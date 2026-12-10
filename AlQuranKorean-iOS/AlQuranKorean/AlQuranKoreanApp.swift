// AlQuranKoreanApp.swift
// SwiftUI lifecycle App struct. Theme: Emerald Dark (default, as in Android),
// Parchment Light, or System.

import SwiftUI
import AppIntents

@main
struct AlQuranKoreanApp: App {
    @StateObject private var settings = AppSettings.shared
    @StateObject private var audio = AudioService.shared
    @StateObject private var bookmarks = BookmarkStore.shared

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(settings)
                .environmentObject(audio)
                .environmentObject(bookmarks)
                .preferredColorScheme(colorScheme)
        }
    }

    private var colorScheme: ColorScheme? {
        switch settings.themeMode {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        case .emeraldBlack: return .dark
        case .sepiaSandstone: return .light
        }
    }
}

struct ContentView: View {
    @EnvironmentObject private var settings: AppSettings
    @Environment(\.scenePhase) private var scenePhase
    @State private var selectedTab = 0

    var body: some View {
        TabView(selection: $selectedTab) {
            HomeScreen()
                .tabItem { Label(settings.language.surahsTab, systemImage: "book.fill") }
                .tag(0)
            BookmarksScreen()
                .tabItem { Label(settings.language.bookmarksTab, systemImage: "bookmark.fill") }
                .tag(1)
            PrayerView()
                .tabItem { Label(settings.language.prayerTab, systemImage: "moon.stars.fill") }
                .tag(2)
            SettingsScreen()
                .tabItem { Label(settings.language.settingsTab, systemImage: "gearshape.fill") }
                .tag(3)
        }
        .tint(.emerald)
        .sheet(isPresented: $settings.showLanguagePrompt) {
            LanguagePromptView()
        }
        .onAppear { consumeSiriTabRequest(); consumeSiriRequestsOnAnyTab() }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active { consumeSiriTabRequest(); consumeSiriRequestsOnAnyTab() }
        }
    }

    /// Build 10 — "Show my bookmarks": ShowBookmarksIntent stores the
    /// tab number in UserDefaults; ContentView consumes it once when
    /// the app appears or becomes active, so it works whether the app
    /// was closed or already open on another tab.
    ///
    /// Build 11 cold-audit fix (M-I6): a pending surah/action request
    /// outranks the tab request. The old code consumed (deleted) the
    /// tab key first, and consumeSiriRequestsOnAnyTab() then switched
    /// back to the Home tab — so "show bookmarks" was lost whenever a
    /// surah request was still pending. Now the tab key is left in
    /// place while a surah/action request is pending, and the switch
    /// is retried shortly after (bounded, 1 s x 5); the surah request
    /// is consumed first via the switch to Home, and the tab switch
    /// applies once it is gone.
    private func consumeSiriTabRequest(retry: Int = 0) {
        let defaults = UserDefaults.standard
        guard let tab = defaults.object(forKey: "siri_show_tab") as? Int else { return }
        if hasPendingSiriSurahOrAction() {
            guard retry < 5 else {
                // Give up waiting: apply the tab anyway rather than
                // leaving the request stuck if the surah request is
                // never consumed (see HomeScreen M-H2).
                defaults.removeObject(forKey: "siri_show_tab")
                if (0...3).contains(tab) { selectedTab = tab }
                return
            }
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                consumeSiriTabRequest(retry: retry + 1)
            }
            return
        }
        defaults.removeObject(forKey: "siri_show_tab")
        if (0...3).contains(tab) { selectedTab = tab }
    }

    /// True when a Siri surah or action request is still waiting to be
    /// consumed by HomeScreen (M-I6).
    private func hasPendingSiriSurahOrAction() -> Bool {
        let defaults = UserDefaults.standard
        return defaults.object(forKey: "siri_requested_surah") != nil
            || defaults.string(forKey: "siri_action") != nil
    }

    /// Build 11 (B27) — Siri surah/action requests are consumed only by
    /// HomeScreen; if the app is sitting on another tab when Siri fires,
    /// switch to the Home tab so HomeScreen consumes them at once
    /// instead of leaving them to fire late. The tab switch itself
    /// triggers HomeScreen's .onAppear consumption.
    private func consumeSiriRequestsOnAnyTab() {
        if hasPendingSiriSurahOrAction() && selectedTab != 0 { selectedTab = 0 }
    }
}

/// Build 10 — one-time language prompt after an update: the six
/// languages with the current one pre-selected. Tapping a row switches
/// immediately (settings.language didSet saves it, and resets the
/// translation voice when the new language does not offer the old one),
/// and Done closes the sheet. Shown once only — AppSettings sets the
/// language_prompt_shown_v10 flag when it decides to show it, so
/// swiping the sheet away also never brings it back.
struct LanguagePromptView: View {
    @EnvironmentObject private var settings: AppSettings
    @Environment(\.dismiss) private var dismiss
    // Build 11 (C20) — initialise from the current language, not a
    // hardcoded .korean, so the checkmark never flashes the wrong
    // language for a frame. (.onAppear still re-syncs it below.)
    @State private var selected: AppLanguage = AppSettings.shared.language

    var body: some View {
        NavigationStack {
            List(AppLanguage.allCases) { lang in
                Button {
                    selected = lang
                    settings.language = lang
                } label: {
                    HStack {
                        Text(lang.nativeLabel)
                        Spacer()
                        if lang == selected { Image(systemName: "checkmark") }
                    }
                }
            }
            .navigationTitle(settings.language.appLanguageLabel)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(settings.language.doneLabel) { dismiss() }
                }
            }
            .onAppear { selected = settings.language }
        }
    }
}

// MARK: - Siri shortcut (build 5; extended build 8)

/// "Play Surah Al-Baqarah" (Table D, D15): the phrases carry no surah
/// slot — Xcode 27.2 rejects the key path for the optional surah
/// parameter, so Siri prompts for it when needed; the intent stores
/// the resolved surah number and opens the app (openAppWhenRun), and
/// HomeScreen consumes the stored number once and opens that surah.
/// No entitlement is needed for AppIntents.
///
/// Build 8: the intent now also carries an optional ayah, an optional
/// reciter and an optional recitation mode, and asks HomeScreen to
/// actually START playback (siri_autoplay) — build 5 only opened the
/// surah, so "Play Surah" never played. The reciter/mode apply to that
/// playback only; the intent never writes AppSettings itself.
/// Build 11 — the interface language as stored in UserDefaults
/// ("app_language", written by AppSettings.language's didSet). Intents
/// run outside the app, so they cannot read AppSettings; this is how
/// they localise a dialog (C5) or pick a language-dependent mode (C7).
func siriInterfaceLanguage() -> AppLanguage {
    if let raw = UserDefaults.standard.string(forKey: "app_language") {
        return AppLanguage.from(code: raw)
    }
    return .korean
}

/// Build 11 cold-audit fix (m-I1): which value Siri is prompting for.
/// The prompt itself is localised through siriInterfaceLanguage() —
/// the same IntentDialog pattern as the ChangeLanguage/ChangeReciter
/// success dialogs — because the @Parameter requestValueDialog
/// strings were English-only. Intent titles are NOT localised here:
/// they are LocalizedStringResource literals, whose proper route is a
/// Localizable.strings table, which this project does not have (it
/// localises through Models.swift instead) — see the fix report.
enum SiriPrompt {
    case surahToPlay, ayahToStart, reciterToUse, modeToUse
    case sleepMinutes, fontDirection, juzzNumber
    case surahToOpen, ayahToOpen, languageToUse, reciterToChange
}

/// The localised "which value?" prompt for a Siri parameter, in the
/// current interface language (m-I1). Wording is built from words
/// already used in this file's phrases and dialogs.
func siriPromptDialog(_ prompt: SiriPrompt) -> IntentDialog {
    switch siriInterfaceLanguage() {
    case .korean:
        switch prompt {
        case .surahToPlay: return "어느 수라를 재생할까요?"
        case .ayahToStart: return "몇 번째 아야부터 시작할까요?"
        case .reciterToUse: return "어느 낭송자를 사용할까요?"
        case .modeToUse: return "어느 낭송 방식을 사용할까요?"
        case .sleepMinutes: return "몇 분 후에 멈출까요?"
        case .fontDirection: return "크게 할까요, 작게 할까요?"
        case .juzzNumber: return "어느 주즈입니까? 1부터 30까지요."
        case .surahToOpen: return "어느 수라를 열까요?"
        case .ayahToOpen: return "몇 번째 아야를 열까요?"
        case .languageToUse: return "어느 언어입니까?"
        case .reciterToChange: return "어느 낭송자입니까?"
        }
    case .urdu:
        switch prompt {
        case .surahToPlay: return "کون سی سورہ چلاؤں؟"
        case .ayahToStart: return "کس آیت سے شروع کروں؟"
        case .reciterToUse: return "کون سا قاری استعمال کروں؟"
        case .modeToUse: return "تلاوت کا کون سا انداز استعمال کروں؟"
        case .sleepMinutes: return "کتنے منٹ بعد روک دوں؟"
        case .fontDirection: return "بڑا کروں یا چھوٹا؟"
        case .juzzNumber: return "کون سا پارہ؟ 1 سے 30 تک۔"
        case .surahToOpen: return "کون سی سورہ کھولوں؟"
        case .ayahToOpen: return "کون سی آیت کھولوں؟"
        case .languageToUse: return "کون سی زبان؟"
        case .reciterToChange: return "کون سا قاری؟"
        }
    case .english:
        switch prompt {
        case .surahToPlay: return "Which surah should I play?"
        case .ayahToStart: return "Which ayah should I start from?"
        case .reciterToUse: return "Which reciter should I use?"
        case .modeToUse: return "Which recitation mode should I use?"
        case .sleepMinutes: return "After how many minutes should I stop?"
        case .fontDirection: return "Bigger or smaller?"
        case .juzzNumber: return "Which Juzz, 1 to 30?"
        case .surahToOpen: return "Which surah should I open?"
        case .ayahToOpen: return "Which ayah should I open?"
        case .languageToUse: return "Which language?"
        case .reciterToChange: return "Which reciter?"
        }
    case .hindi:
        switch prompt {
        case .surahToPlay: return "कौन सा सूरा चलाऊँ?"
        case .ayahToStart: return "किस आयत से शुरू करूँ?"
        case .reciterToUse: return "कौन सा क़ारी इस्तेमाल करूँ?"
        case .modeToUse: return "तिलावत का कौन सा तरीक़ा इस्तेमाल करूँ?"
        case .sleepMinutes: return "कितने मिनट बाद रोक दूँ?"
        case .fontDirection: return "बड़ा करूँ या छोटा?"
        case .juzzNumber: return "कौन सा पारा? 1 से 30 तक।"
        case .surahToOpen: return "कौन सा सूरा खोलूँ?"
        case .ayahToOpen: return "कौन सी आयत खोलूँ?"
        case .languageToUse: return "कौन सी भाषा?"
        case .reciterToChange: return "कौन सा क़ारी?"
        }
    case .spanish:
        switch prompt {
        case .surahToPlay: return "¿Qué sura reproduzco?"
        case .ayahToStart: return "¿Desde qué aleya empiezo?"
        case .reciterToUse: return "¿Qué recitador uso?"
        case .modeToUse: return "¿Qué modo de recitación uso?"
        case .sleepMinutes: return "¿Después de cuántos minutos paro?"
        case .fontDirection: return "¿Más grande o más pequeño?"
        case .juzzNumber: return "¿Qué juz? Del 1 al 30."
        case .surahToOpen: return "¿Qué sura abro?"
        case .ayahToOpen: return "¿Qué aleya abro?"
        case .languageToUse: return "¿Qué idioma?"
        case .reciterToChange: return "¿Qué recitador?"
        }
    case .bengali:
        switch prompt {
        case .surahToPlay: return "কোন সূরা চালাব?"
        case .ayahToStart: return "কোন আয়াত থেকে শুরু করব?"
        case .reciterToUse: return "কোন কারী ব্যবহার করব?"
        case .modeToUse: return "তিলাওয়াতের কোন ধরন ব্যবহার করব?"
        case .sleepMinutes: return "কত মিনিট পরে থামাব?"
        case .fontDirection: return "বড় করব না ছোট?"
        case .juzzNumber: return "কোন জুজ? 1 থেকে 30 পর্যন্ত।"
        case .surahToOpen: return "কোন সূরা খুলব?"
        case .ayahToOpen: return "কোন আয়াত খুলব?"
        case .languageToUse: return "কোন ভাষা?"
        case .reciterToChange: return "কোন কারী?"
        }
    }
}

