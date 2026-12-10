// HomeScreen.swift
// Port of Android HomeScreen.kt: surah list (114), search by name / number / Arabic,
// continue-reading card from last surah/ayah, filter chips (All / Makkan / Madinan).

import SwiftUI

struct HomeScreen: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var bookmarks: BookmarkStore
    @Environment(\.scenePhase) private var scenePhase
    @State private var searchText = ""
    @State private var filter: RevelationType? = nil
    @State private var selectedSurah: SurahInfo?
    /// Build 5 — Juzz jump: the picker sheet, and the ayah the reader
    /// should land on (1 for a plain surah tap, the juz start otherwise).
    @State private var showJuzzPicker = false
    @State private var jumpAyah = 1
    /// Build 8 — Siri playback flags, set by consumeSiriRequests()
    /// just before opening the reader and passed into ReaderScreen.
    /// A manual tap resets all three (see openReader), so a Siri
    /// autoplay can never leak into a later tap.
    @State private var siriAutoplay = false
    @State private var siriModeOverride: RecitationMode?
    @State private var siriReciterOverride: QuranReciter?

    private var filteredSurahs: [SurahInfo] {
        var list = SurahCatalog.allSurahs
        if let filter { list = list.filter { $0.revelationType == filter } }
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return list }
        let lower = query.lowercased()
        return list.filter { surah in
            surah.koreanName.lowercased().contains(lower)
            || surah.transliteratedName.lowercased().contains(lower)
            || surah.arabicName.contains(query)
            || surah.koreanMeaning.lowercased().contains(lower)
            // Build 11 (m-H4) — numeric search compares as Int, so
            // "02" finds Surah 2 (string equality missed it).
            || Int(query) == surah.number
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                languageHeader
                continueReadingCard
                filterChips
                juzzJumpButton
                // Build 11 (m-H4) — a search with no matches shows an
                // empty state instead of a blank list.
                if filteredSurahs.isEmpty && !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "magnifyingglass")
                            .font(.largeTitle)
                            .foregroundStyle(.secondary)
                        Text(noSurahsFoundLabel)
                            .font(.headline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 40)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List(filteredSurahs) { surah in
                        Button {
                            openReader(surah: surah, ayah: 1)
                        } label: {
                            SurahRow(surah: surah, language: settings.language)
                        }
                        .listRowBackground(Color.clear)
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle("Al Quran")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $searchText, prompt: settings.language.searchPrompt)
            .navigationDestination(item: $selectedSurah) { surah in
                ReaderScreen(surah: surah, startAyah: jumpAyah, autoplay: siriAutoplay, modeOverride: siriModeOverride, reciterOverride: siriReciterOverride)
            }
            .sheet(isPresented: $showJuzzPicker) {
                JuzzPickerSheet(
                    title: juzzPickerTitle,
                    name: { juz in juzzDisplayName(juz) },
                    onSelect: { juz in
                        if let start = SurahCatalog.juzStart(juz: juz),
                           let surah = SurahCatalog.surah(number: start.surah) {
                            openReader(surah: surah, ayah: start.ayah)
                        }
                        showJuzzPicker = false
                    }
                )
            }
            .onAppear { consumeSiriRequests() }
            // Build 8 — the Siri check used to run only in .onAppear, so
            // when the app was already open on HomeScreen the intent's
            // stored number sat unread until the user navigated away and
            // back. scenePhase .active fires on every return to the
            // foreground — including after the Siri overlay dismisses —
            // so a request is consumed whenever the app comes forward.
            // consumeSiriRequests() removes each key after use, so a
            // second firing is always a no-op.
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { consumeSiriRequests() }
            }
        }
    }

    /// Interface-language switcher (build 3): the title row from the
    /// reference image — القرآن الكريم / 성 꾸란 — with the three
    /// language pills below it. Tapping a pill sets settings.language,
    /// which drives the WHOLE interface: every label, menu and button
    /// in every screen re-renders in that language at once (all UI
    /// strings come from settings.language), and the choice is saved
    /// by AppSettings.language's didSet. The Settings picker binds to
    /// the same value, so the two stay in sync.
    private var languageHeader: some View {
        VStack(spacing: 6) {
            HStack {
                Text("성 꾸란")
                    .font(.system(size: 22, weight: .bold))
                Spacer()
                Text("القرآن الكريم")
                    .font(.custom("Amiri", size: 22))
            }
            // Build 5 fix 5: the six pills in one HStack overflowed the
            // screen and wrapped mid-word ("Es-pañ-ol"). A horizontal
            // scroll row keeps every pill whole; the user swipes to
            // reach the last languages.
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(AppLanguage.allCases) { lang in
                        Button {
                            settings.language = lang
                        } label: {
                            Text(lang.nativeLabel)
                                .font(.subheadline.weight(.semibold))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 6)
                                .background(settings.language == lang ? Color.orange : Color.secondary.opacity(0.15), in: Capsule())
                                .foregroundStyle(settings.language == lang ? .white : .primary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(lang.nativeLabel)
                    }
                }
            }
        }
        .padding(.horizontal)
        .padding(.top, 8)
    }

    private var continueReadingCard: some View {
        Group {
            // Build 11 (M-H1) — hidden when the stored ayah is < 1
            // (a corrupt/stale position), so the card never offers an
            // impossible ayah; the label below shows the clamped ayah.
            if let surah = SurahCatalog.surah(number: settings.lastSurahNumber), settings.lastAyahNumber >= 1 {
                Button {
                    openReader(surah: surah, ayah: settings.lastAyahNumber)
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "play.circle.fill")
                            .font(.body)
                            .foregroundStyle(Color.gold)
                        Text("\(settings.language.continueReading): \(surah.localizedTitle(language: settings.language)) \(surah.number):\(min(max(settings.lastAyahNumber, 1), surah.ayahCount))")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(settings.themeMode.textColor)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        Spacer()
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    // Build 8 — one solid theme colour with a subtle gold
                    // line (not multicoloured): the theme's surface over a
                    // thin gold border.
                    .background(settings.themeMode.surfaceColor, in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.gold.opacity(0.5), lineWidth: 1))
                    .padding(.horizontal)
                    .padding(.top, 4)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var filterChips: some View {
        HStack(spacing: 8) {
            FilterChip(title: settings.language.allSurahsLabel, isSelected: filter == nil) { filter = nil }
            FilterChip(title: settings.language.makkanLabel, isSelected: filter == .makkah) { filter = .makkah }
            FilterChip(title: settings.language.madinanLabel, isSelected: filter == .madinah) { filter = .madinah }
            Spacer()
        }
        .padding(.horizontal)
        .padding(.vertical, 4)
    }

    /// Build 5 — "Jump to Juzz" (Table D, D9): opens the Juzz picker sheet.
    private var juzzJumpButton: some View {
        Button {
            showJuzzPicker = true
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "list.number")
                    .font(.body)
                    .foregroundStyle(Color.emerald)
                Text(jumpToJuzzLabel)
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Color.emerald.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
            .padding(.horizontal)
            .padding(.top, 4)
        }
        .buttonStyle(.plain)
    }

    /// Build 5 — Juzz labels (Table D, D9/D10/D11). EN/HI/ES/BN are the
    /// approved wording; KO/UR follow the app's own existing words for
    /// juz (반 주즈 / نصف پارہ) — they were never drafted in the table.
    private var jumpToJuzzLabel: String {
        switch settings.language {
        case .korean: return "주즈로 이동"
        case .urdu: return "پارے پر جائیں"
        case .english: return "Jump to Juzz"
        case .hindi: return "पारे पर जाएँ"
        case .spanish: return "Ir al Juzz"
        case .bengali: return "জুজে যান"
        }
    }

    /// Build 11 (m-H4) — empty-state text for a search with no
    /// matches; drafted inline like the other HomeScreen labels
    /// (no Models.swift row exists for it).
    private var noSurahsFoundLabel: String {
        switch settings.language {
        case .korean: return "찾는 수라가 없습니다"
        case .urdu: return "کوئی سورہ نہیں ملی"
        case .english: return "No surahs found"
        case .hindi: return "कोई सूरह नहीं मिली"
        case .spanish: return "No se encontró ninguna sura"
        case .bengali: return "কোনো সূরা পাওয়া যায়নি"
        }
    }

    private var juzzPickerTitle: String {
        switch settings.language {
        case .korean: return "주즈"
        case .urdu: return "پارہ"
        case .english: return "Juzz"
        case .hindi: return "पारा"
        case .spanish: return "Juzz"
        case .bengali: return "জুজ"
        }
    }

    private func juzzDisplayName(_ juz: Int) -> String {
        switch settings.language {
        case .korean: return "주즈 \(juz)"
        case .urdu: return "پارہ \(juz)"
        case .english: return "Juzz \(juz)"
        case .hindi: return "पारा \(juz)"
        case .spanish: return "Juzz \(juz)"
        case .bengali: return "জুজ \(juz)"
        }
    }

    /// Build 8 — single place that opens the reader: a manual tap
    /// passes autoplay false and no overrides (the defaults), a Siri
    /// request passes autoplay true plus whatever it asked for. All
    /// four @State values are set before selectedSurah, so the
    /// navigationDestination closure reads them together — the same
    /// ordering the old code already relied on for jumpAyah.
    private func openReader(surah: SurahInfo, ayah: Int, autoplay: Bool = false, mode: RecitationMode? = nil, reciter: QuranReciter? = nil) {
        // Build 11 (M-H1) — clamp once here, so every caller (continue
        // reading, Siri resume/repeat/step, Juzz jump, surah tap) can
        // never open the reader at an out-of-range ayah.
        jumpAyah = min(max(ayah, 1), surah.ayahCount)
        siriAutoplay = autoplay
        siriModeOverride = mode
        siriReciterOverride = reciter
        // Build 11 (C2): stamp when a Siri autoplay actually starts
        // playback, so CurrentPlaybackIntent can tell a live position
        // from one left over days ago.
        if autoplay {
            UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "last_played_at")
        }
        // Build 11 (B27): navigationDestination(item:) does not re-fire
        // for an unchanged selectedSurah, so a same-surah request
        // ("Play Surah 2 ayah 50" while already reading Surah 2) was a
        // silent no-op. Clear it first and set it on the next runloop
        // turn, so the destination is presented again with the new ayah.
        // Build 11 (m-H5) — KNOWN TRADE-OFF, kept deliberately: the
        // pop-and-re-push above makes the reader visibly flicker back
        // to Home and re-open, resetting reader state. Avoiding it
        // needs ReaderScreen to accept a new startAyah without
        // re-navigation, which is outside this file; the ReaderScreen
        // owner is assessing whether a safe change exists.
        if selectedSurah == surah {
            selectedSurah = nil
            DispatchQueue.main.async { self.selectedSurah = surah }
        } else {
            selectedSurah = surah
        }
    }

    /// Build 8 — consumes every pending Siri request, once each (every
    /// key is removed after use). Called from .onAppear and whenever the
    /// scene becomes active, so it also runs when the app was already
    /// open on HomeScreen when Siri ran. Build 11 (C4): a queued surah
    /// request is handled first; one-shot actions follow.
    private func consumeSiriRequests() {
        let defaults = UserDefaults.standard
        // Build 11 (C4): a queued surah request is the most specific
        // command, so honour it FIRST. Resume / repeat used to return
        // early here, leaving the surah keys pending to fire stale on
        // the next foreground; now the surah request opens (and is
        // consumed), resume / repeat are skipped as redundant, and the
        // in-place actions (sleep, font, bookmark, stop, ...) still run.
        let hasSurahRequest = defaults.object(forKey: "siri_requested_surah") != nil
        if hasSurahRequest { openSiriRequestedSurahIfAny() }
        if let action = defaults.string(forKey: "siri_action") {
            defaults.removeObject(forKey: "siri_action")
            if hasSurahRequest && (action == "resume" || action == "repeat_last_ayah") { return }
            handleSiriAction(action)
        }
    }

    /// Build 8 — the one-shot Siri actions (ResumeLastPositionIntent,
    /// SleepTimerIntent, RepeatLastAyahIntent, AdjustFontSizeIntent,
    /// BookmarkCurrentAyahIntent). Build 10 adds StopPlaybackIntent,
    /// NextAyahIntent, PreviousAyahIntent, ChangeLanguageIntent and
    /// ChangeReciterIntent. Each uses the app's existing state/APIs;
    /// no new storage is invented.
    private func handleSiriAction(_ action: String) {
        let defaults = UserDefaults.standard
        switch action {
        case "resume":
            // Last-read position (AppSettings.lastSurahNumber /
            // lastAyahNumber), opened with autoplay.
            if let surah = SurahCatalog.surah(number: settings.lastSurahNumber) {
                openReader(surah: surah, ayah: settings.lastAyahNumber, autoplay: true)
            }
        case "repeat_last_ayah":
            // The existing Hifz repeat scope (.oneAyah, same setting
            // the three-dots menu changes) plus autoplay from the
            // last-read ayah. The scope stays as left, like a manual
            // menu change.
            settings.repeatScope = .oneAyah
            if let surah = SurahCatalog.surah(number: settings.lastSurahNumber) {
                openReader(surah: surah, ayah: settings.lastAyahNumber, autoplay: true)
            }
        case "sleep_timer":
            // The existing timer (AudioService.setSleepTimer) and the
            // existing setting, so the menu shows the same value.
            let minutes = defaults.integer(forKey: "siri_sleep_minutes")
            defaults.removeObject(forKey: "siri_sleep_minutes")
            guard minutes > 0 else { return }
            settings.sleepTimerMinutes = minutes
            AudioService.shared.setSleepTimer(minutes: minutes)
        case "font_size":
            let direction = defaults.string(forKey: "siri_font_direction") ?? "bigger"
            defaults.removeObject(forKey: "siri_font_direction")
            adjustFontSize(direction == "smaller" ? -1 : 1)
        case "bookmark":
            bookmarkCurrentAyahByVoice()
        case "stop_playback":
            AudioService.shared.stop()
        case "next_ayah":
            siriStepAyah(forward: true)
        case "previous_ayah":
            siriStepAyah(forward: false)
        case "change_language":
            if let raw = defaults.string(forKey: "siri_language") {
                defaults.removeObject(forKey: "siri_language")
                settings.language = AppLanguage.from(code: raw)
            }
        case "change_reciter":
            if let raw = defaults.string(forKey: "siri_reciter") {
                defaults.removeObject(forKey: "siri_reciter")
                if let reciter = QuranReciter(rawValue: raw) {
                    settings.quranReciter = reciter
                }
            }
        default:
            break
        }
    }

    /// Build 8 — "make the font bigger" (or smaller): Arabic +2pt and
    /// the current interface language's translation font +1pt per step,
    /// clamped to the same ranges as the reader settings sliders
    /// (Arabic 20–40, Urdu 14–26, the rest 13–22). The reader
    /// re-renders from settings, so this works while reading too.
    private func adjustFontSize(_ direction: Int) {
        settings.arabicFontSize = min(max(settings.arabicFontSize + Double(direction * 2), 20), 40)
        let step = Double(direction)
        switch settings.language {
        case .korean: settings.koreanFontSize = min(max(settings.koreanFontSize + step, 13), 22)
        case .urdu: settings.urduFontSize = min(max(settings.urduFontSize + step, 14), 26)
        case .english: settings.englishFontSize = min(max(settings.englishFontSize + step, 13), 22)
        case .hindi: settings.hindiFontSize = min(max(settings.hindiFontSize + step, 13), 22)
        case .spanish: settings.spanishFontSize = min(max(settings.spanishFontSize + step, 13), 22)
        case .bengali: settings.bengaliFontSize = min(max(settings.bengaliFontSize + step, 13), 22)
        }
    }

    /// Build 10 — "next ayah" / "previous ayah" by voice: when
    /// something is playing, step with the same AudioService methods
    /// the player bar uses; when nothing is playing, open the
    /// last-read ayah and play it, like Resume.
    private func siriStepAyah(forward: Bool) {
        let audio = AudioService.shared
        if audio.currentSurah != nil {
            if forward { audio.playNext() } else { audio.playPrevious() }
            return
        }
        if let surah = SurahCatalog.surah(number: settings.lastSurahNumber) {
            openReader(surah: surah, ayah: settings.lastAyahNumber, autoplay: true)
        }
    }

    /// Build 8 — "bookmark this ayah": the ayah that is playing, or the
    /// last-read ayah when nothing is playing. Only adds — if the ayah
    /// is already bookmarked, saying it again must not remove it, so
    /// the toggle is guarded by isBookmarked. The Arabic text comes
    /// from QuranApiService (the reader's ayah list is not visible from
    /// HomeScreen); a failed fetch still saves the reference, with an
    /// empty text, rather than dropping the bookmark.
    private func bookmarkCurrentAyahByVoice() {
        Task {
            let audio = AudioService.shared
            let surahNumber = audio.currentSurah ?? settings.lastSurahNumber
            let ayahNumber = audio.currentAyah ?? settings.lastAyahNumber
            guard let info = SurahCatalog.surah(number: surahNumber) else { return }
            let ayah = min(max(ayahNumber, 1), info.ayahCount)
            guard !bookmarks.isBookmarked(surah: surahNumber, ayah: ayah) else { return }
            let arabic = (try? await QuranApiService.shared.fetchUthmaniArabic(surahNumber: surahNumber))?[ayah] ?? ""
            await MainActor.run {
                // Build 11 (m-H1) — re-check immediately before adding:
                // two overlapping invocations can both pass the guard
                // above, and a bare toggle would let the second one
                // remove the bookmark the first just added.
                if !bookmarks.isBookmarked(surah: surahNumber, ayah: ayah) {
                    bookmarks.toggle(surah: surahNumber, ayah: ayah, arabicText: arabic)
                }
            }
        }
    }

    /// Build 8 — Siri shortcut: the PlaySurahIntent stores the requested
    /// surah in UserDefaults and opens the app; HomeScreen consumes it
    /// once (key removed after use) and opens that surah.
    /// Also consumes the ayah (default 1), the autoplay flag
    /// and the reciter/mode overrides, and opens the reader with them.
    private func openSiriRequestedSurahIfAny() {
        let defaults = UserDefaults.standard
        // Build 11 (M-H2) — read the value, then remove the key BEFORE
        // the guard: a malformed (non-Int) stored value used to return
        // before the removal below, so the key stayed forever and every
        // later resume / repeat was swallowed on every foreground.
        let requestedSurah = defaults.object(forKey: "siri_requested_surah")
        defaults.removeObject(forKey: "siri_requested_surah")
        guard let number = requestedSurah as? Int else { return }
        let ayah = defaults.integer(forKey: "siri_requested_ayah")
        defaults.removeObject(forKey: "siri_requested_ayah")
        let autoplay = defaults.bool(forKey: "siri_autoplay")
        defaults.removeObject(forKey: "siri_autoplay")
        var mode: RecitationMode?
        if let raw = defaults.string(forKey: "siri_recitation_mode") {
            mode = RecitationMode(rawValue: raw)
        }
        defaults.removeObject(forKey: "siri_recitation_mode")
        var reciter: QuranReciter?
        if let raw = defaults.string(forKey: "siri_reciter") {
            reciter = QuranReciter(rawValue: raw)
        }
        defaults.removeObject(forKey: "siri_reciter")
        guard (1...114).contains(number), let surah = SurahCatalog.surah(number: number) else { return }
        let clampedAyah = min(max(ayah == 0 ? 1 : ayah, 1), surah.ayahCount)
        openReader(surah: surah, ayah: clampedAyah, autoplay: autoplay, mode: mode, reciter: reciter)
    }
}

