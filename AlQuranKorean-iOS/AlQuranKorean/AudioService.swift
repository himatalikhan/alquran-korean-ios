// AudioService.swift
// Port of Android QuranAudioController / QuranMediaPlaybackService (ExoPlayer -> AVPlayer).
// Per-ayah Arabic (EveryAyah, Abu Bakr Al-Shatri), full-surah Korean/Aswat + Saud Al-Shuraim
// from the user's own R2 stream, verse-sync via Quran.com chapter-recitation timings.
// Background audio: UIBackgroundModes audio in Info.plist; Now Playing via MPNowPlayingInfoCenter.

import Foundation
import AVFoundation
import MediaPlayer
import Combine

@MainActor
final class AudioService: ObservableObject {
    static let shared = AudioService()

    @Published private(set) var isPlaying = false
    @Published private(set) var currentSurah: Int?
    @Published private(set) var currentAyah: Int?
    @Published private(set) var mode: RecitationMode = .bilingualVerseSync
    @Published private(set) var isLoading = false
    @Published private(set) var audioError: String?
    private var playbackGeneration = 0
    private var statusObservation: NSKeyValueObservation?
    @Published var playbackSpeed: Double = 1.0 {
        didSet { player?.rate = isPlaying ? Float(playbackSpeed) : 0; player?.defaultRate = Float(playbackSpeed) }
    }

    private var player: AVPlayer?
    private var timeObserver: Any?
    private var ayahs: [AyahItem] = []
    private var timings: [VerseTiming] = []
    private var settings: AppSettings { AppSettings.shared }

    private init() {
        setupAudioSession()
        setupRemoteCommands()
    }

