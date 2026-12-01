// Models.swift
// Port of com.example.model.QuranModels + PrayerModels (Android/Kotlin).
// No third-party dependencies.

import Foundation

enum RevelationType: String, Codable, CaseIterable {
    case makkah = "MAKKAH"
    case madinah = "MADINAH"

    var koreanLabel: String { self == .makkah ? "메카 계시" : "메디나 계시" }
    var arabicLabel: String { self == .makkah ? "مكية" : "مدنية" }

    func localizedLabel(language: AppLanguage) -> String {
        switch language {
        case .korean: return koreanLabel
        case .urdu: return self == .makkah ? "مکی" : "مدنی"
        case .english: return self == .makkah ? "Makkan" : "Madinan"
        }
    }
}

enum AppLanguage: String, Codable, CaseIterable, Identifiable {
    case korean = "ko"
    case urdu = "ur"
    case english = "en"

    var id: String { rawValue }
    var nativeLabel: String {
        switch self { case .korean: return "한국어"; case .urdu: return "اردو"; case .english: return "English" }
    }

    // Main-screen UI labels, so the interface itself follows the chosen language.
    var continueReading: String {
        switch self { case .korean: return "계속 읽기"; case .urdu: return "جاری رکھیں"; case .english: return "Continue reading" }
    }
    var searchPrompt: String {
        switch self { case .korean: return "수라, 번호 또는 아랍어 이름 검색"; case .urdu: return "سورہ، نمبر یا عربی نام تلاش کریں"; case .english: return "Search surah, number, or Arabic name" }
    }
    var allSurahsLabel: String {
        switch self { case .korean: return "전체 114"; case .urdu: return "تمام 114"; case .english: return "All 114" }
    }
    var makkanLabel: String {
        switch self { case .korean: return "메카"; case .urdu: return "مکی"; case .english: return "Makkan" }
    }
    var madinanLabel: String {
        switch self { case .korean: return "메디나"; case .urdu: return "مدنی"; case .english: return "Madinan" }
    }
    var surahsTab: String {
        switch self { case .korean: return "수라"; case .urdu: return "سورتیں"; case .english: return "Surahs" }
    }
    var bookmarksTab: String {
        switch self { case .korean: return "책갈피"; case .urdu: return "نشانیاں"; case .english: return "Bookmarks" }
    }
    var prayerTab: String {
        switch self { case .korean: return "기도"; case .urdu: return "نماز"; case .english: return "Prayer" }
    }
    var settingsTab: String {
        switch self { case .korean: return "설정"; case .urdu: return "ترتیبات"; case .english: return "Settings" }
    }
    var readingSection: String {
        switch self { case .korean: return "읽기"; case .urdu: return "مطالعہ"; case .english: return "Reading" }
    }
    var languageSection: String {
        switch self { case .korean: return "언어"; case .urdu: return "زبان"; case .english: return "Language" }
    }
    var appearanceSection: String {
        switch self { case .korean: return "모양"; case .urdu: return "ظاہری شکل"; case .english: return "Appearance" }
    }
    var recitationSection: String {
        switch self { case .korean: return "낭송"; case .urdu: return "تلاوت"; case .english: return "Recitation" }
    }
    var prayerSection: String {
        switch self { case .korean: return "기도"; case .urdu: return "نماز"; case .english: return "Prayer" }
    }
    var creditsSection: String {
        switch self { case .korean: return "출처"; case .urdu: return "حوالہ جات"; case .english: return "Credits & attribution" }
    }
    var aboutSection: String {
        switch self { case .korean: return "정보"; case .urdu: return "تعارف"; case .english: return "About" }
    }
    var isRTL: Bool { self == .urdu }
    static func from(code: String?) -> AppLanguage {
        AppLanguage(rawValue: code ?? "") ?? .korean
    }
}

enum DisplayMode: String, Codable, CaseIterable {
    case sideBySide, stacked, arabicOnly, translationOnly, mushaf
}

enum AppThemeMode: String, Codable, CaseIterable {
    case system, light, dark
}

struct SurahInfo: Identifiable, Codable, Hashable {
    let number: Int
    let arabicName: String
    let koreanName: String
    let transliteratedName: String
    let koreanMeaning: String
    let ayahCount: Int
    let revelationType: RevelationType

    var id: Int { number }

    func localizedTitle(language: AppLanguage) -> String {
        switch language {
        case .korean: return koreanName
        case .urdu: return "سورة \(arabicName)"
        case .english: return transliteratedName
        }
    }

    func localizedSubtitle(language: AppLanguage) -> String {
        switch language {
        case .korean: return "\(koreanMeaning) · \(revelationType.localizedLabel(language: language)) · \(ayahCount)절"
        case .urdu: return "\(transliteratedName) · \(revelationType.localizedLabel(language: language)) · \(ayahCount) آیات"
        case .english: return "\(transliteratedName) · \(revelationType.localizedLabel(language: language)) · \(ayahCount) verses"
        }
    }
}