struct FilterChip: View {
    let title: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(isSelected ? Color.emerald : Color.secondary.opacity(0.15), in: Capsule())
                .foregroundStyle(isSelected ? .white : .primary)
        }
        .buttonStyle(.plain)
    }
}

struct SurahRow: View {
    let surah: SurahInfo
    let language: AppLanguage

    var body: some View {
        HStack(spacing: 14) {
            // Build 8 — every surah number sits in the same eight-pointed
            // (rub el hizb) gold star; one shared component, so badges
            // 1–114 all look exactly alike.
            SurahNumberStar(number: surah.number)
            VStack(alignment: .leading, spacing: 2) {
                Text(surah.localizedTitle(language: language))
                    .font(.headline)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Text(surah.localizedSubtitle(language: language))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .layoutPriority(1)
            Spacer(minLength: 8)
            Text(surah.arabicName)
                .font(.custom("Amiri", size: 20))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .environment(\.layoutDirection, .rightToLeft)
        }
        // Build 8 — a little breathing space between rows.
        .padding(.vertical, 6)
    }
}

/// Build 8 — one identical eight-pointed (rub el hizb) gold star badge
/// for every surah number: two squares, one rotated 45°, whose union is
/// the eight-pointed star, with the number in white on top. A single
/// shared component, so all 114 badges look exactly alike (no badge
/// may drift the way mockup badge 1 did).
struct SurahNumberStar: View {
    let number: Int

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 2)
                .fill(Color.gold)
                .frame(width: 32, height: 32)
            RoundedRectangle(cornerRadius: 2)
                .fill(Color.gold)
                .frame(width: 32, height: 32)
                .rotationEffect(.degrees(45))
            Text("\(number)")
                .font(.caption.weight(.bold))
                .foregroundStyle(.white)
        }
        .frame(width: 38, height: 38)
    }
}