struct PlaySurahIntent: AppIntent {
    static var title: LocalizedStringResource = "Play Surah"
    static var description = IntentDescription("Play a surah's recitation in Al Quran.")
    static var openAppWhenRun: Bool = true

    // No default value here: in this SDK the @Parameter initializer
    // does not take a wrappedValue, so `= "Al-Baqarah"` fails with
    // "extra argument 'wrappedValue' in call" — and that broken wrapper
    // is what made every `.$surah` key path fail in the earlier runs.
    // Build 11: surah is OPTIONAL (still no default) — no \(.$surah)
    // slot in the phrases: Xcode 27.2 rejects the key path for an
    // optional parameter, so Siri prompts via requestValueDialog when
    // a surah is needed; when none is spoken ("Play the Quran", or a
    // bare "Play Ayah 5") perform() uses the last-read position
    // instead of prompting.
    @Parameter(title: "Surah", description: "Surah name or number, for example Al-Baqarah or 2", requestValueDialog: siriPromptDialog(.surahToPlay))
    var surah: String?

    /// Optional: "Play Surah Al-Baqarah ayah 228" opens Surah 2 at
    /// ayah 228. Nil = ayah 1. Clamped to the surah's ayah count in
    /// perform() — Siri asks for it only when the user says an ayah.
    @Parameter(title: "Ayah", description: "Ayah number inside the surah, for example 228", requestValueDialog: siriPromptDialog(.ayahToStart))
    var ayah: Int?

    /// Optional: "with Abdul Basit". Nil = the saved reciter.
    @Parameter(title: "Reciter", description: "Arabic reciter, for example Abdul Basit", requestValueDialog: siriPromptDialog(.reciterToUse))
    var reciter: String?

    /// Optional: "Arabic only", "Waheed Korean", "Saud Korean".
    /// Nil = the saved recitation mode.
    @Parameter(title: "Recitation mode", description: "Arabic only, Waheed Korean, or Saud Korean", requestValueDialog: siriPromptDialog(.modeToUse))
    var mode: String?

    static var parameterSummary: some ParameterSummary {
        // Plain string only — every form that names the surah parameter
        // as a key path failed in Xcode 27.2 (interpolation, explicit
        // root type, and the builder closure all hit the same key-path
        // inference wall). The shortcut itself is untouched: Siri still
        // fills the surah and perform() still opens it.
        Summary("Play Surah")
    }

    func perform() async throws -> some IntentResult {
        // Build 11 (B25/C6): no surah spoken at all ("Play the Quran",
        // or a bare "Play Ayah 5" that filled only the ayah slot) means
        // the last-read position, with no prompt; "the Quran" said as
        // the surah value means the same. A bare ayah, or a surah named
        // with an ayah ("Surah Al-Baqarah ayah 228"), is split by
        // parseAyahCommand. Relative words go through
        // resolveSurahNumber, where an explicit number beats "again".
        let defaults = UserDefaults.standard
        // M-I5: a stale siri_action from an earlier command (e.g.
        // stop_playback) must not fire alongside this surah request.
        // This intent sets no siri_action of its own.
        defaults.removeObject(forKey: "siri_action")
        let lowerSurah = (surah ?? "").lowercased()
        let lastSurah = Self.lastReadSurah()
        let lastAyah = Self.lastReadAyah()
        let number: Int
        var resolvedAyah: Int? = ayah
        // M-I7: true when the spoken surah value actually named a
        // surah (or legitimately fell back to the last-read position);
        // false means resolveSurah would have silently fallen back to
        // Surah 1, so nothing is stored and Siri says so.
        var surahMatched = true
        if surah == nil {
            number = lastSurah
            if resolvedAyah == nil { resolvedAyah = lastAyah }
        } else if lowerSurah.contains("quran") {
            number = lastSurah
            // M-I4: an explicit ayah ("Play the Quran, ayah 5") wins
            // over the last-read ayah, as in the other branches.
            if resolvedAyah == nil { resolvedAyah = lastAyah }
        } else if lowerSurah.contains("ayah") || lowerSurah.contains("ayat") || lowerSurah.contains("verse") {
            if let parsed = Self.parseAyahCommand(from: surah ?? "") {
                number = parsed.surah
                if resolvedAyah == nil { resolvedAyah = parsed.ayah }
            } else {
                number = Self.resolveSurahNumber(from: surah ?? "")
                surahMatched = Self.surahInputMatched(surah ?? "")
            }
        } else {
            number = Self.resolveSurahNumber(from: surah ?? "")
            surahMatched = Self.surahInputMatched(surah ?? "")
        }
        // M-I7: unmatched input is answered with a dialog, not a
        // silent Surah 1. (Every return here is .result(dialog:) —
        // the opaque 'some IntentResult' needs one type per return.)
        if !surahMatched {
            return .result(dialog: Self.surahNotFoundDialog())
        }
        defaults.set(number, forKey: "siri_requested_surah")
        if let resolvedAyah {
            let count = SurahCatalog.surah(number: number)?.ayahCount ?? 1
            defaults.set(min(max(resolvedAyah, 1), count), forKey: "siri_requested_ayah")
        }
        // Build 8 — the Siri path must actually PLAY, not just open.
        defaults.set(true, forKey: "siri_autoplay")
        // Build 11 cold-audit fix (M-I5 residual): when this request
        // names no mode/reciter, a previous PlaySurah's stored mode/
        // reciter must not leak into it — clear the keys, as OpenSurah
        // already does for its own requests.
        if let mode = Self.resolveMode(from: mode) {
            defaults.set(mode.rawValue, forKey: "siri_recitation_mode")
        } else {
            defaults.removeObject(forKey: "siri_recitation_mode")
        }
        if let reciter = Self.resolveReciter(from: reciter) {
            defaults.set(reciter.rawValue, forKey: "siri_reciter")
        } else {
            defaults.removeObject(forKey: "siri_reciter")
        }
        return .result(dialog: Self.playingSurahDialog(surah: number))
    }

    /// "2", "Surah 2", "Al-Baqarah" -> 2. Falls back to 1 (Al-Fatihah)
    /// when nothing matches. Callers that must tell a miss from a
    /// match (M-I7) use matchedSurahNumber(_:) instead.
    static func resolveSurah(from input: String) -> Int {
        matchedSurahNumber(from: input) ?? 1
    }

    /// The surah number a spoken value names, or nil when it names
    /// none — so callers can tell "no match" from Surah 1 (M-I7).
    /// Matching is ranked exact > prefix > contains, and the
    /// substring fallbacks need an input of at least 4 characters and
    /// a unique winner (M-I8): "nas" is a substring of both An-Nasr
    /// and An-Nas, so it must not silently pick catalog order.
    /// Normalisation (B22) is unchanged.
    static func matchedSurahNumber(from input: String) -> Int? {
        let cleaned = cleanedSurahInput(input)
        if let n = Int(Self.westernDigits(cleaned)), (1...114).contains(n) { return n }
        // "2nd", "3rd", "1st" → 2, 3, 1.
        for suffix in ["st", "nd", "rd", "th"] {
            if cleaned.hasSuffix(suffix) {
                let digits = String(cleaned.dropLast(suffix.count))
                if let n = Int(digits), (1...114).contains(n) { return n }
                break
            }
        }
        if let n = Self.numberWord(cleaned), (1...114).contains(n) { return n }
        // Build 11 (B22): compare normalised names — hyphens,
        // apostrophes and spaces stripped on both sides — so "al
        // baqarah", "ali imran", "an nisa", "al baqara" and "al maidah"
        // match instead of falling back to Surah 1.
        let normalizedCleaned = normalizedName(cleaned)
        if normalizedCleaned.isEmpty { return nil }
        for info in SurahCatalog.allSurahs {
            if normalizedName(info.transliteratedName) == normalizedCleaned { return info.number }
        }
        if normalizedCleaned.count >= 4 {
            var prefixMatches: [Int] = []
            var containsMatches: [Int] = []
            for info in SurahCatalog.allSurahs {
                let name = normalizedName(info.transliteratedName)
                if name.hasPrefix(normalizedCleaned) {
                    prefixMatches.append(info.number)
                } else if name.contains(normalizedCleaned) || normalizedCleaned.contains(name) {
                    containsMatches.append(info.number)
                }
            }
            if prefixMatches.count == 1 { return prefixMatches[0] }
            if prefixMatches.isEmpty, containsMatches.count == 1 { return containsMatches[0] }
        }
        return nil
    }

    /// True when a spoken surah value names a surah at all — digits,
    /// a number word, an ordinal, or a catalog name — or is a relative
    /// word ("next"/"previous"/"again") or "the Quran", which resolve
    /// against the last-read position. False when the value matched
    /// nothing, so perform() must not store Surah 1 as if it were
    /// requested (M-I7).
    static func surahInputMatched(_ input: String) -> Bool {
        let lower = input.lowercased()
        if lower.contains("next") || lower.contains("previous") || lower.contains("prev")
            || lower.contains("again") || lower.contains("quran") { return true }
        return matchedSurahNumber(from: input) != nil
    }

    /// The shared cleaning for a spoken surah value: strip the surah /
    /// chapter / ayah words in all six languages, then drop command
    /// words Siri may leave in the value ("play surah 2" -> "2").
    /// Surah names and number words never contain these fillers.
    static func cleanedSurahInput(_ input: String) -> String {
        let stripped = input.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "surah", with: "")
            .replacingOccurrences(of: "sura", with: "")
            .replacingOccurrences(of: "chapter", with: "")
            .replacingOccurrences(of: "verse", with: "")
            .replacingOccurrences(of: "ayah", with: "")
            .replacingOccurrences(of: "ayat", with: "")
            .replacingOccurrences(of: "سورہ", with: "")
            .replacingOccurrences(of: "آیت", with: "")
            .replacingOccurrences(of: "آیات", with: "")
            .replacingOccurrences(of: "수라", with: "")
            .replacingOccurrences(of: "아야", with: "")
            .replacingOccurrences(of: "구절", with: "")
            .replacingOccurrences(of: "장", with: "")
            .replacingOccurrences(of: "सूरा", with: "")
            .replacingOccurrences(of: "आयत", with: "")
            .replacingOccurrences(of: "সূরা", with: "")
            .replacingOccurrences(of: "আয়াত", with: "")
            .replacingOccurrences(of: "aleya", with: "")
            .replacingOccurrences(of: "verso", with: "")
            .replacingOccurrences(of: "번째", with: "")
            .replacingOccurrences(of: "번", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let fillers: Set<String> = ["play", "the", "a", "an", "to", "go", "open", "listen", "recite", "read", "show", "take", "me", "jump", "from", "put", "on", "start", "please", "and", "again", "next", "previous", "prev"]
        return stripped.split(separator: " ").filter { !fillers.contains(String($0)) }.joined(separator: " ")
    }

