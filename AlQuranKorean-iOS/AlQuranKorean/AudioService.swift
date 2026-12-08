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
    /// True while the Korean translation phase of the Shatri + Korean mode
    /// is playing (Shatri's Arabic ayah finished, R2 Korean ayah audio
    /// playing). currentAyah stays on the ayah through both phases, so
    /// the highlight and auto-scroll do not move between them.
    @Published private(set) var isPlayingKoreanTranslation = false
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
            if mode == .shatriKoreanVerseSync {
                // Paired mode pairs the Korean audio with the reciter
                // chosen in Settings (default Shatri), so Now Playing
                // names that reciter.
                info[MPMediaItemPropertyArtist] = "\(settings.quranReciter.title) + Korean"
            } else {
                info[MPMediaItemPropertyArtist] = mode.reciterLabel
            }
            info[MPMediaItemPropertyAlbumTitle] = "Al-Quran Korean"
        }
        if let ayah { info[MPMediaItemPropertyAlbumTrackNumber] = ayah }
        info[MPNowPlayingInfoPropertyPlaybackRate] = isPlaying ? playbackSpeed : 0
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    // MARK: - Verse-sync playback (per-ayah audio)

    func playVerseSync(surah: Int, ayahs: [AyahItem], startAyah: Int, mode: RecitationMode) async {
        stop()
        // Build 8 — keep the screen on while playback is active when the
        // user asked for it in Settings; stop() below turns it off again.
        UIApplication.shared.isIdleTimerDisabled = settings.keepScreenOn
        self.ayahs = ayahs
        self.mode = mode
        self.currentSurah = surah
        // Build 7 — anchor the reader to the tapped ayah from the first
        // moment: currentAyah used to stay nil through the whole
        // isti'adha/basmala intro, so nothing scrolled or highlighted
        // the tapped ayah until the intro finished.
        self.currentAyah = startAyah
        // A stretch loops back to where playback started (.fromHere) or
        // to the first ayah (.wholeSurah); .oneAyah counts per ayah.
        repeatLoopStart = (settings.repeatScope == .wholeSurah) ? 1 : startAyah
        isLoading = true
        // Full-surah modes use one MP3 + timings instead of per-ayah files.
        if mode.isFullSurahStreaming {
            await playFullSurah(surah: surah, startAyah: startAyah)
            return
        }
        if settings.quranReciter.isChapterAudio && (mode == .bilingualVerseSync || mode == .arabicVerseSync || mode == .koreanVerseSync || mode == .shatriKoreanVerseSync) {
            await playChapterSync(surah: surah, startAyah: startAyah)
            isLoading = false
            return
        }
        // Build 6 — recitation intro: isti'adha + basmala in the
        // reciter's own voice before the requested ayah (also when
        // starting mid-surah). Full-surah and chapter-audio paths
        // returned above and never reach here. If playback was stopped
        // during the intro, do not start the ayah.
        let generation = playbackGeneration
        await playRecitationIntro(surah: surah, generation: generation)
        // Build 7 — a stop during the intro used to return here with
        // currentSurah set and no player, so the bar's play button called
        // resume() (a no-op with player == nil) and playback looked dead
        // for good. Clear the stranded state so the bar restarts cleanly.
        guard generation == playbackGeneration else {
            currentSurah = nil
            currentAyah = nil
            isLoading = false
            return
        }
        await playAyah(surah: surah, ayah: startAyah)
        isLoading = false
    }

    /// Build 6 — recitation intro (user request 2026-12-05): before Arabic
    /// recitation starts — from the surah start or from an ayah in the
    /// middle — play أعوذ بالله من الشيطان الرجيم then بسم الله الرحمن
    /// الرحيم in the reciter's own voice, then the requested ayah.
    /// - Surah 1: isti'adha only (the basmala IS ayah 1, must not repeat).
    /// - Surah 9: isti'adha only (no basmala in this surah).
    /// - Full-surah streaming and chapter-audio reciters never reach here
    ///   (they returned early in playVerseSync — their recordings already
    ///   include the basmala).
    /// - Isti'adha comes from EveryAyah (audhubillah.mp3) in the
    ///   reciter's own voice where one exists — Shatri and Saud host
    ///   one; Basit and Afasy do not (verified 404), so they fall back
    ///   to Shatri's clip. A missing or failed clip is skipped silently
    ///   by playIntroClip and never blocks the ayah. The old bundled
    ///   istiaadha.mp3 fallback is gone: the user never recorded it, and
    ///   the remote clip is verified live.
    private func playRecitationIntro(surah: Int, generation: Int) async {
        guard generation == playbackGeneration else { return }
        // Isti'adha — EveryAyah, in the reciter's own voice (build 8).
        if let istiaadhaURL = istiaadhaURL() {
            await playIntroClip(url: istiaadhaURL, generation: generation)
            guard generation == playbackGeneration else { return }
        }
        // Basmala — Surah 1 and Surah 9 have none here (see above).
        guard surah != 1, surah != 9 else { return }
        guard let basmalaURL = basmalaURL() else { return }
        await playIntroClip(url: basmalaURL, generation: generation)
    }

    /// The isti'adha (audhubillah.mp3) in the reciter's own voice, from
    /// EveryAyah (build 8). The paired mode uses the reciter chosen in
    /// Settings (default Shatri), so there is no mode special-case here:
    /// the switch below already resolves it. Basit and Afasy host no
    /// audhubillah.mp3 in their EveryAyah folders (verified 404), so
    /// they fall back to Shatri's clip rather than silence. NOTE:
    /// chapter-audio reciters (Saud, Afasy) never reach the intro in
    /// the current flows — playVerseSync routes them to
    /// playChapterSync — so the Saud branch below only takes effect if
    /// a future path routes Saud through the intro.
    private func istiaadhaURL() -> URL? {
        let shatriURL = URL(string: "https://everyayah.com/data/Abu_Bakr_Ash-Shaatree_128kbps/audhubillah.mp3")
        switch settings.quranReciter {
        case .shatri:
            return shatriURL
        case .saud:
            return URL(string: "https://everyayah.com/data/Saood_ash-Shuraym_64kbps/audhubillah.mp3")
        case .abdulBasit, .afasy:
            return shatriURL
        }
    }

    /// The basmala in the current reciter's own voice: surah 1, ayah 1 of
    /// the per-ayah audio, resolved exactly like playAyah (downloaded file
    /// first, then the reciter's EveryAyah folder, then the Shatri fallback).
    private func basmalaURL() -> URL? {
        if let local = DownloadStore.shared.localFileURL(surah: 1, ayah: 1, reciter: settings.quranReciter) {
            return local
        }
        switch mode {
        case .bilingualVerseSync, .arabicVerseSync, .koreanVerseSync, .shatriKoreanVerseSync:
            // The paired mode uses the reciter chosen in Settings
            // (default Shatri), so the basmala is that reciter's
            // Al-Fatihah ayah 1.
            if let folder = settings.quranReciter.everyAyahFolder {
                return URL(string: "https://everyayah.com/data/\(folder)/\(String(format: "%03d%03d", 1, 1)).mp3")
            }
            return QuranApiService.buildShatriEveryAyahURL(surahNumber: 1, ayahNumber: 1)
        default:
            return QuranApiService.buildShatriEveryAyahURL(surahNumber: 1, ayahNumber: 1)
        }
    }

    /// Play one intro clip (isti'adha or basmala) and wait for it to end.
    /// Deliberately NOT like playAyah: it sets no currentAyah (the reader
    /// must not highlight or scroll to the wrong ayah), installs no
    /// end-of-item advance observer and no status observation (a failed
    /// intro clip is skipped silently, never an error), and never touches
    /// now-playing info. The wait is a poll loop, not a continuation, so a
    /// stop during the intro can never resume a dead continuation: stop()
    /// bumps playbackGeneration and the loop bails at the next check. A
    /// clip that never becomes ready (no network, bad URL) is skipped
    /// after ~10 s, and a loaded clip whose length stays unknown is
    /// skipped after ~60 s of playing, so the ayah is never stalled. A
    /// paused player does not count toward the cap — pausing during the
    /// intro waits for resume, as the user expects.
    private func playIntroClip(url: URL, generation: Int) async {
        guard generation == playbackGeneration else { return }
        let item = AVPlayerItem(url: url)
        player = AVPlayer(playerItem: item)
        player?.defaultRate = Float(playbackSpeed)
        player?.play()
        player?.rate = Float(playbackSpeed)
        isPlaying = true
        var waitedForReady: TimeInterval = 0
        var waitedPlaying: TimeInterval = 0
        while generation == playbackGeneration, !Task.isCancelled {
            if item.status == .failed { return }
            if item.status == .readyToPlay {
                let duration = item.duration.seconds
                if duration.isFinite, duration > 0,
                   item.currentTime().seconds >= duration - 0.15 {
                    return
                }
                if player?.timeControlStatus == .playing {
                    waitedPlaying += 0.2
                    if waitedPlaying > 60 { return }
                }
            } else {
                waitedForReady += 0.2
                if waitedForReady > 10 { return }
            }
            try? await Task.sleep(nanoseconds: 200_000_000)
        }
    }

    /// Verse-sync for reciters whose audio is one MP3 per surah (Afasy, Saud
    /// via Quran.com): seek to each ayah's timestamp and play just that span.
    private func playChapterSync(surah: Int, startAyah: Int) async {
        guard !ayahs.isEmpty, startAyah <= ayahs.count else { return }
        let generation = playbackGeneration + 1
        playbackGeneration = generation
        // Offline download (build 5): play the downloaded whole-surah
        // file when the surah was downloaded for this reciter; stream
        // otherwise. Timings are cached on first fetch, so a downloaded
        // surah also plays fully offline (timings need no network then).
        let url = DownloadStore.shared.localChapterFileURL(surah: surah, reciter: settings.quranReciter)
            ?? settings.quranReciter.chapterAudioURL(surahNumber: surah)
        guard let url else { return }
        let chapterTimings: [VerseTiming]
        if let cached = DownloadStore.shared.cachedTimings(surah: surah, reciter: settings.quranReciter) {
            chapterTimings = cached
        } else {
            chapterTimings = (try? await QuranApiService.shared.fetchReciterVerseTimings(
                surahNumber: surah, reciterId: settings.quranReciter.quranComId)) ?? []
            if !chapterTimings.isEmpty {
                DownloadStore.shared.saveTimings(chapterTimings, surah: surah, reciter: settings.quranReciter)
            }
        }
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
                // Pause the chapter player while the translation plays on
                // its own player, or the next ayah's Arabic overlaps it.
                player?.pause()
                await playTranslationVoiceSeparate(surah: surah, ayah: ayah)
                guard generation == playbackGeneration else { return }
            } else if mode == .shatriKoreanVerseSync {
                // Paired mode with a chapter-audio reciter (Afasy/Saud):
                // pause the chapter player while the Korean clip plays
                // on its own player, or the next ayah's Arabic overlaps
                // it. The next loop iteration seeks and resumes it.
                player?.pause()
                await playKoreanAyahAudioSeparate(surah: surah, ayah: ayah)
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
        // A new ayah starts with its Arabic phase (also when Next/Previous
        // is tapped during the Korean phase): the Korean flag belongs to
        // the phase that just ended.
        isPlayingKoreanTranslation = false
        // Build 7 — generation stamp for this ayah's observers. A stop
        // and restart leaves already-dispatched end-of-item Tasks in
        // flight; without this check they run against the NEW playback,
        // wipe its observers and advance it to the wrong ayah.
        let generation = playbackGeneration
        let url: URL?
        // Paired mode: the Arabic is the reciter chosen in Settings
        // (default Shatri) — same resolution as the other verse-sync
        // modes (downloaded file first, then the reciter's EveryAyah
        // folder, then the Shatri fallback).
        if let local = DownloadStore.shared.localFileURL(surah: surah, ayah: ayah, reciter: settings.quranReciter) {
            // Offline download (build 5): play the downloaded 64kbps file
            // for this ayah when the surah was downloaded for the current
            // reciter; stream from EveryAyah otherwise. localFileURL is
            // nil unless the file is on disk, so a missing/partial
            // download just streams.
            url = local
        } else {
            switch mode {
            case .bilingualVerseSync, .arabicVerseSync, .koreanVerseSync, .shatriKoreanVerseSync:
                if let folder = settings.quranReciter.everyAyahFolder {
                    url = URL(string: "https://everyayah.com/data/\(folder)/\(String(format: "%03d%03d", surah, ayah)).mp3")
                } else {
                    url = QuranApiService.buildShatriEveryAyahURL(surahNumber: surah, ayahNumber: ayah)
                }
            default:
                url = QuranApiService.buildShatriEveryAyahURL(surahNumber: surah, ayahNumber: ayah)
            }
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
                guard let self, generation == self.playbackGeneration else { return }
                self.isPlaying = false
                self.audioError = (note.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error)?.localizedDescription ?? "Audio failed to load"
            }
        }
        updateNowPlaying(surah: SurahCatalog.surah(number: surah), ayah: ayah)
        // Advance when the ayah finishes; for bilingual / Korean-sync modes
        // the translation voice plays next, then playback moves on.
        // Auto-advance goes through advanceAfterAyah (Hifz repeat lives
        // there); the manual next button uses playNext() and always moves.
        observeNotification(name: .AVPlayerItemDidPlayToEndTime, object: item) { [weak self] _ in
            Task { @MainActor in
                guard let self, generation == self.playbackGeneration else { return }
                if self.mode == .shatriKoreanVerseSync {
                    // Arabic finished — play the Korean translation for the
                    // same ayah from R2, then move on.
                    await self.playKoreanAyahAudio(surah: surah, ayah: ayah)
                } else if self.mode == .bilingualVerseSync || self.mode == .koreanVerseSync {
                    // Play the translation voice for the same ayah, then move on.
                    await self.playTranslationVoice(surah: surah, ayah: ayah, generation: generation)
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

    /// Best-effort male voice for a language (build 5: every speaking
    /// voice must be male, never female). iOS exposes no gender on
    /// AVSpeechSynthesisVoice, so this matches the voice name against the
    /// known male system voices per language — Daniel / Fred / Alex for
    /// English, Jorge / Diego / Juan for Spanish. For Korean, Urdu, Hindi
    /// and Bengali no male voice names are known to ship with iOS, so
    /// those return nil and the caller uses the default voice for the
    /// locale (the settled rule: use whatever voice is available when no
    /// male voice exists). Returns nil when no male voice is installed.
    private static func preferredMaleVoice(for speechCode: String) -> AVSpeechSynthesisVoice? {
        let maleNamesByLanguage: [String: [String]] = [
            "en": ["daniel", "fred", "alex", "aaron", "albert", "gordon", "ralph", "junior", "thomas"],
            "es": ["jorge", "diego", "juan"]
        ]
        let prefix = String(speechCode.prefix(2))
        guard let maleNames = maleNamesByLanguage[prefix], !maleNames.isEmpty else { return nil }
        let voices = AVSpeechSynthesisVoice.speechVoices()
        // Exact locale first (e.g. es-ES), then any voice for the language.
        let ordered = voices.filter { $0.language == speechCode }
            + voices.filter { $0.language != speechCode && $0.language.hasPrefix(prefix) }
        for voice in ordered {
            let words = voice.name.lowercased().split(whereSeparator: { !$0.isLetter }).map(String.init)
            if maleNames.contains(where: { words.contains($0) }) { return voice }
        }
        return nil
    }

    /// Read the translation aloud with the device's own voice, in the
    /// interface language. Used when no recorded translation audio exists
    /// for that language.
    private func speakTranslation(surah: Int, ayah: Int, language: AppLanguage? = nil) async {
        let language = language ?? settings.language
        guard let item = ayahs.first(where: { $0.ayahNumber == ayah }) else { return }
        let text = item.translation(for: language)
        guard !text.isEmpty else { return }
        let utterance = AVSpeechUtterance(string: text)
        // Build 8 — watch item: when the phone has NO voice for this
        // language at all (both lookups nil), say nothing and move on.
        // Speaking with the system default (usually English) would
        // garble the text — e.g. reading Urdu ، as "comma" — which is
        // worse than silence; the caller advances to the next ayah.
        guard let voice = Self.preferredMaleVoice(for: language.speechCode)
            ?? AVSpeechSynthesisVoice(language: language.speechCode) else { return }
        utterance.voice = voice
        // Build 8 — TTS tuning (one place, covers all TTS languages):
        // low/heavy pitch, slow and gentle, full volume. Volume 1.0 is
        // already the iOS maximum — it cannot be forced above the ayah
        // recitation, only matched; a real iPhone must judge the balance.
        utterance.pitchMultiplier = 0.85
        utterance.volume = 1.0
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * Float(max(0.5, min(2.0, playbackSpeed))) * 0.85
        // Safety timeout: if the device voice never finishes (audio route
        // gone), stop waiting instead of stalling playback on this ayah
        // forever. This must be far longer than real speech: the device
        // voice reads Korean at roughly 5–6 chars/sec, and a slower
        // playback speed stretches it further — a 171-char ayah like
        // 2:25 takes ~31s at normal speed. The old ~10 chars/sec
        // estimate cut long ayahs off mid-way (2:20, 2:25). 4 chars/sec
        // plus the real playback speed leaves a wide margin; the build-8
        // slowdown (×0.85 on the rate) stretches speech by ~1.18×, so
        // the margin drops to 3.4 chars/sec (4.0 × 0.85). The timeout
        // only ever fires when speech is genuinely stuck.
        // The timeout is a plain Task (it inherits the MainActor, so it may
        // touch the synthesizer); stopping the speech fires the delegate's
        // didCancel, which resumes the continuation below.
        let timeoutSeconds = max(30.0, Double(text.count) / 3.4 / max(0.5, min(2.0, playbackSpeed)))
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

    /// Build 7 — `generation` is the playbackGeneration captured by
    /// playAyah for this ayah. A stop and restart during the (long)
    /// translation voice must not let this stale voice advance the NEW
    /// playback, so every advance below is gated on it.
    private func playTranslationVoice(surah: Int, ayah: Int, generation: Int) async {
        removeNotificationObservers()
        // The language whose text is shown (and whose text TTS must read
        // if the recording fails). NOT voice.language: the resolved voice
        // may read another language's recording, and falling back to it
        // would read the wrong text while that language is on screen.
        let displayLanguage = settings.language
        // Build 8 — resolve through voiceForTranslation, not the stored
        // setting directly: auto-play must match the one-shot buttons
        // (Urdu → Shamshad by default, English → Ibrahim Walk, Korean →
        // QuranEnc-or-TTS, Hindi/Spanish/Bengali → device TTS), while an
        // explicit TTS pick is still honored in every language.
        let voice = voiceForTranslation(language: displayLanguage)
        // Device voice: read the translation aloud in the interface language.
        if voice == .device {
            await speakTranslation(surah: surah, ayah: ayah)
            if generation == playbackGeneration { advanceAfterAyah() }
            return
        }
        // Korean QuranEnc audio does not exist (verified 404) — fall back
        // to the device voice in Korean instead of stalling.
        if voice == .koreanQuranEnc {
            await probeTranslationAudioIfNeeded()
            if translationAudioAvailable == false {
                await speakTranslation(surah: surah, ayah: ayah, language: displayLanguage)
                if generation == playbackGeneration { advanceAfterAyah() }
                return
            }
        }
        guard let url = QuranApiService.buildTranslationVoiceURL(
            voice: voice, editionKey: settings.koreanEdition.apiKey, surahNumber: surah, ayahNumber: ayah) else {
            await speakTranslation(surah: surah, ayah: ayah, language: displayLanguage)
            if generation == playbackGeneration { advanceAfterAyah() }
            return
        }
        let item = AVPlayerItem(url: url)
        // A failed translation file falls back to the device voice in that
        // language, then advances — never stalls the whole playback.
        translationStatusObservation?.invalidate()
        translationStatusObservation = item.observe(\.status, options: [.new]) { [weak self] observed, _ in
            Task { @MainActor in
                if observed.status == .failed, let self, generation == self.playbackGeneration {
                    await self.speakTranslation(surah: surah, ayah: ayah, language: displayLanguage)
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
            Task { @MainActor in
                guard let self, generation == self.playbackGeneration else { return }
                self.advanceAfterAyah()
            }
        }
    }

    /// Korean translation phase of the Shatri + Korean mode (build 8):
    /// after Shatri's Arabic ayah finishes, play the same ayah's Korean
    /// translation from the R2 ayah bucket ("001001.mp3" … "114006.mp3").
    /// currentAyah stays on the ayah through both phases, so the highlight
    /// and auto-scroll do not move. If the R2 file fails to load, the error
    /// is shown and playback advances — never stalls. Same observer
    /// discipline as playAyah/playTranslationVoice: observers are cleared
    /// at the start, tokens are kept in notificationTokens, and stale
    /// callbacks are ignored via the generation stamp.
    private func playKoreanAyahAudio(surah: Int, ayah: Int) async {
        removeNotificationObservers()
        let generation = playbackGeneration
        isPlayingKoreanTranslation = true
        guard let url = QuranApiService.buildKoreanAyahAudioURL(surahNumber: surah, ayahNumber: ayah) else {
            isPlayingKoreanTranslation = false
            advanceAfterAyah()
            return
        }
        let item = AVPlayerItem(url: url)
        // If the file cannot load (R2 key missing, network blocked), the
        // status becomes .failed and the end-of-item notification never
        // fires — show the error and move on instead of stalling.
        statusObservation?.invalidate()
        statusObservation = item.observe(\.status, options: [.new]) { [weak self] observed, _ in
            Task { @MainActor in
                guard let self, generation == self.playbackGeneration else { return }
                if observed.status == .failed {
                    self.isPlaying = false
                    self.isPlayingKoreanTranslation = false
                    self.audioError = observed.error?.localizedDescription ?? "Korean audio failed to load"
                    self.advanceAfterAyah()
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
                guard let self, generation == self.playbackGeneration else { return }
                // Same failure handling as playAyah: show the error, do not
                // advance here — the status observer advances on failure.
                // The flag guard stops a late failure callback from
                // clobbering the next ayah after the status handler
                // already advanced.
                guard self.isPlayingKoreanTranslation else { return }
                self.isPlaying = false
                self.isPlayingKoreanTranslation = false
                self.audioError = (note.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error)?.localizedDescription ?? "Korean audio failed to load"
            }
        }
        updateNowPlaying(surah: SurahCatalog.surah(number: surah), ayah: ayah)
        observeNotification(name: .AVPlayerItemDidPlayToEndTime, object: item) { [weak self] _ in
            Task { @MainActor in
                guard let self, generation == self.playbackGeneration else { return }
                self.isPlayingKoreanTranslation = false
                self.advanceAfterAyah()
            }
        }
    }

    /// Translation voice for chapter-audio mode. Uses its OWN player and
    /// waits for the file's duration, so it never touches the chapter
    /// player or triggers playNext() (the shared playTranslationVoice does
    /// both, which broke chapter sync after the first ayah).
    private func playTranslationVoiceSeparate(surah: Int, ayah: Int) async {
        // See playTranslationVoice: TTS fallbacks must read the displayed
        // language, never the recording's language.
        let displayLanguage = settings.language
        // Build 8 — resolve through voiceForTranslation, like
        // playTranslationVoice above, so chapter-audio auto-play agrees
        // with the buttons too.
        let voice = voiceForTranslation(language: displayLanguage)
        if voice == .device {
            await speakTranslation(surah: surah, ayah: ayah)
            return
        }
        if voice == .koreanQuranEnc {
            await probeTranslationAudioIfNeeded()
            if translationAudioAvailable == false {
                await speakTranslation(surah: surah, ayah: ayah, language: displayLanguage)
                return
            }
        }
        guard let url = QuranApiService.buildTranslationVoiceURL(
            voice: voice, editionKey: settings.koreanEdition.apiKey, surahNumber: surah, ayahNumber: ayah) else {
            await speakTranslation(surah: surah, ayah: ayah, language: displayLanguage)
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
            await speakTranslation(surah: surah, ayah: ayah, language: displayLanguage)
            return
        }
        translationPlayer.pause()
    }

    /// Korean ayah audio for chapter-audio reciters (Afasy/Saud) in the
    /// paired mode. Uses its OWN player and waits for the file's duration,
    /// so it never touches the chapter player — same pattern as
    /// playTranslationVoiceSeparate. A file that fails to load is skipped
    /// (the Arabic already played) and the error is shown. Known wart,
    /// shared with the translation separate player: a stop tapped during
    /// the Korean clip does not silence this local player until the clip
    /// ends (a few seconds).
    private func playKoreanAyahAudioSeparate(surah: Int, ayah: Int) async {
        isPlayingKoreanTranslation = true
        defer { isPlayingKoreanTranslation = false }
        guard let url = QuranApiService.buildKoreanAyahAudioURL(surahNumber: surah, ayahNumber: ayah) else { return }
        let item = AVPlayerItem(url: url)
        let koreanPlayer = AVPlayer(playerItem: item)
        koreanPlayer.defaultRate = Float(playbackSpeed)
        koreanPlayer.play()
        koreanPlayer.rate = Float(playbackSpeed)
        let duration = try? await item.asset.load(.duration)
        let seconds = duration.map { CMTimeGetSeconds($0) } ?? 0
        if seconds.isFinite, seconds > 0 {
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000 / max(0.5, playbackSpeed)))
        } else {
            // No duration = the file did not load: show the error and
            // move on instead of waiting on a dead file.
            audioError = "Korean audio failed to load"
            koreanPlayer.pause()
            return
        }
        koreanPlayer.pause()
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
    /// voice for the language (Shamshad Ali Khan for Urdu; Ibrahim Walk
    /// for English; QuranEnc for Korean, which falls back to the device
    /// voice, since QuranEnc hosts no Korean translation audio).
    /// Hindi, Spanish and Bengali have no recording, so they use the
    /// device voice. Build 8 — an explicit TTS pick (.device) is
    /// honored in every language, including Urdu: with the stored
    /// default now .urduShamshad, .device in Settings can only mean the
    /// user chose TTS, so it must not be overridden back to Shamshad.
    private func voiceForTranslation(language: AppLanguage) -> TranslationVoice {
        let chosen = settings.translationVoice
        if chosen == .device { return .device }
        if chosen.language == language { return chosen }
        switch language {
        case .urdu: return .urduShamshad
        case .english: return .englishIbrahimWalk
        case .korean: return .koreanQuranEnc
        case .hindi: return .device
        case .spanish: return .device
        case .bengali: return .device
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
        // Build 7 — after a stop (or a stop during the intro) there is no
        // player, and the old `guard player != nil else { return }` made
        // the bar's play button silently do nothing. Restart from the
        // last ayah when one is known; otherwise clear the stranded
        // surah so the bar's next tap starts from ayah 1.
        guard let player else {
            if let surah = currentSurah, let ayah = currentAyah {
                let ayahs = self.ayahs
                let mode = self.mode
                Task { await playVerseSync(surah: surah, ayahs: ayahs, startAyah: ayah, mode: mode) }
            } else {
                currentSurah = nil
            }
            return
        }
        speechSynthesizer.continueSpeaking()
        player.play()
        player.rate = Float(playbackSpeed)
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
        } else if settings.quranReciter.isChapterAudio && (mode == .bilingualVerseSync || mode == .arabicVerseSync || mode == .koreanVerseSync || mode == .shatriKoreanVerseSync) {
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
        } else if settings.quranReciter.isChapterAudio && (mode == .bilingualVerseSync || mode == .arabicVerseSync || mode == .koreanVerseSync || mode == .shatriKoreanVerseSync) {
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
        isPlayingKoreanTranslation = false
        isLoading = false
        audioError = nil
        playingTranslationLanguage = nil
        currentSurah = nil
        currentAyah = nil
        ayahs = []
        timings = []
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        UIApplication.shared.isIdleTimerDisabled = false
    }
}


// MARK: - Offline downloads (build 5)

/// Per-surah download failure.
enum DownloadError: Error, LocalizedError {
    case notDownloadable
    case httpStatus(Int)
    case emptyFile

    var errorDescription: String? {
        switch self {
        case .notDownloadable: return "This reciter cannot be downloaded"
        case .httpStatus(let code): return "Download failed (HTTP \(code))"
        case .emptyFile: return "Downloaded file was empty"
        }
    }
}

/// Offline downloads of a surah's recitation (build 5). One surah at a
/// time, per reciter: switching reciter invalidates the other reciter's
/// downloads (each reciter has its own folder and its own UserDefaults
/// list). Per-ayah reciters (Shatri, Abdul Basit) download the 64kbps
/// EveryAyah per-ayah MP3s — half the size of 128kbps (Surah 2 is about
/// 54 MB instead of 108 MB; the whole Quran about 0.3–0.55 GB).
/// Chapter-audio reciters (Afasy, Saud) download the single whole-surah
/// file from quranicaudio, the same URL streaming already uses (Surah 2
/// is about 115 MB for Afasy, 83 MB for Saud). Verse timings for chapter
/// reciters are cached on first fetch, so a downloaded surah plays fully
/// offline. Files live in Application Support, never Caches, so iOS
/// cannot purge them silently; the user clears them from inside the app
/// (delete per surah, clear-all in Settings). AudioService prefers a
/// downloaded file when it is present and streams otherwise.
@MainActor
final class DownloadStore: ObservableObject {
    static let shared = DownloadStore()

    private let defaults = UserDefaults.standard
    private let session = URLSession.shared

    /// The reciter the Settings UI is currently showing downloads for.
    private var currentReciter: QuranReciter { AppSettings.shared.quranReciter }

    /// Surahs downloaded for the current reciter (the Settings UI list).
    var downloadedSurahs: [Int] {
        downloadedList(for: currentReciter)
    }

    /// Storage used by ALL downloads, every reciter, in megabytes.
    var totalSizeMB: Double {
        let base = downloadsDirectory
        guard let enumerator = FileManager.default.enumerator(
            at: base, includingPropertiesForKeys: [.fileSizeKey], options: []) else { return 0 }
        var total: Int64 = 0
        for case let url as URL in enumerator {
            if let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize {
                total += Int64(size)
            }
        }
        return Double(total) / 1_000_000
    }

    func isDownloaded(surah: Int, reciter: QuranReciter) -> Bool {
        guard downloadedList(for: reciter).contains(surah) else { return false }
        if reciter.isChapterAudio {
            return FileManager.default.fileExists(atPath: chapterFile(surah: surah, reciter: reciter).path)
        }
        let dir = surahDirectory(surah: surah, reciter: reciter)
        guard let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { return false }
        return files.contains { $0.pathExtension.lowercased() == "mp3" }
    }

    /// Download one surah's per-ayah MP3s at 64kbps for the given reciter.
    /// Already-downloaded surahs are a no-op. A failure midway removes
    /// the surah folder, so a retry starts clean and isDownloaded never
    /// reports a half-downloaded surah.
    func downloadSurah(_ surah: Int, reciter: QuranReciter) async throws {
        let surahNumber = min(max(surah, 1), 114)
        if reciter.isChapterAudio {
            try await downloadChapterSurah(surahNumber, reciter: reciter)
            return
        }
        guard let folder64 = Self.downloadFolder(for: reciter) else { throw DownloadError.notDownloadable }
        guard let ayahCount = SurahCatalog.surah(number: surahNumber)?.ayahCount else { throw DownloadError.notDownloadable }
        if isDownloaded(surah: surahNumber, reciter: reciter) { return }
        let dir = surahDirectory(surah: surahNumber, reciter: reciter)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        do {
            for ayah in 1...ayahCount {
                try Task.checkCancellation()
                let name = String(format: "%03d%03d", surahNumber, ayah)
                guard let url = URL(string: "https://everyayah.com/data/\(folder64)/\(name).mp3") else {
                    throw DownloadError.notDownloadable
                }
                let (data, response) = try await session.data(from: url)
                guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                    throw DownloadError.httpStatus((response as? HTTPURLResponse)?.statusCode ?? 0)
                }
                guard !data.isEmpty else { throw DownloadError.emptyFile }
                try data.write(to: dir.appendingPathComponent("\(name).mp3"))
            }
        } catch {
            try? FileManager.default.removeItem(at: dir)
            throw error
        }
        recordDownloaded(surah: surahNumber, reciter: reciter)
    }

    /// Download one whole-surah file for a chapter-audio reciter (Afasy,
    /// Saud) from quranicaudio — the same URL streaming already uses,
    /// verified live 2026-12-05. A download task writes straight to disk
    /// (a 2-hour surah is ~115 MB — far too big to hold in memory), and a
    /// failure midway removes the partial file, so a retry starts clean.
    private func downloadChapterSurah(_ surah: Int, reciter: QuranReciter) async throws {
        if isDownloaded(surah: surah, reciter: reciter) { return }
        guard let url = reciter.chapterAudioURL(surahNumber: surah) else { throw DownloadError.notDownloadable }
        let file = chapterFile(surah: surah, reciter: reciter)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        do {
            let (tempURL, response) = try await session.download(from: url)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                try? FileManager.default.removeItem(at: tempURL)
                throw DownloadError.httpStatus((response as? HTTPURLResponse)?.statusCode ?? 0)
            }
            let size = (try? FileManager.default.attributesOfItem(atPath: tempURL.path)[.size] as? Int64) ?? 0
            guard size > 0 else {
                try? FileManager.default.removeItem(at: tempURL)
                throw DownloadError.emptyFile
            }
            try? FileManager.default.removeItem(at: file)
            try FileManager.default.moveItem(at: tempURL, to: file)
        } catch {
            try? FileManager.default.removeItem(at: file)
            throw error
        }
        recordDownloaded(surah: surah, reciter: reciter)
    }

    private func recordDownloaded(surah: Int, reciter: QuranReciter) {
        var list = downloadedList(for: reciter)
        if !list.contains(surah) {
            list.append(surah)
            list.sort()
            defaults.set(list, forKey: listKey(for: reciter))
        }
        objectWillChange.send()
    }

    /// Delete one surah's download for the current reciter.
    func deleteDownload(surah: Int) {
        let surahNumber = min(max(surah, 1), 114)
        let reciter = currentReciter
        if reciter.isChapterAudio {
            try? FileManager.default.removeItem(at: chapterFile(surah: surahNumber, reciter: reciter))
            try? FileManager.default.removeItem(at: timingsFile(surah: surahNumber, reciter: reciter))
        } else {
            try? FileManager.default.removeItem(at: surahDirectory(surah: surahNumber, reciter: reciter))
        }
        var list = downloadedList(for: reciter)
        list.removeAll { $0 == surahNumber }
        defaults.set(list, forKey: listKey(for: reciter))
        objectWillChange.send()
    }

    /// Delete every download, every reciter, and clear the stored lists.
    func deleteAll() {
        try? FileManager.default.removeItem(at: downloadsDirectory)
        for reciter in QuranReciter.allCases {
            defaults.removeObject(forKey: listKey(for: reciter))
        }
        objectWillChange.send()
    }

    /// Local file for one ayah when the surah is downloaded for this
    /// reciter, else nil. File-private: the Settings UI contract is the
    /// six members above; this is AudioService's own playback hook.
    fileprivate func localFileURL(surah: Int, ayah: Int, reciter: QuranReciter) -> URL? {
        let file = surahDirectory(surah: surah, reciter: reciter)
            .appendingPathComponent(String(format: "%03d%03d", surah, ayah) + ".mp3")
        return FileManager.default.fileExists(atPath: file.path) ? file : nil
    }

    /// Local whole-surah file for a chapter-audio reciter when downloaded,
    /// else nil. File-private, like localFileURL.
    fileprivate func localChapterFileURL(surah: Int, reciter: QuranReciter) -> URL? {
        guard reciter.isChapterAudio else { return nil }
        let file = chapterFile(surah: surah, reciter: reciter)
        return FileManager.default.fileExists(atPath: file.path) ? file : nil
    }

    /// Cached verse timings for a chapter-audio reciter (Quran.com
    /// timings, saved as JSON on first fetch). A few KB per surah; kept
    /// in the reciter's folder so deleteAll clears them too. File-private.
    fileprivate func cachedTimings(surah: Int, reciter: QuranReciter) -> [VerseTiming]? {
        let file = timingsFile(surah: surah, reciter: reciter)
        guard let data = try? Data(contentsOf: file) else { return nil }
        return try? JSONDecoder().decode([VerseTiming].self, from: data)
    }

    fileprivate func saveTimings(_ timings: [VerseTiming], surah: Int, reciter: QuranReciter) {
        let file = timingsFile(surah: surah, reciter: reciter)
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(timings) {
            try? data.write(to: file)
        }
    }

    // MARK: - Private helpers

    /// 64kbps EveryAyah folder for a reciter, derived from its streaming
    /// folder (Abu_Bakr_Ash-Shaatree_128kbps -> Abu_Bakr_Ash-Shaatree_64kbps).
    /// Nil for reciters with no per-ayah EveryAyah folder (Afasy, Saud —
    /// their audio is one whole-surah file from quranicaudio; they
    /// download through downloadChapterSurah instead).
    private static func downloadFolder(for reciter: QuranReciter) -> String? {
        guard let folder = reciter.everyAyahFolder else { return nil }
        let parts = folder.split(separator: "_")
        guard let last = parts.last, last.hasSuffix("kbps") else { return nil }
        return parts.dropLast().joined(separator: "_") + "_64kbps"
    }

    /// Application Support/Downloads — never Caches, so iOS cannot purge
    /// downloads silently.
    private var downloadsDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("Downloads", isDirectory: true)
    }

    private func surahDirectory(surah: Int, reciter: QuranReciter) -> URL {
        downloadsDirectory
            .appendingPathComponent(reciter.rawValue, isDirectory: true)
            .appendingPathComponent(String(format: "%03d", surah), isDirectory: true)
    }

    /// Whole-surah file for a chapter-audio reciter:
    /// Downloads/<RECITER>/<NNN>.mp3 — a file, not a folder (per-ayah
    /// downloads use Downloads/<RECITER>/<NNN>/<ayah>.mp3 instead, so
    /// the two never collide).
    private func chapterFile(surah: Int, reciter: QuranReciter) -> URL {
        downloadsDirectory
            .appendingPathComponent(reciter.rawValue, isDirectory: true)
            .appendingPathComponent(String(format: "%03d", surah) + ".mp3")
    }

    /// Cached timings for a chapter-audio reciter:
    /// Downloads/<RECITER>/<NNN>-timings.json.
    private func timingsFile(surah: Int, reciter: QuranReciter) -> URL {
        downloadsDirectory
            .appendingPathComponent(reciter.rawValue, isDirectory: true)
            .appendingPathComponent(String(format: "%03d", surah) + "-timings.json")
    }

    private func listKey(for reciter: QuranReciter) -> String {
        "downloaded_surahs_\(reciter.rawValue)"
    }

    private func downloadedList(for reciter: QuranReciter) -> [Int] {
        (defaults.array(forKey: listKey(for: reciter)) as? [Int]) ?? []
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