struct AyahItem: Identifiable, Codable, Hashable {
    let surahNumber: Int
    let ayahNumber: Int
    var verseKey: String { "\(surahNumber):\(ayahNumber)" }
    var arabicUthmani: String
    var koreanTranslation: String
    var urduTranslation: String = ""
    var englishTranslation: String = ""
    var footnotes: String = ""
    var translationEdition: String

    var id: String { verseKey }

    func translation(for language: AppLanguage) -> String {
        switch language {
        case .korean: return koreanTranslation
        case .urdu: return urduTranslation
        case .english: return englishTranslation
        }
    }
}

/// Arabic reciter for verse-sync playback. Sources verified live 2026-11-30:
/// EveryAyah per-ayah MP3s for Al-Shatri and Abdul Basit (HTTP 200), and
/// Quran.com chapter audio (quranicaudio) with per-ayah timestamps for
/// Mishari Al-Afasy and Saud Al-Shuraim (HTTP 200).
enum QuranReciter: String, Codable, CaseIterable, Identifiable {
    case shatri = "SHATRI"
    case abdulBasit = "ABDUL_BASIT"
    case afasy = "AFASY"
    case saud = "SAUD"

    var id: String { rawValue }
    var title: String {
        switch self {
        case .shatri: return "Abu Bakr Al-Shatri"
        case .abdulBasit: return "Abdul Basit (Murattal)"
        case .afasy: return "Mishari Al-Afasy"
        case .saud: return "Saud Al-Shuraim"
        }
    }
    /// Quran.com recitation id (api.quran.com/api/v4/resources/recitations).
    var quranComId: Int {
        switch self { case .shatri: return 4; case .abdulBasit: return 2; case .afasy: return 7; case .saud: return 10 }
    }
    /// Chapter-audio reciters play one MP3 per surah and seek to each ayah's
    /// timestamp; per-ayah reciters play one MP3 file per ayah from EveryAyah.
    var isChapterAudio: Bool { self == .afasy || self == .saud }
    var everyAyahFolder: String? {
        switch self {
        case .shatri: return "Abu_Bakr_Ash-Shaatree_128kbps"
        case .abdulBasit: return "Abdul_Basit_Murattal_192kbps"
        case .afasy, .saud: return nil
        }
    }
    func chapterAudioURL(surahNumber: Int) -> URL? {
        switch self {
        case .afasy: return URL(string: "https://download.quranicaudio.com/qdc/mishari_al_afasy/murattal/\(surahNumber).mp3")
        case .saud: return URL(string: "https://download.quranicaudio.com/qdc/saud_ash-shuraym/murattal/\(String(format: "%03d", surahNumber)).mp3")
        case .shatri, .abdulBasit: return nil
        }
    }
}

enum RecitationMode: String, Codable, CaseIterable, Identifiable {
    case bilingualVerseSync = "BILINGUAL_VERSE_SYNC"
    case arabicVerseSync = "ARABIC_VERSE_SYNC"
    case koreanVerseSync = "KOREAN_VERSE_SYNC"
    case aswatFullSurah = "ASWAT_FULL_SURAH"
    case saudAlShuraimFullSurah = "SAUD_AL_SHURAIM_FULL_SURAH"

    var id: String { rawValue }
    var supportsVerseSync: Bool {
        self == .bilingualVerseSync || self == .arabicVerseSync || self == .koreanVerseSync
    }
    var isFullSurahStreaming: Bool {
        self == .aswatFullSurah || self == .saudAlShuraimFullSurah
    }
    var shortLabel: String {
        switch self {
        case .bilingualVerseSync: return "아랍어+번역"
        case .arabicVerseSync: return "아랍어 (알 샤트리)"
        case .koreanVerseSync: return "번역 낭송"
        case .aswatFullSurah: return "한국어 (Aswat)"
        case .saudAlShuraimFullSurah: return "사우드 알 슈라임"
        }
    }
    var title: String {
        switch self {
        case .bilingualVerseSync: return "Arabic + Translation"
        case .arabicVerseSync: return "Arabic · Al-Shatri"
        case .koreanVerseSync: return "Translation Verse Sync"
        case .aswatFullSurah: return "Korean Full Surah"
        case .saudAlShuraimFullSurah: return "Saud Al-Shuraim"
        }
    }
    var reciterLabel: String {
        switch self {
        case .bilingualVerseSync: return "Abu Bakr Al-Shatri"
        case .arabicVerseSync: return "Abu Bakr Al-Shatri"
        case .koreanVerseSync: return "Translation voice"
        case .aswatFullSurah: return "Waheed Zafar Qasmi"
        case .saudAlShuraimFullSurah: return "Saud Al-Shuraim"
        }
    }
}

enum KoreanEdition: String, Codable, CaseIterable, Identifiable {
    case hamid = "korean_hamid"
    case rowwad = "korean_rwwad"

