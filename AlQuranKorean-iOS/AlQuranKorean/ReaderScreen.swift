// ReaderScreen.swift
// Port of Android ReaderScreen.kt: Arabic Uthmani text + translations in six languages,
// font-size sliders, display modes, recitation modes, playback bar, bookmarks,
// simplified Tajweed tinting (see Tajweed.swift — NOT full tajweed rules).

import SwiftUI

struct ReaderScreen: View {
    let surah: SurahInfo
    var startAyah: Int = 1

    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var audio: AudioService
    @EnvironmentObject private var bookmarks: BookmarkStore

    @State private var ayahs: [AyahItem] = []
    @State private var isLoading = true
    @State private var loadError: String?
    @State private var showSettingsSheet = false
    @State private var highlightedAyah: Int?
    @State private var isFullScreen = false
    @State private var shareAyah: AyahItem?
    /// Build 2 — transient player-bar visibility: the bar auto-hides 3 s
    /// after it appears or after the last interaction with it, and
    /// reappears when the user taps anywhere on the screen. Not persisted;
    /// the Settings "Hide bottom player bar" toggle still hides it fully.
    @State private var barAutoHidden = false
    /// Bumped to restart the 3 s auto-hide timer.
    @State private var barTimerToken = 0
    /// Build 5 — transliteration line and word-by-word data for this
    /// surah, fetched once per surah and refetched on language change.
    @State private var transliteration: [Int: String] = [:]
    @State private var wordByWord: [Int: [QuranApiService.WordMeaning]] = [:]
    /// Build 7 — the delayed auto-scroll Task. The old fire-and-forget
    /// 120 ms scrolls raced each other (and the user's drag) after a
    /// stop/restart, which is what drew the ayah cards on top of each
    /// other. Keeping the Task lets each new scroll cancel the last one.
    @State private var scrollTask: Task<Void, Never>?
    /// Build 5 — sheets.
    @State private var tafsirAyah: AyahItem?
    @State private var wordByWordAyah: AyahItem?
    @State private var showTajweedGuide = false
    /// Build 5 — offline download of this surah for the current reciter.
    @StateObject private var downloads = DownloadStore.shared
    @State private var isDownloading = false
    @State private var downloadError: String?
    @State private var showDownloadError = false

