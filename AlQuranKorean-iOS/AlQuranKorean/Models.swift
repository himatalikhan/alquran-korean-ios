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
    /// iOS speech voice for reading the translation aloud (on-device TTS).
    var speechCode: String {
        switch self { case .korean: return "ko-KR"; case .urdu: return "ur-PK"; case .english: return "en-US" }
    }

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
    // Every Settings / Reader label, so the whole interface follows the
    // chosen language — not just the section titles.
    var settingsTitle: String {
        switch self { case .korean: return "설정"; case .urdu: return "ترتیبات"; case .english: return "Settings" }
    }
    var appLanguageLabel: String {
        switch self { case .korean: return "앱 언어"; case .urdu: return "ایپ کی زبان"; case .english: return "App language" }
    }
    var simpleModeLabel: String {
        switch self { case .korean: return "간단 모드"; case .urdu: return "سادہ موڈ"; case .english: return "Simple mode" }
    }
    var themeLabel: String {
        switch self { case .korean: return "테마"; case .urdu: return "تھیم"; case .english: return "Theme" }
    }
    var themeSystemLabel: String {
        switch self { case .korean: return "시스템"; case .urdu: return "سسٹم"; case .english: return "System" }
    }
    var themeLightLabel: String {
        switch self { case .korean: return "양피지 밝음"; case .urdu: return "ہلکا (پارچمنٹ)"; case .english: return "Parchment Light" }
    }
    var themeDarkLabel: String {
        switch self { case .korean: return "에메랄드 어둡게"; case .urdu: return "گہرا (زمرد)"; case .english: return "Emerald Dark" }
    }
    var koreanEditionSection: String {
        switch self { case .korean: return "한국어 번역판"; case .urdu: return "کورین ترجمہ ایڈیشن"; case .english: return "Korean translation edition" }
    }
    var editionLabel: String {
        switch self { case .korean: return "판"; case .urdu: return "ایڈیشن"; case .english: return "Edition" }
    }
    var arabicReciterLabel: String {
        switch self { case .korean: return "아랍어 낭송자"; case .urdu: return "عربی قاری"; case .english: return "Arabic reciter" }
    }
    var translationVoiceLabel: String {
        switch self { case .korean: return "번역 음성"; case .urdu: return "ترجمے کی آواز"; case .english: return "Translation voice" }
    }
    var modeLabel: String {
        switch self { case .korean: return "모드"; case .urdu: return "موڈ"; case .english: return "Mode" }
    }
    var playbackSpeedLabel: String {
        switch self { case .korean: return "재생 속도"; case .urdu: return "پلے بیک رفتار"; case .english: return "Playback speed" }
    }
    var tajweedLabel: String {
        switch self { case .korean: return "타지위드 색상 (간단)"; case .urdu: return "تجوید کے رنگ (سادہ)"; case .english: return "Tajweed colours (simplified)" }
    }
    var autoScrollLabel: String {
        switch self { case .korean: return "오디오 동기화 자동 스크롤"; case .urdu: return "آڈیو کے ساتھ خودکار اسکرول"; case .english: return "Auto-scroll on audio sync" }
    }
    var hidePlayerBarLabel: String {
        switch self { case .korean: return "하단 플레이어 숨기기"; case .urdu: return "نیچے والا پلیئر چھپائیں"; case .english: return "Hide bottom player bar" }
    }
    var showPlayerLabel: String {
        switch self { case .korean: return "플레이어 표시"; case .urdu: return "پلیئر دکھائیں"; case .english: return "Show player" }
    }
    var repeatLabel: String {
        switch self { case .korean: return "반복"; case .urdu: return "دہرائی"; case .english: return "Repeat" }
    }
    var repeatTimesLabel: String {
        switch self { case .korean: return "반복 횟수"; case .urdu: return "دہرانے کی تعداد"; case .english: return "Repeat count" }
    }
    var sleepTimerLabel: String {
        switch self { case .korean: return "수면 타이머"; case .urdu: return "نیند کا ٹائمر"; case .english: return "Sleep timer" }
    }
    var offLabel: String {
        switch self { case .korean: return "끔"; case .urdu: return "بند"; case .english: return "Off" }
    }
    var minuteShortLabel: String {
        switch self { case .korean: return "분"; case .urdu: return "منٹ"; case .english: return "min" }
    }
    var shareLabel: String {
        switch self { case .korean: return "공유"; case .urdu: return "شیئر کریں"; case .english: return "Share" }
    }
    var dailyReminderSection: String {
        switch self { case .korean: return "매일 알림"; case .urdu: return "روزانہ یاد دہانی"; case .english: return "Daily reminder" }
    }
    var dailyReminderLabel: String {
        switch self { case .korean: return "매일 꾸란 알림"; case .urdu: return "روزانہ قرآن یاد دہانی"; case .english: return "Daily Qur'an reminder" }
    }
    var timeLabel: String {
        switch self { case .korean: return "시간"; case .urdu: return "وقت"; case .english: return "Time" }
    }
    var portionLabel: String {
        switch self { case .korean: return "분량"; case .urdu: return "حصہ"; case .english: return "Portion" }
    }
    var calculationMethodLabel: String {
        switch self { case .korean: return "계산 방법"; case .urdu: return "حساب کا طریقہ"; case .english: return "Calculation method" }
    }
    var asrMethodLabel: String {
        switch self { case .korean: return "아스르 판정법"; case .urdu: return "عصر کا طریقہ"; case .english: return "Asr juristic method" }
    }
    var versionLabel: String {
        switch self { case .korean: return "버전"; case .urdu: return "ورژن"; case .english: return "Version" }
    }
    var aboutText: String {
        switch self {
        case .korean: return "알-쿠란 코리안 — 아랍어 우스마니 본문과 한국어, 우르두어, 영어 번역, 동기화된 낭송. 안드로이드 앱에서 가져옴 (패키지 com.zubairahmed.quranrecitation.korea, v8.0)."
        case .urdu: return "القرآن کورین — عربی عثمانی متن، کورین، اردو اور انگریزی تراجم، اور ہم آہنگ تلاوت۔ اینڈرائیڈ ایپ سے منتقل شدہ (پیکیج com.zubairahmed.quranrecitation.korea، v8.0)۔"
        case .english: return "Al-Quran Korean — Arabic Uthmani text with Korean, Urdu and English translations, and synced recitation. Ported from the Android app (package com.zubairahmed.quranrecitation.korea, v8.0)."
        }
    }
    var reminderSetPrefix: String {
        switch self { case .korean: return "알림 설정됨"; case .urdu: return "یاد دہانی مقرر"; case .english: return "Reminder set for" }
    }
    var displayModeLabel: String {
        switch self { case .korean: return "표시 모드"; case .urdu: return "ڈسپلے موڈ"; case .english: return "Display mode" }
    }
    var fontSizesLabel: String {
        switch self { case .korean: return "글꼴 크기"; case .urdu: return "فونٹ سائز"; case .english: return "Font sizes" }
    }
    var arabicFontLabel: String {
        switch self { case .korean: return "아랍어"; case .urdu: return "عربی"; case .english: return "Arabic" }
    }
    var koreanFontLabel: String {
        switch self { case .korean: return "한국어"; case .urdu: return "کورین"; case .english: return "Korean" }
    }
    var urduFontLabel: String {
        switch self { case .korean: return "우르두어"; case .urdu: return "اردو"; case .english: return "Urdu" }
    }
    var englishFontLabel: String {
        switch self { case .korean: return "영어"; case .urdu: return "انگریزی"; case .english: return "English" }
    }
    var translationsLabel: String {
        switch self { case .korean: return "번역"; case .urdu: return "تراجم"; case .english: return "Translations" }
    }
    var showUrduLabel: String {
        switch self { case .korean: return "우르두어 표시 (잘란드하리)"; case .urdu: return "اردو دکھائیں (جالندھری)"; case .english: return "Show Urdu (Jalandhry)" }
    }
    var showEnglishLabel: String {
        switch self { case .korean: return "영어 표시 (무프티 타키 우스마니)"; case .urdu: return "انگریزی دکھائیں (مفتی تقی عثمانی)"; case .english: return "Show English (Mufti Taqi Usmani)" }
    }
    var showFootnotesLabel: String {
        switch self { case .korean: return "각주 표시"; case .urdu: return "حواشی دکھائیں"; case .english: return "Show footnotes" }
    }
    var readerSettingsTitle: String {
        switch self { case .korean: return "읽기 설정"; case .urdu: return "مطالعہ کی ترتیبات"; case .english: return "Reader settings" }
    }
    var doneLabel: String {
        switch self { case .korean: return "완료"; case .urdu: return "مکمل"; case .english: return "Done" }
    }
    var retryLabel: String {
        switch self { case .korean: return "다시 시도"; case .urdu: return "دوبارہ کوشش کریں"; case .english: return "Retry" }
    }
    var loadingPrefix: String {
        switch self { case .korean: return "불러오는 중"; case .urdu: return "لوڈ ہو رہا ہے"; case .english: return "Loading" }
    }
    var speedLabel: String {
        switch self { case .korean: return "속도"; case .urdu: return "رفتار"; case .english: return "Speed" }
    }
    var stopLabel: String {
        switch self { case .korean: return "정지"; case .urdu: return "روکیں"; case .english: return "Stop" }
    }
    var translationAudioLabel: String {
        switch self { case .korean: return "번역 오디오"; case .urdu: return "ترجمے کی آڈیو"; case .english: return "translation audio" }
    }
    // Mushaf view footer labels (build 3): these were hardcoded English —
    // the header language switch must change them too, like everything else.
    var playThisPageLabel: String {
        switch self { case .korean: return "이 페이지 재생"; case .urdu: return "یہ صفحہ چلائیں"; case .english: return "Play this page" }
    }
    func playingAyahLabel(_ ayah: Int) -> String {
        switch self { case .korean: return "재생 중인 아야 \(ayah)"; case .urdu: return "آیت \(ayah) چل رہی ہے"; case .english: return "Playing ayah \(ayah)" }
    }
    func pageOfLabel(_ page: Int, total: Int) -> String {
        switch self { case .korean: return "\(page)/\(total) 페이지"; case .urdu: return "صفحہ \(page) از \(total)"; case .english: return "Page \(page) of \(total)" }
    }
    var bookmarksTitle: String {
        switch self { case .korean: return "책갈피"; case .urdu: return "نشانیاں"; case .english: return "Bookmarks" }
    }
    var noBookmarksLabel: String {
        switch self { case .korean: return "아직 책갈피가 없습니다"; case .urdu: return "ابھی کوئی نشانی نہیں ہے"; case .english: return "No bookmarks yet" }
    }
    var bookmarksHint: String {
        switch self { case .korean: return "절 옆의 책갈피 아이콘을 눌러 여기에 저장하세요."; case .urdu: return "کسی آیت کے پاس نشانی کے نشان کو دبائیں تاکہ یہ یہاں محفوظ ہو۔"; case .english: return "Tap the bookmark icon beside a verse to save it here." }
    }
    var prayerQiblaTitle: String {
        switch self { case .korean: return "기도 및 키블라"; case .urdu: return "نماز اور قبلہ"; case .english: return "Prayer & Qibla" }
    }
    var cityLabel: String {
        switch self { case .korean: return "도시"; case .urdu: return "شہر"; case .english: return "City" }
    }
    var qiblaDirectionLabel: String {
        switch self { case .korean: return "키블라 방향"; case .urdu: return "قبلے کی سمت"; case .english: return "Qibla direction" }
    }
    var fromTrueNorth: String {
        switch self { case .korean: return "북쪽 기준"; case .urdu: return "شمال سے"; case .english: return "from True North" }
    }
    var nextPrayerPrefix: String {
        switch self { case .korean: return "다음 기도"; case .urdu: return "اگلی نماز"; case .english: return "Next prayer" }
    }
    var nextLabel: String {
        switch self { case .korean: return "다음"; case .urdu: return "اگلی"; case .english: return "NEXT" }
    }
    var creditArabicText: String {
        switch self { case .korean: return "아랍어 우스마니 본문"; case .urdu: return "عربی عثمانی متن"; case .english: return "Arabic Uthmani text" }
    }
    var creditKoreanTranslation: String {
        switch self { case .korean: return "한국어 번역"; case .urdu: return "کورین ترجمہ"; case .english: return "Korean translation" }
    }
    var creditUrduTranslation: String {
        switch self { case .korean: return "우르두어 번역"; case .urdu: return "اردو ترجمہ"; case .english: return "Urdu translation" }
    }
    var creditEnglishTranslation: String {
        switch self { case .korean: return "영어 번역"; case .urdu: return "انگریزی ترجمہ"; case .english: return "English translation" }
    }
    var creditArabicRecitation: String {
        switch self { case .korean: return "아랍어 낭송"; case .urdu: return "عربی تلاوت"; case .english: return "Arabic recitation" }
    }
    var creditKoreanRecitation: String {
        switch self { case .korean: return "한국어 낭송"; case .urdu: return "کورین تلاوت"; case .english: return "Korean recitation" }
    }
    var creditFullSurah: String {
        switch self { case .korean: return "전체 수라 낭송"; case .urdu: return "مکمل سورہ تلاوت"; case .english: return "Full-surah recitation" }
    }
    var creditKoreanStream: String {
        switch self { case .korean: return "한국어 오디오 스트림"; case .urdu: return "کورین آڈیو اسٹریم"; case .english: return "Korean audio stream" }
    }

    /// Translation voices offered for this interface language. Korean-only
    /// options (QuranEnc voice) are not shown for Urdu/English, and Urdu /
    /// English voices are not shown for Korean.
    var availableTranslationVoices: [TranslationVoice] {
        switch self {
        case .korean: return [.device, .koreanQuranEnc]
        case .urdu: return [.device, .urduShamshad, .urduFarhat]
        case .english: return [.device, .englishIbrahimWalk]
        }
    }

    /// Recitation modes offered for this interface language. The Korean
    /// full-surah (Aswat/Waheed) mode is a Korean recitation option, so it
    /// is only listed when the interface is Korean.
    var availableRecitationModes: [RecitationMode] {
        switch self {
        case .korean: return RecitationMode.allCases
        default: return RecitationMode.allCases.filter { $0 != .aswatFullSurah }
        }
    }
    var isRTL: Bool { self == .urdu }
    static func from(code: String?) -> AppLanguage {
        AppLanguage(rawValue: code ?? "") ?? .korean
    }
}