    var id: String { rawValue }
    var apiKey: String { rawValue }
    var title: String {
        switch self { case .hamid: return "Dr. Hamid Choi Translation"; case .rowwad: return "Rowwad Translation Center" }
    }
    var koreanTitle: String {
        switch self { case .hamid: return "최영길 박사 번역"; case .rowwad: return "로와드 번역센터" }
    }
    var subtitle: String {
        switch self {
        case .hamid: return "Dr. Hamid Choi · Medina King Fahd Complex linked translation"
        case .rowwad: return "Rowwad Translation Center · Korean meaning translation"
        }
    }
    static func from(key: String?) -> KoreanEdition {
        KoreanEdition(rawValue: key ?? "") ?? .rowwad
    }
}

enum ReminderPortion: String, Codable, CaseIterable, Identifiable {
    case tenVerses = "ten_verses"
    case oneRuku = "one_ruku"
    case halfJuz = "half_juz"
    case oneSurah = "one_surah"

    var id: String { rawValue }
    var title: String {
        switch self {
        case .tenVerses: return "10 verses"
        case .oneRuku: return "1 ruku"
        case .halfJuz: return "Half juz"
        case .oneSurah: return "1 surah"
        }
    }
}

struct VerseTiming: Codable, Hashable {
    let surahNumber: Int
    let ayahNumber: Int
    let verseKey: String
    let timestampFromMs: Int64
    let timestampToMs: Int64
}

// MARK: - Prayer

enum PrayerCalculationMethod: String, Codable, CaseIterable, Identifiable {
    case muslimWorldLeague = "MUSLIM_WORLD_LEAGUE"
    case isna = "ISNA"
    case karachi = "KARACHI"
    case ummAlQura = "UMM_AL_QURA"

    var id: String { rawValue }
    /// Aladhan API method number (method=3 is Muslim World League, the Android default).
    var aladhanMethod: Int {
        switch self {
        case .muslimWorldLeague: return 3
        case .isna: return 2
        case .karachi: return 1
        case .ummAlQura: return 4
        }
    }
    var title: String {
        switch self {
        case .muslimWorldLeague: return "Muslim World League"
        case .isna: return "ISNA (North America)"
        case .karachi: return "Karachi"
        case .ummAlQura: return "Umm al-Qura"
        }
    }
}

enum AsrJuristicMethod: String, Codable, CaseIterable, Identifiable {
    case shafi = "SHAFI"
    case hanafi = "HANAFI"
    var id: String { rawValue }
    var title: String { self == .shafi ? "Shafi" : "Hanafi" }
}

enum PrayerSlot: String, Codable, CaseIterable {
    case fajr, sunrise, dhuhr, asr, maghrib, isha
    var title: String { rawValue.capitalized }
}

struct PrayerCityPreset: Identifiable, Codable, Hashable {
    let id: String
    let englishName: String
    let koreanName: String
    let urduName: String
    let latitude: Double
    let longitude: Double

    func localizedName(language: AppLanguage) -> String {
        switch language { case .korean: return koreanName; case .urdu: return urduName; case .english: return englishName }
    }
}

enum PrayerCityPresets {
    // Lat/lon copied exactly from Android PrayerModels.kt.
    static let defaultCities: [PrayerCityPreset] = [
        PrayerCityPreset(id: "seoul", englishName: "Seoul", koreanName: "서울", urduName: "سیئول", latitude: 37.5665, longitude: 126.9780),
        PrayerCityPreset(id: "busan", englishName: "Busan", koreanName: "부산", urduName: "بوسان", latitude: 35.1796, longitude: 129.0756),
        PrayerCityPreset(id: "ansan", englishName: "Ansan", koreanName: "안산", urduName: "انسان", latitude: 37.3219, longitude: 126.8309),
        PrayerCityPreset(id: "incheon", englishName: "Incheon", koreanName: "인천", urduName: "انچون", latitude: 37.4563, longitude: 126.7052),
        PrayerCityPreset(id: "fort_mcmurray", englishName: "Fort McMurray", koreanName: "포트맥머리", urduName: "فورٹ مکمرے", latitude: 56.7267, longitude: -111.3790),
        PrayerCityPreset(id: "toronto", englishName: "Toronto", koreanName: "토론토", urduName: "ٹورنٹو", latitude: 43.6532, longitude: -79.3832),
        PrayerCityPreset(id: "karachi", englishName: "Karachi", koreanName: "카라치", urduName: "کراچی", latitude: 24.8607, longitude: 67.0011),
        PrayerCityPreset(id: "makkah", englishName: "Makkah", koreanName: "메카", urduName: "مکہ مکرمہ", latitude: 21.4225, longitude: 39.8262)
    ]
    static func findById(_ id: String?) -> PrayerCityPreset {
        defaultCities.first { $0.id == id } ?? defaultCities[0]
    }
}

struct PrayerTimeRow: Identifiable {
    let slot: PrayerSlot
    let time: Date
    let isNext: Bool
    var id: PrayerSlot { slot }
}

// MARK: - Bookmarks

struct Bookmark: Identifiable, Codable, Hashable {
    let surahNumber: Int
    let ayahNumber: Int
    let arabicText: String
    let savedAt: Date
    var id: String { "\(surahNumber):\(ayahNumber)" }
}