    var body: some View {
        Group {
            if isLoading {
                ProgressView("\(settings.language.loadingPrefix) \(surah.localizedTitle(language: settings.language))…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let loadError {
                VStack(spacing: 12) {
                    Image(systemName: "wifi.exclamationmark").font(.largeTitle)
                    Text(loadError).multilineTextAlignment(.center).padding(.horizontal)
                    Button(settings.language.retryLabel) { Task { await load() } }
                        .buttonStyle(.borderedProminent)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if settings.displayMode == .mushaf {
                MushafView(surah: surah, ayahs: ayahs, isFullScreen: $isFullScreen) { ayah in
                    Task { await startPlayback(from: ayah) }
                }
            } else {
                ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 0) {
                            ForEach(ayahs) { ayah in
                                AyahCard(
                                    ayah: ayah,
                                    surah: surah,
                                    transliteration: transliteration[ayah.ayahNumber] ?? "",
                                    isHighlighted: highlightedAyah == ayah.ayahNumber || audio.currentAyah == ayah.ayahNumber,
                                    isBookmarked: bookmarks.isBookmarked(surah: surah.number, ayah: ayah.ayahNumber),
                                    onBookmark: { bookmarks.toggle(surah: surah.number, ayah: ayah.ayahNumber, arabicText: ayah.arabicUthmani) },
                                    onPlayFromHere: { Task { await startPlayback(from: ayah.ayahNumber) } },
                                    onShare: { shareAyah = ayah },
                                    onTafsir: settings.language == .korean ? nil : { tafsirAyah = ayah },
                                    onWordTap: wordByWordAvailable ? { wordByWordAyah = ayah } : nil
                                )
                                .id(ayah.ayahNumber)
                                .padding(.horizontal)
                                .padding(.vertical, 4)
                                .onAppear {
                                    settings.markReading(surah: surah.number, ayah: ayah.ayahNumber)
                                }
                            }
                        }
                    }
                    .onChange(of: ayahs.count) { _, _ in
                        // First load: jump to the ayah playback starts from
                        // (e.g. Continue reading) instead of the top.
                        if startAyah > 1 {
                            scrollTask?.cancel()
                            scrollTask = Task { @MainActor in
                                try? await Task.sleep(nanoseconds: 120_000_000)
                                guard !Task.isCancelled else { return }
                                withAnimation { proxy.scrollTo(startAyah, anchor: .top) }
                            }
                        }
                    }
                    .onChange(of: audio.currentAyah) { _, newValue in
                        guard settings.autoScrollOnAudioSync, let newValue else { return }
                        highlightedAyah = newValue
                        scrollTask?.cancel()
                        scrollTask = Task { @MainActor in
                            try? await Task.sleep(nanoseconds: 120_000_000)
                            guard !Task.isCancelled else { return }
                            withAnimation { proxy.scrollTo(newValue, anchor: .center) }
                        }
                    }
                }
            }
        }
        // Build 7 — the player bar used to sit inside the VStack, so every
        // show/auto-hide flipped the VStack's child count and SwiftUI
        // rebuilt the ScrollView back at ayah 1. safeAreaInset keeps the
        // ScrollView's identity intact no matter what the bar does.
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !isLoading && loadError == nil && isPlayerBarVisible {
                playbackBar
            }
        }
        .navigationTitle(surah.localizedTitle(language: settings.language))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(isFullScreen ? .hidden : .visible, for: .navigationBar)
        // Build 5 fix 5: the tab bar stays visible even in fullscreen.
        // Hiding it from this pushed view knocked the reader back to
        // its loading screen on the testers' iPhones (the tap-to-
        // fullscreen bug); the nav-bar hide is the safe, standard one.
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { isFullScreen.toggle() } label: {
                    Image(systemName: isFullScreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button { showTajweedGuide = true } label: {
                    Image(systemName: "book")
                }
                .accessibilityLabel(settings.language.creditTajweedGuide)
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button { showSettingsSheet = true } label: {
                    Image(systemName: "textformat.size")
                }
            }
            // Build 5 — offline download of this surah for the current
            // reciter. Nothing downloads on its own: the user taps here,
            // and the surah can be deleted from Settings afterwards.
            ToolbarItem(placement: .topBarTrailing) {
                if isDownloading {
                    ProgressView()
                        .accessibilityLabel(downloadingLabel)
                } else if isDownloaded {
                    Image(systemName: "checkmark.circle.fill")
                        .accessibilityLabel(downloadedLabel)
                } else {
                    Button { Task { await downloadCurrentSurah() } } label: {
                        Image(systemName: "arrow.down.circle")
                    }
                    .accessibilityLabel(downloadThisSurahLabel)
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Section(settings.language.displayModeLabel) {
                        Picker(settings.language.displayModeLabel, selection: $settings.displayMode) {
                            ForEach(DisplayMode.allCases, id: \.self) { mode in
                                Text(mode.localizedTitle(language: settings.language)).tag(mode)
                            }
                        }
                    }
                    Section(settings.language.recitationSection) {
                        Picker(settings.language.modeLabel, selection: $settings.recitationMode) {
                            ForEach(settings.language.availableRecitationModes) { mode in
                                Text(mode.localizedTitle(language: settings.language)).tag(mode)
                            }
                        }
                        Picker(settings.language.arabicReciterLabel, selection: $settings.quranReciter) {
                            ForEach(QuranReciter.allCases) { reciter in
                                Text(reciter.title).tag(reciter)
                            }
                        }
                        Picker(settings.language.translationVoiceLabel, selection: $settings.translationVoice) {
                            ForEach(settings.language.availableTranslationVoices) { voice in
                                Text(voice.localizedLabel(language: settings.language)).tag(voice)
                            }
                        }
                    }
                    Section(settings.language.repeatLabel) {
                        Picker(settings.language.repeatLabel, selection: $settings.repeatScope) {
                            ForEach(RepeatScope.allCases) { scope in
                                Text(scope.localizedTitle(language: settings.language)).tag(scope)
                            }
                        }
                        if settings.repeatScope != .off {
                            Picker(settings.language.repeatTimesLabel, selection: $settings.repeatTimes) {
                                ForEach([1, 2, 3, 5, 10, 0], id: \.self) { times in
                                    Text(times == 0 ? "∞" : "×\(times)").tag(times)
                                }
                            }
                        }
                        Picker(settings.language.sleepTimerLabel, selection: $settings.sleepTimerMinutes) {
                            ForEach([0, 5, 10, 15, 30, 60], id: \.self) { minutes in
                                Text(minutes == 0 ? settings.language.offLabel : "\(minutes) \(settings.language.minuteShortLabel)").tag(minutes)
                            }
                        }
                        .onChange(of: settings.sleepTimerMinutes) { _, newValue in
                            audio.setSleepTimer(minutes: newValue)
                        }
                    }
                    Section {
                        Toggle(settings.language.autoScrollLabel, isOn: $settings.autoScrollOnAudioSync)
                        Toggle(settings.language.hidePlayerBarLabel, isOn: $settings.hidePlayerBar)
                        Picker(settings.language.speedLabel, selection: $settings.playbackSpeed) {
                            ForEach([0.5, 0.75, 1.0, 1.25, 1.5, 2.0], id: \.self) { speed in
                                Text("\(speed, specifier: "%.2g")×").tag(speed)
                            }
                        }
                        .onChange(of: settings.playbackSpeed) { _, newValue in
                            audio.playbackSpeed = newValue
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                }
            }
            // When the player bar is hidden (by the Settings toggle or by
            // the 3 s auto-hide), this brings it back — so the reader is
            // never stuck without playback controls.
            if settings.hidePlayerBar || barAutoHidden {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { settings.hidePlayerBar = false; showPlayerBar() } label: {
                        Image(systemName: "music.note")
                    }
                    .accessibilityLabel(settings.language.showPlayerLabel)
                }
            }
        }
        .alert(downloadLabel, isPresented: $showDownloadError) {
            Button(settings.language.doneLabel) {}
        } message: {
            Text(downloadError ?? "")
        }
        .overlay(alignment: .topTrailing) {
            if isFullScreen {
                Button { isFullScreen.toggle() } label: {
                    Image(systemName: "arrow.down.right.and.arrow.up.left")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(10)
                        .background(Color.black.opacity(0.55), in: Circle())
                }
                .padding(.top, 8)
                .padding(.trailing, 12)
            }
        }
        .sheet(isPresented: $showSettingsSheet) {
            ReaderSettingsSheet()
        }
        .sheet(item: $shareAyah) { ayah in
            if let image = renderAyahShareImage(
                ayah: ayah, surah: surah, language: settings.language,
                arabicFontSize: settings.arabicFontSize,
                translationFontSize: translationFontSizeForSharing
            ) {
                ShareSheet(activityItems: [image])
            }
        }
        .sheet(item: $tafsirAyah) { ayah in
            TafsirSheetView(
                surah: surah, ayah: ayah, language: settings.language,
                title: tafsirTitle(for: ayah.ayahNumber),
                emptyText: tafsirEmptyText,
                doneLabel: settings.language.doneLabel
            )
        }
        .sheet(item: $wordByWordAyah) { ayah in
            WordByWordSheetView(
                ayah: ayah,
                words: wordByWord[ayah.ayahNumber] ?? [],
                title: settings.language.creditWordByWord,
                hint: wordByWordHint,
                doneLabel: settings.language.doneLabel
            )
        }
        .sheet(isPresented: $showTajweedGuide) {
            TajweedGuideView()
        }
        .task(id: settings.language) { await load() }
        .task(id: barTimerToken) {
            // Auto-hide the player bar 3 s after it appears or after the
            // last interaction with it. Tapping anywhere on the screen (or
            // starting playback) shows it again and restarts this timer.
            guard isPlayerBarVisible else { return }
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            if !Task.isCancelled { barAutoHidden = true }
        }
        .onChange(of: audio.isPlaying) { _, playing in
            if playing { showPlayerBar() }
        }
        .onChange(of: audio.currentSurah) { _, surah in
            if surah != nil { showPlayerBar() }
        }
        .onChange(of: isFullScreen) { _, _ in restartBarTimer() }
        .onChange(of: settings.hidePlayerBar) { _, hidden in
            if !hidden { showPlayerBar() }
        }
        .onChange(of: settings.showTransliteration) { _, on in
            if on { Task { await loadTransliterationIfNeeded() } }
        }
        // Build 7 — BarRevealTap removed: its high-priority gesture
        // swallowed the FIRST tap after the bar auto-hid, so tapping an
        // ayah's play button only revealed the bar instead of playing.
        // The music.note toolbar button brings the bar back instead.
    }