    /// Lowercase with hyphens, apostrophes (straight and curly) and
    /// spaces removed, for surah-name matching (B22).
    static func normalizedName(_ s: String) -> String {
        s.lowercased()
            .replacingOccurrences(of: "-", with: "")
            .replacingOccurrences(of: "'", with: "")
            .replacingOccurrences(of: "’", with: "")
            .replacingOccurrences(of: "‘", with: "")
            .replacingOccurrences(of: " ", with: "")
    }

    /// Last-read position (AppSettings "last_surah" / "last_ayah" in
    /// UserDefaults); 1 / 1 when nothing was ever read.
    static func lastReadSurah() -> Int {
        // M-I10: a corrupt stored value above 114 must not propagate.
        min(max(1, UserDefaults.standard.integer(forKey: "last_surah")), 114)
    }

    static func lastReadAyah() -> Int {
        // M-I10: clamp to the longest surah (Al-Baqarah, 286 ayahs).
        min(max(1, UserDefaults.standard.integer(forKey: "last_ayah")), 286)
    }

    /// "next" / "previous" / "again" are relative to the last-read
    /// surah; anything else goes through resolveSurah. Build 11 (C6):
    /// an explicit number in the command beats "again" ("play surah 2
    /// again" plays Surah 2, not the last-read surah). Shared with
    /// OpenSurahIntent (C8).
    static func resolveSurahNumber(from input: String) -> Int {
        let lower = input.lowercased()
        let last = lastReadSurah()
        if lower.contains("next") {
            // m-I2: an explicit number beats the relative word here
            // too ("play surah 5 next" plays Surah 5).
            if let n = explicitSurahNumber(in: input) { return n }
            return min(114, last + 1)
        }
        if lower.contains("previous") || lower.contains("prev") {
            if let n = explicitSurahNumber(in: input) { return n }
            return max(1, last - 1)
        }
        if lower.contains("again") {
            if let n = explicitSurahNumber(in: input) { return n }
            return max(1, last)
        }
        return resolveSurah(from: input)
    }

    /// The surah number explicitly named in a command, if any — digits,
    /// a number word, an ordinal suffix, or a surah name — after
    /// relative words are set aside. Nil when the command names no
    /// surah ("play surah again"). Shares matchedSurahNumber(_:) with
    /// resolveSurah (m-I2, M-I8), so the ordinal-suffix strip and the
    /// ranked name match apply here too.
    static func explicitSurahNumber(in input: String) -> Int? {
        matchedSurahNumber(from: input)
    }