enum DisplayMode: String, Codable, CaseIterable {
    case sideBySide, stacked, arabicOnly, translationOnly, mushaf

    func localizedTitle(language: AppLanguage) -> String {
        switch (self, language) {
        case (.sideBySide, .korean): return "나란히"
        case (.sideBySide, .urdu): return "ساتھ ساتھ"
        case (.sideBySide, .english): return "Side by side"
        case (.stacked, .korean): return "쌓기"
        case (.stacked, .urdu): return "اوپر نیچے"
        case (.stacked, .english): return "Stacked"
        case (.arabicOnly, .korean): return "아랍어만"
        case (.arabicOnly, .urdu): return "صرف عربی"
        case (.arabicOnly, .english): return "Arabic only"
        case (.translationOnly, .korean): return "번역만"
        case (.translationOnly, .urdu): return "صرف ترجمہ"
        case (.translationOnly, .english): return "Translation only"
        case (.mushaf, .korean): return "무스하프 (15행)"
        case (.mushaf, .urdu): return "مصحف (15 سطریں)"
        case (.mushaf, .english): return "Mushaf (15 lines)"
        }
    }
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

/// Voice used to read the translation aloud after each Arabic ayah
/// (bilingual / translation modes). Recorded voices are real per-ayah
/// MP3s, verified live on 2026-11-30 — EveryAyah hosts Urdu and English
/// translation audio; QuranEnc hosts NO Korean translation audio (404),
/// so that option falls back to the device voice.
enum TranslationVoice: String, CaseIterable, Identifiable {
    case device = "device"               // device TTS, in the interface language
    case urduShamshad = "urdu_shamshad" // EveryAyah: Shamshad Ali Khan, 46kbps
    case urduFarhat = "urdu_farhat"     // EveryAyah: Farhat Hashmi
    case englishIbrahimWalk = "english_ibrahim_walk" // EveryAyah: Ibrahim Walk, Saheeh Intl.
    case koreanQuranEnc = "korean_quranenc"          // QuranEnc (unavailable — falls back to device voice)