    /// The player bar, honouring the Settings toggle, full-screen mode,
    /// and the 3 s auto-hide.
    private var isPlayerBarVisible: Bool {
        !isFullScreen && !settings.hidePlayerBar && !barAutoHidden
    }

    /// Show the bar and restart the 3 s auto-hide timer.
    private func showPlayerBar() {
        barAutoHidden = false
        barTimerToken += 1
    }

    /// Restart the auto-hide timer (call on any interaction with the bar).
    private func restartBarTimer() {
        if isPlayerBarVisible { barTimerToken += 1 }
    }

    private func load() async {
        // Build 5 fix 5: only blank the screen on the FIRST load. A
        // later re-run (e.g. the language task firing again) used to
        // show the loading spinner and drop the reader back at ayah 1.
        // Now a re-fetch keeps the loaded ayahs on screen and only
        // swaps in the new ones when they arrive; an error on a
        // re-fetch keeps the old text instead of the error screen.
        let firstLoad = ayahs.isEmpty
        if firstLoad { isLoading = true }
        if firstLoad { loadError = nil }
        // A language switch refetches everything, so stale per-surah
        // data (transliteration, word meanings) must not survive it.
        transliteration = [:]
        wordByWord = [:]
        do {
            ayahs = try await QuranApiService.shared.fetchSurah(
                surahNumber: surah.number,
                edition: settings.koreanEdition,
                language: settings.language
            )
            await loadTransliterationIfNeeded()
            await loadWordByWordIfNeeded()
        } catch {
            if firstLoad { loadError = error.localizedDescription }
        }
        if firstLoad { isLoading = false }
    }

