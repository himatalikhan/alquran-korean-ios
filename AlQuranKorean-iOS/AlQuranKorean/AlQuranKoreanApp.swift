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
        }
    }
}

struct ContentView: View {
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        TabView {
            HomeScreen()
                .tabItem { Label(settings.language.surahsTab, systemImage: "book.fill") }
            BookmarksScreen()
                .tabItem { Label(settings.language.bookmarksTab, systemImage: "bookmark.fill") }
            PrayerView()
                .tabItem { Label(settings.language.prayerTab, systemImage: "moon.stars.fill") }
            SettingsScreen()
                .tabItem { Label(settings.language.settingsTab, systemImage: "gearshape.fill") }
        }
        .tint(.emerald)
    }
}

// MARK: - Siri shortcut (build 5; extended build 8)

/// "Play Surah Al-Baqarah" (Table D, D15): Siri fills the surah parameter
/// from speech, the intent stores the resolved surah number and opens the
/// app (openAppWhenRun), and HomeScreen consumes the stored number once
/// and opens that surah. No entitlement is needed for AppIntents.
///
/// Build 8: the intent now also carries an optional ayah, an optional
/// reciter and an optional recitation mode, and asks HomeScreen to
/// actually START playback (siri_autoplay) — build 5 only opened the
/// surah, so "Play Surah" never played. The reciter/mode apply to that
/// playback only; the intent never writes AppSettings itself.
struct PlaySurahIntent: AppIntent {
    static var title: LocalizedStringResource = "Play Surah"
    static var description = IntentDescription("Play a surah's recitation in Al-Quran Korean.")
    static var openAppWhenRun: Bool = true

    // No default value here: in this SDK the @Parameter initializer
    // does not take a wrappedValue, so `= "Al-Baqarah"` fails with
    // "extra argument 'wrappedValue' in call" — and that broken wrapper
    // is what made every `.$surah` key path fail in the earlier runs.
    // Siri asks for the surah via requestValueDialog instead.
    @Parameter(title: "Surah", description: "Surah name or number, for example Al-Baqarah or 2", requestValueDialog: "Which surah should I play?")
    var surah: String

    /// Optional: "Play Surah Al-Baqarah ayah 228" opens Surah 2 at
    /// ayah 228. Nil = ayah 1. Clamped to the surah's ayah count in
    /// perform() — Siri asks for it only when the user says an ayah.
    @Parameter(title: "Ayah", description: "Ayah number inside the surah, for example 228", requestValueDialog: "Which ayah should I start from?")
    var ayah: Int?

    /// Optional: "with Abdul Basit". Nil = the saved reciter.
    @Parameter(title: "Reciter", description: "Arabic reciter, for example Abdul Basit", requestValueDialog: "Which reciter should I use?")
    var reciter: String?

    /// Optional: "Arabic only", "Waheed Korean", "Saud Korean".
    /// Nil = the saved recitation mode.
    @Parameter(title: "Recitation mode", description: "Arabic only, Waheed Korean, or Saud Korean", requestValueDialog: "Which recitation mode should I use?")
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
        let number = Self.resolveSurah(from: surah)
        let defaults = UserDefaults.standard
        defaults.set(number, forKey: "siri_requested_surah")
        if let ayah {
            let count = SurahCatalog.surah(number: number)?.ayahCount ?? 1
            defaults.set(min(max(ayah, 1), count), forKey: "siri_requested_ayah")
        }
        // Build 8 — the Siri path must actually PLAY, not just open.
        defaults.set(true, forKey: "siri_autoplay")
        if let mode = Self.resolveMode(from: mode) {
            defaults.set(mode.rawValue, forKey: "siri_recitation_mode")
        }
        if let reciter = Self.resolveReciter(from: reciter) {
            defaults.set(reciter.rawValue, forKey: "siri_reciter")
        }
        return .result()
    }

    /// "2", "Surah 2", "Al-Baqarah" -> 2. Falls back to 1 (Al-Fatihah)
    /// when nothing matches.
    static func resolveSurah(from input: String) -> Int {
        let cleaned = input.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "surah", with: "")
            .replacingOccurrences(of: "sura", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if let n = Int(cleaned), (1...114).contains(n) { return n }
        for info in SurahCatalog.allSurahs {
            let name = info.transliteratedName.lowercased()
            if name == cleaned || name.contains(cleaned) || cleaned.contains(name) {
                return info.number
            }
        }
        return 1
    }

    /// "Abdul Basit" -> .abdulBasit, "Afasy" -> .afasy, "Saud" -> .saud,
    /// "Shatri" -> .shatri. Nil when nothing recognisable was said.
    static func resolveReciter(from input: String?) -> QuranReciter? {
        guard let input else { return nil }
        let s = input.lowercased()
        if s.contains("basit") { return .abdulBasit }
        if s.contains("afasy") { return .afasy }
        if s.contains("saud") { return .saud }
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
        if s.contains("arabic only") || s == "arabic" { return .arabicVerseSync }
        if s.contains("korean") { return .koreanVerseSync }
        if s.contains("translation") || s.contains("bilingual") { return .bilingualVerseSync }
        return nil
    }
}