    private func setupAudioSession() {
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [])
            try AVAudioSession.sharedInstance().setActive(true)
        } catch {
            print("AudioService: audio session error: \(error)")
        }
    }

    private func setupRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.resume() }
            return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.pause() }
            return .success
        }
        center.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.playNext() }
            return .success
        }
        center.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.playPrevious() }
            return .success
        }
    }

    private func updateNowPlaying(surah: SurahInfo?, ayah: Int?) {
        var info: [String: Any] = [:]
        if let surah {
            info[MPMediaItemPropertyTitle] = surah.localizedTitle(language: settings.language)
            info[MPMediaItemPropertyArtist] = mode.reciterLabel
            info[MPMediaItemPropertyAlbumTitle] = "Al-Quran Korean"
        }
        if let ayah { info[MPMediaItemPropertyAlbumTrackNumber] = ayah }
        info[MPNowPlayingInfoPropertyPlaybackRate] = isPlaying ? playbackSpeed : 0
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    // MARK: - Verse-sync playback (per-ayah audio)

    func playVerseSync(surah: Int, ayahs: [AyahItem], startAyah: Int, mode: RecitationMode) async {
        stop()
        self.ayahs = ayahs
        self.mode = mode
        self.currentSurah = surah
        isLoading = true
        // Full-surah modes use one MP3 + timings instead of per-ayah files.
        if mode.isFullSurahStreaming {
            await playFullSurah(surah: surah, startAyah: startAyah)
            return
        }
        if settings.quranReciter.isChapterAudio, mode == .bilingualVerseSync || mode == .arabicVerseSync {
            await playChapterSync(surah: surah, startAyah: startAyah)
            isLoading = false
            return
        }
        await playAyah(surah: surah, ayah: startAyah)
        isLoading = false
    }

    /// Verse-sync for reciters whose audio is one MP3 per surah (Afasy, Saud
    /// via Quran.com): seek to each ayah's timestamp and play just that span.
    private func playChapterSync(surah: Int, startAyah: Int) async {
        let generation = playbackGeneration + 1
        playbackGeneration = generation
        guard let url = settings.quranReciter.chapterAudioURL(surahNumber: surah) else { return }
        let chapterTimings = (try? await QuranApiService.shared.fetchReciterVerseTimings(
            surahNumber: surah, reciterId: settings.quranReciter.quranComId)) ?? []
        guard !chapterTimings.isEmpty else {
            audioError = "Could not load reciter timings"; return
        }
        let item = AVPlayerItem(url: url)
        player = AVPlayer(playerItem: item)
        player?.defaultRate = Float(playbackSpeed)
        isPlaying = true
        for ayah in startAyah...ayahs.count {
            guard generation == playbackGeneration else { return }
            guard let timing = chapterTimings.first(where: { $0.ayahNumber == ayah }) else { continue }
            currentAyah = ayah
            updateNowPlaying(surah: SurahCatalog.surah(number: surah), ayah: ayah)
            await player?.seek(to: CMTime(seconds: Double(timing.timestampFromMs) / 1000.0, preferredTimescale: 1000))
            player?.play()
            player?.rate = Float(playbackSpeed)
            let spanMs = max(500, timing.timestampToMs - timing.timestampFromMs)
            try? await Task.sleep(nanoseconds: UInt64(Double(spanMs) * 1_000_000 / max(0.5, playbackSpeed)))
            guard generation == playbackGeneration else { return }
            if mode == .bilingualVerseSync {
                await playTranslationVoice(surah: surah, ayah: ayah)
                guard generation == playbackGeneration else { return }
            }
        }
        stop()
    }

    private func playAyah(surah: Int, ayah: Int) async {
        currentAyah = ayah
        let url: URL?
        switch mode {
        case .bilingualVerseSync, .arabicVerseSync:
            if let folder = settings.quranReciter.everyAyahFolder {
                url = URL(string: "https://everyayah.com/data/\(folder)/\(String(format: "%03d%03d", surah, ayah)).mp3")
            } else {
                url = QuranApiService.buildShatriEveryAyahURL(surahNumber: surah, ayahNumber: ayah)
            }
        case .koreanVerseSync:
            url = QuranApiService.buildQuranEncVerseAudioURL(
                editionKey: settings.koreanEdition.apiKey, surahNumber: surah, ayahNumber: ayah)
        default:
            url = QuranApiService.buildShatriEveryAyahURL(surahNumber: surah, ayahNumber: ayah)
        }
        guard let url else { return }
        audioError = nil
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
        try? AVAudioSession.sharedInstance().setActive(true)
        let item = AVPlayerItem(url: url)
        // If the file cannot load (network blocked, bad URL, simulator with
        // no audio route), AVPlayerItem status becomes .failed and the
        // end-of-item notification never fires — so watch the status and
        // show the real error instead of playing silently forever.
        statusObservation?.invalidate()
        statusObservation = item.observe(\.status, options: [.new]) { [weak self] observed, _ in
            Task { @MainActor in
                guard let self else { return }
                if observed.status == .failed {
                    self.isPlaying = false
                    self.audioError = observed.error?.localizedDescription ?? "Audio failed to load"
                }
            }
        }
        player = AVPlayer(playerItem: item)
        player?.defaultRate = Float(playbackSpeed)
        player?.play()
        player?.rate = Float(playbackSpeed)
        isPlaying = true
        NotificationCenter.default.addObserver(
            forName: .AVPlayerItemFailedToPlayToEndTime, object: item, queue: .main
        ) { [weak self] note in
            Task { @MainActor in
                self?.isPlaying = false
                self?.audioError = (note.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error)?.localizedDescription ?? "Audio failed to load"
            }
        }
        updateNowPlaying(surah: SurahCatalog.surah(number: surah), ayah: ayah)
        // Advance when the ayah finishes; for bilingual mode the translation voice
        // is the next per-ayah file from QuranEnc (same verse key).
        NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                if self.mode == .bilingualVerseSync {
                    // Play the translation voice for the same ayah, then move on.
                    await self.playTranslationVoice(surah: surah, ayah: ayah)
                } else {
                    self.playNext()
                }
            }
        }
    }

    private func playTranslationVoice(surah: Int, ayah: Int) async {
        guard let url = QuranApiService.buildQuranEncVerseAudioURL(
            editionKey: settings.koreanEdition.apiKey, surahNumber: surah, ayahNumber: ayah) else {
            playNext(); return
        }
        let item = AVPlayerItem(url: url)
        player = AVPlayer(playerItem: item)
        player?.defaultRate = Float(playbackSpeed)
        player?.play()
        player?.rate = Float(playbackSpeed)
        isPlaying = true
        NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.playNext() }
        }
    }

    // MARK: - Full-surah playback with verse-sync timings

    private func playFullSurah(surah: Int, startAyah: Int) async {
        let url: URL?
        if mode == .saudAlShuraimFullSurah {
            url = QuranApiService.buildSaudSurahAudioURL(surahNumber: surah)
        } else {
            url = QuranApiService.buildSurahAudioURL(surahNumber: surah)
        }
        guard let url else { return }
        timings = (try? await QuranApiService.shared.fetchReciterVerseTimings(surahNumber: surah)) ?? []
        let item = AVPlayerItem(url: url)
        player = AVPlayer(playerItem: item)
        player?.defaultRate = Float(playbackSpeed)
        player?.play()
        // Seek to the start ayah using timings when available.
        if startAyah > 1, let t = timings.first(where: { $0.ayahNumber == startAyah }) {
            await player?.seek(to: CMTime(seconds: Double(t.timestampFromMs) / 1000.0, preferredTimescale: 1000))
        }
        player?.rate = Float(playbackSpeed)
        isPlaying = true
        currentAyah = startAyah
        updateNowPlaying(surah: SurahCatalog.surah(number: surah), ayah: startAyah)
        addTimeObserver()
        NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.stop() }
        }
        isLoading = false
    }

    private func addTimeObserver() {
        removeTimeObserver()
        guard let player else { return }
        let interval = CMTime(seconds: 0.25, preferredTimescale: 600)
        timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            Task { @MainActor in
                guard let self, !self.timings.isEmpty else { return }
                let ms = Int64(CMTimeGetSeconds(time) * 1000)
                if let t = self.timings.last(where: { $0.timestampFromMs <= ms }) {
                    if self.currentAyah != t.ayahNumber {
                        self.currentAyah = t.ayahNumber
                        self.updateNowPlaying(surah: SurahCatalog.surah(number: self.currentSurah ?? 1), ayah: t.ayahNumber)
                    }
                }
            }
        }
    }

    private func removeTimeObserver() {
        if let observer = timeObserver {
            player?.removeTimeObserver(observer)
            timeObserver = nil
        }
    }

    // MARK: - Controls

    func pause() {
        player?.pause()
        isPlaying = false
        updateNowPlaying(surah: SurahCatalog.surah(number: currentSurah ?? 1), ayah: currentAyah)
    }

    func resume() {
        guard player != nil else { return }
        player?.play()
        player?.rate = Float(playbackSpeed)
        isPlaying = true
        updateNowPlaying(surah: SurahCatalog.surah(number: currentSurah ?? 1), ayah: currentAyah)
    }

    func togglePlayPause() {
        isPlaying ? pause() : resume()
    }

    func playNext() {
        guard let surah = currentSurah, let ayah = currentAyah else { return }
        let next = ayah + 1
        guard next <= ayahs.count else { stop(); return }
        Task { await playAyah(surah: surah, ayah: next) }
    }

    func playPrevious() {
        guard let surah = currentSurah, let ayah = currentAyah, ayah > 1 else { return }
        Task { await playAyah(surah: surah, ayah: ayah - 1) }
    }

    func seekToAyah(_ ayah: Int) {
        guard let surah = currentSurah else { return }
        if mode.isFullSurahStreaming, let t = timings.first(where: { $0.ayahNumber == ayah }) {
            Task { await player?.seek(to: CMTime(seconds: Double(t.timestampFromMs) / 1000.0, preferredTimescale: 1000)) }
            currentAyah = ayah
        } else {
            Task { await playAyah(surah: surah, ayah: ayah) }
        }
    }

    func stop() {
        playbackGeneration += 1
        statusObservation?.invalidate()
        statusObservation = nil
        removeTimeObserver()
        player?.pause()
        player = nil
        isPlaying = false
        isLoading = false
        audioError = nil
        currentSurah = nil
        currentAyah = nil
        ayahs = []
        timings = []
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }
}