    /// Word-by-word is offered only where Quran.com has native word
    /// translations: Urdu, English, Hindi, Bengali. Never Korean or
    /// Spanish (decided 2026-12-05 — no native source for those).
    private var wordByWordAvailable: Bool {
        switch settings.language {
        case .urdu, .english, .hindi, .bengali: return true
        case .korean, .spanish: return false
        }
    }

    /// Fetch the Roman transliteration for this surah once, when the
    /// toggle is on. Best-effort: a failure just leaves the line hidden.
    private func loadTransliterationIfNeeded() async {
        guard settings.showTransliteration, transliteration.isEmpty else { return }
        transliteration = (try? await QuranApiService.shared.fetchTransliteration(surahNumber: surah.number)) ?? [:]
    }

    /// Fetch word meanings for this surah once, when the language offers
    /// word-by-word. Best-effort, like transliteration.
    private func loadWordByWordIfNeeded() async {
        guard wordByWordAvailable, wordByWord.isEmpty else { return }
        wordByWord = (try? await QuranApiService.shared.fetchWordByWord(surahNumber: surah.number, language: settings.language)) ?? [:]
    }

    /// Build 5 — offline download of this surah for the current reciter.
    /// Downloading is the user's choice: nothing downloads on its own,
    /// and a downloaded surah can be deleted from Settings (per surah or
    /// clear-all). The button refreshes on its own when the download
    /// finishes (DownloadStore sends objectWillChange) or the reciter
    /// changes (settings is an EnvironmentObject).
    private var isDownloaded: Bool {
        downloads.isDownloaded(surah: surah.number, reciter: settings.quranReciter)
    }

    private func downloadCurrentSurah() async {
        guard !isDownloading, !isDownloaded else { return }
        isDownloading = true
        downloadError = nil
        do {
            try await downloads.downloadSurah(surah.number, reciter: settings.quranReciter)
        } catch {
            downloadError = error.localizedDescription
            showDownloadError = true
        }
        isDownloading = false
    }

    /// Table D download labels. D16/D17/D19/D21 wording is the approved
    /// EN/HI/ES/BN; KO/UR are drafted from the app's own vocabulary (the
    /// table never drafted them), matching the SettingsScreen drafts.
    private var downloadLabel: String {
        switch settings.language {
        case .korean: return "다운로드"
        case .urdu: return "ڈاؤن لوڈ"
        case .english: return "Download"
        case .hindi: return "डाउनलोड करें"
        case .spanish: return "Descargar"
        case .bengali: return "ডাউনলোড করুন"
        }
    }

