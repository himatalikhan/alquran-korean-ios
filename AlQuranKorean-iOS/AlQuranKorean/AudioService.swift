// AudioService.swift
// Port of Android QuranAudioController / QuranMediaPlaybackService (ExoPlayer -> AVPlayer).
// Per-ayah Arabic (EveryAyah: Abu Bakr Al-Shatri, Abdul Basit, and the
// seven build-10 reciters; R2: Noreen Muhammad Siddiq), full-surah "Saud + Korean"
// (the user's own R2 stream: Saud Al-Shuraim + his Korean recording) and
// "Waheed + Korean" (Aswat originals: Waheed Zafar Qasmi + the same Korean
// recording), verse-sync via Quran.com chapter-recitation timings.
// Background audio: UIBackgroundModes audio in Info.plist; Now Playing via MPNowPlayingInfoCenter.

import Foundation
import AVFoundation
import MediaPlayer
import Combine
import Network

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
    /// Build 10 — seek slider position (seconds into the current clip,
    /// or into the whole-surah file for chapter/full-surah audio) and
    /// its duration, published by the periodic time observer. Duration
    /// is 0 while TTS speaks or nothing is loaded, and the player bar
    /// hides the slider then.
    @Published private(set) var currentPosition: Double = 0
    @Published private(set) var currentDuration: Double = 0
    /// Build 10 — auto-reconnect after a network drop (Android parity:
    /// up to 10 attempts, backoff 1.5 s → 30 s). True while retries are
    /// pending; the player bar shows it instead of the final error.
    @Published private(set) var isReconnecting = false
    private var reconnectAttempt = 0
    private var reconnectTask: Task<Void, Never>?
    private var networkMonitor: NWPathMonitor?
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
    /// Build 11 (C14) — full-surah audio has one item per part, so one
    /// observation cannot watch them all; each part gets its own.
    private var fullSurahStatusObservations: [NSKeyValueObservation] = []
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
    /// editions — so when no recorded voice exists the app reads the
    /// translation aloud with on-device speech instead of stalling on
    /// a dead file. Build 11 (C16) — the QuranEnc probe is gone: it
    /// must never run for Korean, and its cached result went stale
    /// when the Korean edition changed.
    private let speechSynthesizer = AVSpeechSynthesizer()
    private var speechDelegate: SpeechFinishDelegate?
    @Published var playbackSpeed: Double = 1.0 {
        didSet { player?.rate = isPlaying ? Float(playbackSpeed) : 0; player?.defaultRate = Float(playbackSpeed) }
    }

    private var player: AVPlayer?
    /// The currently playing separate (translation/Korean) clip player, if
    /// any. The two Separate functions use their own player so they never
    /// touch the chapter player — but a local player is invisible to
    /// stop(), so it is tracked here and paused there. Without this, a
    /// stop tapped mid-clip left the clip playing until it ended.
    private var activeSeparatePlayer: AVPlayer?
    private var timeObserver: Any?
    /// Build 11 (A1) — the player the time-observer token belongs to.
    /// The token must be removed from THIS instance, never from the
    /// current player (every play function replaces the player first).
    private var timeObserverPlayer: AVPlayer?
    private var ayahs: [AyahItem] = []
    private var timings: [VerseTiming] = []
    private var settings: AppSettings { AppSettings.shared }

    private init() {
        setupAudioSession()
        setupRemoteCommands()
        startNetworkMonitor()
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
                info[MPMediaItemPropertyArtist] = mode.reciterLabel(for: settings.quranReciter)
            }
            info[MPMediaItemPropertyAlbumTitle] = "Al Quran"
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
        // Build 10 — Korean-only mode: no Arabic at all, just the
        // recorded Korean clips ayah by ayah, for every reciter. The
        // reciter choice is irrelevant here (no Arabic plays), so this
        // runs before the chapter-audio branch and skips the intro.
        if mode == .koreanVerseSync {
            await playKoreanAyahAudio(surah: surah, ayah: startAyah)
            isLoading = false
            return
        }
        if settings.quranReciter.isChapterAudio && (mode == .bilingualVerseSync || mode == .arabicVerseSync || mode == .shatriKoreanVerseSync) {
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
        // Build 11 (B10) — a Next during the intro also bumps the
        // generation, but it already started the next ayah's playback:
        // only clear the stranded state when no player is active.
        guard generation == playbackGeneration else {
            if player == nil {
                currentSurah = nil
                currentAyah = nil
            }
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
    /// they fall back to Shatri's clip rather than silence. Build 10 —
    /// Husary and Ghamdi DO host one (verified live 2026-12-09: HTTP
    /// 200); Mujawwad, Sudais, Muaiqly, Rifai and Dosari do not
    /// (verified 404), so they fall back to Shatri's like Basit. NOTE:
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
        case .husary:
            return URL(string: "https://everyayah.com/data/Husary_128kbps/audhubillah.mp3")
        case .ghamdi:
            return URL(string: "https://everyayah.com/data/Ghamadi_40kbps/audhubillah.mp3")
        case .abdulBasit, .afasy, .noreenSiddiq, .abdulBasitMujawwad, .sudais, .muaiqly, .rifai, .dosari:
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
            return settings.quranReciter.perAyahAudioURL(surahNumber: 1, ayahNumber: 1)
                ?? QuranApiService.buildShatriEveryAyahURL(surahNumber: 1, ayahNumber: 1)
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
        // Build 11 (A1) — remove the old player's time observer BEFORE
        // replacing the player, or the token is removed from the wrong
        // player and the app terminates.
        removeTimeObserver()
        // Build 11 (B10) — capture the intro player locally and poll
        // THAT instance below, not the current player.
        let introPlayer = AVPlayer(playerItem: item)
        player = introPlayer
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
                // Build 11 (B10) — poll the intro clip's own player:
                // the shared player may already be the next ayah's.
                if introPlayer.timeControlStatus == .playing {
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
            // Build 10 — timings need the network (unless cached): retry
            // them with the same backoff as a failed clip.
            handlePlaybackFailure(error: "Could not load reciter timings")
            return
        }
        let item = AVPlayerItem(url: url)
        // Build 11 (A1) — remove the old player's time observer BEFORE
        // replacing the player.
        removeTimeObserver()
        player = AVPlayer(playerItem: item)
        player?.defaultRate = Float(playbackSpeed)
        isPlaying = true
        // Build 10 — seek slider: track the position in the whole-surah
        // file (and the ayah from its timings, like playFullSurah).
        currentPosition = 0
        addTimeObserver()
        // Build 10 — auto-reconnect: a chapter file that cannot load
        // retries with backoff like a per-ayah clip; a loaded file ends
        // any retry chain.
        statusObservation?.invalidate()
        statusObservation = item.observe(\.status, options: [.new]) { [weak self] observed, _ in
            Task { @MainActor in
                guard let self else { return }
                if observed.status == .failed {
                    self.handlePlaybackFailure(error: observed.error?.localizedDescription ?? "Audio failed to load", underlyingError: observed.error)
                } else if observed.status == .readyToPlay {
                    self.cancelReconnect()
                }
            }
        }
        var ayah = startAyah
        while ayah <= ayahs.count {
            guard generation == playbackGeneration else { return }
            guard let timing = chapterTimings.first(where: { $0.ayahNumber == ayah }) else { ayah += 1; continue }
            currentAyah = ayah
            updateNowPlaying(surah: SurahCatalog.surah(number: surah), ayah: ayah)
            await player?.seek(to: CMTime(seconds: Double(timing.timestampFromMs) / 1000.0, preferredTimescale: 1000))
            player?.play()
            player?.rate = Float(playbackSpeed)
            // Build 11 (B12) — track position instead of sleeping the
            // ayah's span: a ±10 s seek moves the player, so the old
            // sleep desynced highlight/advance from the audio. Poll
            // the chapter player's currentTime against this ayah's end
            // time (same pattern as waitForSeparatePlayer); a paused
            // player does not count toward the cap.
            let ayahStartSeconds = Double(timing.timestampFromMs) / 1000.0
            let ayahEndSeconds = Double(timing.timestampToMs) / 1000.0
            var waitedPlaying: TimeInterval = 0
            let chapterCap = max(5.0, (ayahEndSeconds - ayahStartSeconds) / max(0.5, playbackSpeed) + 20)
            while generation == playbackGeneration {
                let position = player?.currentTime().seconds ?? 0
                if position.isFinite, position >= ayahEndSeconds - 0.15 { break }
                if player?.timeControlStatus == .playing {
                    waitedPlaying += 0.2
                    if waitedPlaying > chapterCap { break }
                }
                try? await Task.sleep(nanoseconds: 200_000_000)
            }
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
        // Build 7 — generation stamp for this ayah's observers. A stop
        // and restart leaves already-dispatched end-of-item Tasks in
        // flight; without this check they run against the NEW playback,
        // wipe its observers and advance it to the wrong ayah.
        let generation = playbackGeneration
        let url: URL?
        // Paired mode: the Arabic is the reciter chosen in Settings
        // (default Shatri) — same resolution as the other verse-sync
        // modes (downloaded file first, then the reciter's per-ayah
        // audio — EveryAyah, or the R2 bucket for Noreen — then the
        // Shatri fallback).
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
                url = settings.quranReciter.perAyahAudioURL(surahNumber: surah, ayahNumber: ayah)
                    ?? QuranApiService.buildShatriEveryAyahURL(surahNumber: surah, ayahNumber: ayah)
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
                    // Build 10 — a failed clip retries with backoff
                    // instead of stopping with an error.
                    self.handlePlaybackFailure(error: observed.error?.localizedDescription ?? "Audio failed to load", underlyingError: observed.error)
                } else if observed.status == .readyToPlay {
                    // The item loaded: a retry chain (if any) ends here.
                    self.cancelReconnect()
                }
            }
        }
        // Build 11 (A1) — remove the old player's time observer BEFORE
        // replacing the player.
        removeTimeObserver()
        player = AVPlayer(playerItem: item)
        player?.defaultRate = Float(playbackSpeed)
        player?.play()
        player?.rate = Float(playbackSpeed)
        isPlaying = true
        // Build 10 — seek slider: track this clip's position.
        currentPosition = 0
        addTimeObserver()
        // Build 10 — precache the next ayahs while this one plays, so a
        // slow connection gets a head start (Android parity, lookahead
        // 5). Best-effort: a stop (currentAyah nil) or a jump back
        // skips it, and the next playAyah call precaches from the
        // ayah actually playing.
        Task { @MainActor in
            guard let current = self.currentAyah, current >= ayah else { return }
            await DownloadStore.shared.precacheUpcomingAyahs(surah: surah, reciter: self.settings.quranReciter, fromAyah: current)
        }
        observeNotification(name: .AVPlayerItemFailedToPlayToEndTime, object: item) { [weak self] note in
            Task { @MainActor in
                guard let self, generation == self.playbackGeneration else { return }
                // Build 10 — a failed clip retries with backoff instead
                // of stopping with an error.
                self.handlePlaybackFailure(error: (note.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error)?.localizedDescription ?? "Audio failed to load", underlyingError: note.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error)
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
        // Build 10 — seek slider: TTS has no seekable player item, so
        // drop the old clip's position and hide the slider until
        // recorded audio plays again.
        removeTimeObserver()
        currentPosition = 0
        currentDuration = 0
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
        // Build 11 (A1) — remove the old player's time observer BEFORE
        // replacing the player.
        removeTimeObserver()
        player = AVPlayer(playerItem: item)
        player?.defaultRate = Float(playbackSpeed)
        player?.play()
        player?.rate = Float(playbackSpeed)
        isPlaying = true
        // Build 10 — seek slider: track this clip's position.
        currentPosition = 0
        addTimeObserver()
        observeNotification(name: .AVPlayerItemDidPlayToEndTime, object: item) { [weak self] _ in
            Task { @MainActor in
                guard let self, generation == self.playbackGeneration else { return }
                self.advanceAfterAyah()
            }
        }
    }

    /// Korean translation phase of the Shatri + Korean mode (build 8):
    /// after Shatri's Arabic ayah finishes, play the same ayah's Korean
    /// translation from the Cloudflare Worker ("001001.mp3" …
    /// "114006.mp3", precached when available).
    /// currentAyah stays on the ayah through both phases, so the highlight
    /// and auto-scroll do not move. If a clip fails to load it retries
    /// with backoff like playAyah (build 11, B15) — never stalls. Same observer
    /// discipline as playAyah/playTranslationVoice: observers are cleared
    /// at the start, tokens are kept in notificationTokens, and stale
    /// callbacks are ignored via the generation stamp.
    private func playKoreanAyahAudio(surah: Int, ayah: Int) async {
        removeNotificationObservers()
        // The ayah being played (the paired mode's playAyah already set
        // it, but Korean-only mode reaches here directly, so set it here
        // or the highlight and auto-scroll would not advance).
        currentAyah = ayah
        let generation = playbackGeneration
        // Build 11 (B15) — play a precached clip from disk when one is
        // there, else stream the Worker clip.
        guard let url = DownloadStore.shared.localKoreanFileURL(surah: surah, ayah: ayah)
            ?? QuranApiService.buildKoreanAyahAudioURL(surahNumber: surah, ayahNumber: ayah) else {
            advanceAfterAyah()
            return
        }
        let item = AVPlayerItem(url: url)
        // Build 11 (C11) — set the audio session like playAyah does;
        // the Korean-only path used to rely on the init-time session.
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
        try? AVAudioSession.sharedInstance().setActive(true)
        // If the file cannot load (R2 key missing, network blocked), the
        // status becomes .failed and the end-of-item notification never
        // fires — retry with backoff like playAyah instead of skipping
        // silently (build 11, B15).
        statusObservation?.invalidate()
        statusObservation = item.observe(\.status, options: [.new]) { [weak self] observed, _ in
            Task { @MainActor in
                guard let self, generation == self.playbackGeneration else { return }
                if observed.status == .failed {
                    self.handlePlaybackFailure(error: observed.error?.localizedDescription ?? "Korean audio failed to load", underlyingError: observed.error)
                }
            }
        }
        // Build 11 (A1) — remove the old player's time observer BEFORE
        // replacing the player.
        removeTimeObserver()
        player = AVPlayer(playerItem: item)
        player?.defaultRate = Float(playbackSpeed)
        player?.play()
        player?.rate = Float(playbackSpeed)
        isPlaying = true
        // Build 10 — seek slider: track this clip's position.
        // Build 11 (C10) — reset the duration too, like speakTranslation
        // does, or the slider briefly uses the previous clip's length.
        currentPosition = 0
        currentDuration = 0
        addTimeObserver()
        // Build 11 (B15) — ready timeout: a clip that never becomes
        // ready retries instead of stalling playback forever.
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 10_000_000_000)
            guard generation == self.playbackGeneration, self.currentAyah == ayah,
                  item.status != .readyToPlay else { return }
            self.handlePlaybackFailure(error: "Korean audio failed to load", underlyingError: item.error)
        }
        // Build 11 (B15) — precache the next Korean clips while this
        // one plays, the way playAyah prefetches 5 ahead.
        Task { @MainActor in
            guard let current = self.currentAyah, current >= ayah else { return }
            await DownloadStore.shared.precacheUpcomingKoreanAyahs(surah: surah, fromAyah: current)
        }
        observeNotification(name: .AVPlayerItemFailedToPlayToEndTime, object: item) { [weak self] note in
            Task { @MainActor in
                guard let self, generation == self.playbackGeneration else { return }
                // Build 11 (B16) — a late failure from the previous clip
                // must not clobber the healthy clip now playing: only
                // act when this item is still the current player item.
                // (The old flag guard did not prevent this — the flag
                // was set true again the moment the next clip started.)
                guard let failedItem = note.object as? AVPlayerItem, failedItem === item,
                      self.player?.currentItem === item else { return }
                self.isPlaying = false
                self.audioError = (note.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error)?.localizedDescription ?? "Korean audio failed to load"
            }
        }
        updateNowPlaying(surah: SurahCatalog.surah(number: surah), ayah: ayah)
        observeNotification(name: .AVPlayerItemDidPlayToEndTime, object: item) { [weak self] _ in
            Task { @MainActor in
                guard let self, generation == self.playbackGeneration else { return }
                self.advanceAfterAyah()
            }
        }
    }

    /// Wait for a separate (chapter-mode) clip to REALLY finish. A
    /// duration-based sleep ends early when the file streams slowly,
    /// and the chapter player then resumes over the still-playing clip
    /// — the overlap the tester reported on build 9. Poll the player's
    /// time and state instead; stop early if playback was stopped or
    /// the wait runs far past the clip's length.
    private func waitForSeparatePlayer(_ separatePlayer: AVPlayer, seconds: Double, generation: Int) async {
        let started = Date()
        let deadline = started.addingTimeInterval(seconds + 20)
        while Date() < deadline {
            guard generation == playbackGeneration else { break }
            // The player pauses itself at the end of the item (and on
            // failure); ignore the first second, while playback is
            // still starting up and the status is briefly .paused.
            if separatePlayer.timeControlStatus == .paused,
               Date().timeIntervalSince(started) > 1.0 { break }
            // Backstop for a duration the file over-reports: once the
            // played time is a full second past the nominal length,
            // the clip is done even if the player hasn't paused yet.
            let played = CMTimeGetSeconds(separatePlayer.currentTime())
            if played.isFinite, played >= seconds + 1.0 { break }
            try? await Task.sleep(nanoseconds: 200_000_000)
        }
        separatePlayer.pause()
    }

    /// Translation voice for chapter-audio mode. Uses its OWN player and
    /// waits for the file's duration, so it never touches the chapter
    /// player or triggers playNext() (the shared playTranslationVoice does
    /// both, which broke chapter sync after the first ayah).
    private func playTranslationVoiceSeparate(surah: Int, ayah: Int) async {
        // Generation stamp: a stop bumps playbackGeneration, so the
        // wait below ends promptly instead of playing on over the
        // next audio.
        let generation = playbackGeneration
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
        guard let url = QuranApiService.buildTranslationVoiceURL(
            voice: voice, editionKey: settings.koreanEdition.apiKey, surahNumber: surah, ayahNumber: ayah) else {
            await speakTranslation(surah: surah, ayah: ayah, language: displayLanguage)
            return
        }
        let item = AVPlayerItem(url: url)
        let translationPlayer = AVPlayer(playerItem: item)
        activeSeparatePlayer = translationPlayer
        translationPlayer.defaultRate = Float(playbackSpeed)
        translationPlayer.play()
        translationPlayer.rate = Float(playbackSpeed)
        let duration = try? await item.asset.load(.duration)
        let seconds = duration.map { CMTimeGetSeconds($0) } ?? 0
        if seconds.isFinite, seconds > 0 {
            await waitForSeparatePlayer(translationPlayer, seconds: seconds, generation: generation)
        } else {
            // No duration = the file did not load: read the translation
            // aloud instead of silently waiting 2 seconds.
            translationPlayer.pause()
            activeSeparatePlayer = nil
            await speakTranslation(surah: surah, ayah: ayah, language: displayLanguage)
            return
        }
        translationPlayer.pause()
        activeSeparatePlayer = nil
    }

    /// Korean ayah audio for chapter-audio reciters (Afasy/Saud) in the
    /// paired mode. Uses its OWN player and waits for the file's duration,
    /// so it never touches the chapter player — same pattern as
    /// playTranslationVoiceSeparate. A file that fails to load is skipped
    /// (the Arabic already played) and the error is shown. The player is
    /// tracked in activeSeparatePlayer so stop() silences it at once.
    private func playKoreanAyahAudioSeparate(surah: Int, ayah: Int) async {
        let generation = playbackGeneration
        guard let url = DownloadStore.shared.localKoreanFileURL(surah: surah, ayah: ayah)
            ?? QuranApiService.buildKoreanAyahAudioURL(surahNumber: surah, ayahNumber: ayah) else { return }
        let item = AVPlayerItem(url: url)
        let koreanPlayer = AVPlayer(playerItem: item)
        activeSeparatePlayer = koreanPlayer
        koreanPlayer.defaultRate = Float(playbackSpeed)
        koreanPlayer.play()
        koreanPlayer.rate = Float(playbackSpeed)
        let duration = try? await item.asset.load(.duration)
        let seconds = duration.map { CMTimeGetSeconds($0) } ?? 0
        if seconds.isFinite, seconds > 0 {
            await waitForSeparatePlayer(koreanPlayer, seconds: seconds, generation: generation)
        } else {
            // No duration = the file did not load: show the error and
            // move on instead of waiting on a dead file.
            audioError = "Korean audio failed to load"
            koreanPlayer.pause()
            activeSeparatePlayer = nil
            return
        }
        koreanPlayer.pause()
        activeSeparatePlayer = nil
    }

    // MARK: - One-shot translation playback (build 2)

    /// Play one ayah's translation audio in the given language, then
    /// keep going through the surah's translations. Used by the
    /// translation buttons in the player bar. Stops any recitation
    /// first, then plays that ayah's translation and moves on to the
    /// next ayah's, until the surah ends.
    func playTranslationOnly(surah: Int, ayahs: [AyahItem], ayah: Int, language: AppLanguage) async {
        stop()
        self.ayahs = ayahs
        // Build 11 (B4) — do NOT change the recitation mode: forcing
        // .koreanVerseSync made a later Next / resume play Korean
        // instead of the tapped language's translation. The run is
        // tracked by playingTranslationLanguage instead, which stop()
        // clears and advanceToNextAyah / playPrevious read.
        self.currentSurah = surah
        self.currentAyah = ayah
        self.playingTranslationLanguage = language
        isLoading = true
        let voice = voiceForTranslation(language: language)
        // Build 11 (B4) — run the surah-long chain in the background:
        // isLoading covers only the first clip's start, not the whole run.
        Task { await playTranslationOneShot(surah: surah, ayah: ayah, voice: voice, language: language) }
        isLoading = false
    }

    /// Recorded voice for a translation language: the voice chosen in
    /// Settings when it reads that language, else the default recorded
    /// voice for the language (Shamshad Ali Khan for Urdu; Ibrahim Walk
    /// for English; Korean recorded clips from the Cloudflare Worker when
    /// the user picks them, device TTS by default — QuranEnc hosts no
    /// Korean translation audio, build 11).
    /// Hindi, Spanish and Bengali have no recording, so they use the
    /// device voice. Build 8 — an explicit TTS pick (.device) is
    /// honored in every language, including Urdu: with the stored
    /// default now .urduShamshad, .device in Settings can only mean the
    /// user chose TTS, so it must not be overridden back to Shamshad.
    private func voiceForTranslation(language: AppLanguage) -> TranslationVoice {
        let chosen = settings.translationVoice
        if chosen == .device { return .device }
        // Build 11 — .koreanQuranEnc is dead (QuranEnc hosts no Korean
        // audio): a stored legacy value falls back to device TTS.
        if chosen == .koreanQuranEnc { return .device }
        if chosen.language == language { return chosen }
        switch language {
        case .urdu: return .urduShamshad
        case .english: return .englishIbrahimWalk
        case .korean: return .device
        case .hindi: return .device
        case .spanish: return .device
        case .bengali: return .device
        }
    }

    /// Play one recorded translation file (or read it aloud with the
    /// device voice when no recording exists), then move on to the next
    /// ayah's translation, until the surah ends — the language buttons
    /// in the player bar start a translation run from the tapped ayah,
    /// they don't play one ayah and stop. A failed file falls back to
    /// the device voice instead of stalling or playing silently — the
    /// same rule as the verse-sync translation voice. A stop (or a new
    /// playback) bumps the generation, so a stale callback never
    /// resumes a dead run.
    private func playTranslationOneShot(surah: Int, ayah: Int, voice: TranslationVoice, language: AppLanguage) async {
        let generation = playbackGeneration
        currentAyah = ayah
        if voice == .device {
            await speakTranslation(surah: surah, ayah: ayah, language: language)
            await advanceTranslation(surah: surah, fromAyah: ayah, voice: voice, language: language, generation: generation)
            return
        }
        guard let url = QuranApiService.buildTranslationVoiceURL(
            voice: voice, editionKey: settings.koreanEdition.apiKey, surahNumber: surah, ayahNumber: ayah) else {
            await speakTranslation(surah: surah, ayah: ayah, language: language)
            await advanceTranslation(surah: surah, fromAyah: ayah, voice: voice, language: language, generation: generation)
            return
        }
        removeNotificationObservers()
        let item = AVPlayerItem(url: url)
        statusObservation?.invalidate()
        statusObservation = item.observe(\.status, options: [.new]) { [weak self] observed, _ in
            Task { @MainActor in
                guard let self, generation == self.playbackGeneration else { return }
                if observed.status == .failed {
                    await self.speakTranslation(surah: surah, ayah: ayah, language: language)
                    await self.advanceTranslation(surah: surah, fromAyah: ayah, voice: voice, language: language, generation: generation)
                }
            }
        }
        // Build 11 (A1) — remove the old player's time observer BEFORE
        // replacing the player.
        removeTimeObserver()
        player = AVPlayer(playerItem: item)
        player?.defaultRate = Float(playbackSpeed)
        player?.play()
        player?.rate = Float(playbackSpeed)
        isPlaying = true
        // Build 10 — seek slider: track this clip's position.
        currentPosition = 0
        addTimeObserver()
        updateNowPlaying(surah: SurahCatalog.surah(number: surah), ayah: ayah)
        observeNotification(name: .AVPlayerItemDidPlayToEndTime, object: item) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                await self.advanceTranslation(surah: surah, fromAyah: ayah, voice: voice, language: language, generation: generation)
            }
        }
    }

    /// Next ayah's translation in a player-bar translation run, or stop
    /// at the surah end. A stop (or a new playback) bumps the
    /// generation, so a stale callback never resumes a dead run.
    private func advanceTranslation(surah: Int, fromAyah: Int, voice: TranslationVoice, language: AppLanguage, generation: Int) async {
        guard generation == playbackGeneration else { return }
        let next = fromAyah + 1
        guard next <= ayahs.count else { stop(); return }
        await playTranslationOneShot(surah: surah, ayah: next, voice: voice, language: language)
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
        // Build 11 (A1) — remove the old player's time observer BEFORE
        // replacing the player.
        removeTimeObserver()
        if urls.count > 1 {
            player = AVQueuePlayer(items: items)
        } else {
            player = AVPlayer(playerItem: firstItem)
        }
        // A file that cannot load (network blocked, host unreachable)
        // must show its error instead of playing silently forever.
        // Build 11 (C14) — observe EVERY part's item, not just the
        // first: a middle part of a multi-part surah can fail too.
        statusObservation?.invalidate()
        statusObservation = nil
        for observation in fullSurahStatusObservations { observation.invalidate() }
        fullSurahStatusObservations.removeAll()
        for partItem in items {
            fullSurahStatusObservations.append(partItem.observe(\.status, options: [.new]) { [weak self] observed, _ in
                Task { @MainActor in
                    guard let self else { return }
                    if observed.status == .failed {
                        // Build 10 — a failed file retries with backoff
                        // instead of stopping with an error.
                        self.handlePlaybackFailure(error: observed.error?.localizedDescription ?? "Audio failed to load", underlyingError: observed.error)
                    } else if observed.status == .readyToPlay {
                        // The file loaded: a retry chain (if any) ends here.
                        self.cancelReconnect()
                    }
                }
            })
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
        timeObserverPlayer = player
        let interval = CMTime(seconds: 0.25, preferredTimescale: 600)
        timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            Task { @MainActor in
                guard let self else { return }
                // Build 10 — seek slider: publish the position and the
                // clip duration on every tick, whatever the mode. The
                // ayah tracking below still needs timings (chapter
                // audio), so it keeps its own guard.
                let seconds = CMTimeGetSeconds(time)
                if seconds.isFinite { self.currentPosition = seconds }
                if let duration = self.player?.currentItem?.duration.seconds,
                   duration.isFinite, duration > 0 {
                    self.currentDuration = duration
                }
                guard !self.timings.isEmpty else { return }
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
            // Build 11 (A1) — remove from the player the token was
            // added to, not the current player: removing a token from
            // a different AVPlayer throws NSInvalidArgumentException.
            (timeObserverPlayer ?? player)?.removeTimeObserver(observer)
            timeObserver = nil
            timeObserverPlayer = nil
        }
    }

    // MARK: - Controls

    func pause() {
        player?.pause()
        speechSynthesizer.pauseSpeaking(at: .word)
        isPlaying = false
        // Build 11 (C15) — with nothing loaded there is no Now Playing
        // to update; the old `currentSurah ?? 1` showed Surah 1.
        if let surah = currentSurah {
            updateNowPlaying(surah: SurahCatalog.surah(number: surah), ayah: currentAyah)
        }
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
        // Build 11 (C15) — skip the Now Playing update when nothing is loaded.
        if let surah = currentSurah {
            updateNowPlaying(surah: SurahCatalog.surah(number: surah), ayah: currentAyah)
        }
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
    /// Play one ayah in the current mode: the recorded Korean clip for
    /// Korean-only mode, the Arabic ayah otherwise. Used by the advance
    /// and previous controls so Korean-only never plays Arabic.
    private func playAyahForMode(surah: Int, ayah: Int) async {
        if mode == .koreanVerseSync {
            await playKoreanAyahAudio(surah: surah, ayah: ayah)
        } else {
            await playAyah(surah: surah, ayah: ayah)
        }
    }

    private func advanceAfterAyah() {
        // Build 11 (C13) — with no ayahs (or no position) there is
        // nothing to advance to: stop cleanly instead of returning
        // with isPlaying still true and nothing playing.
        guard let surah = currentSurah, let ayah = currentAyah, !ayahs.isEmpty else { stop(); return }
        if shouldReplayCurrentAyah() {
            Task { await playAyahForMode(surah: surah, ayah: ayah) }
            return
        }
        if ayah >= ayahs.count, shouldLoopStretch() {
            Task { await playAyahForMode(surah: surah, ayah: repeatLoopStart) }
            return
        }
        advanceToNextAyah()
    }

    private func advanceToNextAyah() {
        guard let surah = currentSurah, let ayah = currentAyah else { return }
        let next = ayah + 1
        // Build 11 (B4) — a player-bar translation run stays in its
        // language: play the next ayah's translation, never Arabic.
        if let language = playingTranslationLanguage {
            guard next <= ayahs.count else { stop(); return }
            let voice = voiceForTranslation(language: language)
            Task { await playTranslationOneShot(surah: surah, ayah: next, voice: voice, language: language) }
            return
        }
        guard next <= ayahs.count else { stop(); return }
        if mode.isFullSurahStreaming {
            // One file for the whole surah: seek inside it, don't swap in
            // a per-ayah file (the old code played Shatri verse audio here).
            seekToAyah(next)
        } else if settings.quranReciter.isChapterAudio && (mode == .bilingualVerseSync || mode == .arabicVerseSync || mode == .shatriKoreanVerseSync) {
            // Chapter-audio mode: restart the timing loop from the next ayah.
            Task { await playChapterSync(surah: surah, startAyah: next) }
        } else {
            Task { await playAyahForMode(surah: surah, ayah: next) }
        }
    }

    /// Manual next (player bar / lock screen): always move on, fresh
    /// repeat count for the new ayah.
    func playNext() {
        cancelReconnect()
        // Build 11 (B9) — stop the shared TTS voice, or it keeps
        // speaking over the new ayah. Build 11 (B10) — bump the
        // generation so a stale intro return cannot replay the start
        // ayah after a Next during the intro; only when navigation
        // will actually happen, or a bump with nowhere to go would
        // stall the current clip's auto-advance.
        speechSynthesizer.stopSpeaking(at: .immediate)
        guard currentSurah != nil, currentAyah != nil else { return }
        playbackGeneration += 1
        repeatAyahPlays = 0
        advanceToNextAyah()
    }

    func playPrevious() {
        cancelReconnect()
        // Build 11 (B9/B10) — same as playNext: silence TTS and bump
        // the generation so the stale intro cannot replay the start ayah.
        speechSynthesizer.stopSpeaking(at: .immediate)
        guard let surah = currentSurah, let ayah = currentAyah, ayah > 1 else { return }
        playbackGeneration += 1
        repeatAyahPlays = 0
        // Build 11 (B4) — a player-bar translation run stays in its language.
        if let language = playingTranslationLanguage {
            let voice = voiceForTranslation(language: language)
            Task { await playTranslationOneShot(surah: surah, ayah: ayah - 1, voice: voice, language: language) }
            return
        }
        if mode.isFullSurahStreaming {
            seekToAyah(ayah - 1)
        } else if settings.quranReciter.isChapterAudio && (mode == .bilingualVerseSync || mode == .arabicVerseSync || mode == .shatriKoreanVerseSync) {
            Task { await playChapterSync(surah: surah, startAyah: ayah - 1) }
        } else {
            Task { await playAyahForMode(surah: surah, ayah: ayah - 1) }
        }
    }

    // MARK: - Sleep timer

    /// Arm (or cancel, with 0) a timer that stops playback after the
    /// given minutes. Called from the three-dots menu when the user
    /// changes the sleep-timer setting. Build 11 (B14) — stop() no
    /// longer cancels it: a timer set in Settings/menu must survive a
    /// new playback starting. It is cancelled only when it fires, when
    /// the user turns it off (0), or when a new timer is set.
    func setSleepTimer(minutes: Int) {
        sleepTimerTask?.cancel()
        sleepTimerTask = nil
        guard minutes > 0 else { return }
        sleepTimerTask = Task {
            try? await Task.sleep(nanoseconds: UInt64(minutes) * 60_000_000_000)
            guard !Task.isCancelled else { return }
            self.sleepTimerTask = nil
            stop()
        }
    }

    // MARK: - Seek (build 10)

    /// Seek within the current clip by a delta (player-bar ±10 s
    /// buttons, Android parity). Clamped to the clip; past the end
    /// moves on like the next button, before the start restarts the
    /// clip. No-op while TTS speaks (no player item) or when the
    /// duration is unknown.
    func seek(by seconds: Double) {
        guard currentDuration > 0 else { return }
        seek(to: currentPosition + seconds)
    }

    /// Scrub to an absolute position in the current clip (player-bar
    /// slider). Same end behaviour as seek(by:).
    func seek(to seconds: Double) {
        guard let player, currentDuration > 0 else { return }
        let target = min(max(seconds, 0), currentDuration)
        if target >= currentDuration - 0.1 {
            // Past the end of this clip: move on like the next button.
            // (Chapter mode: advanceToNextAyah seeks the next ayah's
            // timestamp in the same file.)
            playNext()
            return
        }
        Task { await player.seek(to: CMTime(seconds: target, preferredTimescale: 1000)) }
        currentPosition = target
    }

    // MARK: - Auto-reconnect (build 10)

    /// Backoff delays in seconds between reconnect attempts (Android
    /// parity: 1.5 s → 30 s, 10 attempts max).
    private static let reconnectDelays: [TimeInterval] = [1.5, 3, 6, 12, 24, 30, 30, 30, 30, 30]

    /// Build 11 (B13) — is this failure permanent (retrying cannot
    /// help)? A missing file surfaces as an HTTP 4xx, which AVFoundation
    /// reports as NSURLErrorBadServerResponse (-1011) in the underlying
    /// error chain; network drops, timeouts and connection losses are
    /// transient and stay retryable. Walks the NSUnderlyingError chain
    /// because AVPlayerItem wraps the URL error inside its own -11800.
    private static func isPermanentPlaybackError(_ error: Error?) -> Bool {
        var current = error
        while let nsError = current as NSError? {
            if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorBadServerResponse { return true }
            if nsError.code == 404 || nsError.code == 403 || nsError.code == 410 { return true }
            guard let next = nsError.userInfo[NSUnderlyingErrorKey] as? Error else { return false }
            current = next
        }
        return false
    }

    /// A main-player failure that may be the network: retry the current
    /// ayah with backoff instead of stopping with an error. Only the
    /// main player routes here (playAyah, playChapterSync, playFullSurah
    /// status/failure observers); TTS and intro clips skip silently as
    /// before, and the Korean/translation clips advance as before. When
    /// the attempts run out, the real error is shown and playback is
    /// left stopped. A stop, next or previous cancels the chain.
    /// Build 11 (B13) — permanent failures (e.g. a 404 for a missing
    /// file) are shown immediately instead of retrying 10 times over
    /// ~2.5 minutes; only transient/network failures retry.
    private func handlePlaybackFailure(error: String?, underlyingError: Error? = nil) {
        // A retry is already pending for this failure (both the status
        // observer and the failed-to-end notification can fire for one
        // bad item) — do not count it twice.
        guard reconnectTask == nil else { return }
        if Self.isPermanentPlaybackError(underlyingError) {
            cancelReconnect()
            isPlaying = false
            audioError = error ?? "Audio failed to load"
            return
        }
        guard let surah = currentSurah, let ayah = currentAyah else {
            isPlaying = false
            audioError = error
            return
        }
        if reconnectAttempt >= Self.reconnectDelays.count {
            cancelReconnect()
            isPlaying = false
            audioError = error ?? "Audio failed to load"
            return
        }
        let delay = Self.reconnectDelays[reconnectAttempt]
        reconnectAttempt += 1
        isReconnecting = true
        isPlaying = false
        audioError = nil
        reconnectTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard !Task.isCancelled else { return }
            await self.retryCurrentAyah(surah: surah, ayah: ayah)
        }
    }

    /// Retry the ayah that failed, in whatever mode was playing. The
    /// guard drops a retry whose ayah the user has already left (next /
    /// previous / stop while the backoff slept).
    private func retryCurrentAyah(surah: Int, ayah: Int) async {
        reconnectTask = nil
        guard isReconnecting, currentSurah == surah, currentAyah == ayah else {
            cancelReconnect()
            return
        }
        audioError = nil
        if mode.isFullSurahStreaming {
            await playFullSurah(surah: surah, startAyah: ayah)
        } else if settings.quranReciter.isChapterAudio && (mode == .bilingualVerseSync || mode == .arabicVerseSync || mode == .shatriKoreanVerseSync) {
            await playChapterSync(surah: surah, startAyah: ayah)
        } else {
            await playAyahForMode(surah: surah, ayah: ayah)
        }
    }

    /// End a retry chain: cancel any pending backoff, forget the count.
    /// Called on success (item ready to play), on stop/next/previous,
    /// and when the attempts run out.
    private func cancelReconnect() {
        reconnectTask?.cancel()
        reconnectTask = nil
        reconnectAttempt = 0
        isReconnecting = false
    }

    /// Retry at once when the network comes back, instead of waiting
    /// out the backoff. Started once in init; the handler only acts
    /// while a retry chain is pending (the initial path update is a
    /// no-op). NWPathMonitor needs no project change: `import Network`
    /// auto-links the system framework.
    private func startNetworkMonitor() {
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            Task { @MainActor in
                guard let self, self.isReconnecting, path.status == .satisfied else { return }
                guard let surah = self.currentSurah, let ayah = self.currentAyah else { return }
                self.reconnectTask?.cancel()
                self.reconnectTask = nil
                await self.retryCurrentAyah(surah: surah, ayah: ayah)
            }
        }
        monitor.start(queue: DispatchQueue(label: "quran.networkMonitor"))
        networkMonitor = monitor
    }

    func seekToAyah(_ ayah: Int) {
        guard let surah = currentSurah else { return }
        repeatAyahPlays = 0
        if mode.isFullSurahStreaming {
            // Without timings (Aswat/Waheed mode) seeking is impossible —
            // do nothing instead of silently playing a different reciter.
            // Build 11 (B11) — the pre-mixed whole-surah file cannot
            // seek to an ayah, so at least move the reading position
            // (highlight/scroll/Now Playing); the audio keeps playing
            // from its current point. Limitation, not a seek.
            guard let t = timings.first(where: { $0.ayahNumber == ayah }) else {
                currentAyah = ayah
                updateNowPlaying(surah: SurahCatalog.surah(number: surah), ayah: ayah)
                return
            }
            Task { await player?.seek(to: CMTime(seconds: Double(t.timestampFromMs) / 1000.0, preferredTimescale: 1000)) }
            currentAyah = ayah
        } else {
            Task { await playAyah(surah: surah, ayah: ayah) }
        }
    }

    func stop() {
        playbackGeneration += 1
        cancelReconnect()
        // Build 11 (B14) — the sleep timer is NOT cancelled here: it
        // survives a new playback and fires on its own schedule.
        repeatAyahPlays = 0
        repeatLoopPlays = 0
        statusObservation?.invalidate()
        statusObservation = nil
        translationStatusObservation?.invalidate()
        translationStatusObservation = nil
        for observation in fullSurahStatusObservations { observation.invalidate() }
        fullSurahStatusObservations.removeAll()
        removeNotificationObservers()
        speechSynthesizer.stopSpeaking(at: .immediate)
        removeTimeObserver()
        player?.pause()
        player = nil
        activeSeparatePlayer?.pause()
        activeSeparatePlayer = nil
        isPlaying = false
        isLoading = false
        audioError = nil
        playingTranslationLanguage = nil
        currentSurah = nil
        currentAyah = nil
        currentPosition = 0
        currentDuration = 0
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

    /// Download one surah's per-ayah MP3s for the given reciter (64kbps
    /// where the reciter hosts one, else the streaming folder — see
    /// QuranReciter.downloadEveryAyahFolder). Already-downloaded
    /// surahs are a no-op. A failure midway removes the surah folder,
    /// so a retry starts clean and isDownloaded never reports a
    /// half-downloaded surah.
    func downloadSurah(_ surah: Int, reciter: QuranReciter) async throws {
        let surahNumber = min(max(surah, 1), 114)
        if reciter.isChapterAudio {
            try await downloadChapterSurah(surahNumber, reciter: reciter)
            return
        }
        guard let ayahCount = SurahCatalog.surah(number: surahNumber)?.ayahCount else { throw DownloadError.notDownloadable }
        if isDownloaded(surah: surahNumber, reciter: reciter) { return }
        let dir = surahDirectory(surah: surahNumber, reciter: reciter)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        do {
            for ayah in 1...ayahCount {
                try Task.checkCancellation()
                let name = String(format: "%03d%03d", surahNumber, ayah)
                guard let url = Self.perAyahDownloadURL(reciter: reciter, surahNumber: surahNumber, ayah: ayah) else {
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

    /// Build 10 — precache the next few ayahs' audio while playing
    /// (Android parity: lookahead 5). Writes into the same per-ayah
    /// layout playback reads (localFileURL), so a precached ayah plays
    /// from disk on a slow connection and on repeat listens; it is NOT
    /// recorded in the downloaded list, so the Settings UI never claims
    /// the surah is downloaded, and deleteDownload still removes the
    /// whole folder including precached files. Best-effort: any failure
    /// is swallowed (the ayah just streams later), and in-flight keys
    /// are deduped. Only per-ayah reciters; chapter audio is one file,
    /// and Noreen's R2 files precache through the same URL builder.
    /// The write is atomic, so a concurrent explicit download of the
    /// same surah can never leave a torn file behind.
    private var precacheInFlight: Set<String> = []
    /// Build 11 (C21) — bumped by deleteAll so a precache already in
    /// flight stops before writing after a wipe.
    private var precacheGeneration = 0

    func precacheUpcomingAyahs(surah: Int, reciter: QuranReciter, fromAyah: Int, count: Int = 5) async {
        guard !reciter.isChapterAudio else { return }
        guard let ayahCount = SurahCatalog.surah(number: surah)?.ayahCount, fromAyah < ayahCount else { return }
        let generation = precacheGeneration
        let dir = surahDirectory(surah: surah, reciter: reciter)
        for ayah in (fromAyah + 1)...min(fromAyah + count, ayahCount) {
            guard generation == precacheGeneration else { return }
            let name = String(format: "%03d%03d", surah, ayah)
            let key = "\(reciter.rawValue)/\(name)"
            guard !precacheInFlight.contains(key) else { continue }
            let file = dir.appendingPathComponent("\(name).mp3")
            guard !FileManager.default.fileExists(atPath: file.path) else { continue }
            guard let url = Self.perAyahDownloadURL(reciter: reciter, surahNumber: surah, ayah: ayah) else { continue }
            precacheInFlight.insert(key)
            do {
                try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                let (data, response) = try await session.data(from: url)
                guard generation == precacheGeneration else { precacheInFlight.remove(key); return }
                guard let http = response as? HTTPURLResponse, http.statusCode == 200, !data.isEmpty else {
                    precacheInFlight.remove(key)
                    continue
                }
                try data.write(to: file, options: [.atomic])
            } catch {
                // Best-effort: a failed precache just streams later.
            }
            precacheInFlight.remove(key)
        }
    }

    /// Build 11 (B15) — precache the next Korean clips (Cloudflare
    /// Worker) the way precacheUpcomingAyahs prefetches Arabic audio:
    /// same lookahead of 5, same atomic writes into the Downloads
    /// layout (Downloads/korean/<NNN>/), same best-effort failures.
    /// Precached clips are a playback cache, NOT a recorded download:
    /// they are never listed in Settings, so there is no persistent
    /// offline download of Korean clips in this build (deferred —
    /// DownloadStore's download lists are per-reciter and there is no
    /// reciter key for Korean).
    func precacheUpcomingKoreanAyahs(surah: Int, fromAyah: Int, count: Int = 5) async {
        guard let ayahCount = SurahCatalog.surah(number: surah)?.ayahCount, fromAyah < ayahCount else { return }
        let generation = precacheGeneration
        let dir = koreanSurahDirectory(surah: surah)
        for ayah in (fromAyah + 1)...min(fromAyah + count, ayahCount) {
            guard generation == precacheGeneration else { return }
            let name = String(format: "%03d%03d", surah, ayah)
            let key = "korean/\(name)"
            guard !precacheInFlight.contains(key) else { continue }
            let file = dir.appendingPathComponent("\(name).mp3")
            guard !FileManager.default.fileExists(atPath: file.path) else { continue }
            guard let url = QuranApiService.buildKoreanAyahAudioURL(surahNumber: surah, ayahNumber: ayah) else { continue }
            precacheInFlight.insert(key)
            do {
                try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                let (data, response) = try await session.data(from: url)
                guard generation == precacheGeneration else { precacheInFlight.remove(key); return }
                guard let http = response as? HTTPURLResponse, http.statusCode == 200, !data.isEmpty else {
                    precacheInFlight.remove(key)
                    continue
                }
                try data.write(to: file, options: [.atomic])
            } catch {
                // Best-effort: a failed precache just streams later.
            }
            precacheInFlight.remove(key)
        }
    }

    /// Precached Korean clip for one ayah, when one is on disk, else nil.
    /// File-private, like localFileURL.
    fileprivate func localKoreanFileURL(surah: Int, ayah: Int) -> URL? {
        let file = koreanSurahDirectory(surah: surah)
            .appendingPathComponent(String(format: "%03d%03d", surah, ayah) + ".mp3")
        return FileManager.default.fileExists(atPath: file.path) ? file : nil
    }

    /// Precached Korean clips live in Downloads/korean/<NNN>/ — the
    /// same per-ayah layout as reciter downloads, under their own
    /// folder so they never collide with a reciter's files.
    private func koreanSurahDirectory(surah: Int) -> URL {
        downloadsDirectory
            .appendingPathComponent("korean", isDirectory: true)
            .appendingPathComponent(String(format: "%03d", surah), isDirectory: true)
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
        // Build 11 (C21) — cancel/clear in-flight precaches so no
        // precache writes a file after the wipe, and bump the
        // generation so an already-running precache stops before
        // writing.
        precacheInFlight.removeAll()
        precacheGeneration += 1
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

    /// Per-ayah file URL for one ayah, for downloading and precache:
    /// the reciter's download folder (64kbps where one exists, else
    /// the streaming folder — see QuranReciter.downloadEveryAyahFolder),
    /// the R2 bucket for Noreen. Nil for chapter-audio reciters (they
    /// download one whole-surah file).
    private static func perAyahDownloadURL(reciter: QuranReciter, surahNumber: Int, ayah: Int) -> URL? {
        let name = String(format: "%03d%03d", surahNumber, ayah)
        if reciter == .noreenSiddiq {
            return URL(string: "https://pub-86d98bfd739d48929f38b0bb1bb687ae.r2.dev/noreen_ayahs/\(name).mp3")
        }
        guard let folder64 = downloadFolder(for: reciter) else { return nil }
        return URL(string: "https://everyayah.com/data/\(folder64)/\(name).mp3")
    }

    /// Download folder for a reciter (build 10: explicit per-reciter
    /// mapping on QuranReciter, not derived — the old derivation broke
    /// for Muaiqly, whose folder has no "_" before the bitrate
    /// ("MaherAlMuaiqly128kbps" derived "_64kbps"), and four reciters
    /// host no 64kbps folder at all, so they download their streaming
    /// folder instead). Nil for reciters with no per-ayah EveryAyah
    /// folder (Afasy, Saud — their audio is one whole-surah file from
    /// quranicaudio; they download through downloadChapterSurah
    /// instead) and for Noreen (R2, handled in perAyahDownloadURL).
    private static func downloadFolder(for reciter: QuranReciter) -> String? {
        reciter.downloadEveryAyahFolder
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