    var id: String { rawValue }

    var label: String { localizedLabel(language: .english) }

    func localizedLabel(language: AppLanguage) -> String {
        switch (self, language) {
        case (.device, .korean): return "기기 음성 (번역 읽기)"
        case (.device, .urdu): return "ڈیوائس کی آواز (ترجمہ پڑھیں)"
        case (.device, .english): return "Device voice (reads translation)"
        case (.urduShamshad, .korean): return "우르두어 — 샴샤드 알리 칸"
        case (.urduShamshad, .urdu): return "اردو — شمشاد علی خان"
        case (.urduShamshad, .english): return "Urdu — Shamshad Ali Khan"
        case (.urduFarhat, .korean): return "우르두어 — 파르하트 하시미"
        case (.urduFarhat, .urdu): return "اردو — فرحت ہاشمی"
        case (.urduFarhat, .english): return "Urdu — Farhat Hashmi"
        case (.englishIbrahimWalk, .korean): return "영어 — 이브라힘 워크 (사히흐 인터내셔널)"
        case (.englishIbrahimWalk, .urdu): return "انگریزی — ابراہیم واک (صحیح انٹرنیشنل)"
        case (.englishIbrahimWalk, .english): return "English — Ibrahim Walk (Saheeh Intl.)"
        case (.koreanQuranEnc, .korean): return "한국어 — QuranEnc"
        case (.koreanQuranEnc, .urdu): return "کورین — QuranEnc"
        case (.koreanQuranEnc, .english): return "Korean — QuranEnc"
        }
    }