    private var downloadedLabel: String {
        switch settings.language {
        case .korean: return "다운로드됨"
        case .urdu: return "ڈاؤن لوڈ ہو گیا"
        case .english: return "Downloaded"
        case .hindi: return "डाउनलोड हो गया"
        case .spanish: return "Descargado"
        case .bengali: return "ডাউনলোড হয়েছে"
        }
    }

    private var downloadThisSurahLabel: String {
        switch settings.language {
        case .korean: return "이 수라 다운로드"
        case .urdu: return "یہ سورہ ڈاؤن لوڈ کریں"
        case .english: return "Download this Surah"
        case .hindi: return "यह सूरह डाउनलोड करें"
        case .spanish: return "Descargar esta Surah"
        case .bengali: return "এই সূরাটি ডাউনলোড করুন"
        }
    }

    private var downloadingLabel: String {
        switch settings.language {
        case .korean: return "다운로드 중…"
        case .urdu: return "ڈاؤن لوڈ ہو رہا ہے…"
        case .english: return "Downloading…"
        case .hindi: return "डाउनलोड हो रहा है…"
        case .spanish: return "Descargando…"
        case .bengali: return "ডাউনলোড হচ্ছে…"
        }
    }

    /// Tafsir sheet title (D2). English/Hindi/Spanish/Bengali are the
    /// approved label-file wording; Korean/Urdu were not drafted there
    /// and follow the Hindi pattern — they need a native review.
    private func tafsirTitle(for ayah: Int) -> String {
        switch settings.language {
        case .korean: return "\(ayah)번 아야의 타프시르"
        case .urdu: return "آیت \(ayah) کی تفسیر"
        case .english: return "Tafsir of Ayah \(ayah)"
        case .hindi: return "आयत \(ayah) की तफ़सीर"
        case .spanish: return "Tafsir de la Ayah \(ayah)"
        case .bengali: return "আয়াত \(ayah)-এর তাফসির"
        }
    }

    /// Tafsir empty state (D3).
    private var tafsirEmptyText: String {
        switch settings.language {
        case .korean: return "이 아야에 대한 타프시르가 없습니다"
        case .urdu: return "اس آیت کے لیے کوئی تفسیر دستیاب نہیں ہے"
        case .english: return "No tafsir available for this Ayah"
        case .hindi: return "इस आयत के लिए कोई तफ़सीर उपलब्ध नहीं है"
        case .spanish: return "No hay tafsir disponible para esta Ayah"
        case .bengali: return "এই আয়াতের জন্য কোনো তাফসীর পাওয়া যায়নি"
        }
    }

    /// Word-by-word hint (D8), shown at the top of the word sheet.
    private var wordByWordHint: String {
        switch settings.language {
        case .korean: return "단어를 눌러 뜻을 확인하세요"
        case .urdu: return "معنی دیکھنے کے لیے کسی لفظ پر ٹیپ کریں"
        case .english: return "Tap a word to see its meaning"
        case .hindi: return "अर्थ देखने के लिए किसी शब्द पर टैप करें"
        case .spanish: return "Toca una palabra para ver su significado"
        case .bengali: return "অর্থ দেখতে কোনো শব্দে ট্যাপ করুন"
        }
    }

    private var translationFontSizeForSharing: Double {
        switch settings.language {
        case .korean: return settings.koreanFontSize
        case .urdu: return settings.urduFontSize
        case .english: return settings.englishFontSize
        case .hindi: return settings.hindiFontSize
        case .spanish: return settings.spanishFontSize
        case .bengali: return settings.bengaliFontSize
        }
    }

    private func startPlayback(from ayah: Int) async {
        // Build 7 — highlight the tapped ayah BEFORE the intro plays, so
        // the reader is anchored to it from the first moment, not only
        // after the basmala finishes.
        highlightedAyah = ayah
        showPlayerBar()
        await audio.playVerseSync(surah: surah.number, ayahs: ayahs, startAyah: ayah, mode: settings.recitationMode)
    }