/// Build 5 — Juzz picker sheet: Juzz 1–30, each row showing where that
/// Juzz starts (surah title + surah:ayah). The start comes from
/// SurahCatalog.juzStart (SurahCatalog.swift).
struct JuzzPickerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var settings: AppSettings
    let title: String
    let name: (Int) -> String
    let onSelect: (Int) -> Void

    var body: some View {
        NavigationStack {
            List(1...30, id: \.self) { juz in
                Button {
                    onSelect(juz)
                } label: {
                    HStack {
                        Text(name(juz))
                            .font(.headline)
                        Spacer()
                        if let start = SurahCatalog.juzStart(juz: juz),
                           let surah = SurahCatalog.surah(number: start.surah) {
                            Text("\(surah.localizedTitle(language: settings.language)) \(start.surah):\(start.ayah)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                    }
                }
            }
        }
    }
}

// MARK: - Bookmarks

struct BookmarksScreen: View {
    @EnvironmentObject private var bookmarks: BookmarkStore
    @EnvironmentObject private var settings: AppSettings
    @State private var selected: (surah: Int, ayah: Int)?
    /// Build 11 (m-H6) — a tap on a bookmark whose surah no longer
    /// resolves used to do nothing at all; now it shows an alert.
    @State private var showStaleBookmarkAlert = false

    var body: some View {
        NavigationStack {
            Group {
                if bookmarks.bookmarks.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "bookmark")
                            .font(.largeTitle)
                            .foregroundStyle(.secondary)
                        Text(settings.language.noBookmarksLabel)
                            .font(.headline)
                        Text(settings.language.bookmarksHint)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 40)
                    }
                } else {
                    List(bookmarks.bookmarks) { mark in
                        Button {
                            // Build 11 (m-H6) — a stale bookmark (surah
                            // no longer in the catalogue) shows an alert
                            // instead of silently doing nothing.
                            if SurahCatalog.surah(number: mark.surahNumber) == nil {
                                showStaleBookmarkAlert = true
                            } else {
                                selected = (mark.surahNumber, mark.ayahNumber)
                            }
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("\(mark.surahNumber):\(mark.ayahNumber)")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(Color.emerald)
                                Text(mark.arabicText)
                                    .font(.custom("Amiri", size: 20))
                                    .environment(\.layoutDirection, .rightToLeft)
                                    .frame(maxWidth: .infinity, alignment: .trailing)
                            }
                        }
                    }
                }
            }
            .navigationTitle(settings.language.bookmarksTitle)
            .alert(staleBookmarkTitle, isPresented: $showStaleBookmarkAlert) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(staleBookmarkMessage)
            }
            .navigationDestination(item: Binding(
                get: { selected.map { SurahCatalog.surah(number: $0.surah) } ?? nil },
                set: { _ in selected = nil }
            )) { surah in
                // Build 11 (M-H1) — clamp the stored bookmark ayah to
                // this surah's count, like openReader does.
                ReaderScreen(surah: surah, startAyah: min(max(selected?.ayah ?? 1, 1), surah.ayahCount))
            }
        }
    }

    /// Build 11 (m-H6) — stale-bookmark alert text; drafted inline
    /// like the other HomeScreen labels (no Models.swift row exists).
    private var staleBookmarkTitle: String {
        switch settings.language {
        case .korean: return "책갈피를 열 수 없습니다"
        case .urdu: return "نشانی کھولی نہیں جا سکی"
        case .english: return "Bookmark unavailable"
        case .hindi: return "बुकमार्क उपलब्ध नहीं है"
        case .spanish: return "Marcador no disponible"
        case .bengali: return "বুকমার্ক উপলভ্য নয়"
        }
    }

    private var staleBookmarkMessage: String {
        switch settings.language {
        case .korean: return "이 책갈피는 더 이상 존재하지 않는 수라를 가리킵니다."
        case .urdu: return "یہ نشانی اب کسی موجودہ سورہ کی طرف اشارہ نہیں کرتی۔"
        case .english: return "This bookmark no longer points to an existing surah."
        case .hindi: return "यह बुकमार्क अब किसी मौजूदा सूरह की ओर इशारा नहीं करता।"
        case .spanish: return "Este marcador ya no apunta a una sura existente."
        case .bengali: return "এই বুকমার্কটি আর কোনো বিদ্যমান সূরার দিকে নির্দেশ করে না।"
        }
    }
}