/// Build 8 — "Play last position": Siri returns to where reading
/// stopped (AppSettings.lastSurahNumber / lastAyahNumber, updated by
/// every ayah that appears on screen). HomeScreen opens that spot and
/// autoplays; nothing is stored beyond the existing last-read position.
struct ResumeLastPositionIntent: AppIntent {
    static var title: LocalizedStringResource = "Play Last Position"
    static var description = IntentDescription("Resume reading where you left off in Al-Quran Korean.")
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
    static var description = IntentDescription("Stop recitation after a number of minutes in Al-Quran Korean.")
    static var openAppWhenRun: Bool = true

    @Parameter(title: "Minutes", description: "Minutes until playback stops, for example 10", requestValueDialog: "After how many minutes should I stop?")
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
    static var description = IntentDescription("Repeat the last-read ayah in Al-Quran Korean.")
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
    static var description = IntentDescription("Make the reading font bigger or smaller in Al-Quran Korean.")
    static var openAppWhenRun: Bool = true

    @Parameter(title: "Direction", description: "Bigger or smaller", requestValueDialog: "Bigger or smaller?")
    var direction: String?

    static var parameterSummary: some ParameterSummary {
        Summary("Adjust Font Size")
    }

    func perform() async throws -> some IntentResult {
        let defaults = UserDefaults.standard
        defaults.set("font_size", forKey: "siri_action")
        let smaller = direction?.lowercased().contains("small") == true
            || direction?.lowercased().contains("decrease") == true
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
    static var description = IntentDescription("Bookmark the ayah you are reading in Al-Quran Korean.")
    static var openAppWhenRun: Bool = true

    static var parameterSummary: some ParameterSummary {
        Summary("Bookmark This Ayah")
    }

    func perform() async throws -> some IntentResult {
        UserDefaults.standard.set("bookmark", forKey: "siri_action")
        return .result()
    }
}

/// Surfaces the intents in the Shortcuts app so the user can say
/// "Play Surah in Al-Quran Korean" (and Siri fills in the surah name).
///
/// NOTE (honest, build 8): "open app Al-Quran Korean" is iOS's own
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
                "Play Surah number in \(.applicationName)"
            ],
            shortTitle: "Play Surah",
            systemImageName: "play.circle.fill"
        )
        AppShortcut(
            intent: ResumeLastPositionIntent(),
            phrases: [
                "Resume reading in \(.applicationName)",
                "Play last position in \(.applicationName)",
                "Continue reading in \(.applicationName)"
            ],
            shortTitle: "Play Last Position",
            systemImageName: "play.fill"
        )
        AppShortcut(
            intent: SleepTimerIntent(),
            phrases: [
                "Set a sleep timer in \(.applicationName)",
                "Sleep timer in \(.applicationName)",
                "Stop playing after in \(.applicationName)"
            ],
            shortTitle: "Sleep Timer",
            systemImageName: "moon.fill"
        )
        AppShortcut(
            intent: RepeatLastAyahIntent(),
            phrases: [
                "Repeat the last ayah in \(.applicationName)",
                "Repeat last ayah in \(.applicationName)"
            ],
            shortTitle: "Repeat Last Ayah",
            systemImageName: "repeat.circle.fill"
        )
        AppShortcut(
            intent: AdjustFontSizeIntent(),
            phrases: [
                "Make the font bigger in \(.applicationName)",
                "Increase font size in \(.applicationName)",
                "Make the font smaller in \(.applicationName)",
                "Decrease font size in \(.applicationName)"
            ],
            shortTitle: "Adjust Font Size",
            systemImageName: "textformat.size"
        )
        AppShortcut(
            intent: BookmarkCurrentAyahIntent(),
            phrases: [
                "Bookmark this ayah in \(.applicationName)",
                "Bookmark the current ayah in \(.applicationName)",
                "Save this ayah in \(.applicationName)"
            ],
            shortTitle: "Bookmark This Ayah",
            systemImageName: "bookmark.fill"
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