    /// EveryAyah folder under https://everyayah.com/data/ (nil = QuranEnc / device).
    var everyAyahFolder: String? {
        switch self {
        case .urduShamshad: return "translations/urdu_shamshad_ali_khan_46kbps"
        case .urduFarhat: return "translations/urdu_farhat_hashmi"
        case .englishIbrahimWalk: return "English/Sahih_Intnl_Ibrahim_Walk_192kbps"
        default: return nil
        }
    }

    /// Language of the translation this voice reads — for the TTS fallback.
    var language: AppLanguage {
        switch self {
        case .urduShamshad, .urduFarhat: return .urdu
        case .englishIbrahimWalk: return .english
        case .koreanQuranEnc: return .korean
        case .device: return .korean // unused; device voice uses the interface language
        }
    }
}

/// Hifz repeat scope. One ayah = repeat each ayah N times, then move on
/// (the classic memorization drill). From here = repeat the stretch from
/// the ayah playback started at to the end of the surah, N times, then
/// stop. Whole surah = repeat the surah N times, then stop.
enum RepeatScope: String, Codable, CaseIterable, Identifiable {
    case off
    case oneAyah
    case fromHere
    case wholeSurah

    var id: String { rawValue }

    func localizedTitle(language: AppLanguage) -> String {
        switch (self, language) {
        case (.off, .korean): return "반복 안 함"
        case (.off, .urdu): return "دہرائی بند"
        case (.off, .english): return "Off"
        case (.oneAyah, .korean): return "이 구절 반복"
        case (.oneAyah, .urdu): return "یہی آیت دہرائیں"
        case (.oneAyah, .english): return "Repeat this ayah"
        case (.fromHere, .korean): return "여기부터 끝까지 반복"
        case (.fromHere, .urdu): return "یہاں سے آخر تک دہرائیں"
        case (.fromHere, .english): return "Repeat from here to end"
        case (.wholeSurah, .korean): return "수라 전체 반복"
        case (.wholeSurah, .urdu): return "پوری سورہ دہرائیں"
        case (.wholeSurah, .english): return "Repeat whole surah"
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
        case .aswatFullSurah: return "와히드 + 한국어"
        case .saudAlShuraimFullSurah: return "사우드 + 한국어"
        }
    }
    var title: String { localizedTitle(language: .english) }

