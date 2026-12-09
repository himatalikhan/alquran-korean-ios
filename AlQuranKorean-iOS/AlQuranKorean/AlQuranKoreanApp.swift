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
        .onAppear { consumeSiriTabRequest() }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active { consumeSiriTabRequest() }
        }
    }

    /// Build 10 — "Show my bookmarks": ShowBookmarksIntent stores the
    /// tab number in UserDefaults; ContentView consumes it once when
    /// the app appears or becomes active, so it works whether the app
    /// was closed or already open on another tab.
    private func consumeSiriTabRequest() {
        let defaults = UserDefaults.standard
        guard let tab = defaults.object(forKey: "siri_show_tab") as? Int else { return }
        defaults.removeObject(forKey: "siri_show_tab")
        if (0...3).contains(tab) { selectedTab = tab }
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
    @State private var selected: AppLanguage = .korean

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
    static var description = IntentDescription("Play a surah's recitation in Al Quran.")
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
        // "next" / "previous" / "again" are relative to the last-read
        // surah (AppSettings "last_surah" in UserDefaults).
        let lowerSurah = surah.lowercased()
        let number: Int
        if lowerSurah.contains("next") {
            number = min(114, UserDefaults.standard.integer(forKey: "last_surah") + 1)
        } else if lowerSurah.contains("previous") || lowerSurah.contains("prev") {
            number = max(1, UserDefaults.standard.integer(forKey: "last_surah") - 1)
        } else if lowerSurah.contains("again") {
            number = max(1, UserDefaults.standard.integer(forKey: "last_surah"))
        } else {
            number = Self.resolveSurah(from: surah)
        }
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
        for info in SurahCatalog.allSurahs {
            let name = info.transliteratedName.lowercased()
            if name == cleaned || name.contains(cleaned) || cleaned.contains(name) {
                return info.number
            }
        }
        return 1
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

    /// Hindi number words, 11–114. 1–10 are in numberWords.
    private static func hindiNumberWord(_ s: String) -> Int? {
        if let n = hindiWords[s] { return n }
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

    /// Bengali number words, 11–114. 1–10 are in numberWords.
    private static func bengaliNumberWord(_ s: String) -> Int? {
        if let n = bengaliWords[s] { return n }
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
        if s.contains("afasy") { return .afasy }
        if s.contains("saud") { return .saud }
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

/// Build 10 — "Stop the recitation": stops playback by voice. The app
/// just stops; nothing opens, so this is an in-place siri_action that
/// HomeScreen applies and then falls through.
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

    @Parameter(title: "Juzz", description: "Juzz number, 1 to 30", requestValueDialog: "Which Juzz, 1 to 30?")
    var juzz: Int

    static var parameterSummary: some ParameterSummary {
        Summary("Play Juzz")
    }

    func perform() async throws -> some IntentResult {
        let number = min(max(juzz, 1), 30)
        guard let start = SurahCatalog.juzStart(juz: number) else { return .result() }
        let defaults = UserDefaults.standard
        defaults.set(start.surah, forKey: "siri_requested_surah")
        defaults.set(start.ayah, forKey: "siri_requested_ayah")
        defaults.set(true, forKey: "siri_autoplay")
        return .result()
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

    @Parameter(title: "Surah", description: "Surah name or number, for example 2 or Al-Baqarah", requestValueDialog: "Which surah should I open?")
    var surah: String

    @Parameter(title: "Ayah", description: "Ayah number, for example 255", requestValueDialog: "Which ayah should I open?")
    var ayah: Int?

    static var parameterSummary: some ParameterSummary {
        Summary("Open Surah to Read")
    }

    func perform() async throws -> some IntentResult {
        let number = PlaySurahIntent.resolveSurah(from: surah)
        let defaults = UserDefaults.standard
        defaults.set(number, forKey: "siri_requested_surah")
        if let ayah {
            let count = SurahCatalog.surah(number: number)?.ayahCount ?? 1
            defaults.set(min(max(ayah, 1), count), forKey: "siri_requested_ayah")
        }
        return .result()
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

    @Parameter(title: "Language", description: "Korean, Urdu, English, Hindi, Spanish or Bengali", requestValueDialog: "Which language?")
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

    func perform() async throws -> some IntentResult {
        guard let lang = Self.resolveLanguage(from: language) else {
            return .result(dialog: "Sorry, I don't know that language yet. Please say Korean, Urdu, English, Hindi, Spanish or Bengali.")
        }
        let defaults = UserDefaults.standard
        defaults.set("change_language", forKey: "siri_action")
        defaults.set(lang.rawValue, forKey: "siri_language")
        // Both returns use .result(dialog:) — .result() has a different
        // underlying type, and an opaque 'some IntentResult' needs one
        // type for every return (Xcode 27.2 refused the mixed pair).
        let name: String
        switch lang {
        case .korean: name = "Korean"
        case .urdu: name = "Urdu"
        case .english: name = "English"
        case .hindi: name = "Hindi"
        case .spanish: name = "Spanish"
        case .bengali: name = "Bengali"
        }
        return .result(dialog: "Language changed to \(name).")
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

    @Parameter(title: "Reciter", description: "Shatri, Abdul Basit, Afasy, Saud, Noreen, Mujawwad, Husary, Sudais, Muaiqly, Ghamdi, Rifai or Dosari", requestValueDialog: "Which reciter?")
    var reciter: String

    static var parameterSummary: some ParameterSummary {
        Summary("Change Reciter")
    }

    static func resolveReciter(from spoken: String) -> QuranReciter? {
        let lower = spoken.lowercased()
        // "mujawwad" first: "basit" alone would match Murattal too.
        if lower.contains("mujawwad") { return .abdulBasitMujawwad }
        if lower.contains("husary") { return .husary }
        if lower.contains("sudais") { return .sudais }
        if lower.contains("muaiqly") { return .muaiqly }
        if lower.contains("ghamdi") || lower.contains("ghamadi") { return .ghamdi }
        if lower.contains("rifai") { return .rifai }
        if lower.contains("dosari") || lower.contains("dussary") || lower.contains("dossary") { return .dosari }
        if lower.contains("shatri") { return .shatri }
        if lower.contains("basit") { return .abdulBasit }
        if lower.contains("afasy") || lower.contains("mishari") || lower.contains("mishary") { return .afasy }
        if lower.contains("saud") || lower.contains("shuraim") { return .saud }
        if lower.contains("noreen") || lower.contains("siddiq") { return .noreenSiddiq }
        return nil
    }

    func perform() async throws -> some IntentResult {
        guard let reciter = Self.resolveReciter(from: reciter) else {
            return .result(dialog: "Sorry, I don't know that reciter yet. Please say Shatri, Abdul Basit, Afasy, Saud, Noreen, Mujawwad, Husary, Sudais, Muaiqly, Ghamdi, Rifai or Dosari.")
        }
        let defaults = UserDefaults.standard
        defaults.set("change_reciter", forKey: "siri_action")
        defaults.set(reciter.rawValue, forKey: "siri_reciter")
        // Same opaque-type rule as ChangeLanguageIntent above: both
        // returns must be .result(dialog:).
        return .result(dialog: "Reciter changed to \(reciter.title).")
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

    func perform() async throws -> some IntentResult {
        let defaults = UserDefaults.standard
        guard let surahNumber = defaults.object(forKey: "last_surah") as? Int,
              let info = SurahCatalog.surah(number: surahNumber) else {
            return .result(dialog: "Nothing is playing right now in Al Quran.")
        }
        let ayah = max(1, defaults.integer(forKey: "last_ayah"))
        return .result(dialog: "You are on Surah \(surahNumber), \(info.transliteratedName), ayah \(ayah).")
    }
}

/// Surfaces the intents in the Shortcuts app so the user can say
/// "Play Surah in Al Quran" (and Siri fills in the surah name).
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
                "\(.applicationName)에서 수라 읽어 줘",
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
                "꾸란에서 수라 틀어 줘",
                "꾸란에서 수라 재생해 줘",
                "코란에서 수라 틀어 줘",
                "코란에서 수라 재생해 줘",
                "\(.applicationName) میں سورہ شروع کریں",
                "\(.applicationName) میں سورہ سنیں",
                "\(.applicationName) میں سورہ پڑھیں",
                "\(.applicationName) میں سورہ تلاوت کریں",
                "\(.applicationName) میں سورہ کھولیں اور تلاوت کریں",
                "\(.applicationName) میں آیت چلائیں",
                "\(.applicationName) میں آیت تلاوت کریں",
                // "Read / recite the ayah of the surah of Al-Quran" —
                // with the app name written in Urdu, as said.
                "القرآن کی سورہ کی آیت پڑھو",
                "القرآن کی سورہ کی آیت تلاوت کرو",
                "القرآن کی سورہ پڑھو",
                "القرآن کی سورہ تلاوت کرو",
                "\(.applicationName)-এ সূরা শুরু করুন",
                "\(.applicationName)-এ সূরা শুনুন",
                "\(.applicationName)-এ সূরা পড়ুন",
                "\(.applicationName)-এ সূরা তিলাওয়াত করুন",
                "\(.applicationName)-এ সূরা খুলে তিলাওয়াত করুন",
                "\(.applicationName)-এ আয়াত চালান",
                "\(.applicationName)-এ আয়াত তিলাওয়াত করুন",
                "\(.applicationName) में सूरा शुरू करें",
                "\(.applicationName) में सूरा सुनें",
                "\(.applicationName) में सूरा पढ़ें",
                "\(.applicationName) में सूरा तिलावत करें",
                "\(.applicationName) में सूरा खोलें और तिलावत करें",
                "\(.applicationName) में आयत चलाएं",
                "\(.applicationName) में आयत तिलावत करें",
                "Empieza una sura en \(.applicationName)",
                "Escucha una sura en \(.applicationName)",
                "Lee una sura en \(.applicationName)",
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
                "Play Surah Again in \(.applicationName)"
            ],
            shortTitle: "Play Surah",
            systemImageName: "play.circle.fill"
        )
        AppShortcut(
            intent: ResumeLastPositionIntent(),
            phrases: [
                "Resume reading in \(.applicationName)",
                "Play last position in \(.applicationName)",
                "Continue reading in \(.applicationName)",
                "\(.applicationName)에서 이어서 읽기",
                "\(.applicationName) میں پڑھنا جاری رکھیں",
                "\(.applicationName)-এ পড়া চালিয়ে যান",
                "\(.applicationName) में पढ़ना जारी रखें",
                "Continúa leyendo en \(.applicationName)"
            ],
            shortTitle: "Play Last Position",
            systemImageName: "play.fill"
        )
        AppShortcut(
            intent: SleepTimerIntent(),
            phrases: [
                "Set a sleep timer in \(.applicationName)",
                "Sleep timer in \(.applicationName)",
                "Stop playing after in \(.applicationName)",
                "\(.applicationName)에서 수면 타이머 설정해 줘",
                "\(.applicationName) میں سلیپ ٹائمر لگائیں",
                "\(.applicationName)-এ স্লিপ টাইমার সেট করুন",
                "\(.applicationName) में स्लीप टाइमर लगाएं",
                "Pon un temporizador en \(.applicationName)"
            ],
            shortTitle: "Sleep Timer",
            systemImageName: "moon.fill"
        )
        AppShortcut(
            intent: RepeatLastAyahIntent(),
            phrases: [
                "Repeat the last ayah in \(.applicationName)",
                "Repeat last ayah in \(.applicationName)",
                "\(.applicationName)에서 마지막 아야 반복해 줘",
                "\(.applicationName) میں آخری آیت دہرائیں",
                "\(.applicationName)-এ শেষ আয়াতটি আবার চালান",
                "\(.applicationName) में आखिरी आयत दोहराएं",
                "Repite la última aleya en \(.applicationName)"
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
                "Decrease font size in \(.applicationName)",
                "\(.applicationName)에서 글자 크게 해 줘",
                "\(.applicationName) میں فونٹ بڑا کریں",
                "\(.applicationName)-এ ফন্ট বড় করুন",
                "\(.applicationName) में फ़ॉन्ट बड़ा करें",
                "Haz la letra más grande en \(.applicationName)"
            ],
            shortTitle: "Adjust Font Size",
            systemImageName: "textformat.size"
        )
        AppShortcut(
            intent: BookmarkCurrentAyahIntent(),
            phrases: [
                "Bookmark this ayah in \(.applicationName)",
                "Bookmark the current ayah in \(.applicationName)",
                "Save this ayah in \(.applicationName)",
                "\(.applicationName)에서 이 아야 책갈피에 저장해 줘",
                "\(.applicationName) میں اس آیت کو بک مارک کریں",
                "\(.applicationName)-এ এই আয়াতটি বুকমার্ক করুন",
                "\(.applicationName) में इस आयत को बुकमार्क करें",
                "Marca esta aleya en \(.applicationName)"
            ],
            shortTitle: "Bookmark This Ayah",
            systemImageName: "bookmark.fill"
        )
        AppShortcut(
            intent: StopPlaybackIntent(),
            phrases: [
                "Stop the recitation in \(.applicationName)",
                "Stop recitation in \(.applicationName)",
                "Pause the recitation in \(.applicationName)",
                "Stop playing in \(.applicationName)"
            ],
            shortTitle: "Stop Recitation",
            systemImageName: "stop.circle.fill"
        )
        AppShortcut(
            intent: NextAyahIntent(),
            phrases: [
                "Next ayah in \(.applicationName)",
                "Go to the next ayah in \(.applicationName)",
                "Play the next ayah in \(.applicationName)"
            ],
            shortTitle: "Next Ayah",
            systemImageName: "forward.fill"
        )
        AppShortcut(
            intent: PreviousAyahIntent(),
            phrases: [
                "Previous ayah in \(.applicationName)",
                "Go to the previous ayah in \(.applicationName)",
                "Play the previous ayah in \(.applicationName)"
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
                "Play Juzz number in \(.applicationName)"
            ],
            shortTitle: "Play Juzz",
            systemImageName: "book.pages.fill"
        )
        AppShortcut(
            intent: OpenSurahIntent(),
            phrases: [
                "Open Surah to read in \(.applicationName)",
                "Open Surah for reading in \(.applicationName)",
                "Show Surah for reading in \(.applicationName)"
            ],
            shortTitle: "Open Surah to Read",
            systemImageName: "book.fill"
        )
        AppShortcut(
            intent: ChangeLanguageIntent(),
            phrases: [
                "Change language in \(.applicationName)",
                "Change the language in \(.applicationName)",
                "Switch language in \(.applicationName)"
            ],
            shortTitle: "Change Language",
            systemImageName: "globe"
        )
        AppShortcut(
            intent: ChangeReciterIntent(),
            phrases: [
                "Change reciter in \(.applicationName)",
                "Change the reciter in \(.applicationName)",
                "Switch reciter in \(.applicationName)"
            ],
            shortTitle: "Change Reciter",
            systemImageName: "person.wave.2.fill"
        )
        AppShortcut(
            intent: ShowBookmarksIntent(),
            phrases: [
                "Show my bookmarks in \(.applicationName)",
                "Open my bookmarks in \(.applicationName)",
                "Show bookmarks in \(.applicationName)"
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
                "What surah is playing in \(.applicationName)"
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
