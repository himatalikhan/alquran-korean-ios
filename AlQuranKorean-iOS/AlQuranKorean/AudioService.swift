// AudioService.swift
// Port of Android QuranAudioController / QuranMediaPlaybackService (ExoPlayer -> AVPlayer).
// Per-ayah Arabic (EveryAyah, Abu Bakr Al-Shatri), full-surah "Saud + Korean"
// (the user's own R2 stream: Saud Al-Shuraim + his Korean recording) and
// "Waheed + Korean" (Aswat originals: Waheed Zafar Qasmi + the same Korean
// recording), verse-sync via Quran.com chapter-recitation timings.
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
    /// Language of a one-shot translation playback (reader-screen /
    /// player-bar translation buttons, build 2); nil for all other
    /// playback, so the UI can show which translation is playing.
    @Published private(set) var playingTranslationLanguage: AppLanguage?
    private var playbackGeneration = 0
    /// Hifz repeat session state (settings live in AppSettings).
    /// repeatAyahPlays = times the current ayah has finished in .oneAyah
    /// mode; repeatLoopPlays = times the stretch has finished in
    /// .fromHere/.wholeSurah mode; repeatLoopStart = ayah a stretch
    /// loops back to. All reset by stop(), which playVerseSync calls.
    private var repeatAyahPlays = 0
    private var repeatLoopPlays = 0
    private var repeatLoopStart = 1
    private var sleepTimerTask: Task<Void, Never>?
    private var statusObservation: NSKeyValueObservation?
    private var translationStatusObservation: NSKeyValueObservation?
    /// Block-based NotificationCenter tokens MUST be kept: the token is
    /// thrown away at every addObserver call below, so the end-of-item
    /// notification is either lost (no auto-advance) or leaks a new
    /// observer on every ayah. Keep one set and replace it each time.
    private var notificationTokens: [NSObjectProtocol] = []

    private func observeNotification(name: NSNotification.Name, object: Any?, handler: @escaping @Sendable (Notification) -> Void) {
        // NOTE: this only appends. It used to clear the whole set on every
        // call, which deleted the failure observer registered just before
        // the end-of-item observer — a failed file then played silently
        // forever with no error shown. Callers clear once at their start.
        let token = NotificationCenter.default.addObserver(forName: name, object: object, queue: .main, using: handler)
        notificationTokens.append(token)
    }

    private func removeNotificationObservers() {
        for token in notificationTokens { NotificationCenter.default.removeObserver(token) }
        notificationTokens.removeAll()
    }
    /// QuranEnc hosts NO translation audio for korean_rwwad / korean_hamid
    /// (verified live: 001001.mp3 is HTTP 404), nor for Urdu/English
    /// editions — so the translation voice must be probed, and when it is
    /// missing the app reads the translation aloud with on-device speech
    /// instead of stalling on a dead file.
    private var translationAudioAvailable: Bool?
    private let speechSynthesizer = AVSpeechSynthesizer()
    private var speechDelegate: SpeechFinishDelegate?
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
        // Lock-screen / Control Center stop (build 2): the tester had no
        // way to stop the recitation at all, so stop must be reachable
        // from everywhere playback can be heard.
        center.stopCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.stop() }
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
        // A stretch loops back to where playback started (.fromHere) or
        // to the first ayah (.wholeSurah); .oneAyah counts per ayah.
        repeatLoopStart = (settings.repeatScope == .wholeSurah) ? 1 : startAyah
        isLoading = true
        // Full-surah modes use one MP3 + timings instead of per-ayah files.
        if mode.isFullSurahStreaming {
            await playFullSurah(surah: surah, startAyah: startAyah)
            return
        }
        if settings.quranReciter.isChapterAudio && (mode == .bilingualVerseSync || mode == .arabicVerseSync || mode == .koreanVerseSync) {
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
        guard !ayahs.isEmpty, startAyah <= ayahs.count else { return }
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
        var ayah = startAyah
        while ayah <= ayahs.count {
            guard generation == playbackGeneration else { return }
            guard let timing = chapterTimings.first(where: { $0.ayahNumber == ayah }) else { ayah += 1; continue }
            currentAyah = ayah
            updateNowPlaying(surah: SurahCatalog.surah(number: surah), ayah: ayah)
            await player?.seek(to: CMTime(seconds: Double(timing.timestampFromMs) / 1000.0, preferredTimescale: 1000))
            player?.play()
            player?.rate = Float(playbackSpeed)
            let spanMs = max(500, timing.timestampToMs - timing.timestampFromMs)
            try? await Task.sleep(nanoseconds: UInt64(Double(spanMs) * 1_000_000 / max(0.5, playbackSpeed)))
            guard generation == playbackGeneration else { return }
            if mode == .bilingualVerseSync {
                await playTranslationVoiceSeparate(surah: surah, ayah: ayah)
                guard generation == playbackGeneration else { return }
            }
            // Hifz repeat: same ayah again, or loop the stretch back.
            if shouldReplayCurrentAyah() { continue }
            if ayah >= ayahs.count, shouldLoopStretch() { ayah = repeatLoopStart; continue }
            ayah += 1
        }
        stop()
    }

    private func playAyah(surah: Int, ayah: Int) async {
        removeNotificationObservers()
        currentAyah = ayah
        let url: URL?
        switch mode {
        case .bilingualVerseSync, .arabicVerseSync, .koreanVerseSync:
            if let folder = settings.quranReciter.everyAyahFolder {
                url = URL(string: "https://everyayah.com/data/\(folder)/\(String(format: "%03d%03d", surah, ayah)).mp3")
            } else {
                url = QuranApiService.buildShatriEveryAyahURL(surahNumber: surah, ayahNumber: ayah)
            }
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
        observeNotification(name: .AVPlayerItemFailedToPlayToEndTime, object: item) { [weak self] note in
            Task { @MainActor in
                self?.isPlaying = false
                self?.audioError = (note.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error)?.localizedDescription ?? "Audio failed to load"
            }
        }
        updateNowPlaying(surah: SurahCatalog.surah(number: surah), ayah: ayah)
        // Advance when the ayah finishes; for bilingual / Korean-sync modes
        // the translation voice plays next, then playback moves on.
        // Auto-advance goes through advanceAfterAyah (Hifz repeat lives
        // there); the manual next button uses playNext() and always moves.
        observeNotification(name: .AVPlayerItemDidPlayToEndTime, object: item) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                if self.mode == .bilingualVerseSync || self.mode == .koreanVerseSync {
                    // Play the translation voice for the same ayah, then move on.
                    await self.playTranslationVoice(surah: surah, ayah: ayah)
                } else {
                    self.advanceAfterAyah()
                }
            }
        }
    }

    /// HEAD-probe the translation audio file once per session. Android
    /// probes the same URL and skips the voice when it is missing; iOS did
    /// not, so bilingual mode stalled on ayah 1 waiting for a file that
    /// does not exist.
    private func probeTranslationAudioIfNeeded() async {
        if translationAudioAvailable != nil { return }
        guard let url = QuranApiService.buildQuranEncVerseAudioURL(
            editionKey: settings.koreanEdition.apiKey, surahNumber: 1, ayahNumber: 1) else {
            translationAudioAvailable = false; return
        }
        var request = URLRequest(url: url)
        request.httpMethod = "HEAD"
        request.timeoutInterval = 10
        do {
            let (_, response) = try await URLSession.shared.data(for: request)
            translationAudioAvailable = (response as? HTTPURLResponse)?.statusCode == 200
        } catch {
            translationAudioAvailable = false
        }
    }

    /// Read the translation aloud with the device's own voice, in the
    /// chosen language (Korean / Urdu / English). Used when no recorded
    /// translation audio exists for that language.
    private func speakTranslation(surah: Int, ayah: Int, language: AppLanguage? = nil) async {
        let language = language ?? settings.language
        guard let item = ayahs.first(where: { $0.ayahNumber == ayah }) else { return }
        let text = item.translation(for: language)
        guard !text.isEmpty else { return }
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: language.speechCode)
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * Float(max(0.5, min(2.0, playbackSpeed)))
        // Safety timeout: if the device voice never finishes (no voice
        // installed, audio route gone), stop waiting instead of stalling
        // playback on this ayah forever. This must be far longer than real
        // speech: the device voice reads Korean at roughly 5–6 chars/sec,
        // and a slower playback speed stretches it further — a 171-char
        // ayah like 2:25 takes ~31s at normal speed. The old ~10 chars/sec
        // estimate cut long ayahs off mid-way (2:20, 2:25). 4 chars/sec
        // plus the real playback speed leaves a wide margin; the timeout
        // only ever fires when speech is genuinely stuck.
        // The timeout is a plain Task (it inherits the MainActor, so it may
        // touch the synthesizer); stopping the speech fires the delegate's
        // didCancel, which resumes the continuation below.
        let timeoutSeconds = max(30.0, Double(text.count) / 4.0 / max(0.5, min(2.0, playbackSpeed)))
        let timeoutTask = Task {
            try? await Task.sleep(nanoseconds: UInt64(timeoutSeconds * 1_000_000_000))
            speechSynthesizer.stopSpeaking(at: .immediate)
        }
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let delegate = SpeechFinishDelegate { continuation.resume() }
            self.speechDelegate = delegate
            speechSynthesizer.delegate = delegate
            speechSynthesizer.speak(utterance)
        }
        timeoutTask.cancel()
        speechSynthesizer.delegate = nil
        speechDelegate = nil
    }

    private func playTranslationVoice(surah: Int, ayah: Int) async {
        removeNotificationObservers()
        let voice = settings.translationVoice
        // Device voice: read the translation aloud in the interface language.
        if voice == .device {
            await speakTranslation(surah: surah, ayah: ayah)
            advanceAfterAyah(); return
        }
        // Korean QuranEnc audio does not exist (verified 404) — fall back
        // to the device voice in Korean instead of stalling.
        if voice == .koreanQuranEnc {
            await probeTranslationAudioIfNeeded()
            if translationAudioAvailable == false {
                await speakTranslation(surah: surah, ayah: ayah, language: .korean)
                advanceAfterAyah(); return
            }
        }
        guard let url = QuranApiService.buildTranslationVoiceURL(
            voice: voice, editionKey: settings.koreanEdition.apiKey, surahNumber: surah, ayahNumber: ayah) else {
            await speakTranslation(surah: surah, ayah: ayah, language: voice.language)
            advanceAfterAyah(); return
        }
        let item = AVPlayerItem(url: url)
        // A failed translation file falls back to the device voice in that
        // language, then advances — never stalls the whole playback.
        translationStatusObservation?.invalidate()
        translationStatusObservation = item.observe(\.status, options: [.new]) { [weak self] observed, _ in
            Task { @MainActor in
                if observed.status == .failed, let self {
                    await self.speakTranslation(surah: surah, ayah: ayah, language: voice.language)
                    self.advanceAfterAyah()
                }
            }
        }
        player = AVPlayer(playerItem: item)
        player?.defaultRate = Float(playbackSpeed)
        player?.play()
        player?.rate = Float(playbackSpeed)
        isPlaying = true
        observeNotification(name: .AVPlayerItemDidPlayToEndTime, object: item) { [weak self] _ in
            Task { @MainActor in self?.advanceAfterAyah() }
        }
    }

    /// Translation voice for chapter-audio mode. Uses its OWN player and
    /// waits for the file's duration, so it never touches the chapter
    /// player or triggers playNext() (the shared playTranslationVoice does
    /// both, which broke chapter sync after the first ayah).
    private func playTranslationVoiceSeparate(surah: Int, ayah: Int) async {
        let voice = settings.translationVoice
        if voice == .device {
            await speakTranslation(surah: surah, ayah: ayah)
            return
        }
        if voice == .koreanQuranEnc {
            await probeTranslationAudioIfNeeded()
            if translationAudioAvailable == false {
                await speakTranslation(surah: surah, ayah: ayah, language: .korean)
                return
            }
        }
        guard let url = QuranApiService.buildTranslationVoiceURL(
            voice: voice, editionKey: settings.koreanEdition.apiKey, surahNumber: surah, ayahNumber: ayah) else {
            await speakTranslation(surah: surah, ayah: ayah, language: voice.language)
            return
        }
        let item = AVPlayerItem(url: url)
        let translationPlayer = AVPlayer(playerItem: item)
        translationPlayer.defaultRate = Float(playbackSpeed)
        translationPlayer.play()
        translationPlayer.rate = Float(playbackSpeed)
        let duration = try? await item.asset.load(.duration)
        let seconds = duration.map { CMTimeGetSeconds($0) } ?? 0
        if seconds.isFinite, seconds > 0 {
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000 / max(0.5, playbackSpeed)))
        } else {
            // No duration = the file did not load: read the translation
            // aloud instead of silently waiting 2 seconds.
            translationPlayer.pause()
            await speakTranslation(surah: surah, ayah: ayah, language: voice.language)
            return
        }
        translationPlayer.pause()
    }

    // MARK: - One-shot translation playback (build 2)

    /// Play one ayah's translation audio in the given language, once.
    /// Used by the translation buttons on the reader screen and in the
    /// player bar. Stops any recitation first, then plays only that
    /// translation and stops again when it finishes — it never advances
    /// to the next ayah.
    func playTranslationOnly(surah: Int, ayahs: [AyahItem], ayah: Int, language: AppLanguage) async {
        stop()
        self.ayahs = ayahs
        self.mode = .koreanVerseSync
        self.currentSurah = surah
        self.currentAyah = ayah
        self.playingTranslationLanguage = language
        isLoading = true
        let voice = voiceForTranslation(language: language)
        await playTranslationOneShot(surah: surah, ayah: ayah, voice: voice, language: language)
        isLoading = false
    }

    /// Recorded voice for a translation language: the voice chosen in
    /// Settings when it reads that language, else the default recorded
    /// voice for the language (Shamshad Ali Khan for Urdu, Ibrahim Walk
    /// for English, QuranEnc for Korean — which falls back to the device
    /// voice, since QuranEnc hosts no Korean translation audio).
    private func voiceForTranslation(language: AppLanguage) -> TranslationVoice {
        let chosen = settings.translationVoice
        if chosen != .device && chosen.language == language { return chosen }
        switch language {
        case .urdu: return .urduShamshad
        case .english: return .englishIbrahimWalk
        case .korean: return .koreanQuranEnc
        }
    }

    /// Play one recorded translation file (or read it aloud with the
    /// device voice when no recording exists), then stop. A failed file
    /// falls back to the device voice instead of stalling or playing
    /// silently — the same rule as the verse-sync translation voice.
    private func playTranslationOneShot(surah: Int, ayah: Int, voice: TranslationVoice, language: AppLanguage) async {
        if voice == .device {
            await speakTranslation(surah: surah, ayah: ayah, language: language)
            stop()
            return
        }
        if voice == .koreanQuranEnc {
            await probeTranslationAudioIfNeeded()
            if translationAudioAvailable == false {
                await speakTranslation(surah: surah, ayah: ayah, language: language)
                stop()
                return
            }
        }
        guard let url = QuranApiService.buildTranslationVoiceURL(
            voice: voice, editionKey: settings.koreanEdition.apiKey, surahNumber: surah, ayahNumber: ayah) else {
            await speakTranslation(surah: surah, ayah: ayah, language: language)
            stop()
            return
        }
        removeNotificationObservers()
        let item = AVPlayerItem(url: url)
        statusObservation?.invalidate()
        statusObservation = item.observe(\.status, options: [.new]) { [weak self] observed, _ in
            Task { @MainActor in
                guard let self else { return }
                if observed.status == .failed {
                    await self.speakTranslation(surah: surah, ayah: ayah, language: language)
                    self.stop()
                }
            }
        }
        player = AVPlayer(playerItem: item)
        player?.defaultRate = Float(playbackSpeed)
        player?.play()
        player?.rate = Float(playbackSpeed)
        isPlaying = true
        updateNowPlaying(surah: SurahCatalog.surah(number: surah), ayah: ayah)
        observeNotification(name: .AVPlayerItemDidPlayToEndTime, object: item) { [weak self] _ in
            Task { @MainActor in self?.stop() }
        }
    }

    // MARK: - Full-surah playback with verse-sync timings

    private func playFullSurah(surah: Int, startAyah: Int) async {
        removeNotificationObservers()
        // Build 2 — the two full-surah modes were swapped:
        // "Saud + Korean" is the R2 file: Saud Al-Shuraim's Arabic +
        // Zubair's own Korean recording (2000). It is a DIFFERENT Saud
        // recording from quranicaudio's, so Quran.com Saud timings do NOT
        // match it: no timings, no seeking, no ayah highlight here.
        // "Waheed + Korean" is the Aswat original: Waheed Zafar Qasmi's
        // Arabic + the same Korean recording. No timings exist for Waheed
        // anywhere, so it plays without sync too. Surah 2 comes in 4 parts
        // on Aswat and is queued in order.
        let urls: [URL]
        if mode == .saudAlShuraimFullSurah {
            urls = QuranApiService.buildSurahAudioURL(surahNumber: surah).map { [$0] } ?? []
        } else {
            urls = QuranApiService.buildAswatSurahAudioURLs(surahNumber: surah)
        }
        guard !urls.isEmpty else {
            audioError = "Audio file not found for this surah"
            isLoading = false
            return
        }
        timings = []
        let items = urls.map { AVPlayerItem(url: $0) }
        let firstItem = items[0]
        let lastItem = items[items.count - 1]
        if urls.count > 1 {
            player = AVQueuePlayer(items: items)
        } else {
            player = AVPlayer(playerItem: firstItem)
        }
        // A file that cannot load (network blocked, host unreachable)
        // must show its error instead of playing silently forever.
        statusObservation?.invalidate()
        statusObservation = firstItem.observe(\.status, options: [.new]) { [weak self] observed, _ in
            Task { @MainActor in
                guard let self else { return }
                if observed.status == .failed {
                    self.isPlaying = false
                    self.audioError = observed.error?.localizedDescription ?? "Audio failed to load"
                }
            }
        }
        player?.defaultRate = Float(playbackSpeed)
        player?.play()
        // Seek to the start ayah using timings when available (none for
        // these two modes, so playback starts at the file's beginning).
        if startAyah > 1, let t = timings.first(where: { $0.ayahNumber == startAyah }) {
            await player?.seek(to: CMTime(seconds: Double(t.timestampFromMs) / 1000.0, preferredTimescale: 1000))
        }
        player?.rate = Float(playbackSpeed)
        isPlaying = true
        currentAyah = startAyah
        updateNowPlaying(surah: SurahCatalog.surah(number: surah), ayah: startAyah)
        addTimeObserver()
        observeNotification(name: .AVPlayerItemDidPlayToEndTime, object: lastItem) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                // Full-surah modes are one file, so one ayah cannot repeat
                // on its own: any repeat scope loops the whole surah file
                // (for .oneAyah the file itself is the loop, counted the
                // same way as a stretch).
                var shouldLoop = false
                if self.settings.repeatScope == .oneAyah {
                    let loopsDone = self.repeatLoopPlays + 1
                    if self.settings.repeatTimes == 0 || loopsDone < self.settings.repeatTimes {
                        self.repeatLoopPlays = loopsDone
                        shouldLoop = true
                    }
                } else if self.settings.repeatScope != .off {
                    shouldLoop = self.shouldLoopStretch()
                }
                if shouldLoop {
                    await self.playFullSurah(surah: surah, startAyah: self.repeatLoopStart)
                } else {
                    self.stop()
                }
            }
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
        speechSynthesizer.pauseSpeaking(at: .word)
        isPlaying = false
        updateNowPlaying(surah: SurahCatalog.surah(number: currentSurah ?? 1), ayah: currentAyah)
    }

    func resume() {
        guard player != nil else { return }
        speechSynthesizer.continueSpeaking()
        player?.play()
        player?.rate = Float(playbackSpeed)
        isPlaying = true
        updateNowPlaying(surah: SurahCatalog.surah(number: currentSurah ?? 1), ayah: currentAyah)
    }

    func togglePlayPause() {
        isPlaying ? pause() : resume()
    }

    // MARK: - Hifz repeat

    /// .oneAyah: should the ayah that just finished play again? Counts
    /// completed plays; repeatTimes is the TOTAL plays (0 = loop forever).
    private func shouldReplayCurrentAyah() -> Bool {
        guard settings.repeatScope == .oneAyah else { return false }
        let playsDone = repeatAyahPlays + 1
        if settings.repeatTimes == 0 || playsDone < settings.repeatTimes {
            repeatAyahPlays = playsDone
            return true
        }
        repeatAyahPlays = 0
        return false
    }

    /// .fromHere/.wholeSurah: should the stretch that just finished loop
    /// back to repeatLoopStart? Counts completed loops the same way.
    private func shouldLoopStretch() -> Bool {
        guard settings.repeatScope == .fromHere || settings.repeatScope == .wholeSurah else { return false }
        let loopsDone = repeatLoopPlays + 1
        if settings.repeatTimes == 0 || loopsDone < settings.repeatTimes {
            repeatLoopPlays = loopsDone
            return true
        }
        return false
    }

    /// Auto-advance after an ayah (and its translation voice) finishes.
    /// Repeat is applied here; the manual next button uses playNext().
    private func advanceAfterAyah() {
        guard let surah = currentSurah, let ayah = currentAyah else { return }
        if shouldReplayCurrentAyah() {
            Task { await playAyah(surah: surah, ayah: ayah) }
            return
        }
        if ayah >= ayahs.count, shouldLoopStretch() {
            Task { await playAyah(surah: surah, ayah: repeatLoopStart) }
            return
        }
        advanceToNextAyah()
    }

    private func advanceToNextAyah() {
        guard let surah = currentSurah, let ayah = currentAyah else { return }
        let next = ayah + 1
        guard next <= ayahs.count else { stop(); return }
        if mode.isFullSurahStreaming {
            // One file for the whole surah: seek inside it, don't swap in
            // a per-ayah file (the old code played Shatri verse audio here).
            seekToAyah(next)
        } else if settings.quranReciter.isChapterAudio && (mode == .bilingualVerseSync || mode == .arabicVerseSync || mode == .koreanVerseSync) {
            // Chapter-audio mode: restart the timing loop from the next ayah.
            Task { await playChapterSync(surah: surah, startAyah: next) }
        } else {
            Task { await playAyah(surah: surah, ayah: next) }
        }
    }

    /// Manual next (player bar / lock screen): always move on, fresh
    /// repeat count for the new ayah.
    func playNext() {
        repeatAyahPlays = 0
        advanceToNextAyah()
    }

    func playPrevious() {
        guard let surah = currentSurah, let ayah = currentAyah, ayah > 1 else { return }
        repeatAyahPlays = 0
        if mode.isFullSurahStreaming {
            seekToAyah(ayah - 1)
        } else if settings.quranReciter.isChapterAudio && (mode == .bilingualVerseSync || mode == .arabicVerseSync || mode == .koreanVerseSync) {
            Task { await playChapterSync(surah: surah, startAyah: ayah - 1) }
        } else {
            Task { await playAyah(surah: surah, ayah: ayah - 1) }
        }
    }

    // MARK: - Sleep timer

    /// Arm (or cancel, with 0) a timer that stops playback after the
    /// given minutes. Called from the three-dots menu when the user
    /// changes the sleep-timer setting; stop() cancels it.
    func setSleepTimer(minutes: Int) {
        sleepTimerTask?.cancel()
        sleepTimerTask = nil
        guard minutes > 0 else { return }
        sleepTimerTask = Task {
            try? await Task.sleep(nanoseconds: UInt64(minutes) * 60_000_000_000)
            guard !Task.isCancelled else { return }
            stop()
        }
    }

    func seekToAyah(_ ayah: Int) {
        guard let surah = currentSurah else { return }
        repeatAyahPlays = 0
        if mode.isFullSurahStreaming {
            // Without timings (Aswat/Waheed mode) seeking is impossible —
            // do nothing instead of silently playing a different reciter.
            guard let t = timings.first(where: { $0.ayahNumber == ayah }) else { return }
            Task { await player?.seek(to: CMTime(seconds: Double(t.timestampFromMs) / 1000.0, preferredTimescale: 1000)) }
            currentAyah = ayah
        } else {
            Task { await playAyah(surah: surah, ayah: ayah) }
        }
    }

    func stop() {
        playbackGeneration += 1
        sleepTimerTask?.cancel()
        sleepTimerTask = nil
        repeatAyahPlays = 0
        repeatLoopPlays = 0
        statusObservation?.invalidate()
        statusObservation = nil
        translationStatusObservation?.invalidate()
        translationStatusObservation = nil
        removeNotificationObservers()
        speechSynthesizer.stopSpeaking(at: .immediate)
        removeTimeObserver()
        player?.pause()
        player = nil
        isPlaying = false
        isLoading = false
        audioError = nil
        playingTranslationLanguage = nil
        currentSurah = nil
        currentAyah = nil
        ayahs = []
        timings = []
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }
}

// MARK: - Speech delegate (resumes the waiting task when TTS finishes)

private final class SpeechFinishDelegate: NSObject, AVSpeechSynthesizerDelegate {
    private var onFinish: (() -> Void)?
    private var didFinish = false

    init(onFinish: @escaping () -> Void) {
        self.onFinish = onFinish
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        guard !didFinish else { return }
        didFinish = true
        onFinish?()
        onFinish = nil
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        guard !didFinish else { return }
        didFinish = true
        onFinish?()
        onFinish = nil
    }
}
