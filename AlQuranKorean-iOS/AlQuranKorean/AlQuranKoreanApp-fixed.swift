// AlQuranKoreanApp.swift
// SwiftUI lifecycle App struct. Theme: Emerald Dark (default, as in Android),
// Parchment Light, or System.

import SwiftUI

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

// MARK: - Theme colours (Android Theme.kt: Emerald Dark / Parchment Light)

extension Color {
    static let emerald = Color(red: 0.05, green: 0.45, blue: 0.35)
    static let emeraldDeep = Color(red: 0.03, green: 0.25, blue: 0.20)
    static let parchment = Color(red: 0.98, green: 0.95, blue: 0.88)
    static let gold = Color(red: 0.80, green: 0.65, blue: 0.25)
}
