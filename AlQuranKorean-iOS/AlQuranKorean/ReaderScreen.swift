// ReaderScreen.swift
// Port of Android ReaderScreen.kt: Arabic Uthmani text + translations in six languages,
// font-size sliders, display modes, recitation modes, playback bar, bookmarks,
// simplified Tajweed tinting (see Tajweed.swift — NOT full tajweed rules).

import SwiftUI

struct ReaderScreen: View {
    let surah: SurahInfo
    var startAyah: Int = 1
    /// Build 8 — Siri autoplay hook (set only by HomeScreen's Siri
    /// path; every other caller leaves the defaults, so nothing else
    /// changes). autoplay starts recitation once the ayahs have loaded;
    /// modeOverride / reciterOverride apply to that playback only.
    var autoplay: Bool = false
    var modeOverride: RecitationMode? = nil
    var reciterOverride: QuranReciter? = nil

    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var audio: AudioService
    @EnvironmentObject private var bookmarks: BookmarkStore

    @State private var ayahs: [AyahItem] = []
    @State private var isLoading = true
    @State private var loadError: String?
    @State private var showSettingsSheet = false
    /// Build 10 — the ••• menu stays open: a SwiftUI Menu closes
    /// itself on every selection, so the menu is a custom panel (see
    /// readerMenuPanel) that stays open until a tap outside it.
    @State private var showReaderMenu = false
    @State private var highlightedAyah: Int?
    /// Build 11 cold audit (M-R3) — the last ayah that played, kept across
    /// Stop / end-of-surah: the player-bar Play button resumes from here
    /// instead of restarting at ayah 1. Unlike highlightedAyah it is NOT
    /// cleared when playback stops (M-R1 clears only the highlight, so a
    /// stopped ayah no longer looks as if it is still playing).
    @State private var lastPlayedAyah: Int?
    @State private var isFullScreen = false
    @State private var shareAyah: AyahItem?
    /// Build 2 — transient player-bar visibility: the bar auto-hides 4 s
    /// after it appears or after the last interaction with it, and
    /// reappears when the user taps anywhere on the screen. Not persisted;
    /// the Settings "Hide bottom player bar" toggle still hides it fully.
    @State private var barAutoHidden = false
    /// Bumped to restart the 4 s auto-hide timer.
    @State private var barTimerToken = 0
    /// Build 10 — seek slider drag value: while the user drags, the
    /// slider shows this instead of the playing position; nil follows
    /// playback again.
    @State private var seekDraft: Double?
    /// Build 5 — transliteration line and word-by-word data for this
    /// surah, fetched once per surah and refetched on language change.
    @State private var transliteration: [Int: String] = [:]
    @State private var wordByWord: [Int: [QuranApiService.WordMeaning]] = [:]
    /// Build 7 — the delayed auto-scroll Task. The old fire-and-forget
    /// 120 ms scrolls raced each other (and the user's drag) after a
    /// stop/restart, which is what drew the ayah cards on top of each
    /// other. Keeping the Task lets each new scroll cancel the last one.
    @State private var scrollTask: Task<Void, Never>?
    /// Build 11 cold audit (C4) — load generation: the language, English-
    /// edition and Korean-edition tasks plus the Retry button can all run
    /// load() concurrently, and cancelling a .task does not stop its
    /// in-flight fetch from assigning. Each load() bumps this counter and
    /// captures it; after every await the load bails out if a newer load
    /// started (or the task was cancelled), so a stale fetch can never
    /// overwrite a newer surah, transliteration or word list.
    @State private var loadGeneration = 0
    /// Build 8 — Siri autoplay bookkeeping: autoplay must fire once
    /// (load() re-runs on a language change); siriSavedReciter holds
    /// the Settings reciter while a Siri reciter override is in force,
    /// so it can be restored when playback stops.
    @State private var siriAutoplayDone = false
    @State private var siriSavedReciter: QuranReciter?
    @State private var siriOverridesUsed = false
    /// Build 5 — sheets.
    @State private var tafsirAyah: AyahItem?
    /// Build 8 (D1) — the footnote whose popup is open (tap a number).
    @State private var footnoteNote: Footnote?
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
                // Build 11 cold audit (M-R2): MushafView opens on the
                // page containing the clamped start ayah (jumpToStartAyah)
                // — audio starts from the same ayah (load()'s autoplay /
                // startPlayback), and the page follows once playback's
                // auto-scroll moves it (only when auto-scroll is on).
                MushafView(surah: surah, ayahs: ayahs, startAyah: clampedStartAyah, isFullScreen: $isFullScreen) { ayah in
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
                                    // Build 11 (C3) — only compute the
                                    // transliteration when the toggle is
                                    // on: generating Hangul/Devanagari/
                                    // Bengali/Spanish for every ayah on
                                    // every render was wasted work (and
                                    // any generator bug could crash the
                                    // reader for users who never enabled
                                    // it). Display was already gated;
                                    // now the computation is too.
                                    transliteration: settings.showTransliteration ? ayah.transliteration(for: settings.language, romanTransliteration: transliteration[ayah.ayahNumber] ?? "") : "",
                                    isHighlighted: highlightedAyah == ayah.ayahNumber || audio.currentAyah == ayah.ayahNumber,
                                    isBookmarked: bookmarks.isBookmarked(surah: surah.number, ayah: ayah.ayahNumber),
                                    onBookmark: { bookmarks.toggle(surah: surah.number, ayah: ayah.ayahNumber, arabicText: ayah.arabicUthmani) },
                                    onPlayFromHere: { Task { await startPlayback(from: ayah.ayahNumber) } },
                                    onShare: { shareAyah = ayah },
                                    onTafsir: settings.language == .korean ? nil : { tafsirAyah = ayah },
                                    onFootnoteTap: { note in footnoteNote = note },
                                    onWordTap: wordByWordAvailable ? { wordByWordAyah = ayah } : nil,
                                    isFullScreen: isFullScreen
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
                        // Build 11 cold audit (M-R2): the target is
                        // clamped to the loaded surah — an out-of-range
                        // saved ayah used to scrollTo() a row that does
                        // not exist (a silent no-op at the top).
                        if clampedStartAyah > 1 {
                            scrollToStartAyah(proxy)
                        }
                    }
                    // Build 11 cold audit (m-H5): a new startAyah on the
                    // already-open reader (same-surah Siri request) jumps
                    // to that ayah without re-navigation — once the caller
                    // passes a live value instead of re-pushing. Today no
                    // caller changes it after navigation, so this never
                    // fires yet; it is the ReaderScreen half of the fix
                    // (HomeScreen must stop the nil-reset re-push).
                    .onChange(of: startAyah) { _, _ in
                        scrollToStartAyah(proxy)
                    }
                    .onChange(of: audio.currentAyah) { _, newValue in
                        // Build 11 cold audit (M-R3): remember the last
                        // ayah that played even when auto-scroll is off,
                        // so the player-bar Play button can resume here.
                        if let newValue { lastPlayedAyah = newValue }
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
        // Build 11 (B19) — paint the whole reader with the theme
        // palette: Sepia Sandstone really is sepia (#F3E9D2) and
        // Emerald Black really is black, instead of the stock iOS
        // background the reader used to show in every theme.
        .background(settings.themeMode.backgroundColor)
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
        // Build 11 (B20) — fullscreen hides the tab bar too: the
        // build-8 decision is "Quran + translation ONLY — nothing
        // else on screen". Build 5 fix 5 kept it because hiding it
        // knocked the reader back to its loading state — but that
        // reload came from load() blanking on every re-run, and fix 5
        // item (3) already stopped that (load() only blanks on the
        // FIRST load; a re-fetch keeps the ayahs on screen). The only
        // load() triggers are .task(id: settings.language),
        // .task(id: settings.englishEdition) and .task(id:
        // settings.koreanEdition) below: none of them changes
        // when isFullScreen flips, so hiding the tab bar cannot
        // re-run load(), and the ScrollView keeps its identity (the
        // player bar lives in .safeAreaInset, per the build-7 fix),
        // so the scroll position is untouched.
        .toolbar(isFullScreen ? .hidden : .visible, for: .tabBar)
        .toolbar {
            // Build 10 fix — iOS 26 overflow: with five trailing items
            // the system hid the ••• (and Download) inside its own
            // overflow menu, so the ••• in the bar was the system's,
            // not the app's, and tapping it opened nothing. Four items
            // fit; the ••• goes FIRST so it is the last one the system
            // would ever hide, and Download lives in the ••• menu
            // instead. (ToolbarOverflowMenu would need iOS 27; the app
            // still supports iOS 17, so the fix is fewer items.)
            ToolbarItem(placement: .topBarTrailing) {
                Button { showReaderMenu.toggle() } label: {
                    Image(systemName: "ellipsis")
                }
            }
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
            // Build 11 (B18) — no fifth toolbar item: the old
            // conditional music.note button reappeared whenever the bar
            // auto-hid (the normal reading state) and recreated the
            // iOS 26 overflow that hides •••. The toolbar stays at
            // four items, ••• first, in every state. The reveal path
            // now lives in the ••• menu ("Show player" row).
        }
        .alert(downloadLabel, isPresented: $showDownloadError) {
            Button(settings.language.doneLabel) {}
        } message: {
            Text(downloadError ?? "")
        }
        .overlay(alignment: .topTrailing) {
            // Build 8 — fullscreen reading shows ONLY Quran + translation:
            // no top bar, no player bar, no per-ayah buttons. This one
            // small floating ••• button is the ONLY way out: it opens the
            // same flat menu as the toolbar ••• (display / recitation /
            // repeat / speed / sleep), with an Exit-fullscreen row at the
            // top that brings the controls and the player bar back.
            if isFullScreen {
                Button { showReaderMenu.toggle() } label: {
                    Image(systemName: "ellipsis")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(10)
                        .background(Color.black.opacity(0.55), in: Circle())
                }
                .padding(.top, 8)
                .padding(.trailing, 12)
            }
        }
        .overlay {
            // Build 10 — the ••• menu stays open (see showReaderMenu):
            // a tap anywhere outside the panel closes it; the panel
            // itself never closes on a selection, so several settings
            // can be changed in one go.
            if showReaderMenu {
                ZStack(alignment: .topTrailing) {
                    Color.black.opacity(0.001)
                        .contentShape(Rectangle())
                        .onTapGesture { showReaderMenu = false }
                    readerMenuPanel
                        .padding(.top, isFullScreen ? 64 : 8)
                        .padding(.trailing, 12)
                }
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
            } else {
                // M-R6 cold audit — a failed render used to open an empty
                // sheet with no explanation. PROVISIONAL wording: needs
                // native review like the other inline drafts in this file.
                VStack(spacing: 16) {
                    Text(shareImageFailedText)
                        .multilineTextAlignment(.center)
                    Button(settings.language.doneLabel) { shareAyah = nil }
                        .buttonStyle(.borderedProminent)
                }
                .padding()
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
        // Build 8 (D1) — footnote popup. The text is fetched on tap, one
        // small request per tap, never at surah load.
        .sheet(item: $footnoteNote) { note in
            FootnoteSheetView(
                note: note,
                title: footnoteTitle(for: note.number),
                emptyText: footnoteUnavailableText,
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
        // Build 8 (D1) — a new English edition applies on the open surah
        // too, not only on the next surah opened. Reuses load()'s
        // first-load guard, so the reader keeps its text on screen while
        // refetching.
        .task(id: settings.englishEdition) { await load() }
        // Build 11 cold audit (C3) — a new Korean edition applies on the
        // open surah too, not only on the next surah opened: the English
        // edition already had this task, the Korean one was missing, so
        // picking another Korean edition in Reader Settings changed
        // nothing until the language was switched or the surah reopened.
        .task(id: settings.koreanEdition) { await load() }
        .task(id: barTimerToken) {
            // Auto-hide the player bar 4 s after it appears or after the
            // last interaction with it. Tapping anywhere on the screen (or
            // starting playback) shows it again and restarts this timer.
            guard isPlayerBarVisible else { return }
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            if !Task.isCancelled { barAutoHidden = true }
        }
        .onChange(of: audio.isPlaying) { _, playing in
            if playing {
                showPlayerBar()
            } else if audio.currentAyah == nil {
                // Build 11 cold audit (M-R1): playback stopped with no
                // current ayah — the last ayah must not keep its
                // highlight shade as if it were still playing.
                // (Paused mid-ayah keeps currentAyah, so its highlight
                // correctly stays.)
                highlightedAyah = nil
            }
        }
        .onChange(of: audio.currentSurah) { _, surah in
            if surah != nil {
                showPlayerBar()
            } else {
                // Build 8 — playback fully stopped (Stop button, or the
                // end of the surah): restore the Settings reciter that a
                // Siri "with Abdul Basit" request temporarily replaced.
                restoreSiriReciterIfAny()
                // Build 11 cold audit (M-R1): clear the highlight too —
                // nothing is playing any more. lastPlayedAyah is kept
                // (see M-R3) so Play can still resume where it stopped.
                highlightedAyah = nil
            }
        }
        .onChange(of: isFullScreen) { _, _ in restartBarTimer() }
        .onChange(of: settings.hidePlayerBar) { _, hidden in
            if !hidden { showPlayerBar() }
        }
        .onChange(of: settings.showTransliteration) { _, on in
            if on { Task { await loadTransliterationIfNeeded(generation: loadGeneration) } }
        }
        // Build 8 (C) — keep the screen on while reading when the main
        // Settings toggle is on; cleared on leaving the reader.
        // AudioService asserts the same flag while reciting.
        .onAppear { UIApplication.shared.isIdleTimerDisabled = settings.keepScreenOn }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        // Build 7 — BarRevealTap removed: its high-priority gesture
        // swallowed the FIRST tap after the bar auto-hid, so tapping an
        // ayah's play button only revealed the bar instead of playing.
        // Build 11 (B18) — the "Show player" row in the ••• menu
        // brings the bar back instead (the music.note toolbar button
        // is gone: it grew the toolbar to 5 items).
    }

    /// The player bar, honouring the Settings toggle, full-screen mode,
    /// and the 4 s auto-hide.
    private var isPlayerBarVisible: Bool {
        !isFullScreen && !settings.hidePlayerBar && !barAutoHidden
    }

    /// Show the bar and restart the 4 s auto-hide timer.
    private func showPlayerBar() {
        barAutoHidden = false
        barTimerToken += 1
    }

    /// Restart the auto-hide timer (call on any interaction with the bar).
    private func restartBarTimer() {
        if isPlayerBarVisible { barTimerToken += 1 }
    }

    /// Build 11 cold audit (M-R2) — startAyah clamped to the loaded
    /// surah (1 while nothing is loaded yet).
    private var clampedStartAyah: Int {
        guard !ayahs.isEmpty else { return 1 }
        return min(max(startAyah, 1), ayahs.count)
    }

    /// Build 11 cold audit (M-R2 / m-H5) — jump to the clamped start
    /// ayah after a short delay, cancelling any earlier pending scroll
    /// so rapid changes do not race each other (or the user's drag).
    private func scrollToStartAyah(_ proxy: ScrollViewProxy) {
        let target = clampedStartAyah
        scrollTask?.cancel()
        scrollTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 120_000_000)
            guard !Task.isCancelled else { return }
            withAnimation { proxy.scrollTo(target, anchor: .top) }
            // X1 — on long surahs a single scrollTo can land off-target
            // when the target is far down: LazyVStack estimates
            // unmeasured row heights above it. A second, non-animated
            // scroll once the rows are measured lands exactly.
            if target > 50 {
                try? await Task.sleep(nanoseconds: 130_000_000)
                guard !Task.isCancelled else { return }
                proxy.scrollTo(target, anchor: .top)
            }
        }
    }

    // MARK: - Build 8 — flat ••• menu

    /// The flat ••• menu, shared by the toolbar ••• button and the
    /// floating fullscreen ••• button: direct rows with a ✓ on the
    /// selected value, NO nested Picker submenus. It holds the Download
    /// row, display mode, recitation mode, repeat, speed and sleep
    /// timer. Reciter, translation voice, toggles and font sizes live
    /// ONLY in the settings sheet. In fullscreen the menu also carries
    /// the Exit fullscreen row, since the top bar is hidden; the
    /// Reader-settings row is in every mode, so settings stay reachable
    /// even if the AA button ever overflows off the bar.
    @ViewBuilder
    private var readerMenuContent: some View {
        // Build 10 fix — Download lives here, not in the top bar (see
        // the toolbar note): five trailing items overflowed on iOS 26
        // and hid the •••. Tapping the row starts the download and the
        // panel stays open, so it changes to Downloading… then
        // Downloaded in place; a failure still shows the alert.
        Section(downloadLabel) {
            if isDownloading {
                HStack {
                    ProgressView()
                    Text(downloadingLabel)
                }
            } else if isDownloaded {
                Label(downloadedLabel, systemImage: "checkmark.circle.fill")
            } else {
                Button { Task { await downloadCurrentSurah() } } label: {
                    Label(downloadThisSurahLabel, systemImage: "arrow.down.circle")
                }
            }
        }
        // Build 11 (B18) — the reveal path for a hidden player bar
        // (Settings toggle or 4 s auto-hide): the old music.note
        // toolbar button is gone (it grew the toolbar to 5 items),
        // so this row in the ••• menu brings the bar back instead.
        // The panel stays open; the bar reappears behind it.
        if !isFullScreen && (settings.hidePlayerBar || barAutoHidden) {
            Button { settings.hidePlayerBar = false; showPlayerBar() } label: {
                Label(settings.language.showPlayerLabel, systemImage: "music.note")
            }
        }
        if isFullScreen {
            // This one leaves the menu (exit fullscreen), so it closes
            // it; every other row keeps it open.
            Button { showReaderMenu = false; exitFullScreen() } label: {
                Label(exitFullScreenLabel, systemImage: "arrow.down.right.and.arrow.up.left")
            }
        }
        // Reader settings leaves the menu too (opens the sheet).
        Button { showReaderMenu = false; showSettingsSheet = true } label: {
            Label(settings.language.readerSettingsTitle, systemImage: "textformat.size")
        }
        Section(settings.language.displayModeLabel) {
            ForEach(DisplayMode.allCases, id: \.self) { mode in
                checkmarkRow(
                    title: mode.localizedTitle(language: settings.language),
                    isSelected: settings.displayMode == mode
                ) { settings.displayMode = mode }
            }
        }
        // Build 11 cold audit (m-R5) — known behaviour, by design: changing
        // the recitation mode or translation voice while audio is playing
        // applies to the NEXT playback. startPlayback captures the mode /
        // voice once when it starts; nothing re-applies a mid-playback
        // change to the running clip, and restarting playback silently
        // under the user would be worse than waiting for the next play.
        Section(settings.language.recitationSection) {
            ForEach(settings.language.availableRecitationModes) { mode in
                checkmarkRow(
                    title: mode.localizedTitle(language: settings.language),
                    isSelected: settings.recitationMode == mode
                ) { settings.recitationMode = mode }
            }
        }
        // Coordinator (merge-time restore): build 7's menu also held the
        // reciter and translation-voice pickers, and the reader settings
        // sheet has neither — dropping them here would have removed the
        // only way to change them while reading. They stay as flat rows
        // (same shape as the mode rows above); main Settings has them too.
        Section(settings.language.arabicReciterLabel) {
            ForEach(QuranReciter.allCases) { reciter in
                checkmarkRow(
                    title: reciter.title,
                    isSelected: settings.quranReciter == reciter
                ) { settings.quranReciter = reciter }
            }
        }
        Section(settings.language.translationVoiceLabel) {
            ForEach(settings.language.availableTranslationVoices) { voice in
                checkmarkRow(
                    title: voice.localizedLabel(language: settings.language),
                    isSelected: settings.translationVoice == voice
                ) { settings.translationVoice = voice }
            }
        }
        Section(settings.language.repeatLabel) {
            // Repeat lives ONLY in this menu (no repeat control in the
            // settings sheet or main Settings), so Off is a row here too.
            checkmarkRow(title: settings.language.offLabel, isSelected: settings.repeatScope == .off) {
                settings.repeatScope = .off
            }
            ForEach([1, 2, 3, 4, 0], id: \.self) { times in
                checkmarkRow(
                    title: times == 0 ? "∞" : "×\(times)",
                    isSelected: settings.repeatScope == .oneAyah && settings.repeatTimes == times
                ) {
                    // A count means "repeat this ayah N times";
                    // repeatTimes 0 is loop-forever (AudioService).
                    settings.repeatScope = .oneAyah
                    settings.repeatTimes = times
                }
            }
            // Coordinator (merge-time restore): build 7's menu also offered
            // "repeat from here" and "repeat whole surah" scopes, and no
            // other screen sets them — dropping them would have made two
            // working AudioService scopes unreachable. They keep the
            // current count (AudioService honours repeatTimes for them too).
            checkmarkRow(
                title: RepeatScope.fromHere.localizedTitle(language: settings.language),
                isSelected: settings.repeatScope == .fromHere
            ) { settings.repeatScope = .fromHere }
            checkmarkRow(
                title: RepeatScope.wholeSurah.localizedTitle(language: settings.language),
                isSelected: settings.repeatScope == .wholeSurah
            ) { settings.repeatScope = .wholeSurah }
        }
        Section(settings.language.speedLabel) {
            ForEach([0.5, 0.75, 1.0, 1.25, 1.5, 2.0], id: \.self) { speed in
                checkmarkRow(
                    title: "\(String(format: "%.2g", speed))×",
                    isSelected: settings.playbackSpeed == speed
                ) {
                    settings.playbackSpeed = speed
                    audio.playbackSpeed = speed
                }
            }
        }
        Section(settings.language.sleepTimerLabel) {
            ForEach([0, 5, 10, 15, 30, 60], id: \.self) { minutes in
                checkmarkRow(
                    title: minutes == 0 ? settings.language.offLabel : "\(minutes) \(settings.language.minuteShortLabel)",
                    isSelected: settings.sleepTimerMinutes == minutes
                ) {
                    settings.sleepTimerMinutes = minutes
                    audio.setSleepTimer(minutes: minutes)
                }
            }
        }
    }

    /// Build 10 — the ••• menu as a panel that stays open: a SwiftUI
    /// Menu closes itself on every selection, so the menu is this
    /// scrolling card instead. The rows are the same flat
    /// readerMenuContent; tapping one applies the setting and the
    /// panel stays open, and a tap outside it closes it.
    private var readerMenuPanel: some View {
        GeometryReader { proxy in
            List {
                readerMenuContent
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .frame(width: 300, height: min(560, proxy.size.height * 0.72))
            // Build 11 (B19) — the menu panel is a theme surface too.
            .background(settings.themeMode.surfaceColor)
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .shadow(color: .black.opacity(0.25), radius: 12, y: 4)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
        }
    }

    /// One flat menu row: the title with a ✓ at the trailing edge when
    /// it is the selected value.
    private func checkmarkRow(title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(title)
                Spacer()
                if isSelected {
                    Image(systemName: "checkmark")
                }
            }
        }
    }

    /// Leave fullscreen reading: the top bar, the per-ayah buttons and
    /// the player bar come back. The floating ••• button is the only
    /// way out.
    private func exitFullScreen() {
        isFullScreen = false
        showPlayerBar()
    }

    /// "Exit fullscreen" — drafted inline like the download labels
    /// (no label-table wording exists for it).
    private var exitFullScreenLabel: String {
        switch settings.language {
        case .korean: return "전체 화면 종료"
        case .urdu: return "فل اسکرین بند کریں"
        case .english: return "Exit fullscreen"
        case .hindi: return "फ़ुलस्क्रीन बंद करें"
        case .spanish: return "Salir de pantalla completa"
        case .bengali: return "পূর্ণ পর্দা থেকে বের হন"
        }
    }

    private func load() async {
        // Build 5 fix 5: only blank the screen on the FIRST load. A
        // later re-run (e.g. the language task firing again) used to
        // show the loading spinner and drop the reader back at ayah 1.
        // Now a re-fetch keeps the loaded ayahs on screen and only
        // swaps in the new ones when they arrive; an error on a
        // re-fetch keeps the old text instead of the error screen.
        // Build 11 cold audit (C4): capture the load generation up
        // front; a stale load bails out after its fetch instead of
        // overwriting the newer surah. The bail-out deliberately does
        // NOT clear isLoading — the newer load that bumped the
        // generation is the one that finishes and clears it.
        loadGeneration += 1
        let generation = loadGeneration
        let firstLoad = ayahs.isEmpty
        if firstLoad { isLoading = true }
        if firstLoad { loadError = nil }
        // A language switch refetches everything, so stale per-surah
        // data (transliteration, word meanings) must not survive it.
        transliteration = [:]
        wordByWord = [:]
        do {
            let fetched = try await QuranApiService.shared.fetchSurah(
                surahNumber: surah.number,
                edition: settings.koreanEdition,
                language: settings.language,
                englishEdition: settings.englishEdition
            )
            guard generation == loadGeneration, !Task.isCancelled else { return }
            // Build 11 cold audit (M-R6 / m-R6): a successful fetch that
            // returns zero ayahs is a load error on first load, not a
            // blank reader with no message. On a re-fetch the old text
            // stays (the catch below only sets loadError on first load).
            guard !fetched.isEmpty else {
                throw QuranApiError.decoding("no ayahs returned for surah \(surah.number)")
            }
            ayahs = fetched
            // Build 12 — the voice reads from the audio service's own copy
            // of the surah, so a reload (edition/language change) must
            // refresh it too, or the voice keeps reading the old edition
            // while this screen shows the new one.
            audio.updateAyahs(fetched)
            await loadTransliterationIfNeeded(generation: generation)
            await loadWordByWordIfNeeded(generation: generation)
            guard generation == loadGeneration, !Task.isCancelled else { return }
        } catch {
            if firstLoad { loadError = error.localizedDescription }
        }
        // Build 8 — Siri autoplay: start recitation once, after the
        // ayahs have loaded (startPlayback needs the list). A failed
        // first load leaves siriAutoplayDone false, so the Retry button
        // still autoplays; a language-change reload never replays it.
        if autoplay && !siriAutoplayDone && !ayahs.isEmpty {
            siriAutoplayDone = true
            // Build 11 cold audit (M-R2): clamped like every other
            // start-ayah path (startPlayback clamps again as well).
            let start = clampedStartAyah
            Task { await startPlayback(from: start, siriOverride: true) }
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
    /// Build 8 (D2) — English only: Korean/Spanish/Hindi/Bengali use the
    /// generated line now, so fetching Roman for them would be wasted.
    /// Build 11 cold audit (C4): `generation` is the load that asked for
    /// this fetch — a stale fetch never assigns (see load()).
    private func loadTransliterationIfNeeded(generation: Int) async {
        guard settings.showTransliteration, settings.language == .english, transliteration.isEmpty else { return }
        let fetched = (try? await QuranApiService.shared.fetchTransliteration(surahNumber: surah.number)) ?? [:]
        guard generation == loadGeneration, !Task.isCancelled else { return }
        transliteration = fetched
    }

    /// Fetch word meanings for this surah once, when the language offers
    /// word-by-word. Best-effort, like transliteration.
    /// Build 11 cold audit (C4): `generation` is the load that asked for
    /// this fetch — a stale fetch never assigns (see load()).
    private func loadWordByWordIfNeeded(generation: Int) async {
        guard wordByWordAvailable, wordByWord.isEmpty else { return }
        let fetched = (try? await QuranApiService.shared.fetchWordByWord(surahNumber: surah.number, language: settings.language)) ?? [:]
        guard generation == loadGeneration, !Task.isCancelled else { return }
        wordByWord = fetched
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

    /// Footnote sheet title (D1) — localised like the tafsir title.
    /// Build 11 cold audit (m-R1): was hard-coded English.
    private func footnoteTitle(for number: Int) -> String {
        switch settings.language {
        case .korean: return "각주 \(number)"
        case .urdu: return "حاشیہ \(number)"
        case .english: return "Footnote \(number)"
        case .hindi: return "फ़ुटनोट \(number)"
        case .spanish: return "Nota al pie \(number)"
        case .bengali: return "পাদটীকা \(number)"
        }
    }

    /// Footnote empty state (D1) — localised like the tafsir empty text.
    /// Build 11 cold audit (m-R1): was hard-coded English.
    private var footnoteUnavailableText: String {
        switch settings.language {
        case .korean: return "각주를 볼 수 없습니다"
        case .urdu: return "حاشیہ دستیاب نہیں ہے"
        case .english: return "Footnote unavailable"
        case .hindi: return "फ़ुटनोट उपलब्ध नहीं है"
        case .spanish: return "Nota al pie no disponible"
        case .bengali: return "পাদটীকা পাওয়া যায়নি"
        }
    }

    /// Share-image failure text (M-R6 cold audit). PROVISIONAL wording:
    /// needs native review like the other inline drafts in this file.
    private var shareImageFailedText: String {
        switch settings.language {
        case .korean: return "공유 이미지를 만들 수 없습니다"
        case .urdu: return "شیئر کی تصویر بنائی نہیں جا سکی"
        case .english: return "Could not create the share image"
        case .hindi: return "शेयर की छवि नहीं बनाई जा सकी"
        case .spanish: return "No se pudo crear la imagen para compartir"
        case .bengali: return "শেয়ারের ছবি তৈরি করা যায়নি"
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

    private func startPlayback(from ayah: Int, siriOverride: Bool = false) async {
        // Build 11 cold audit (M-R2): clamp the requested ayah to the
        // loaded surah before highlighting or playing it — a stale or
        // out-of-range start ayah (e.g. from Continue reading / Siri)
        // used to reach AudioService unchecked.
        let ayah = ayahs.isEmpty ? ayah : min(max(ayah, 1), ayahs.count)
        // Build 7 — highlight the tapped ayah BEFORE the intro plays, so
        // the reader is anchored to it from the first moment, not only
        // after the basmala finishes.
        highlightedAyah = ayah
        // Build 11 cold audit (M-R3): remember where playback started,
        // so the player-bar Play button can resume here after Stop.
        lastPlayedAyah = ayah
        showPlayerBar()
        // Build 8 — Siri overrides apply to the Siri playback only.
        // A manual tap first restores any Siri reciter that is still in
        // force, so it never leaks into later playback; the mode
        // override is a parameter of playVerseSync, so it needs no
        // Settings change at all. The reciter has no such parameter —
        // AudioService reads settings.quranReciter live — so it is set
        // here and restored when playback stops (see the
        // audio.currentSurah onChange above). If the app is force-quit
        // mid-playback the override is left in Settings; the clean fix
        // is a reciter parameter on playVerseSync (AudioService work).
        let mode: RecitationMode
        if siriOverride && !siriOverridesUsed {
            siriOverridesUsed = true
            if let reciter = reciterOverride, siriSavedReciter == nil {
                siriSavedReciter = settings.quranReciter
                settings.quranReciter = reciter
            }
            if reciterOverride != nil && modeOverride == nil && settings.recitationMode == .shatriKoreanVerseSync {
                // Shatri + Korean fixes the Arabic to Shatri, so a
                // "with Abdul Basit" request would silently still play
                // Shatri. Fall back to the verse-sync mode that honours
                // the reciter — only when no mode was explicitly asked
                // for (an explicit Waheed/Saud mode always wins).
                mode = .bilingualVerseSync
            } else {
                mode = modeOverride ?? settings.recitationMode
            }
        } else {
            if !siriOverride { restoreSiriReciterIfAny() }
            mode = settings.recitationMode
        }
        await audio.playVerseSync(surah: surah.number, ayahs: ayahs, startAyah: ayah, mode: mode)
    }

    /// Build 8 — put the Settings reciter back after a Siri override.
    /// No-op when no override is in force.
    private func restoreSiriReciterIfAny() {
        if let saved = siriSavedReciter {
            settings.quranReciter = saved
            siriSavedReciter = nil
        }
    }

    /// Build 10 — seek slider time labels ("1:23").
    private func seekTimeText(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0:00" }
        let total = Int(seconds)
        return "\(total / 60):\(String(format: "%02d", total % 60))"
    }

    private var playbackBar: some View {
        VStack(spacing: 0) {
            Divider()
            // Build 10 — seek slider + ±10 s skip (Android parity):
            // scrubs the current clip (or the whole-surah file for
            // chapter/full-surah audio). Hidden while TTS speaks or
            // nothing is loaded (duration 0).
            if audio.currentDuration > 0 {
                HStack(spacing: 8) {
                    Button { audio.seek(by: -10); restartBarTimer() } label: {
                        Image(systemName: "gobackward.10")
                    }
                    .accessibilityLabel(settings.language.seekBackLabel)
                    Text(seekTimeText(seekDraft ?? audio.currentPosition))
                        .font(.caption2.monospacedDigit())
                        // Build 11 (C5) — flexible width, not fixed 34 pt:
                        // "121:04" (Afasy Surah 2, 2:01:04) overflowed.
                        .frame(minWidth: 34, alignment: .trailing)
                    Slider(
                        value: Binding(
                            get: { seekDraft ?? audio.currentPosition },
                            set: { seekDraft = $0 }
                        ),
                        in: 0...(audio.currentDuration > 0 ? audio.currentDuration : 1)
                    ) { editing in
                        if editing {
                            if seekDraft == nil { seekDraft = audio.currentPosition }
                        } else if let draft = seekDraft {
                            seekDraft = nil
                            // Build 11 cold audit (M-R4): clamp the draft
                            // to the CURRENT clip's duration — a draft
                            // captured before a track change could exceed
                            // it. AudioService.seek(to:) clamps too
                            // (verified: min(max(seconds, 0),
                            // currentDuration)); this is the second,
                            // commit-time check.
                            audio.seek(to: min(max(draft, 0), audio.currentDuration))
                        }
                        restartBarTimer()
                    }
                    Text(seekTimeText(audio.currentDuration))
                        .font(.caption2.monospacedDigit())
                        // Build 11 (C5) — flexible width (see above).
                        .frame(minWidth: 34, alignment: .leading)
                    Button { audio.seek(by: 10); restartBarTimer() } label: {
                        Image(systemName: "goforward.10")
                    }
                    .accessibilityLabel(settings.language.seekForwardLabel)
                }
                .padding(.horizontal)
                .padding(.vertical, 4)
            }
            HStack(spacing: 10) {
                Button { audio.playPrevious(); restartBarTimer() } label: {
                    Image(systemName: "backward.fill").font(.title3)
                }
                Button {
                    if audio.currentSurah == nil {
                        // Build 11 cold audit (M-R3): resume where
                        // playback stopped instead of restarting at ayah
                        // 1 — lastPlayedAyah survives Stop (M-R1 clears
                        // only the highlight). startPlayback clamps it.
                        Task { await startPlayback(from: lastPlayedAyah ?? 1) }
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
                    if audio.currentAyah != nil {
                        Text(settings.recitationMode.reciterLabel(for: settings.quranReciter, language: settings.language))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    } else {
                        Text(settings.recitationMode.reciterLabel(for: settings.quranReciter, language: settings.language))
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
                    // M-R5 cold audit — six language buttons in a plain
                    // HStack overflow on narrow phones; the buttons scroll
                    // horizontally instead, speaker icon stays visible.
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(AppLanguage.allCases, id: \.self) { language in
                                barTranslationButton(language, item: item)
                            }
                        }
                    }
                }
                .padding(.horizontal)
                .padding(.bottom, 6)
            }
            // Build 10 — auto-reconnect: while retries are pending, show
            // that instead of the final error (the error appears only
            // when the attempts run out).
            if audio.isReconnecting {
                Text(settings.language.reconnectingLabel)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal)
                    .padding(.bottom, 4)
            } else if let audioError = audio.audioError {
                Text(audioError)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .padding(.horizontal)
                    .padding(.bottom, 4)
            }
        }
        // Build 11 (B19) — the bar is a theme surface, not the stock
        // .bar material, so it matches the reader in every theme.
        .background(settings.themeMode.surfaceColor)
    }

    /// One translation-audio button in the player bar, for the ayah that
    /// is playing. Shown only when that translation text exists. Tapping
    /// it while it plays stops it; otherwise it plays that ayah's
    /// translation in that language and keeps going through the surah's
    /// translations.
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

// MARK: - Footnote sheet (build 8, D1)

/// Footnote popup, mirroring TafsirSheetView: the text is fetched on tap
/// via Quran.com /v4/foot_notes/{id}. A failed fetch shows the same
/// centred secondary empty state as the tafsir sheet (localised
/// emptyText — build 11 cold audit m-R1; no label-table string exists
/// for it yet, so the wording is drafted inline like the other labels
/// in this file).
private struct FootnoteSheetView: View {
    let note: Footnote
    let title: String
    let emptyText: String
    let doneLabel: String

    @State private var footnoteText: String?
    @State private var isLoading = true
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                if isLoading {
                    ProgressView().padding()
                } else if let footnoteText {
                    Text(footnoteText)
                        .multilineTextAlignment(.leading)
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
            footnoteText = await QuranApiService.shared.fetchFootnoteText(id: note.id)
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
    /// Build 8 (D1) — footnote-number tap: opens the footnote popup.
    /// Nil when footnotes are off or the ayah has none (no row renders).
    var onFootnoteTap: ((Footnote) -> Void)? = nil
    /// Build 5 — nil for Korean/Spanish (no native word source); otherwise opens word-by-word.
    var onWordTap: (() -> Void)? = nil
    /// Build 8 — fullscreen reading shows only Quran + translation, so
    /// the per-ayah action row is hidden while fullscreen.
    var isFullScreen: Bool = false

    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Per-ayah actions above the ayah: play, bookmark, share and
            // tafsir (tafsir only where a source exists — never Korean).
            // Hidden in fullscreen: reading shows only Quran + translation.
            if !isFullScreen {
                HStack(spacing: 18) {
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
            }
            // Build 8 — side-by-side is real now: Arabic and translation
            // in two columns (Arabic right, translation left) when
            // displayMode == .sideBySide; stacked (Arabic above the
            // translation) when .stacked. The arabicOnly / translationOnly
            // guards already worked and are kept.
            if settings.displayMode == .sideBySide {
                HStack(alignment: .top, spacing: 12) {
                    translationBlock(withMedallion: false)
                        .frame(maxWidth: .infinity)
                    arabicText
                        .frame(maxWidth: .infinity)
                }
                .environment(\.layoutDirection, .leftToRight)
            } else {
                if settings.displayMode != .translationOnly {
                    arabicText
                }
                // Translation (selected language only, build 5) + transliteration.
                if settings.displayMode != .arabicOnly {
                    // Translation-only has no Arabic line, so the
                    // medallion follows the translation instead — the
                    // ayah number must stay visible in every mode.
                    translationBlock(withMedallion: settings.displayMode == .translationOnly)
                }
            }
            // Thin divider only — no boxes/cards around ayahs (build 8):
            // ayahs flow on one uniform background.
            Divider()
        }
        .padding(.vertical, 6)
        // Build 8 — no card styling: the playing ayah is shown ONLY by a
        // slight background shade, never a gold outline/border, and a
        // non-playing ayah has no background at all.
        // Build 11 (B19) — the shade is theme-aware so it stays visible
        // on every theme: emerald on light/system, stronger emerald on
        // the near-black themes, bronze on Sepia Sandstone.
        .background(isHighlighted ? highlightBackground : Color.clear)
    }

    /// Build 11 (B19) — playing-ayah shade per theme (see above).
    private var highlightBackground: Color {
        switch settings.themeMode {
        case .sepiaSandstone: return settings.themeMode.accentColor.opacity(0.18)
        case .dark, .emeraldBlack: return Color.emerald.opacity(0.22)
        case .system, .light: return Color.emerald.opacity(0.12)
        }
    }

    /// Arabic (Uthmani) in Amiri (bundled in build 6, registered in
    /// Info.plist UIAppFonts), with the build-8 medallion inline
    /// immediately after the last word. Tapping the text opens
    /// word-by-word where available and NEVER toggles fullscreen
    /// (build 5 fix 5).
    private var arabicText: some View {
        Group {
            if settings.showTajweedColors {
                Text(tintedArabic) + medallionText
            } else {
                Text(ayah.arabicUthmani) + medallionText
            }
        }
        .font(.custom("Amiri", size: arabicFontSizeForDisplay))
        .foregroundStyle(settings.themeMode.textColor)
        .multilineTextAlignment(.trailing)
        .frame(maxWidth: .infinity, alignment: .trailing)
        // NOTE: do NOT use .rightToLeft here — same reason as TajweedText:
        // "trailing" follows the layout direction, so in an RTL
        // environment it means LEFT. Forcing LTR pins trailing to the
        // right edge; the Arabic glyphs still render right-to-left
        // (Unicode bidi), only the alignment is affected.
        .environment(\.layoutDirection, .leftToRight)
        .onTapGesture {
            // Build 5 fix 5: a tap with no word-by-word used to
            // toggle fullscreen, and that switch hid the tab bar
            // and knocked the reader back to its loading screen
            // (testers saw the surah blank and restart at ayah 1).
            // Now it does nothing; fullscreen stays on the
            // toolbar button.
            // Build 11 cold audit (m-R2): no word-by-word sheet in
            // fullscreen either — fullscreen is Quran + translation
            // ONLY, and the per-ayah action row is already hidden
            // there; the Arabic tap was the remaining way a sheet
            // could open over it.
            if !isFullScreen, let onWordTap { onWordTap() }
        }
    }

    /// The medallion as inline text: a space plus the drawn medallion
    /// image, so it flows immediately after the last word of the ayah
    /// and the Arabic keeps wrapping naturally over 2–4 lines at the
    /// same Amiri size for every ayah — never squeezed to one line.
    private var medallionText: Text {
        Text(" \(Image(uiImage: ayahMedallionImage(number: ayah.ayahNumber, diameter: medallionDiameter, easternArabic: settings.language == .urdu)))")
    }

    /// Translation (selected language only, build 5) + transliteration +
    /// footnotes. In translation-only mode the medallion follows the
    /// translation, since there is no Arabic line to attach it to.
    private func translationBlock(withMedallion: Bool) -> some View {
        VStack(alignment: translationVStackAlignment, spacing: 6) {
            let translation = ayah.translation(for: settings.language)
            if !translation.isEmpty {
                Group {
                    if withMedallion {
                        Text(translation) + medallionText
                    } else {
                        Text(translation)
                    }
                }
                .font(.system(size: translationFontSize))
                .multilineTextAlignment(translationAlignment)
                .frame(maxWidth: .infinity, alignment: translationFrameAlignment)
                // Build 11 (B19) — translation in the theme text colour
                // (white on the dark themes, espresso on Sepia).
                .foregroundStyle(settings.themeMode.textColor)
            }
            if settings.showTransliteration, !transliteration.isEmpty {
                Text(transliteration)
                    .font(.system(size: max(11, translationFontSize - 2)))
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .foregroundStyle(.secondary)
            }
            // Build 8 (D1) — footnote numbers after the translation text
            // (superscripts of the translation, small and secondary).
            // footnoteList is populated only for English + Saheeh
            // International, so no extra guard is needed here; when it is
            // empty no row renders at all.
            if settings.showFootnotes, !ayah.footnoteList.isEmpty {
                HStack(spacing: 6) {
                    ForEach(ayah.footnoteList) { note in
                        Button("\(note.number)") {
                            onFootnoteTap?(note)
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    /// Build 8 — the same simplified tajweed tinting as TajweedText
    /// (Tajweed.swift): shaddah/maddah marks gold, sukun emerald.
    /// Duplicated here because AyahCard builds the Arabic as one Text
    /// with the medallion appended inline, and TajweedText's tinted
    /// AttributedString is private to that file. Keep the two mark sets
    /// in sync with Tajweed.swift.
    private var tintedArabic: AttributedString {
        var result = AttributedString()
        for ch in ayah.arabicUthmani {
            var part = AttributedString(String(ch))
            if Self.goldMarks.contains(ch) {
                part.foregroundColor = .gold
            } else if Self.emeraldMarks.contains(ch) {
                part.foregroundColor = .emerald
            }
            result += part
        }
        return result
    }

    private static let goldMarks: Set<Character> = ["ّ", "ٓ", "ٰ", "ٖ", "ٗ"]
    private static let emeraldMarks: Set<Character> = ["ْ"]

    /// Build 11 cold audit (m-R4) — Arabic size actually used on screen:
    /// in side-by-side the two columns are ~180 pt each on a portrait
    /// iPhone, so Arabic at the 40 pt slider maximum is very cramped
    /// there. Cap it at 26 pt in side-by-side (stacked modes keep the
    /// full slider range); there is no width threshold in this view to
    /// key a layout switch on, so the cap is the narrow-screen guard.
    private var arabicFontSizeForDisplay: Double {
        settings.displayMode == .sideBySide ? min(settings.arabicFontSize, 26) : settings.arabicFontSize
    }

    /// Build 8 — medallion size: ~70% of the old header number badge
    /// (~28 pt), so it stays small and delicate at any Arabic size.
    /// Build 11 cold audit (m-R3): in translation-only mode the medallion
    /// follows the translation text, so it is sized from the translation
    /// font there — an Arabic-sized badge beside small translation text
    /// was oversized. In side-by-side it follows the capped Arabic size.
    private var medallionDiameter: CGFloat {
        if settings.displayMode == .translationOnly {
            CGFloat(translationFontSize) * 0.72
        } else {
            CGFloat(arabicFontSizeForDisplay) * 0.72
        }
    }

    /// Build 11 (C4) — rendered medallions are cached by number +
    /// size + digit style, instead of redrawing with
    /// UIGraphicsImageRenderer on every AyahCard render.
    private static let medallionCache = NSCache<NSString, UIImage>()

    /// Build 8 — the ayah-number medallion: small and delicate, plain
    /// lighter-gold ring, dark-green centre, small white numeral —
    /// Eastern Arabic in Urdu, Western in the other languages —
    /// no extra decoration. Drawn as a UIImage so it can sit
    /// INLINE in the Arabic Text (see medallionText).
    private func ayahMedallionImage(number: Int, diameter: CGFloat, easternArabic: Bool) -> UIImage {
        let key = "\(number)-\(String(format: "%.1f", diameter))-\(easternArabic)" as NSString
        if let cached = Self.medallionCache.object(forKey: key) { return cached }
        let size = CGSize(width: diameter, height: diameter)
        let format = UIGraphicsImageRendererFormat()
        format.scale = UIScreen.main.scale
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        let image = renderer.image { context in
            let cg = context.cgContext
            // Dark-green centre.
            cg.setFillColor(UIColor(Color.emeraldDeep).cgColor)
            cg.fillEllipse(in: CGRect(x: 1, y: 1, width: diameter - 2, height: diameter - 2))
            // Plain lighter-gold ring, no decoration.
            cg.setStrokeColor(UIColor(Color(red: 0.87, green: 0.74, blue: 0.42)).cgColor)
            cg.setLineWidth(1.5)
            cg.strokeEllipse(in: CGRect(x: 0.75, y: 0.75, width: diameter - 1.5, height: diameter - 1.5))
            // Numeral: Eastern Arabic (١٢٣) in Urdu, Western (123)
            // otherwise — Korean, Spanish, Hindi and Bengali readers
            // cannot read Eastern Arabic numerals.
            let digits = easternArabic ? Self.easternArabicNumerals(number) : String(number)
            let font = UIFont.systemFont(ofSize: diameter * 0.52, weight: .semibold)
            let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: UIColor.white]
            let textSize = digits.size(withAttributes: attributes)
            digits.draw(
                at: CGPoint(x: (diameter - textSize.width) / 2, y: (diameter - textSize.height) / 2),
                withAttributes: attributes
            )
        }
        Self.medallionCache.setObject(image, forKey: key)
        return image
    }

    /// Western digits → Eastern Arabic numerals (١٢٣), used for the
    /// medallion in the Urdu interface only.
    private static func easternArabicNumerals(_ number: Int) -> String {
        let digits = ["٠", "١", "٢", "٣", "٤", "٥", "٦", "٧", "٨", "٩"]
        return String(number).map { digits[$0.wholeNumberValue ?? 0] }.joined()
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

    private var translationVStackAlignment: HorizontalAlignment {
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
                    // Build 11 (C9) — Urdu/English sliders only in their
                    // own interfaces, like the Korean/Hindi/Spanish/
                    // Bengali ones already are.
                    if settings.language == .urdu {
                        fontSlider(settings.language.urduFontLabel, value: $settings.urduFontSize, range: 14...26)
                    }
                    if settings.language == .english {
                        fontSlider(settings.language.englishFontLabel, value: $settings.englishFontSize, range: 13...22)
                    }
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
