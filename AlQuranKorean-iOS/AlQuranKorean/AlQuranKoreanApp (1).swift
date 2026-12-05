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

// MARK: - Siri shortcut (build 5)

/// "Play Surah Al-Baqarah" (Table D, D15): Siri fills the surah parameter
/// from speech, the intent stores the resolved surah number and opens the
/// app (openAppWhenRun), and HomeScreen consumes the stored number once
/// and opens that surah. No entitlement is needed for AppIntents.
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

    static var parameterSummary: some ParameterSummary {
        // Plain string only — every form that names the surah parameter
        // as a key path failed in Xcode 27.2 (interpolation, explicit
        // root type, and the builder closure all hit the same key-path
        // inference wall). The shortcut itself is untouched: Siri still
        // fills the surah and perform() still opens it.
        Summary("Play Surah")
    }

    func perform() async throws -> some IntentResult {
        UserDefaults.standard.set(Self.resolveSurah(from: surah), forKey: "siri_requested_surah")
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
}

/// Surfaces the intent in the Shortcuts app so the user can say
/// "Play Surah in Al-Quran Korean" (and Siri fills in the surah name).
struct QuranShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: PlaySurahIntent(),
            phrases: [
                "Play Surah in \(.applicationName)",
                "Play a Surah in \(.applicationName)"
            ],
            shortTitle: "Play Surah",
            systemImageName: "play.circle.fill"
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