    private var playbackBar: some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: 10) {
                Button { audio.playPrevious(); restartBarTimer() } label: {
                    Image(systemName: "backward.fill").font(.title3)
                }
                Button {
                    if audio.currentSurah == nil {
                        Task { await startPlayback(from: 1) }
                    } else {
                        audio.togglePlayPause()
                    }
                    restartBarTimer()
                } label: {
                    Image(systemName: audio.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                        .font(.system(size: 34))
                        .foregroundStyle(Color.emerald)
                }
                // Build 2 — Stop: fully stops the recitation (audio,
                // speech, Now Playing) instead of only pausing it. The
                // testers had no way to stop it at all.
                Button { audio.stop(); restartBarTimer() } label: {
                    Image(systemName: "stop.fill")
                        .font(.title3)
                        .foregroundStyle(.red)
                }
                .accessibilityLabel(settings.language.stopLabel)
                Button { audio.playNext(); restartBarTimer() } label: {
                    Image(systemName: "forward.fill").font(.title3)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(settings.recitationMode.localizedTitle(language: settings.language))
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                    if let ayah = audio.currentAyah {
                        Text(settings.recitationMode.reciterLabel)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    } else {
                        Text(settings.recitationMode.reciterLabel)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer()
                Menu {
                    Picker(settings.language.speedLabel, selection: $settings.playbackSpeed) {
                        ForEach([0.5, 0.75, 1.0, 1.25, 1.5, 2.0], id: \.self) { speed in
                            Text("\(speed, specifier: "%.2g")×").tag(speed)
                        }
                    }
                } label: {
                    Text("\(settings.playbackSpeed, specifier: "%.2g")×")
                        .font(.caption.weight(.bold))
                        .padding(6)
                        .background(Color.secondary.opacity(0.15), in: Capsule())
                }
                .onChange(of: settings.playbackSpeed) { _, newValue in
                    audio.playbackSpeed = newValue
                    restartBarTimer()
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 6)
            // Translation audio for the ayah that is playing (build 2):
            // the same buttons as on the ayah cards, so they stay
            // reachable from the player bar too. Hidden when nothing is
            // playing — the card buttons cover that case.
            if let ayah = audio.currentAyah, let item = ayahs.first(where: { $0.ayahNumber == ayah }) {
                HStack(spacing: 8) {
                    Image(systemName: "speaker.wave.2.fill")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    ForEach(AppLanguage.allCases, id: \.self) { language in
                        barTranslationButton(language, item: item)
                    }
                    Spacer()
                }
                .padding(.horizontal)
                .padding(.bottom, 6)
            }
            if let audioError = audio.audioError {
                Text(audioError)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .padding(.horizontal)
                    .padding(.bottom, 4)
            }
        }
        .background(.bar)
    }

    /// One translation-audio button in the player bar, for the ayah that
    /// is playing. Shown only when that translation text exists. Tapping
    /// it while it plays stops it; otherwise it plays that ayah's
    /// translation once in that language.
    @ViewBuilder
    private func barTranslationButton(_ language: AppLanguage, item: AyahItem) -> some View {
        // NOTE: this must stay a switch EXPRESSION, not a switch
        // statement. A switch statement inside a @ViewBuilder must
        // produce a view in every case; one that only assigns a value
        // fails to compile ("only concrete types can conform to
        // protocols") — that is what broke the first Codemagic build 2
        // run. A switch expression just produces the String, so it is
        // legal here.
        let text: String = switch language {
        case .korean: item.koreanTranslation
        case .urdu: item.urduTranslation
        case .english: item.englishTranslation
        case .hindi: item.hindiTranslation
        case .spanish: item.spanishTranslation
        case .bengali: item.bengaliTranslation
        }
        if !text.isEmpty {
            let isActive = audio.isPlaying && audio.currentAyah == item.ayahNumber && audio.playingTranslationLanguage == language
            Button {
                if isActive {
                    audio.stop()
                } else {
                    Task { await audio.playTranslationOnly(surah: surah.number, ayahs: ayahs, ayah: item.ayahNumber, language: language) }
                }
                restartBarTimer()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: isActive ? "stop.fill" : "speaker.wave.2.fill").font(.caption2)
                    Text(language.nativeLabel)
                }
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(isActive ? Color.emerald : Color.secondary.opacity(0.15), in: Capsule())
                .foregroundStyle(isActive ? .white : .primary)
            }
            .accessibilityLabel("\(language.nativeLabel) \(settings.language.translationAudioLabel)")
        }
    }
}

// MARK: - Tafsir sheet (build 5)

