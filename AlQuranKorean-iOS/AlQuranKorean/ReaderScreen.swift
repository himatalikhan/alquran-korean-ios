// ReaderScreen.swift
// Port of Android ReaderScreen.kt: Arabic Uthmani text + Korean/Urdu/English translations,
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

    var body: some View {
        VStack(spacing: 0) {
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
            } else {
                if settings.displayMode == .mushaf {
                    MushafView(surah: surah, ayahs: ayahs, isFullScreen: $isFullScreen) { ayah in
                        Task { await startPlayback(from: ayah) }
                    }
                } else {
                    ScrollViewReader { proxy in
                    ScrollView {
                        VStack(spacing: 0) {
                            ForEach(ayahs) { ayah in
                                AyahCard(
                                    ayah: ayah,
                                    surah: surah,
                                    isHighlighted: highlightedAyah == ayah.ayahNumber || audio.currentAyah == ayah.ayahNumber,
                                    isBookmarked: bookmarks.isBookmarked(surah: surah.number, ayah: ayah.ayahNumber),
                                    onBookmark: { bookmarks.toggle(surah: surah.number, ayah: ayah.ayahNumber, arabicText: ayah.arabicUthmani) },
                                    onPlayFromHere: { Task { await startPlayback(from: ayah.ayahNumber) } },
                                    onShare: { shareAyah = ayah },
                                    onPlayTranslation: { lang in
                                        let isActive = audio.isPlaying && audio.currentAyah == ayah.ayahNumber && audio.playingTranslationLanguage == lang
                                        if isActive {
                                            audio.stop()
                                        } else {
                                            Task { await audio.playTranslationOnly(surah: surah.number, ayahs: ayahs, ayah: ayah.ayahNumber, language: lang) }
                                        }
                                    },
                                    onFullScreenTap: {
                                        if settings.hidePlayerBar { settings.hidePlayerBar = false; showPlayerBar() }
                                        else { isFullScreen.toggle(); restartBarTimer() }
                                    }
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
                            Task { @MainActor in
                                try? await Task.sleep(nanoseconds: 120_000_000)
                                withAnimation { proxy.scrollTo(startAyah, anchor: .top) }
                            }
                        }
                    }
                    .onChange(of: audio.currentAyah) { _, newValue in
                        guard settings.autoScrollOnAudioSync, let newValue else { return }
                        highlightedAyah = newValue
                        Task { @MainActor in
                            try? await Task.sleep(nanoseconds: 120_000_000)
                            withAnimation { proxy.scrollTo(newValue, anchor: .center) }
                        }
                    }
                }
                }
                if isPlayerBarVisible { playbackBar }
            }
        }
        .navigationTitle(surah.localizedTitle(language: settings.language))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(isFullScreen ? .hidden : .visible, for: .navigationBar)
        .toolbar(isFullScreen ? .hidden : .visible, for: .tabBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { isFullScreen.toggle() } label: {
                    Image(systemName: isFullScreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button { showSettingsSheet = true } label: {
                    Image(systemName: "textformat.size")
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
        .task { await load() }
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
        // Tap anywhere reveals the bar while it is auto-hidden. The
        // high-priority gesture swallows that tap, so revealing the bar
        // never also turns a page, toggles full-screen, or presses a
        // button underneath. It is only attached while the bar is hidden.
        .modifier(BarRevealTap(
            isActive: barAutoHidden && !settings.hidePlayerBar && !isFullScreen,
            onReveal: { showPlayerBar() }
        ))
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
        isLoading = true
        loadError = nil
        do {
            ayahs = try await QuranApiService.shared.fetchBilingualSurah(
                surahNumber: surah.number,
                edition: settings.koreanEdition,
                includeUrdu: settings.showUrduTranslation,
                includeEnglish: settings.showEnglishTranslation
            )
        } catch {
            loadError = error.localizedDescription
        }
        isLoading = false
    }

    private var translationFontSizeForSharing: Double {
        switch settings.language {
        case .korean: return settings.koreanFontSize
        case .urdu: return settings.urduFontSize
        case .english: return settings.englishFontSize
        }
    }

    private func startPlayback(from ayah: Int) async {
        showPlayerBar()
        await audio.playVerseSync(surah: surah.number, ayahs: ayahs, startAyah: ayah, mode: settings.recitationMode)
        highlightedAyah = ayah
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
                    barTranslationButton(.korean, item: item)
                    barTranslationButton(.urdu, item: item)
                    barTranslationButton(.english, item: item)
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

// MARK: - Tap to reveal the auto-hidden player bar

/// While the player bar is auto-hidden, a high-priority tap gesture over
/// the reader swallows the tap that reveals the bar — so that tap never
/// also turns a Mushaf page, toggles full-screen, or presses a button
/// underneath. Only attached while the bar is hidden.
private struct BarRevealTap: ViewModifier {
    let isActive: Bool
    let onReveal: () -> Void

    func body(content: Content) -> some View {
        if isActive {
            content.highPriorityGesture(
                TapGesture().onEnded { onReveal() }
            )
        } else {
            content
        }
    }
}

// MARK: - Ayah card

struct AyahCard: View {
    let ayah: AyahItem
    let surah: SurahInfo
    let isHighlighted: Bool
    let isBookmarked: Bool
    let onBookmark: () -> Void
    let onPlayFromHere: () -> Void
    var onShare: (() -> Void)? = nil
    var onPlayTranslation: ((AppLanguage) -> Void)? = nil
    var onFullScreenTap: (() -> Void)? = nil

    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var audio: AudioService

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
            }
            // Arabic (Uthmani). Amiri-style: use the system serif fallback on iOS;
            // bundle Amiri.ttf in Assets if a closer match is wanted (see README).
            if settings.displayMode != .translationOnly {
                TajweedText(
                    text: ayah.arabicUthmani,
                    fontSize: settings.arabicFontSize,
                    enabled: settings.showTajweedColors
                )
                .onTapGesture { onFullScreenTap?() }
            }
            // Translations, per display mode.
            if settings.displayMode != .arabicOnly {
                let translation = ayah.translation(for: settings.language)
                if !translation.isEmpty {
                    Text(translation)
                        .font(.system(size: translationFontSize))
                        .multilineTextAlignment(translationAlignment)
                        .frame(maxWidth: .infinity, alignment: translationFrameAlignment)
                        .foregroundStyle(.primary)
                        .onTapGesture { onFullScreenTap?() }
                }
                if settings.showUrduTranslation, !ayah.urduTranslation.isEmpty, settings.language != .urdu {
                    Text(ayah.urduTranslation)
                        .font(.system(size: settings.urduFontSize))
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .onTapGesture { onFullScreenTap?() }
                }
                if settings.showEnglishTranslation, !ayah.englishTranslation.isEmpty, settings.language != .english {
                    Text(ayah.englishTranslation)
                        .font(.system(size: settings.englishFontSize))
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .foregroundStyle(.secondary)
                        .onTapGesture { onFullScreenTap?() }
                }
                if settings.showFootnotes, !ayah.footnotes.isEmpty {
                    Text(ayah.footnotes)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                // Translation audio (build 2): play this ayah's translation
                // in Korean / Urdu / English without opening Settings.
                // Each button shows only when that translation text exists.
                HStack(spacing: 8) {
                    translationButton(.korean)
                    translationButton(.urdu)
                    translationButton(.english)
                    Spacer()
                }
                .padding(.top, 2)
            }
        }
        .padding()
        .background(
            isHighlighted ? Color.emerald.opacity(0.18) : Color.secondary.opacity(0.07),
            in: RoundedRectangle(cornerRadius: 14)
        )
    }

    /// One translation-audio button on an ayah card. Tapping it while
    /// that translation plays stops it; otherwise it plays this ayah's
    /// translation once in that language.
    @ViewBuilder
    private func translationButton(_ language: AppLanguage) -> some View {
        // NOTE: this must stay a switch EXPRESSION, not a switch
        // statement. A switch statement inside a @ViewBuilder must
        // produce a view in every case; one that only assigns a value
        // fails to compile ("only concrete types can conform to
        // protocols") — that is what broke the first Codemagic build 2
        // run. A switch expression just produces the String, so it is
        // legal here.
        let text: String = switch language {
        case .korean: ayah.koreanTranslation
        case .urdu: ayah.urduTranslation
        case .english: ayah.englishTranslation
        }
        if !text.isEmpty {
            let isActive = audio.isPlaying && audio.currentAyah == ayah.ayahNumber && audio.playingTranslationLanguage == language
            Button { onPlayTranslation?(language) } label: {
                HStack(spacing: 4) {
                    Image(systemName: isActive ? "stop.fill" : "play.fill").font(.caption2)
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

    private var translationFontSize: Double {
        switch settings.language {
        case .korean: return settings.koreanFontSize
        case .urdu: return settings.urduFontSize
        case .english: return settings.englishFontSize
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
                }
                Section(settings.language.translationsLabel) {
                    Toggle(settings.language.showUrduLabel, isOn: $settings.showUrduTranslation)
                    Toggle(settings.language.showEnglishLabel, isOn: $settings.showEnglishTranslation)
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