    /// Split a command that names an ayah: "Ayah 5" -> (last-read
    /// surah, 5); "Surah Al-Baqarah ayah 228" -> (2, 228). Nil when no
    /// ayah number can be read after the ayah / ayat / verse word.
    static func parseAyahCommand(from input: String) -> (surah: Int, ayah: Int)? {
        let lower = input.lowercased()
        var keywordRange: Range<String.Index>?
        for word in ["ayat", "ayah", "verse"] {
            if let range = lower.range(of: word) { keywordRange = range; break }
        }
        guard let range = keywordRange else { return nil }
        let after = String(lower[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
        let ayah: Int?
        if let n = numberWord(after) {
            ayah = n
        } else {
            let first = after.split(separator: " ").first.map(String.init) ?? ""
            if let n = Int(westernDigits(first)) { ayah = n } else { ayah = numberWord(first) }
        }
        guard let ayah, (1...286).contains(ayah) else { return nil }
        let before = String(lower[..<range.lowerBound])
        // M-I7: the part before the ayah word must name a surah (or be
        // empty / "the Quran", meaning the last-read surah). Without
        // this, "Surah [unrecognised] ayah 5" silently fell back to
        // Surah 1 via resolveSurah(_:); nil here lets the caller
        // answer with a dialog instead.
        let cleanedBefore = cleanedSurahInput(before)
        if cleanedBefore.isEmpty || cleanedBefore.contains("quran") { return (lastReadSurah(), ayah) }
        guard surahInputMatched(before) else { return nil }
        return (resolveSurah(from: before), ayah)
    }


    /// Number words → surah number. Siri passes the word ("two"), not
    /// the digit, when the tester says the number as a word — without
    /// this, every word-number fell back to Surah 1 (tester video
    /// 2026-12-08: "play surah two" played Al-Fatiha).
    private static func numberWord(_ s: String) -> Int? {
        if let n = numberWords[s] { return n }
        if let n = englishNumberWord(s) { return n }
        if let n = ordinalNumberWord(s) { return n }
        if let n = spanishNumberWord(s) { return n }
        if let n = koreanNumberWord(s) { return n }
        if let n = urduNumberWord(s) { return n }
        if let n = hindiNumberWord(s) { return n }
        return bengaliNumberWord(s)
    }

    /// 1–10 in Korean (Sino-Korean and native), Urdu, Hindi, Bengali
    /// and Spanish.
    private static let numberWords: [String: Int] = [
        "일": 1, "이": 2, "삼": 3, "사": 4, "오": 5, "육": 6, "칠": 7, "팔": 8, "구": 9, "십": 10,
        "하나": 1, "둘": 2, "셋": 3, "넷": 4, "다섯": 5, "여섯": 6, "일곱": 7, "여덟": 8, "아홉": 9, "열": 10,
        "ایک": 1, "دو": 2, "تین": 3, "چار": 4, "پانچ": 5, "چھ": 6, "سات": 7, "آٹھ": 8, "نو": 9, "دس": 10,
        "एक": 1, "दो": 2, "तीन": 3, "चार": 4, "पाँच": 5, "छह": 6, "सात": 7, "आठ": 8, "नौ": 9, "दस": 10,
        "এক": 1, "দুই": 2, "তিন": 3, "চার": 4, "পাঁচ": 5, "ছয়": 6, "সাত": 7, "আট": 8, "নয়": 9, "দশ": 10,
        "uno": 1, "dos": 2, "tres": 3, "cuatro": 4, "cinco": 5, "seis": 6, "siete": 7, "ocho": 8, "nueve": 9, "diez": 10
    ]

    /// English number words, one to one hundred fourteen.
    private static func englishNumberWord(_ s: String) -> Int? {
        let ones = ["one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10, "eleven": 11, "twelve": 12, "thirteen": 13, "fourteen": 14, "fifteen": 15, "sixteen": 16, "seventeen": 17, "eighteen": 18, "nineteen": 19]
        let tens = ["twenty": 20, "thirty": 30, "forty": 40, "fifty": 50, "sixty": 60, "seventy": 70, "eighty": 80, "ninety": 90]
        var current = 0
        var sawWord = false
        for part in s.split(separator: " ") {
            let w = String(part)
            if let v = ones[w] { current += v; sawWord = true }
            else if let v = tens[w] { current += v; sawWord = true }
            else if w == "hundred" { current = (current == 0 ? 1 : current) * 100; sawWord = true }
            else if w == "and" || w == "the" { continue }
            else { return nil }
        }
        return sawWord && current > 0 ? current : nil
    }


    /// Ordinal words: "second" → 2, "twenty first" → 21,
    /// "one hundred fourteenth" → 114. Needed for "play the second
    /// surah" — Siri passes "second" (or "the second surah") as the
    /// surah value, and without this it fell back to Surah 1.
    private static func ordinalNumberWord(_ s: String) -> Int? {
        let ones = ["first": 1, "second": 2, "third": 3, "fourth": 4, "fifth": 5, "sixth": 6, "seventh": 7, "eighth": 8, "ninth": 9, "tenth": 10, "eleventh": 11, "twelfth": 12, "thirteenth": 13, "fourteenth": 14, "fifteenth": 15, "sixteenth": 16, "seventeenth": 17, "eighteenth": 18, "nineteenth": 19]
        let tens = ["twentieth": 20, "thirtieth": 30, "fortieth": 40, "fiftieth": 50, "sixtieth": 60, "seventieth": 70, "eightieth": 80, "ninetieth": 90]
        let tensCardinal = ["twenty": 20, "thirty": 30, "forty": 40, "fifty": 50, "sixty": 60, "seventy": 70, "eighty": 80, "ninety": 90]
        let onesCardinal = ["one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9]
        var current = 0
        var sawWord = false
        for part in s.split(separator: " ") {
            let w = String(part)
            if let v = ones[w] { current += v; sawWord = true }
            else if let v = tens[w] { current += v; sawWord = true }
            else if let v = tensCardinal[w] { current += v; sawWord = true }
            else if let v = onesCardinal[w] { current += v; sawWord = true }
            else if w == "hundred" || w == "hundredth" { current = (current == 0 ? 1 : current) * 100; sawWord = true }
            else if w == "and" || w == "the" { continue }
            else { return nil }
        }
        return sawWord && current > 0 ? current : nil
    }


    /// Non-Western digits → Western: Urdu/Arabic ۰-۹ and ٠-٩, Hindi ०-९,
    /// Bengali ০-৯. Siri in those languages passes the number in the
    /// local digits ("سورہ ۲"), which Int() cannot read.
    private static func westernDigits(_ s: String) -> String {
        let map: [Character: Character] = [
            "٠": "0", "١": "1", "٢": "2", "٣": "3", "٤": "4", "٥": "5", "٦": "6", "٧": "7", "٨": "8", "٩": "9",
            "۰": "0", "۱": "1", "۲": "2", "۳": "3", "۴": "4", "۵": "5", "۶": "6", "۷": "7", "۸": "8", "۹": "9",
            "०": "0", "१": "1", "२": "2", "३": "3", "४": "4", "५": "5", "६": "6", "७": "7", "८": "8", "९": "9",
            "০": "0", "১": "1", "২": "2", "৩": "3", "৪": "4", "৫": "5", "৬": "6", "৭": "7", "৮": "8", "৯": "9"
        ]
        return String(s.map { map[$0] ?? $0 })
    }


    /// Spanish number words, uno to ciento catorce.
    private static func spanishNumberWord(_ s: String) -> Int? {
        let ones = ["uno": 1, "dos": 2, "tres": 3, "cuatro": 4, "cinco": 5, "seis": 6, "siete": 7, "ocho": 8, "nueve": 9, "diez": 10, "once": 11, "doce": 12, "trece": 13, "catorce": 14, "quince": 15, "dieciséis": 16, "diecisiete": 17, "dieciocho": 18, "diecinueve": 19]
        let veinti = ["veintiuno": 21, "veintidós": 22, "veintitrés": 23, "veinticuatro": 24, "veinticinco": 25, "veintiséis": 26, "veintisiete": 27, "veintiocho": 28, "veintinueve": 29]
        let tens = ["veinte": 20, "treinta": 30, "cuarenta": 40, "cincuenta": 50, "sesenta": 60, "setenta": 70, "ochenta": 80, "noventa": 90]
        var current = 0
        var sawWord = false
        for part in s.split(separator: " ") {
            let w = String(part)
            if let v = ones[w] { current += v; sawWord = true }
            else if let v = veinti[w] { current += v; sawWord = true }
            else if let v = tens[w] { current += v; sawWord = true }
            else if w == "ciento" || w == "cien" { current = (current == 0 ? 1 : current) * 100; sawWord = true }
            else if w == "y" { continue }
            else { return nil }
        }
        return sawWord && current > 0 ? current : nil
    }

    /// Korean number words: Sino-Korean (일, 이십이, 백십사) and native
    /// (둘, 스물둘, 서른셋), up to 114.
    private static func koreanNumberWord(_ s: String) -> Int? {
        if let n = sinoKoreanNumber(s) { return n }
        return nativeKoreanNumber(s)
    }

    /// Sino-Korean, read character by character: 이십이 → 22, 백십사 → 114.
    private static func sinoKoreanNumber(_ s: String) -> Int? {
        let digits: [Character: Int] = ["일": 1, "이": 2, "삼": 3, "사": 4, "오": 5, "육": 6, "칠": 7, "팔": 8, "구": 9]
        var result = 0
        var pending = 0
        var saw = false
        for c in s {
            if let d = digits[c] { pending = d; saw = true }
            else if c == "십" { result += (pending == 0 ? 1 : pending) * 10; pending = 0; saw = true }
            else if c == "백" { result += (pending == 0 ? 1 : pending) * 100; pending = 0; saw = true }
            else if c == " " { continue }
            else { return nil }
        }
        result += pending
        return saw && result > 0 ? result : nil
    }

    /// Native Korean: 열하나 → 11, 스물둘 → 22, 쉰 → 50.
    private static func nativeKoreanNumber(_ s: String) -> Int? {
        let tens: [(String, Int)] = [("스물", 20), ("서른", 30), ("마흔", 40), ("쉰", 50), ("예순", 60), ("일흔", 70), ("여든", 80), ("아흔", 90), ("열", 10)]
        let ones = ["하나": 1, "둘": 2, "셋": 3, "넷": 4, "다섯": 5, "여섯": 6, "일곱": 7, "여덟": 8, "아홉": 9]
        let w = s.replacingOccurrences(of: " ", with: "")
        for (prefix, value) in tens {
            if w == prefix { return value }
            if w.hasPrefix(prefix) {
                let rest = String(w.dropFirst(prefix.count))
                if let v = ones[rest] { return value + v }
                return nil
            }
        }
        return nil
    }

    /// Urdu number words, 1-114 (Build 11, B23 - previously only 1-10
    /// existed, in numberWords). 101-114 use the same prefix rule as
    /// Hindi / Bengali: the "one hundred" prefix plus ones.
    private static func urduNumberWord(_ s: String) -> Int? {
        if let n = urduWords[s] { return n }
        if s == "ایک سو" || s == "سو" { return 100 }
        for prefix in ["ایک سو ", "سو "] {
            if s.hasPrefix(prefix) {
                let rest = String(s.dropFirst(prefix.count))
                if rest.isEmpty { return 100 }
                if let n = urduWords[rest] { return 100 + n }
                if let n = numberWords[rest] { return 100 + n }
                return nil
            }
        }
        return nil
    }

    private static let urduWords: [String: Int] = [
        "ایک": 1, "دو": 2, "تین": 3, "چار": 4, "پانچ": 5, "چھ": 6, "سات": 7, "آٹھ": 8, "نو": 9, "دس": 10,
        "گیارہ": 11, "بارہ": 12, "تیرہ": 13, "چودہ": 14, "پندرہ": 15, "سولہ": 16, "سترہ": 17, "اٹھارہ": 18, "انیس": 19, "بیس": 20,
        "اکیس": 21, "بائیس": 22, "تیئیس": 23, "چوبیس": 24, "پچیس": 25, "چھبیس": 26, "ستائیس": 27, "اٹھائیس": 28, "انتیس": 29, "تیس": 30,
        "اکتیس": 31, "بتیس": 32, "تینتیس": 33, "چونتیس": 34, "پینتیس": 35, "چھتیس": 36, "سینتیس": 37, "اڑتیس": 38, "انتالیس": 39, "چالیس": 40,
        "اکتالیس": 41, "بیالیس": 42, "تینتالیس": 43, "چوالیس": 44, "پینتالیس": 45, "چھیالیس": 46, "سینتالیس": 47, "اڑتالیس": 48, "انچاس": 49, "پچاس": 50,
        "اکیاون": 51, "باون": 52, "ترپن": 53, "چون": 54, "پچپن": 55, "چھپن": 56, "ستاون": 57, "اٹھاون": 58, "انسٹھ": 59, "ساٹھ": 60,
        "اکسٹھ": 61, "باسٹھ": 62, "تریسٹھ": 63, "چونسٹھ": 64, "پینسٹھ": 65, "چھیاسٹھ": 66, "ستاسٹھ": 67, "اٹھاسٹھ": 68, "انھتر": 69, "ستر": 70,
        "اکہتر": 71, "بہتر": 72, "تہتر": 73, "چوہتر": 74, "پچہتر": 75, "چھہتر": 76, "ستتر": 77, "اٹھہتر": 78, "اناسی": 79, "اسی": 80,
        "اکیاسی": 81, "بیاسی": 82, "تیراسی": 83, "چوراسی": 84, "پچاسی": 85, "چھیاسی": 86, "ستاسی": 87, "اٹھاسی": 88, "نواسی": 89, "نوے": 90,
        "اکیانوے": 91, "بانوے": 92, "ترانوے": 93, "چورانوے": 94, "پچانوے": 95, "چھیانوے": 96, "ستانوے": 97, "اٹھانوے": 98, "ننانوے": 99, "سو": 100
    ]

    /// Hindi number words, 1–114 (Build 11, B24: 1–10 live here too,
    /// so "एक सौ एक" -> 101 resolves).
    private static func hindiNumberWord(_ s: String) -> Int? {
        if let n = hindiWords[s] { return n }
        // Build 11 (B24): "एक सौ" with no trailing space is 100 too.
        if s == "एक सौ" || s == "सौ" { return 100 }
        for prefix in ["एक सौ ", "सौ "] {
            if s.hasPrefix(prefix) {
                let rest = String(s.dropFirst(prefix.count))
                if rest.isEmpty { return 100 }
                if let n = hindiWords[rest] { return 100 + n }
                return nil
            }
        }
        return nil
    }

    private static let hindiWords: [String: Int] = [
        "एक": 1, "दो": 2, "तीन": 3, "चार": 4, "पाँच": 5, "छह": 6, "सात": 7, "आठ": 8, "नौ": 9, "दस": 10,
        "ग्यारह": 11, "बारह": 12, "तेरह": 13, "चौदह": 14, "पंद्रह": 15, "सोलह": 16, "सत्रह": 17, "अठारह": 18, "उन्नीस": 19, "बीस": 20,
        "इक्कीस": 21, "बाईस": 22, "तेईस": 23, "चौबीस": 24, "पच्चीस": 25, "छब्बीस": 26, "सत्ताईस": 27, "अट्ठाईस": 28, "उनतीस": 29, "तीस": 30,
        "इकतीस": 31, "बत्तीस": 32, "तैंतीस": 33, "चौंतीस": 34, "पैंतीस": 35, "छत्तीस": 36, "सैंतीस": 37, "अड़तीस": 38, "उनतालीस": 39, "चालीस": 40,
        "इकतालीस": 41, "बयालीस": 42, "तैंतालीस": 43, "चौवालीस": 44, "पैंतालीस": 45, "छियालीस": 46, "सैंतालीस": 47, "अड़तालीस": 48, "उनचास": 49, "पचास": 50,
        "इक्यावन": 51, "बावन": 52, "तिरपन": 53, "चौवन": 54, "पचपन": 55, "छप्पन": 56, "सत्तावन": 57, "अट्ठावन": 58, "उनसठ": 59, "साठ": 60,
        "इकसठ": 61, "बासठ": 62, "तिरसठ": 63, "चौंसठ": 64, "पैंसठ": 65, "छियासठ": 66, "सड़सठ": 67, "अड़सठ": 68, "उनहत्तर": 69, "सत्तर": 70,
        "इकहत्तर": 71, "बहत्तर": 72, "तिहत्तर": 73, "चौहत्तर": 74, "पचहत्तर": 75, "छिहत्तर": 76, "सतहत्तर": 77, "अठहत्तर": 78, "उनासी": 79, "अस्सी": 80,
        "इक्यासी": 81, "बयासी": 82, "तिरासी": 83, "चौरासी": 84, "पचासी": 85, "छियासी": 86, "सतासी": 87, "अठासी": 88, "नवासी": 89, "नब्बे": 90,
        "इक्यानबे": 91, "बानबे": 92, "तिरानबे": 93, "चौरानबे": 94, "पचानबे": 95, "छियानबे": 96, "सत्तानबे": 97, "अट्ठानबे": 98, "निन्यानबे": 99, "सौ": 100
    ]

    /// Bengali number words, 1–114 (Build 11, B24: 1–10 live here too,
    /// so the 101–114 rest lookup resolves).
    private static func bengaliNumberWord(_ s: String) -> Int? {
        if let n = bengaliWords[s] { return n }
        // Build 11 (B24): "একশত" with no trailing space is 100 too.
        if s == "একশত" || s == "শত" { return 100 }
        for prefix in ["একশত ", "শত "] {
            if s.hasPrefix(prefix) {
                let rest = String(s.dropFirst(prefix.count))
                if rest.isEmpty { return 100 }
                if let n = bengaliWords[rest] { return 100 + n }
                return nil
            }
        }
        return nil
    }

    private static let bengaliWords: [String: Int] = [
        "এক": 1, "দুই": 2, "তিন": 3, "চার": 4, "পাঁচ": 5, "ছয়": 6, "সাত": 7, "আট": 8, "নয়": 9, "দশ": 10,
        "এগারো": 11, "বারো": 12, "তেরো": 13, "চৌদ্দ": 14, "পনেরো": 15, "ষোলো": 16, "সতেরো": 17, "আঠারো": 18, "ঊনিশ": 19, "বিশ": 20,
        "একুশ": 21, "বাইশ": 22, "তেইশ": 23, "চব্বিশ": 24, "পঁচিশ": 25, "ছাব্বিশ": 26, "সাতাশ": 27, "আটাশ": 28, "ঊনত্রিশ": 29, "ত্রিশ": 30,
        "একত্রিশ": 31, "বত্রিশ": 32, "তেত্রিশ": 33, "চৌত্রিশ": 34, "পঁয়ত্রিশ": 35, "ছত্রিশ": 36, "সাঁইত্রিশ": 37, "আটত্রিশ": 38, "ঊনচল্লিশ": 39, "চল্লিশ": 40,
        "একচল্লিশ": 41, "বিয়াল্লিশ": 42, "তেতাল্লিশ": 43, "চুয়াল্লিশ": 44, "পঁয়তাল্লিশ": 45, "ছেচল্লিশ": 46, "সাতচল্লিশ": 47, "আটচল্লিশ": 48, "ঊনপঞ্চাশ": 49, "পঞ্চাশ": 50,
        "একান্ন": 51, "বায়ান্ন": 52, "তিপ্পান্ন": 53, "চুয়ান্ন": 54, "পঞ্চান্ন": 55, "ছাপ্পান্ন": 56, "সাতান্ন": 57, "আটান্ন": 58, "ঊনষাট": 59, "ষাট": 60,
        "একষট্টি": 61, "বাষট্টি": 62, "তেষট্টি": 63, "চৌষট্টি": 64, "পঁয়ষট্টি": 65, "ছেষট্টি": 66, "সাতষট্টি": 67, "আটষট্টি": 68, "ঊনসত্তর": 69, "সত্তর": 70,
        "একাত্তর": 71, "বাহাত্তর": 72, "তিয়াত্তর": 73, "চুয়াত্তর": 74, "পঁচাত্তর": 75, "ছিয়াত্তর": 76, "সাতাত্তর": 77, "আটাত্তর": 78, "ঊনআশি": 79, "আশি": 80,
        "একাশি": 81, "বিরাশি": 82, "তিরাশি": 83, "চুরাশি": 84, "পঁচাশি": 85, "ছিয়াশি": 86, "সাতাশি": 87, "আটাশি": 88, "ঊননব্বই": 89, "নব্বই": 90,
        "একানব্বই": 91, "বিরানব্বই": 92, "তিরানব্বই": 93, "চুরানব্বই": 94, "পঁচানব্বই": 95, "ছিয়ানব্বই": 96, "সাতানব্বই": 97, "আটানব্বই": 98, "নিরানব্বই": 99, "একশত": 100
    ]

    /// "Abdul Basit" -> .abdulBasit, "Afasy" -> .afasy, "Saud" -> .saud,
    /// "Shatri" -> .shatri. Nil when nothing recognisable was said.
    static func resolveReciter(from input: String?) -> QuranReciter? {
        guard let input else { return nil }
        let s = input.lowercased()
        if s.contains("mujawwad") { return .abdulBasitMujawwad }
        if s.contains("husary") { return .husary }
        if s.contains("sudais") { return .sudais }
        if s.contains("muaiqly") { return .muaiqly }
        if s.contains("ghamdi") || s.contains("ghamadi") { return .ghamdi }
        if s.contains("rifai") { return .rifai }
        if s.contains("dosari") || s.contains("dussary") || s.contains("dossary") { return .dosari }
        if s.contains("basit") { return .abdulBasit }
        if s.contains("afasy") || s.contains("mishari") || s.contains("mishary") { return .afasy }
        if s.contains("saud") || s.contains("shuraim") { return .saud }
        if s.contains("noreen") || s.contains("siddiq") { return .noreenSiddiq }
        if s.contains("shatri") { return .shatri }
        return nil
    }

    /// "Waheed Korean" -> .aswatFullSurah, "Saud Korean" ->
    /// .saudAlShuraimFullSurah, "Arabic only" -> .arabicVerseSync,
    /// "Shatri Korean" -> .shatriKoreanVerseSync. "Saud" on its own is
    /// a reciter, not a mode — it is handled by resolveReciter, so it
    /// is deliberately NOT matched here. Nil = saved mode.
    static func resolveMode(from input: String?) -> RecitationMode? {
        guard let input else { return nil }
        let s = input.lowercased()
        if s.contains("waheed") { return .aswatFullSurah }
        if s.contains("saud") && s.contains("korean") { return .saudAlShuraimFullSurah }
        if s.contains("shatri") && s.contains("korean") { return .shatriKoreanVerseSync }
        // m-I3: bare "Arabic" with any extra word ("Arabic and
        // translation") is still Arabic-only; checked before the
        // generic "translation"/"korean" branches below, as before.
        if s.contains("arabic") { return .arabicVerseSync }
        // Build 11 (C7): "translation only" is a real mode for Korean —
        // the Korean-only paired mode when the interface is Korean,
        // bilingual otherwise. Checked before the generic "translation"
        // match below, which would send it to bilingual in all cases.
        if s.contains("translation only") || s.contains("only translation") {
            return siriInterfaceLanguage() == .korean ? .koreanVerseSync : .bilingualVerseSync
        }
        if s.contains("korean") { return .koreanVerseSync }
        if s.contains("translation") || s.contains("bilingual") { return .bilingualVerseSync }
        return nil
    }

    /// Build 11 cold-audit fix (M-I7, m-I1): the spoken dialogs for
    /// PlaySurah/OpenSurah, in the current interface language (same
    /// IntentDialog pattern as ChangeLanguageIntent). Wording is built
    /// from words already used in this file's phrases and dialogs.
    static func surahNotFoundDialog() -> IntentDialog {
        switch siriInterfaceLanguage() {
        case .korean: return "그 수라를 찾을 수 없습니다."
        case .urdu: return "وہ سورہ نہیں ملی۔"
        case .english: return "I couldn't find that surah."
        case .hindi: return "वह सूरा नहीं मिला।"
        case .spanish: return "No encontré esa sura."
        case .bengali: return "সেই সূরা পাওয়া যায়নি।"
        }
    }

    private static func playingSurahDialog(surah: Int) -> IntentDialog {
        let name = SurahCatalog.surah(number: surah)?.transliteratedName ?? ""
        switch siriInterfaceLanguage() {
        case .korean: return "수라 \(name) 재생하고 있습니다."
        case .urdu: return "سورہ \(name) چل رہی ہے۔"
        case .english: return "Playing Surah \(surah), \(name)."
        case .hindi: return "सूरा \(name) चल रहा है।"
        case .spanish: return "Reproduciendo la sura \(name)."
        case .bengali: return "সূরা \(name) চালানো হচ্ছে।"
        }
    }

    static func openingSurahDialog(surah: Int) -> IntentDialog {
        let name = SurahCatalog.surah(number: surah)?.transliteratedName ?? ""
        switch siriInterfaceLanguage() {
        case .korean: return "수라 \(name) 읽기로 열었습니다."
        case .urdu: return "سورہ \(name) پڑھنے کے لیے کھول دی گئی ہے۔"
        case .english: return "Opening Surah \(surah), \(name), to read."
        case .hindi: return "सूरा \(name) पढ़ने के लिए खोल दिया गया है।"
        case .spanish: return "Abriendo la sura \(name) para leer."
        case .bengali: return "সূরা \(name) পড়ার জন্য খোলা হয়েছে।"
        }
    }
}

/// Build 8 — "Play last position": Siri returns to where reading
/// stopped (AppSettings.lastSurahNumber / lastAyahNumber, updated by
/// every ayah that appears on screen). HomeScreen opens that spot and
/// autoplays; nothing is stored beyond the existing last-read position.
struct ResumeLastPositionIntent: AppIntent {
    static var title: LocalizedStringResource = "Play Last Position"
    static var description = IntentDescription("Resume reading where you left off in Al Quran.")
    static var openAppWhenRun: Bool = true

    static var parameterSummary: some ParameterSummary {
        Summary("Play Last Position")
    }

    func perform() async throws -> some IntentResult {
        UserDefaults.standard.set("resume", forKey: "siri_action")
        return .result()
    }
}

/// Build 8 — "Sleep after ten minutes": the sleep timer itself already
/// exists (AudioService.setSleepTimer); this only arms it by voice.
/// HomeScreen applies the minutes to the existing setting and timer, so
/// the three-dots menu shows the same value as a manual change.
struct SleepTimerIntent: AppIntent {
    static var title: LocalizedStringResource = "Sleep Timer"
    static var description = IntentDescription("Stop recitation after a number of minutes in Al Quran.")
    static var openAppWhenRun: Bool = true

    @Parameter(title: "Minutes", description: "Minutes until playback stops, for example 10", requestValueDialog: siriPromptDialog(.sleepMinutes))
    var minutes: Int

    static var parameterSummary: some ParameterSummary {
        Summary("Sleep Timer")
    }

    func perform() async throws -> some IntentResult {
        let defaults = UserDefaults.standard
        defaults.set("sleep_timer", forKey: "siri_action")
        defaults.set(min(max(minutes, 1), 180), forKey: "siri_sleep_minutes")
        return .result()
    }
}

/// Build 8 — "Repeat the last ayah": opens the last-read ayah, starts
/// it playing, and sets the existing repeat scope to .oneAyah (the same
/// setting the three-dots menu changes) so the ayah repeats. The scope
/// stays as the user left it afterwards, exactly like a manual change.
struct RepeatLastAyahIntent: AppIntent {
    static var title: LocalizedStringResource = "Repeat Last Ayah"
    static var description = IntentDescription("Repeat the last-read ayah in Al Quran.")
    static var openAppWhenRun: Bool = true

    static var parameterSummary: some ParameterSummary {
        Summary("Repeat Last Ayah")
    }

    func perform() async throws -> some IntentResult {
        UserDefaults.standard.set("repeat_last_ayah", forKey: "siri_action")
        return .result()
    }
}

/// Build 8 — "Make the font bigger" while reading: bumps the Arabic
/// font by 2pt and the current interface language's translation font by
/// 1pt (same sizes and limits as the reader settings sliders). The
/// optional direction is "smaller" when the user says so; anything else
/// (including Siri leaving it empty) means bigger.
struct AdjustFontSizeIntent: AppIntent {
    static var title: LocalizedStringResource = "Adjust Font Size"
    static var description = IntentDescription("Make the reading font bigger or smaller in Al Quran.")
    static var openAppWhenRun: Bool = true

    @Parameter(title: "Direction", description: "Bigger or smaller", requestValueDialog: siriPromptDialog(.fontDirection))
    var direction: String?

    static var parameterSummary: some ParameterSummary {
        Summary("Adjust Font Size")
    }

    func perform() async throws -> some IntentResult {
        let defaults = UserDefaults.standard
        defaults.set("font_size", forKey: "siri_action")
        // M-I11: "smaller" in all six languages (and English
        // "reduce"/"down"/"shrink"); anything else means bigger.
        let direction = direction?.lowercased() ?? ""
        let smallerWords = ["small", "decrease", "reduce", "down", "shrink", "작게", "چھوٹا", "छोटा", "ছোট", "más pequeño"]
        let smaller = smallerWords.contains { direction.contains($0) }
        defaults.set(smaller ? "smaller" : "bigger", forKey: "siri_font_direction")
        return .result()
    }
}

/// Build 8 — "Bookmark this ayah": bookmarks the ayah that is playing,
/// or the last-read ayah when nothing is playing. HomeScreen fetches
/// the Arabic text for the bookmark (the reader's ayah list is not
/// visible from HomeScreen); a failed fetch still saves the reference
/// with an empty text rather than dropping the bookmark.
struct BookmarkCurrentAyahIntent: AppIntent {
    static var title: LocalizedStringResource = "Bookmark This Ayah"
    static var description = IntentDescription("Bookmark the ayah you are reading in Al Quran.")
    static var openAppWhenRun: Bool = true

    static var parameterSummary: some ParameterSummary {
        Summary("Bookmark This Ayah")
    }

    func perform() async throws -> some IntentResult {
        UserDefaults.standard.set("bookmark", forKey: "siri_action")
        return .result()
    }
}

/// Build 10 — "Stop the recitation": stops playback by voice. The stop
/// itself opens nothing new, but openAppWhenRun is true, so the app
/// does come to the foreground and then stops — this is an in-place
/// siri_action that HomeScreen applies (the old comment wrongly said
/// nothing opens at all; build 11 C1).
struct StopPlaybackIntent: AppIntent {
    static var title: LocalizedStringResource = "Stop Recitation"
    static var description = IntentDescription("Stop the recitation in Al Quran.")
    static var openAppWhenRun: Bool = true

    static var parameterSummary: some ParameterSummary {
        Summary("Stop Recitation")
    }

    func perform() async throws -> some IntentResult {
        UserDefaults.standard.set("stop_playback", forKey: "siri_action")
        return .result()
    }
}

/// Build 10 — "Next ayah" / "Previous ayah": move one ayah while
/// listening, using the same AudioService.playNext/playPrevious the
/// player bar uses. When nothing is playing, HomeScreen opens the
/// last-read ayah and plays it instead.
struct NextAyahIntent: AppIntent {
    static var title: LocalizedStringResource = "Next Ayah"
    static var description = IntentDescription("Play the next ayah in Al Quran.")
    static var openAppWhenRun: Bool = true

    static var parameterSummary: some ParameterSummary {
        Summary("Next Ayah")
    }

    func perform() async throws -> some IntentResult {
        UserDefaults.standard.set("next_ayah", forKey: "siri_action")
        return .result()
    }
}

struct PreviousAyahIntent: AppIntent {
    static var title: LocalizedStringResource = "Previous Ayah"
    static var description = IntentDescription("Play the previous ayah in Al Quran.")
    static var openAppWhenRun: Bool = true

    static var parameterSummary: some ParameterSummary {
        Summary("Previous Ayah")
    }

    func perform() async throws -> some IntentResult {
        UserDefaults.standard.set("previous_ayah", forKey: "siri_action")
        return .result()
    }
}

/// Build 10 — "Play Juzz 5": starts playing from the first ayah of the
/// Juzz (SurahCatalog.juzStart, the same table the Juzz picker uses).
/// The Juzz number is an Int parameter, so Siri converts number words
/// ("five") itself; it is clamped to 1...30.
struct PlayJuzzIntent: AppIntent {
    static var title: LocalizedStringResource = "Play Juzz"
    static var description = IntentDescription("Play a Juzz of the Quran in Al Quran.")
    static var openAppWhenRun: Bool = true

    @Parameter(title: "Juzz", description: "Juzz number, 1 to 30", requestValueDialog: siriPromptDialog(.juzzNumber))
    var juzz: Int

    static var parameterSummary: some ParameterSummary {
        Summary("Play Juzz")
    }

    /// Build 11 cold-audit fix (m-I6, m-I1): the Juzz dialogs in the
    /// current interface language (same IntentDialog pattern as
    /// ChangeLanguageIntent).
    private static func playingJuzzDialog(juzz: Int) -> IntentDialog {
        switch siriInterfaceLanguage() {
        case .korean: return "주즈 \(juzz)를 재생하고 있습니다."
        case .urdu: return "پارہ \(juzz) چل رہا ہے۔"
        case .english: return "Playing Juzz \(juzz)."
        case .hindi: return "पारा \(juzz) चल रहा है।"
        case .spanish: return "Reproduciendo el juz \(juzz)."
        case .bengali: return "জুজ \(juzz) চালানো হচ্ছে।"
        }
    }

    private static func juzzNotFoundDialog() -> IntentDialog {
        switch siriInterfaceLanguage() {
        case .korean: return "그 주즈를 찾을 수 없습니다. 1부터 30까지 말씀해 주세요."
        case .urdu: return "وہ پارہ نہیں ملا۔ براہ کرم 1 سے 30 تک کوئی پارہ کہیں۔"
        case .english: return "I couldn't find that Juzz. Please say a Juzz from 1 to 30."
        case .hindi: return "वह पारा नहीं मिला। कृपया 1 से 30 तक कोई पारा कहें।"
        case .spanish: return "No encontré ese juz. Di un juz del 1 al 30."
        case .bengali: return "সেই জুজ পাওয়া যায়নি। 1 থেকে 30 পর্যন্ত একটি জুজ বলুন।"
        }
    }

    func perform() async throws -> some IntentResult {
        // M-I5: this intent sets no siri_action of its own; clear any
        // stale one so it cannot fire alongside the Juzz request.
        UserDefaults.standard.removeObject(forKey: "siri_action")
        let number = min(max(juzz, 1), 30)
        // m-I6: the guard below is unreachable in practice (every Juzz
        // 1...30 has a start), but if it ever fires it must say so —
        // and every return here is .result(dialog:), because the
        // opaque 'some IntentResult' needs one type for every return.
        guard let start = SurahCatalog.juzStart(juz: number) else {
            return .result(dialog: Self.juzzNotFoundDialog())
        }
        let defaults = UserDefaults.standard
        defaults.set(start.surah, forKey: "siri_requested_surah")
        defaults.set(start.ayah, forKey: "siri_requested_ayah")
        defaults.set(true, forKey: "siri_autoplay")
        return .result(dialog: Self.playingJuzzDialog(juzz: number))
    }
}

/// Build 10 — "Open Surah to read": opens the surah in the reader
/// without playing, for reading. It reuses PlaySurahIntent.resolveSurah
/// (names, digits, number words, ordinals), but never sets
/// siri_autoplay, so HomeScreen opens it silent. Its phrases are kept
/// distinct from PlaySurahIntent's ("Open Surah in Al Quran" plays),
/// so Siri can tell the two apart.
struct OpenSurahIntent: AppIntent {
    static var title: LocalizedStringResource = "Open Surah to Read"
    static var description = IntentDescription("Open a surah to read without playing in Al Quran.")
    static var openAppWhenRun: Bool = true

    @Parameter(title: "Surah", description: "Surah name or number, for example 2 or Al-Baqarah", requestValueDialog: siriPromptDialog(.surahToOpen))
    var surah: String

    @Parameter(title: "Ayah", description: "Ayah number, for example 255", requestValueDialog: siriPromptDialog(.ayahToOpen))
    var ayah: Int?

    static var parameterSummary: some ParameterSummary {
        Summary("Open Surah to Read")
    }

    func perform() async throws -> some IntentResult {
        // Build 11 (C8): next / previous / again work exactly as in
        // PlaySurahIntent (resolveSurahNumber), and a surah spoken with
        // an ayah ("Open Surah 2 ayah 50") is split the same way, so
        // the ayah is honoured instead of being parsed as a surah.
        let defaults = UserDefaults.standard
        // M-I5: "read" must never inherit a stale autoplay/mode/
        // reciter from an earlier "play", and a stale siri_action
        // must not fire alongside this request.
        defaults.removeObject(forKey: "siri_action")
        defaults.removeObject(forKey: "siri_autoplay")
        defaults.removeObject(forKey: "siri_recitation_mode")
        defaults.removeObject(forKey: "siri_reciter")
        let lowerSurah = surah.lowercased()
        let number: Int
        var parsedAyah: Int? = nil
        // M-I7: see PlaySurahIntent — an unmatched value is answered
        // with a dialog instead of silently opening Surah 1.
        var surahMatched = true
        if lowerSurah.contains("quran"),
           !(lowerSurah.contains("ayah") || lowerSurah.contains("ayat") || lowerSurah.contains("verse")) {
            // "Open the Quran" means the last-read surah, as in
            // PlaySurahIntent — not Surah 1 (M-I7).
            number = PlaySurahIntent.lastReadSurah()
        } else if (lowerSurah.contains("ayah") || lowerSurah.contains("ayat") || lowerSurah.contains("verse")),
           let parsed = PlaySurahIntent.parseAyahCommand(from: surah) {
            number = parsed.surah
            parsedAyah = parsed.ayah
        } else {
            number = PlaySurahIntent.resolveSurahNumber(from: surah)
            surahMatched = PlaySurahIntent.surahInputMatched(surah)
        }
        if !surahMatched {
            return .result(dialog: PlaySurahIntent.surahNotFoundDialog())
        }
        defaults.set(number, forKey: "siri_requested_surah")
        if let ayahToUse = ayah ?? parsedAyah {
            let count = SurahCatalog.surah(number: number)?.ayahCount ?? 1
            defaults.set(min(max(ayahToUse, 1), count), forKey: "siri_requested_ayah")
        }
        return .result(dialog: PlaySurahIntent.openingSurahDialog(surah: number))
    }
}

/// Build 10 — "Change language to Urdu": switches the interface
/// language by voice. The intent only resolves the name to a language
/// code; HomeScreen applies it to settings.language, so the whole UI
/// switches at once, exactly like the in-app language buttons.
struct ChangeLanguageIntent: AppIntent {
    static var title: LocalizedStringResource = "Change Language"
    static var description = IntentDescription("Change the app language in Al Quran.")
    static var openAppWhenRun: Bool = true

    @Parameter(title: "Language", description: "Korean, Urdu, English, Hindi, Spanish or Bengali", requestValueDialog: siriPromptDialog(.languageToUse))
    var language: String

    static var parameterSummary: some ParameterSummary {
        Summary("Change Language")
    }

    static func resolveLanguage(from spoken: String) -> AppLanguage? {
        let lower = spoken.lowercased()
        if lower.contains("korean") || lower.contains("한국") { return .korean }
        if lower.contains("urdu") || lower.contains("اردو") { return .urdu }
        if lower.contains("english") { return .english }
        if lower.contains("hindi") || lower.contains("हिन्दी") || lower.contains("हिंदी") { return .hindi }
        if lower.contains("spanish") || lower.contains("español") { return .spanish }
        if lower.contains("bengali") || lower.contains("bangla") || lower.contains("বাংলা") { return .bengali }
        return nil
    }
    /// Build 11 (C5): the success dialog in the current interface
    /// language, with the new language's own native name.
    private static func languageChangedDialog(for lang: AppLanguage) -> IntentDialog {
        let name = lang.nativeLabel
        switch siriInterfaceLanguage() {
        case .korean: return "언어가 \(name)로 변경되었습니다."
        case .urdu: return "زبان \(name) میں تبدیل کر دی گئی ہے۔"
        case .english: return "Language changed to \(name)."
        case .hindi: return "भाषा \(name) में बदल दी गई है।"
        case .spanish: return "Idioma cambiado a \(name)."
        case .bengali: return "ভাষা \(name)-এ পরিবর্তন করা হয়েছে।"
        }
    }

    /// Build 11 cold-audit fix (m-I1): the failure dialog in the
    /// current interface language, like the success dialog above.
    /// Language names stay in Latin script, as in the English source.
    private static func unknownLanguageDialog() -> IntentDialog {
        switch siriInterfaceLanguage() {
        case .korean: return "그 언어를 알 수 없습니다. 한국어, 우르두어, 영어, 힌디어, 스페인어, 벵골어 중에서 말씀해 주세요."
        case .urdu: return "مجھے وہ زبان معلوم نہیں ہے۔ براہ کرم Korean, Urdu, English, Hindi, Spanish یا Bengali میں سے کوئی ایک کہیں۔"
        case .english: return "Sorry, I don't know that language yet. Please say Korean, Urdu, English, Hindi, Spanish or Bengali."
        case .hindi: return "मुझे वह भाषा नहीं पता। कृपया Korean, Urdu, English, Hindi, Spanish या Bengali में से कोई एक कहें।"
        case .spanish: return "No conozco ese idioma todavía. Di coreano, urdu, inglés, hindi, español o bengalí."
        case .bengali: return "সেই ভাষাটি আমি চিনি না। Korean, Urdu, English, Hindi, Spanish বা Bengali বলুন।"
        }
    }



    func perform() async throws -> some IntentResult {
        guard let lang = Self.resolveLanguage(from: language) else {
            return .result(dialog: Self.unknownLanguageDialog())
        }
        let defaults = UserDefaults.standard
        defaults.set("change_language", forKey: "siri_action")
        defaults.set(lang.rawValue, forKey: "siri_language")
        // Both returns use .result(dialog:) — .result() has a different
        // underlying type, and an opaque 'some IntentResult' needs one
        // type for every return (Xcode 27.2 refused the mixed pair).
        return .result(dialog: Self.languageChangedDialog(for: lang))
    }
}

/// Build 10 — "Change reciter to Abdul Basit": switches the Settings
/// reciter by voice without starting playback. HomeScreen applies it
/// to settings.quranReciter (the same setting the reader menu
/// changes), so the next play uses the new reciter.
struct ChangeReciterIntent: AppIntent {
    static var title: LocalizedStringResource = "Change Reciter"
    static var description = IntentDescription("Change the reciter in Al Quran.")
    static var openAppWhenRun: Bool = true

    @Parameter(title: "Reciter", description: "Shatri, Abdul Basit, Afasy, Saud, Noreen, Mujawwad, Husary, Sudais, Muaiqly, Ghamdi, Rifai or Dosari", requestValueDialog: siriPromptDialog(.reciterToChange))
    var reciter: String

    static var parameterSummary: some ParameterSummary {
        Summary("Change Reciter")
    }

    static func resolveReciter(from spoken: String) -> QuranReciter? {
        // m-I4: one shared resolver — PlaySurahIntent owns it, so the
        // two copies (whose check order used to differ) can never drift
        // apart again. "mujawwad" is checked first there, so "basit"
        // alone never matches Murattal.
        PlaySurahIntent.resolveReciter(from: spoken)
    }
    /// Build 11 (C5): the success dialog in the current interface
    /// language, with the reciter's title.
    private static func reciterChangedDialog(for reciter: QuranReciter) -> IntentDialog {
        let name = reciter.title
        switch siriInterfaceLanguage() {
        case .korean: return "낭송자가 \(name)로 변경되었습니다."
        case .urdu: return "قاری بدل کر \(name) کر دیا گیا ہے۔"
        case .english: return "Reciter changed to \(name)."
        case .hindi: return "क़ारी बदलकर \(name) कर दिया गया है।"
        case .spanish: return "Recitador cambiado a \(name)."
        case .bengali: return "কারী \(name)-এ পরিবর্তন করা হয়েছে।"
        }
    }

    /// Build 11 cold-audit fix (m-I1): the failure dialog in the
    /// current interface language, like the success dialog above.
    /// Reciter names stay in Latin script, as in the success dialog
    /// (it uses the reciter title as-is).
    private static func unknownReciterDialog() -> IntentDialog {
        switch siriInterfaceLanguage() {
        case .korean: return "그 낭송자를 알 수 없습니다. Shatri, Abdul Basit, Afasy, Saud, Noreen, Mujawwad, Husary, Sudais, Muaiqly, Ghamdi, Rifai, Dosari 중에서 말씀해 주세요."
        case .urdu: return "مجھے وہ قاری معلوم نہیں ہے۔ براہ کرم Shatri, Abdul Basit, Afasy, Saud, Noreen, Mujawwad, Husary, Sudais, Muaiqly, Ghamdi, Rifai یا Dosari میں سے کوئی ایک کہیں۔"
        case .english: return "Sorry, I don't know that reciter yet. Please say Shatri, Abdul Basit, Afasy, Saud, Noreen, Mujawwad, Husary, Sudais, Muaiqly, Ghamdi, Rifai or Dosari."
        case .hindi: return "मुझे वह क़ारी नहीं पता। कृपया Shatri, Abdul Basit, Afasy, Saud, Noreen, Mujawwad, Husary, Sudais, Muaiqly, Ghamdi, Rifai या Dosari में से कोई एक कहें।"
        case .spanish: return "No conozco a ese recitador todavía. Di Shatri, Abdul Basit, Afasy, Saud, Noreen, Mujawwad, Husary, Sudais, Muaiqly, Ghamdi, Rifai o Dosari."
        case .bengali: return "সেই কারীকে আমি চিনি না। Shatri, Abdul Basit, Afasy, Saud, Noreen, Mujawwad, Husary, Sudais, Muaiqly, Ghamdi, Rifai বা Dosari বলুন।"
        }
    }



    func perform() async throws -> some IntentResult {
        guard let reciter = Self.resolveReciter(from: reciter) else {
            return .result(dialog: Self.unknownReciterDialog())
        }
        let defaults = UserDefaults.standard
        defaults.set("change_reciter", forKey: "siri_action")
        defaults.set(reciter.rawValue, forKey: "siri_reciter")
        // Same opaque-type rule as ChangeLanguageIntent above: both
        // returns must be .result(dialog:).
        return .result(dialog: Self.reciterChangedDialog(for: reciter))
    }
}

/// Build 10 — "Show my bookmarks": switches the app to the Bookmarks
/// tab. The intent only stores the tab number; ContentView consumes
/// it when the app appears or becomes active, so it works whether the
/// app was closed or already open.
struct ShowBookmarksIntent: AppIntent {
    static var title: LocalizedStringResource = "Show Bookmarks"
    static var description = IntentDescription("Show your bookmarks in Al Quran.")
    static var openAppWhenRun: Bool = true

    static var parameterSummary: some ParameterSummary {
        Summary("Show Bookmarks")
    }

    func perform() async throws -> some IntentResult {
        // M-I5: this intent sets no siri_action; clear any stale one
        // so it cannot fire alongside the tab request.
        UserDefaults.standard.removeObject(forKey: "siri_action")
        UserDefaults.standard.set(1, forKey: "siri_show_tab")
        return .result()
    }
}

/// Build 10 — "What surah am I listening to?": answers from the
/// last-read position (UserDefaults "last_surah"/"last_ayah", updated
/// by every ayah that appears on screen) — the intent runs outside
/// the app, so it cannot read AudioService's in-memory state. It does
/// not open the app; Siri just speaks the answer.
struct CurrentPlaybackIntent: AppIntent {
    static var title: LocalizedStringResource = "What Am I Listening To"
    static var description = IntentDescription("Ask which surah and ayah you are on in Al Quran.")
    static var openAppWhenRun: Bool = false

    static var parameterSummary: some ParameterSummary {
        Summary("What Am I Listening To")
    }

    /// Build 11 cold-audit fix (M-I9, m-I1): the answers in the
    /// current interface language (same IntentDialog pattern as
    /// ChangeLanguageIntent).
    private static func nothingPlayingDialog() -> IntentDialog {
        switch siriInterfaceLanguage() {
        case .korean: return "지금 듣고 있는 수라가 없습니다."
        case .urdu: return "ابھی کوئی سورہ نہیں چل رہی ہے۔"
        case .english: return "Nothing is playing right now in Al Quran."
        case .hindi: return "अभी कोई सूरा नहीं चल रहा है।"
        case .spanish: return "Ahora mismo no está sonando ninguna sura."
        case .bengali: return "এখন কোনো সূরা চলছে না।"
        }
    }

    private static func listeningToDialog(surah: Int, name: String, ayah: Int) -> IntentDialog {
        switch siriInterfaceLanguage() {
        case .korean: return "지금 수라 \(name), \(ayah)번째 아야를 듣고 있습니다."
        case .urdu: return "آپ سورہ \(name) کی آیت \(ayah) سن رہے ہیں۔"
        case .english: return "You are on Surah \(surah), \(name), ayah \(ayah)."
        case .hindi: return "आप सूरा \(name) की आयत \(ayah) सुन रहे हैं।"
        case .spanish: return "Estás en la sura \(name), aleya \(ayah)."
        case .bengali: return "আপনি সূরা \(name)-এর \(ayah) নম্বর আয়াত শুনছেন।"
        }
    }

    func perform() async throws -> some IntentResult {
        let defaults = UserDefaults.standard
        // M-I5: this intent sets no siri_action; clear any stale one
        // so it cannot fire alongside a later request.
        defaults.removeObject(forKey: "siri_action")
        // Build 11 (C2) + cold-audit fix (M-I9): a last-read position
        // is only "playing" when a last_played_at stamp exists and is
        // less than a day old. HomeScreen stamps last_played_at when a
        // Siri autoplay opens the reader; with no stamp at all — e.g.
        // playback started only from inside the app — the old code
        // still answered the days-old position as if it were playing.
        // With no stamp this now answers "nothing playing", and it
        // does not depend on any other file stamping it.
        guard let lastPlayed = defaults.object(forKey: "last_played_at") as? Double,
              Date().timeIntervalSince1970 - lastPlayed <= 86400,
              let surahNumber = defaults.object(forKey: "last_surah") as? Int,
              let info = SurahCatalog.surah(number: surahNumber) else {
            return .result(dialog: Self.nothingPlayingDialog())
        }
        // M-I9: clamp the ayah to the surah's count, as Play/Open do.
        let ayah = min(max(1, defaults.integer(forKey: "last_ayah")), info.ayahCount)
        return .result(dialog: Self.listeningToDialog(surah: surahNumber, name: info.transliteratedName, ayah: ayah))
    }
}

/// Surfaces the intents in the Shortcuts app so the user can say
/// "Play Surah in Al Quran" (and Siri fills in the surah name).
///
/// Build 11 cold-audit fix (M-I1): five intents deliberately have NO
/// AppShortcut below, so they have no Siri phrases by design — Apple
/// allows at most 10 shortcuts and this file already has exactly 10.
/// These five (ResumeLastPositionIntent, SleepTimerIntent,
/// RepeatLastAyahIntent, AdjustFontSizeIntent,
/// BookmarkCurrentAyahIntent) are Shortcuts-app-only: they work as
/// manual actions in Apple's Shortcuts app and through personal
/// shortcuts the user builds there, but saying their command to Siri
/// will not trigger them. Do NOT add an 11th shortcut to "fix" this —
/// that risks App Store rejection. (User's decision, 2026-12-10:
/// "Use personal shortcuts, no rebuild".)
///
/// NOTE (honest, build 8): "open app Al Quran" is iOS's own
/// open command — it launches the app and never runs any intent, so no
/// phrase or code in this app can make it play a surah. The phrases
/// below are the ones Siri connects to the intents.
struct QuranShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: PlaySurahIntent(),
            phrases: [
                "Play Surah in \(.applicationName)",
                "Play a Surah in \(.applicationName)",
                // Build 8 — the phrases the tester actually tried.
                "Go to Surah in \(.applicationName)",
                "Open Surah in \(.applicationName)",
                "Play Surah number in \(.applicationName)",
                // Build 10 — the tester says "Chapter", not "Surah":
                // "play Chapter 2" with no app name went to Music/web
                // search instead, so the app name stays required, but
                // "Chapter" now works the same as "Surah".
                "Play Chapter in \(.applicationName)",
                "Go to Chapter in \(.applicationName)",
                "Play Chapter number in \(.applicationName)",
                // "Verse" too, and the same command in Korean, Urdu,
                // Bengali, Hindi and Spanish.
                "Play Verse in \(.applicationName)",
                "Go to Verse in \(.applicationName)",
                "Play Verse number in \(.applicationName)",
                "\(.applicationName)에서 수라 재생해 줘",
                "\(.applicationName) میں سورہ چلائیں",
                "\(.applicationName)-এ সূরা চালান",
                "\(.applicationName) में सूरा चलाएं",
                "Reproduce una sura en \(.applicationName)",
                // A few more common ways to say it.
                "Start Surah in \(.applicationName)",
                "Listen to Surah in \(.applicationName)",
                "Read Surah in \(.applicationName)",
                "Start playing Surah in \(.applicationName)",
                "Play the Surah in \(.applicationName)",
                // "Recite", and verse / ayah with a number.
                "Recite Surah in \(.applicationName)",
                "Recite the Surah in \(.applicationName)",
                "Open Surah and recite in \(.applicationName)",
                "Play Ayah in \(.applicationName)",
                "Recite Ayah in \(.applicationName)",
                "Recite Verse in \(.applicationName)",
                // The same new verbs in Korean, Urdu, Bengali,
                // Hindi and Spanish.
                "\(.applicationName)에서 수라 재생 시작해 줘",
                "\(.applicationName)에서 수라 들어 줘",
                "\(.applicationName)에서 수라 낭송해 줘",
                "\(.applicationName)에서 수라 열고 낭송해 줘",
                "\(.applicationName)에서 아야 재생해 줘",
                "\(.applicationName)에서 아야 낭송해 줘",
                "\(.applicationName)에서 구절 낭송해 줘",
                // More common Korean styles (searched 2026-12-08):
                // 틀어 줘 / 들려 줘 / 켜 줘 are how Koreans actually
                // say "play" to Siri; most Korean Muslims say 꾸란.
                "\(.applicationName)에서 수라 틀어 줘",
                "\(.applicationName)에서 수라 들려 줘",
                "\(.applicationName)에서 수라 켜 줘",
                "\(.applicationName)에서 아야 틀어 줘",
                "\(.applicationName) میں سورہ شروع کریں",
                "\(.applicationName) میں سورہ سنیں",
                "\(.applicationName) میں سورہ تلاوت کریں",
                "\(.applicationName) میں سورہ کھولیں اور تلاوت کریں",
                "\(.applicationName) میں آیت چلائیں",
                "\(.applicationName) میں آیت تلاوت کریں",
                // "Read / recite the ayah of the surah of Al-Quran" —
                // Apple requires \(.applicationName) in every phrase,
                // so the app name comes from the token, not القرآن.
                "\(.applicationName) کی سورہ کی آیت پڑھو",
                "\(.applicationName) کی سورہ کی آیت تلاوت کرو",
                "\(.applicationName) کی سورہ پڑھو",
                "\(.applicationName) کی سورہ تلاوت کرو",
                "\(.applicationName)-এ সূরা শুরু করুন",
                "\(.applicationName)-এ সূরা শুনুন",
                "\(.applicationName)-এ সূরা তিলাওয়াত করুন",
                "\(.applicationName)-এ সূরা খুলে তিলাওয়াত করুন",
                "\(.applicationName)-এ আয়াত চালান",
                "\(.applicationName)-এ আয়াত তিলাওয়াত করুন",
                "\(.applicationName) में सूरा शुरू करें",
                "\(.applicationName) में सूरा सुनें",
                "\(.applicationName) में सूरा तिलावत करें",
                "\(.applicationName) में सूरा खोलें और तिलावत करें",
                "\(.applicationName) में आयत चलाएं",
                "\(.applicationName) में आयत तिलावत करें",
                "Empieza una sura en \(.applicationName)",
                "Escucha una sura en \(.applicationName)",
                "Recita una sura en \(.applicationName)",
                "Abre una sura y recítala en \(.applicationName)",
                "Reproduce una aleya en \(.applicationName)",
                "Recita una aleya en \(.applicationName)",
                "Recita un verso en \(.applicationName)",
                // Show / take me / jump to, and go to / play from an ayah.
                "Show Surah in \(.applicationName)",
                "Take me to Surah in \(.applicationName)",
                "Jump to Surah in \(.applicationName)",
                "Go to Ayah in \(.applicationName)",
                "Play from Ayah in \(.applicationName)",
                "Put on Surah in \(.applicationName)",
                "Play Me Surah in \(.applicationName)",
                "Play the Quran in \(.applicationName)",
                "Play the Holy Quran in \(.applicationName)",
                "Play Ayat in \(.applicationName)",
                "Recite Ayat in \(.applicationName)",
                "I want to listen to Surah in \(.applicationName)",
                "Play Next Surah in \(.applicationName)",
                "Play Previous Surah in \(.applicationName)",
                "Play Surah Again in \(.applicationName)",
                // Build 11 fix (M-I2): NO .$parameter slot exists
                // anywhere in this file. The slots were removed for
                // PlaySurahIntent because all four parameters are
                // optional (same key-path wall as the parameterSummary
                // note above) — and the .$juzz slot then failed the
                // Release archive build too, even though it passed
                // Debug, so the $language / $reciter slots went as well
                // (B21). Siri prompts via requestValueDialog when a
                // value is needed; do NOT restore any slot.
            ],
            shortTitle: "Play Surah",
            systemImageName: "play.circle.fill"
        )
        AppShortcut(
            intent: StopPlaybackIntent(),
            phrases: [
                "Stop the recitation in \(.applicationName)",
                "Stop recitation in \(.applicationName)",
                "Pause the recitation in \(.applicationName)",
                "Stop playing in \(.applicationName)",
                // Build 11 (B28): Korean, Urdu, Bengali, Hindi, Spanish.
                // m-I5: "암송" (reciting from memory) was the wrong word for stopping playback — "재생" (playback) only.
                "\(.applicationName)에서 재생을 멈춰 줘",
                "\(.applicationName) میں تلاوت روک دیں",
                "\(.applicationName) میں تلاوت بند کریں",
                "\(.applicationName)-এ তিলাওয়াত থামান",
                "\(.applicationName)-এ তিলাওয়াত বন্ধ করুন",
                "\(.applicationName) में तिलावत रोकें",
                "\(.applicationName) में तिलावत बंद करें",
                "Detén la recitación en \(.applicationName)",
                "Para la recitación en \(.applicationName)"
            ],
            shortTitle: "Stop Recitation",
            systemImageName: "stop.circle.fill"
        )
        AppShortcut(
            intent: NextAyahIntent(),
            phrases: [
                "Next ayah in \(.applicationName)",
                "Go to the next ayah in \(.applicationName)",
                "Play the next ayah in \(.applicationName)",
                // Build 11 (B28): Korean, Urdu, Bengali, Hindi, Spanish.
                "\(.applicationName)에서 다음 아야 재생해 줘",
                "\(.applicationName)에서 다음 구절로 가 줘",
                "\(.applicationName) میں اگلی آیت چلائیں",
                "\(.applicationName) میں اگلی آیت پر جائیں",
                "\(.applicationName)-এ পরের আয়াত চালান",
                "\(.applicationName)-এ পরের আয়াতে যান",
                "\(.applicationName) में अगली आयत चलाएं",
                "\(.applicationName) में अगली आयत पर जाएँ",
                "Reproduce la siguiente aleya en \(.applicationName)",
                "Ve a la siguiente aleya en \(.applicationName)"
            ],
            shortTitle: "Next Ayah",
            systemImageName: "forward.fill"
        )
        AppShortcut(
            intent: PreviousAyahIntent(),
            phrases: [
                "Previous ayah in \(.applicationName)",
                "Go to the previous ayah in \(.applicationName)",
                "Play the previous ayah in \(.applicationName)",
                // Build 11 (B28): Korean, Urdu, Bengali, Hindi, Spanish.
                "\(.applicationName)에서 이전 아야 재생해 줘",
                "\(.applicationName)에서 이전 구절로 가 줘",
                "\(.applicationName) میں پچھلی آیت چلائیں",
                "\(.applicationName) میں پچھلی آیت پر جائیں",
                "\(.applicationName)-এ আগের আয়াত চালান",
                "\(.applicationName)-এ আগের আয়াতে যান",
                "\(.applicationName) में पिछली आयत चलाएं",
                "\(.applicationName) में पिछली आयत पर जाएँ",
                "Reproduce la aleya anterior en \(.applicationName)",
                "Ve a la aleya anterior en \(.applicationName)"
            ],
            shortTitle: "Previous Ayah",
            systemImageName: "backward.fill"
        )
        AppShortcut(
            intent: PlayJuzzIntent(),
            phrases: [
                "Play Juzz in \(.applicationName)",
                "Play Juz in \(.applicationName)",
                "Play Para in \(.applicationName)",
                "Play Juzz number in \(.applicationName)",
                // Build 11 (B28): Korean, Urdu, Bengali, Hindi, Spanish.
                "\(.applicationName)에서 주즈 재생해 줘",
                "\(.applicationName)에서 주즈 열어 줘",
                "\(.applicationName) میں پارہ چلائیں",
                "\(.applicationName) میں پارہ کھولیں",
                "\(.applicationName)-এ জুজ চালান",
                "\(.applicationName)-এ জুজ খুলুন",
                "\(.applicationName) में पारा चलाएं",
                "\(.applicationName) में पारा खोलें",
                "Reproduce un juz en \(.applicationName)",
                "Abre un juz en \(.applicationName)"
            ],
            shortTitle: "Play Juzz",
            systemImageName: "book.pages.fill"
        )
        AppShortcut(
            intent: OpenSurahIntent(),
            phrases: [
                "Open Surah to read in \(.applicationName)",
                "Open Surah for reading in \(.applicationName)",
                "Show Surah for reading in \(.applicationName)",
                // Build 11 (B28): Korean, Urdu, Bengali, Hindi, Spanish.
                "\(.applicationName)에서 수라 읽기로 열어 줘",
                "\(.applicationName)에서 수라 읽기만 열어 줘",
                "\(.applicationName) میں سورہ پڑھنے کے لیے کھولیں",
                "\(.applicationName) میں سورہ صرف پڑھنے کے لیے کھولیں",
                "\(.applicationName)-এ সূরা পড়ার জন্য খুলুন",
                "\(.applicationName) में सूरा पढ़ने के लिए खोलें",
                "Abre una sura para leer en \(.applicationName)",
            ],
            shortTitle: "Open Surah to Read",
            systemImageName: "book.fill"
        )
        AppShortcut(
            intent: ChangeLanguageIntent(),
            phrases: [
                "Change language in \(.applicationName)",
                "Change the language in \(.applicationName)",
                "Switch language in \(.applicationName)",
                // Build 11 (B28): Korean, Urdu, Bengali, Hindi, Spanish.
                "\(.applicationName)에서 언어 바꿔 줘",
                "\(.applicationName)에서 언어를 한국어로 바꿔 줘",
                "\(.applicationName) میں زبان بدلیں",
                "\(.applicationName) میں زبان اردو کریں",
                "\(.applicationName)-এ ভাষা বদলান",
                "\(.applicationName)-এ ভাষা বাংলা করুন",
                "\(.applicationName) में भाषा बदलें",
                "\(.applicationName) में भाषा हिंदी करें",
                "Cambia el idioma en \(.applicationName)",
                "Cambia el idioma a español en \(.applicationName)"
            ],
            shortTitle: "Change Language",
            systemImageName: "globe"
        )
        AppShortcut(
            intent: ChangeReciterIntent(),
            phrases: [
                "Change reciter in \(.applicationName)",
                "Change the reciter in \(.applicationName)",
                "Switch reciter in \(.applicationName)",
                // Build 11 (B28): Korean, Urdu, Bengali, Hindi, Spanish.
                "\(.applicationName)에서 낭송자 바꿔 줘",
                "\(.applicationName)에서 낭송자를 바꿔 줘",
                "\(.applicationName) میں قاری بدلیں",
                "\(.applicationName) میں قاری تبدیل کریں",
                "\(.applicationName)-এ কারী বদলান",
                "\(.applicationName)-এ কারী পরিবর্তন করুন",
                "\(.applicationName) में क़ारी बदलें",
                "\(.applicationName) में दूसरा क़ारी चुनें",
                "Cambia el recitador en \(.applicationName)",
                "Cambia de recitador en \(.applicationName)"
            ],
            shortTitle: "Change Reciter",
            systemImageName: "person.wave.2.fill"
        )
        AppShortcut(
            intent: ShowBookmarksIntent(),
            phrases: [
                "Show my bookmarks in \(.applicationName)",
                "Open my bookmarks in \(.applicationName)",
                "Show bookmarks in \(.applicationName)",
                // Build 11 (B28): Korean, Urdu, Bengali, Hindi, Spanish.
                "\(.applicationName)에서 책갈피 보여 줘",
                "\(.applicationName)에서 내 책갈피 열어 줘",
                "\(.applicationName) میں بک مارکس دکھائیں",
                "\(.applicationName) میں میرے بک مارکس کھولیں",
                "\(.applicationName)-এ বুকমার্ক দেখান",
                "\(.applicationName)-এ আমার বুকমার্ক খুলুন",
                "\(.applicationName) में बुकमार्क दिखाएं",
                "\(.applicationName) में मेरे बुकमार्क खोलें",
                "Muestra mis marcadores en \(.applicationName)",
                "Abre mis marcadores en \(.applicationName)"
            ],
            shortTitle: "Show Bookmarks",
            systemImageName: "bookmark.fill"
        )
        AppShortcut(
            intent: CurrentPlaybackIntent(),
            phrases: [
                "What surah am I listening to in \(.applicationName)",
                "What am I listening to in \(.applicationName)",
                "Which surah am I on in \(.applicationName)",
                "What surah is playing in \(.applicationName)",
                // Build 11 (B28): Korean, Urdu, Bengali, Hindi, Spanish.
                "\(.applicationName)에서 지금 듣고 있는 수라가 뭐야",
                "\(.applicationName)에서 지금 무슨 수라 듣고 있어",
                "\(.applicationName) میں میں کون سی سورہ سن رہا ہوں",
                "\(.applicationName) میں ابھی کون سی سورہ چل رہی ہے",
                "\(.applicationName)-এ আমি কোন সূরা শুনছি",
                "\(.applicationName)-এ এখন কোন সূরা চলছে",
                "\(.applicationName) में मैं कौन सा सूरा सुन रहा हूँ",
                "\(.applicationName) में अभी कौन सा सूरा चल रहा है",
                "¿Qué sura estoy escuchando en \(.applicationName)?",
                "¿Qué sura está sonando en \(.applicationName)?"
            ],
            shortTitle: "What Am I Listening To",
            systemImageName: "questionmark.circle.fill"
        )
    }
}

// MARK: - Theme colours (Android Theme.kt: Emerald Dark / Parchment Light)

extension Color {
    static let emerald = Color(red: 0.05, green: 0.45, blue: 0.35)
    static let emeraldDeep = Color(red: 0.03, green: 0.25, blue: 0.20)
    static let parchment = Color(red: 0.98, green: 0.95, blue: 0.88)
    static let gold = Color(red: 0.80, green: 0.65, blue: 0.25)
}