/// One ayah's tafsir, fetched when the sheet opens. Shows the approved
/// empty-state text when the edition has no tafsir for this ayah.
private struct TafsirSheetView: View {
    let surah: SurahInfo
    let ayah: AyahItem
    let language: AppLanguage
    let title: String
    let emptyText: String
    let doneLabel: String

    @State private var tafsirText: String?
    @State private var isLoading = true
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                if isLoading {
                    ProgressView().padding()
                } else if let tafsirText {
                    Text(tafsirText)
                        .multilineTextAlignment(language == .urdu ? .trailing : .leading)
                        .padding()
                } else {
                    Text(emptyText)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding()
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(doneLabel) { dismiss() }
                }
            }
        }
        .task {
            tafsirText = await QuranApiService.shared.fetchTafsir(
                surahNumber: surah.number, ayahNumber: ayah.ayahNumber, language: language
            )
            isLoading = false
        }
    }
}

// MARK: - Word-by-word sheet (build 5)

/// The tapped ayah's words with their translation and transliteration.
/// Only offered for Urdu, English, Hindi and Bengali — never Korean or
/// Spanish, which have no native word source (decided 2026-12-05).
private struct WordByWordSheetView: View {
    let ayah: AyahItem
    let words: [QuranApiService.WordMeaning]
    let title: String
    let hint: String
    let doneLabel: String

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text(hint)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                ForEach(Array(words.enumerated()), id: \.offset) { _, word in
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(word.text)
                            .font(.system(size: 22))
                        if !word.transliteration.isEmpty {
                            Text(word.transliteration)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        if !word.translation.isEmpty {
                            Text(word.translation)
                                .font(.subheadline)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(doneLabel) { dismiss() }
                }
            }
        }
    }
}

// MARK: - Ayah card