    func localizedTitle(language: AppLanguage) -> String {
        switch (self, language) {
        case (.bilingualVerseSync, .korean): return "아랍어+번역"
        case (.bilingualVerseSync, .urdu): return "عربی + ترجمہ"
        case (.bilingualVerseSync, .english): return "Arabic + Translation"
        case (.arabicVerseSync, .korean): return "아랍어 · 알 샤트리"
        case (.arabicVerseSync, .urdu): return "عربی · الشاطری"
        case (.arabicVerseSync, .english): return "Arabic · Al-Shatri"
        case (.koreanVerseSync, .korean): return "번역 낭송"
        case (.koreanVerseSync, .urdu): return "ترجمہ کی تلاوت"
        case (.koreanVerseSync, .english): return "Translation Verse Sync"
        case (.aswatFullSurah, .korean): return "와히드 + 한국어"
        case (.aswatFullSurah, .urdu): return "وحید + کورین"
        case (.aswatFullSurah, .english): return "Waheed + Korean"
        case (.saudAlShuraimFullSurah, .korean): return "사우드 + 한국어"
        case (.saudAlShuraimFullSurah, .urdu): return "سعود + کورین"
        case (.saudAlShuraimFullSurah, .english): return "Saud + Korean"
        }
    }
    var reciterLabel: String {
        switch self {
        case .bilingualVerseSync: return "Abu Bakr Al-Shatri"
        case .arabicVerseSync: return "Abu Bakr Al-Shatri"
        case .koreanVerseSync: return "Translation voice"
        case .aswatFullSurah: return "Waheed Zafar Qasmi + Korean"
        case .saudAlShuraimFullSurah: return "Saud Al-Shuraim + Korean"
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
    var title: String { localizedTitle(language: .english) }

    func localizedTitle(language: AppLanguage) -> String {
        switch (self, language) {
        case (.tenVerses, .korean): return "10절"
        case (.tenVerses, .urdu): return "10 آیات"
        case (.tenVerses, .english): return "10 verses"
        case (.oneRuku, .korean): return "1루쿠"
        case (.oneRuku, .urdu): return "1 رکوع"
        case (.oneRuku, .english): return "1 ruku"
        case (.halfJuz, .korean): return "반 주즈"
        case (.halfJuz, .urdu): return "نصف پارہ"
        case (.halfJuz, .english): return "Half juz"
        case (.oneSurah, .korean): return "1수라"
        case (.oneSurah, .urdu): return "1 سورہ"
        case (.oneSurah, .english): return "1 surah"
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