struct AyahCard: View {
    let ayah: AyahItem
    let surah: SurahInfo
    /// Build 5 — Roman transliteration line for this ayah ("" when off).
    var transliteration: String = ""
    let isHighlighted: Bool
    let isBookmarked: Bool
    let onBookmark: () -> Void
    let onPlayFromHere: () -> Void
    var onShare: (() -> Void)? = nil
    /// Build 5 — nil for Korean (no tafsir source); otherwise opens the tafsir sheet.
    var onTafsir: (() -> Void)? = nil
    /// Build 5 — nil for Korean/Spanish (no native word source); otherwise opens word-by-word.
    var onWordTap: (() -> Void)? = nil

    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        VStack(alignment: .trailing, spacing: 10) {
            HStack(spacing: 18) {
                Text("\(ayah.ayahNumber)")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Color.emerald)
                    .padding(6)
                    .background(Color.emerald.opacity(0.15), in: Circle())
                Spacer()
                Button(action: onPlayFromHere) {
                    Image(systemName: "play.fill").font(.caption)
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                Button(action: onBookmark) {
                    Image(systemName: isBookmarked ? "bookmark.fill" : "bookmark")
                        .foregroundStyle(isBookmarked ? Color.gold : Color.secondary)
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                Button(action: { onShare?() }) {
                    Image(systemName: "square.and.arrow.up").font(.caption)
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(settings.language.shareLabel)
                if let onTafsir {
                    Button(action: onTafsir) {
                        Image(systemName: "text.book.closed").font(.caption)
                            .frame(width: 28, height: 28)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel(settings.language.creditTafsir)
                }
            }
            // Arabic (Uthmani) in Amiri (bundled in build 6, registered in
            // Info.plist UIAppFonts); TajweedText handles the font itself.
            if settings.displayMode != .translationOnly {
                TajweedText(
                    text: ayah.arabicUthmani,
                    fontSize: settings.arabicFontSize,
                    enabled: settings.showTajweedColors
                )
                .onTapGesture {
                    // Build 5 fix 5: a tap with no word-by-word used to
                    // toggle fullscreen, and that switch hid the tab bar
                    // and knocked the reader back to its loading screen
                    // (testers saw the surah blank and restart at ayah 1).
                    // Now it does nothing; fullscreen stays on the
                    // toolbar button.
                    if let onWordTap { onWordTap() }
                }
            }
            // Translation (selected language only, build 5) + transliteration.
            if settings.displayMode != .arabicOnly {
                let translation = ayah.translation(for: settings.language)
                if !translation.isEmpty {
                    Text(translation)
                        .font(.system(size: translationFontSize))
                        .multilineTextAlignment(translationAlignment)
                        .frame(maxWidth: .infinity, alignment: translationFrameAlignment)
                        .foregroundStyle(.primary)
                }
                if settings.showTransliteration, !transliteration.isEmpty {
                    Text(transliteration)
                        .font(.system(size: max(11, translationFontSize - 2)))
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .foregroundStyle(.secondary)
                }
                if settings.showFootnotes, !ayah.footnotes.isEmpty {
                    Text(ayah.footnotes)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding()
        .background(
            isHighlighted ? Color.emerald.opacity(0.18) : Color.secondary.opacity(0.07),
            in: RoundedRectangle(cornerRadius: 14)
        )
    }

    private var translationFontSize: Double {
        switch settings.language {
        case .korean: return settings.koreanFontSize
        case .urdu: return settings.urduFontSize
        case .english: return settings.englishFontSize
        case .hindi: return settings.hindiFontSize
        case .spanish: return settings.spanishFontSize
        case .bengali: return settings.bengaliFontSize
        }
    }

    private var translationAlignment: TextAlignment {
        settings.language == .urdu ? .trailing : .leading
    }

    private var translationFrameAlignment: Alignment {
        settings.language == .urdu ? .trailing : .leading
    }
}

// MARK: - Reader settings sheet (font sliders, display mode, recitation mode, edition)

struct ReaderSettingsSheet: View {
    @EnvironmentObject private var settings: AppSettings
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section(settings.language.displayModeLabel) {
                    Picker(settings.language.modeLabel, selection: $settings.displayMode) {
                        ForEach(DisplayMode.allCases, id: \.self) { mode in
                            Text(mode.localizedTitle(language: settings.language)).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                }
                Section(settings.language.fontSizesLabel) {
                    fontSlider(settings.language.arabicFontLabel, value: $settings.arabicFontSize, range: 20...40)
                    if settings.language == .korean {
                        fontSlider(settings.language.koreanFontLabel, value: $settings.koreanFontSize, range: 13...22)
                    }
                    fontSlider(settings.language.urduFontLabel, value: $settings.urduFontSize, range: 14...26)
                    fontSlider(settings.language.englishFontLabel, value: $settings.englishFontSize, range: 13...22)
                    if settings.language == .hindi {
                        fontSlider(AppLanguage.hindi.nativeLabel, value: $settings.hindiFontSize, range: 13...22)
                    }
                    if settings.language == .spanish {
                        fontSlider(AppLanguage.spanish.nativeLabel, value: $settings.spanishFontSize, range: 13...22)
                    }
                    if settings.language == .bengali {
                        fontSlider(AppLanguage.bengali.nativeLabel, value: $settings.bengaliFontSize, range: 13...22)
                    }
                }
                Section(settings.language.translationsLabel) {
                    Toggle(settings.language.creditTransliteration, isOn: $settings.showTransliteration)
                    Toggle(settings.language.showFootnotesLabel, isOn: $settings.showFootnotes)
                }
                if settings.language == .korean {
                    Section(settings.language.koreanEditionSection) {
                        Picker(settings.language.editionLabel, selection: $settings.koreanEdition) {
                            ForEach(KoreanEdition.allCases) { edition in
                                Text(edition.title).tag(edition)
                            }
                        }
                    }
                }
                Section(settings.language.recitationSection) {
                    Picker(settings.language.modeLabel, selection: $settings.recitationMode) {
                        ForEach(settings.language.availableRecitationModes) { mode in
                            Text(mode.localizedTitle(language: settings.language)).tag(mode)
                        }
                    }
                    Toggle(settings.language.autoScrollLabel, isOn: $settings.autoScrollOnAudioSync)
                    Toggle(settings.language.hidePlayerBarLabel, isOn: $settings.hidePlayerBar)
                    Toggle(settings.language.tajweedLabel, isOn: $settings.showTajweedColors)
                }
            }
            .navigationTitle(settings.language.readerSettingsTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(settings.language.doneLabel) { dismiss() }
                }
            }
        }
    }

    private func fontSlider(_ label: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        VStack(alignment: .leading) {
            Text("\(label) · \(Int(value.wrappedValue))")
            Slider(value: value, in: range, step: 1)
        }
    }
}
