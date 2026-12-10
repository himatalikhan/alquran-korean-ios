// Models.swift
// Port of com.example.model.QuranModels + PrayerModels (Android/Kotlin).
// No third-party dependencies.

import Foundation
import SwiftUI // Build 8 — AppThemeMode palette is SwiftUI Color.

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
        case .hindi: return self == .makkah ? "मक्की" : "मदनी"
        case .spanish: return self == .makkah ? "de La Meca" : "de Medina"
        case .bengali: return self == .makkah ? "মক্কী" : "মাদানী"
        }
    }
}

enum AppLanguage: String, Codable, CaseIterable, Identifiable {
    case korean = "ko"
    case urdu = "ur"
    case english = "en"
    case hindi = "hi"
    case spanish = "es"
    case bengali = "bn"

    var id: String { rawValue }
    /// iOS speech voice for reading the translation aloud (on-device TTS).
    var speechCode: String {
        switch self { case .korean: return "ko-KR"; case .urdu: return "ur-PK"; case .english: return "en-US"; case .hindi: return "hi-IN"; case .spanish: return "es-ES"; case .bengali: return "bn-BD" }
    }

    var nativeLabel: String {
        switch self { case .korean: return "한국어"; case .urdu: return "اردو"; case .english: return "English"; case .hindi: return "हिन्दी"; case .spanish: return "Español"; case .bengali: return "বাংলা" }
    }

    // Main-screen UI labels, so the interface itself follows the chosen language.
    var continueReading: String {
        switch self { case .korean: return "계속 읽기"; case .urdu: return "جاری رکھیں"; case .english: return "Continue reading"; case .hindi: return "पढ़ना जारी रखें"; case .spanish: return "Seguir leyendo"; case .bengali: return "পড়া চালিয়ে যান" }
    }
    var searchPrompt: String {
        switch self { case .korean: return "수라, 번호 또는 아랍어 이름 검색"; case .urdu: return "سورہ، نمبر یا عربی نام تلاش کریں"; case .english: return "Search Surah, number, or Arabic name"; case .hindi: return "सूरह, संख्या या अरबी नाम खोजें"; case .spanish: return "Buscar Surah, número o nombre árabe"; case .bengali: return "সূরা, সংখ্যা বা আরবি নাম খুঁজুন" }
    }
    var allSurahsLabel: String {
        switch self { case .korean: return "전체 114"; case .urdu: return "تمام 114"; case .english: return "All 114"; case .hindi: return "सभी 114"; case .spanish: return "Las 114"; case .bengali: return "সব 114" }
    }
    var makkanLabel: String {
        switch self { case .korean: return "메카"; case .urdu: return "مکی"; case .english: return "Makkan"; case .hindi: return "मक्की"; case .spanish: return "de La Meca"; case .bengali: return "মক্কী" }
    }
    var madinanLabel: String {
        switch self { case .korean: return "메디나"; case .urdu: return "مدنی"; case .english: return "Madinan"; case .hindi: return "मदनी"; case .spanish: return "de Medina"; case .bengali: return "মাদানী" }
    }
    var surahsTab: String {
        switch self { case .korean: return "수라"; case .urdu: return "سورتیں"; case .english: return "Surahs"; case .hindi: return "सूरहें"; case .spanish: return "Suras"; case .bengali: return "সূরা" }
    }
    var bookmarksTab: String {
        switch self { case .korean: return "책갈피"; case .urdu: return "نشانیاں"; case .english: return "Bookmarks"; case .hindi: return "बुकमार्क"; case .spanish: return "Favoritos"; case .bengali: return "বুকমার্ক" }
    }
    var prayerTab: String {
        switch self { case .korean: return "기도"; case .urdu: return "نماز"; case .english: return "Prayer"; case .hindi: return "नमाज़"; case .spanish: return "Oración"; case .bengali: return "নামাজ" }
    }
    var settingsTab: String {
        switch self { case .korean: return "설정"; case .urdu: return "ترتیبات"; case .english: return "Settings"; case .hindi: return "सेटिंग्स"; case .spanish: return "Configuración"; case .bengali: return "সেটিংস" }
    }
    var readingSection: String {
        switch self { case .korean: return "읽기"; case .urdu: return "مطالعہ"; case .english: return "Reading"; case .hindi: return "पढ़ना"; case .spanish: return "Lectura"; case .bengali: return "পড়া" }
    }
    var languageSection: String {
        switch self { case .korean: return "언어"; case .urdu: return "زبان"; case .english: return "Language"; case .hindi: return "भाषा"; case .spanish: return "Idioma"; case .bengali: return "ভাষা" }
    }
    var appearanceSection: String {
        switch self { case .korean: return "모양"; case .urdu: return "ظاہری شکل"; case .english: return "Appearance"; case .hindi: return "दिखावट"; case .spanish: return "Apariencia"; case .bengali: return "চেহারা" }
    }
    var recitationSection: String {
        switch self { case .korean: return "낭송"; case .urdu: return "تلاوت"; case .english: return "Recitation"; case .hindi: return "तिलावत"; case .spanish: return "Recitación"; case .bengali: return "রেসিটেশন" }
    }
    var prayerSection: String {
        switch self { case .korean: return "기도"; case .urdu: return "نماز"; case .english: return "Prayer"; case .hindi: return "नमाज़"; case .spanish: return "Oración"; case .bengali: return "নামাজ" }
    }
    var creditsSection: String {
        switch self { case .korean: return "출처"; case .urdu: return "حوالہ جات"; case .english: return "Credits & attribution"; case .hindi: return "श्रेय और आभार"; case .spanish: return "Créditos y atribución"; case .bengali: return "কৃতিত্ব ও স্বীকৃতি" }
    }
    var aboutSection: String {
        switch self { case .korean: return "정보"; case .urdu: return "تعارف"; case .english: return "About"; case .hindi: return "परिचय"; case .spanish: return "Acerca de"; case .bengali: return "সম্পর্কে" }
    }
    // Every Settings / Reader label, so the whole interface follows the
    // chosen language — not just the section titles.
    var settingsTitle: String {
        switch self { case .korean: return "설정"; case .urdu: return "ترتیبات"; case .english: return "Settings"; case .hindi: return "सेटिंग्स"; case .spanish: return "Configuración"; case .bengali: return "সেটিংস" }
    }
    var appLanguageLabel: String {
        switch self { case .korean: return "앱 언어"; case .urdu: return "ایپ کی زبان"; case .english: return "App language"; case .hindi: return "ऐप की भाषा"; case .spanish: return "Idioma de la app"; case .bengali: return "অ্যাপের ভাষা" }
    }
    var simpleModeLabel: String {
        switch self { case .korean: return "간단 모드"; case .urdu: return "سادہ موڈ"; case .english: return "Simple mode"; case .hindi: return "सरल मोड"; case .spanish: return "Modo simple"; case .bengali: return "সহজ মোড" }
    }
    var themeLabel: String {
        switch self { case .korean: return "테마"; case .urdu: return "تھیم"; case .english: return "Theme"; case .hindi: return "थीम"; case .spanish: return "Tema"; case .bengali: return "থিম" }
    }
    var themeSystemLabel: String {
        switch self { case .korean: return "시스템"; case .urdu: return "سسٹم"; case .english: return "System"; case .hindi: return "सिस्टम"; case .spanish: return "Sistema"; case .bengali: return "সিস্টেম" }
    }
    var themeLightLabel: String {
        // Build 8 — the day theme is clean off-white/white, no yellow or
        // cream tint, so it is named "Day Light", not "Parchment Light".
        switch self { case .korean: return "낮 밝음"; case .urdu: return "روشن (دن)"; case .english: return "Day Light"; case .hindi: return "हल्का (दिन)"; case .spanish: return "Claro (día)"; case .bengali: return "দিনের আলো" }
    }
    var themeDarkLabel: String {
        switch self { case .korean: return "에메랄드 어둡게"; case .urdu: return "گہرا (زمرد)"; case .english: return "Emerald Dark"; case .hindi: return "गहरा (ज़ुमरुद)"; case .spanish: return "Esmeralda oscuro"; case .bengali: return "এমারেল্ড ডার্ক" }
    }
    // Build 8 — second dark theme: blacker than Emerald Dark, same gold
    // accents, white text. Offered in Settings next to Emerald Dark.
    var themeEmeraldBlackLabel: String {
        switch self { case .korean: return "에메랄드 블랙"; case .urdu: return "سیاہ (زمرد)"; case .english: return "Emerald Black"; case .hindi: return "काला (ज़ुमरुद)"; case .spanish: return "Esmeralda negro"; case .bengali: return "এমারেল্ড কালো" }
    }
    // Build 10 — Sepia Sandstone, ported from the Android app (review
    // 2026-12-09): warm paper theme, bronze accent, espresso text.
    var themeSepiaLabel: String {
        switch self { case .korean: return "세피아 샌드스톤"; case .urdu: return "سیپیا سینڈ اسٹون"; case .english: return "Sepia Sandstone"; case .hindi: return "सेपिया सैंडस्टोन"; case .spanish: return "Sepia arenisca"; case .bengali: return "সেপিয়া স্যান্ডস্টোন" }
    }
    // Build 10 — player-bar seek buttons (±10 s, Android parity).
    var seekBackLabel: String {
        switch self { case .korean: return "10초 뒤로"; case .urdu: return "10 سیکنڈ پیچھے"; case .english: return "Back 10 seconds"; case .hindi: return "10 सेकंड पीछे"; case .spanish: return "Atrás 10 segundos"; case .bengali: return "১০ সেকেন্ড পেছনে" }
    }
    var seekForwardLabel: String {
        switch self { case .korean: return "10초 앞으로"; case .urdu: return "10 سیکنڈ آگے"; case .english: return "Forward 10 seconds"; case .hindi: return "10 सेकंड आगे"; case .spanish: return "Adelante 10 segundos"; case .bengali: return "১০ সেকেন্ড সামনে" }
    }
    // Build 10 — shown in the player bar while auto-reconnect retries
    // after a network drop (Android parity).
    var reconnectingLabel: String {
        switch self { case .korean: return "다시 연결하는 중…"; case .urdu: return "دوبارہ جوڑا جا رہا ہے…"; case .english: return "Reconnecting…"; case .hindi: return "फिर से जुड़ रहा है…"; case .spanish: return "Reconectando…"; case .bengali: return "আবার সংযোগ করা হচ্ছে…" }
    }
    var koreanEditionSection: String {
        switch self { case .korean: return "한국어 번역판"; case .urdu: return "کورین ترجمہ ایڈیشن"; case .english: return "Korean translation edition"; case .hindi: return "कोरियाई अनुवाद संस्करण"; case .spanish: return "Edición de traducción coreana"; case .bengali: return "কোরীয় অনুবাদ সংস্করণ" }
    }
    var englishEditionSection: String {
        switch self { case .korean: return "영어 번역판"; case .urdu: return "انگریزی ترجمہ ایڈیشن"; case .english: return "English translation edition"; case .hindi: return "अंग्रेज़ी अनुवाद संस्करण"; case .spanish: return "Edición de traducción en inglés"; case .bengali: return "ইংরেজি অনুবাদ সংস্করণ" }
    }
    var editionLabel: String {
        switch self { case .korean: return "판"; case .urdu: return "ایڈیشن"; case .english: return "Edition"; case .hindi: return "संस्करण"; case .spanish: return "Edición"; case .bengali: return "সংস্করণ" }
    }
    var arabicReciterLabel: String {
        switch self { case .korean: return "아랍어 낭송자"; case .urdu: return "عربی قاری"; case .english: return "Arabic reciter"; case .hindi: return "अरबी क़ारी"; case .spanish: return "Recitador árabe"; case .bengali: return "আরবি আবৃত্তিকারী" }
    }
    var translationVoiceLabel: String {
        switch self { case .korean: return "번역 음성"; case .urdu: return "ترجمے کی آواز"; case .english: return "Translation voice"; case .hindi: return "अनुवाद की आवाज़"; case .spanish: return "Voz de traducción"; case .bengali: return "অনুবাদের কণ্ঠ" }
    }
    var modeLabel: String {
        switch self { case .korean: return "모드"; case .urdu: return "موڈ"; case .english: return "Mode"; case .hindi: return "मोड"; case .spanish: return "Modo"; case .bengali: return "মোড" }
    }
    var playbackSpeedLabel: String {
        switch self { case .korean: return "재생 속도"; case .urdu: return "پلے بیک رفتار"; case .english: return "Playback speed"; case .hindi: return "प्लेबैक गति"; case .spanish: return "Velocidad de reproducción"; case .bengali: return "প্লেব্যাক গতি" }
    }
    var tajweedLabel: String {
        switch self { case .korean: return "타지위드 색상 (간단)"; case .urdu: return "تجوید کے رنگ (سادہ)"; case .english: return "Tajweed colours (simplified)"; case .hindi: return "तजवीद के रंग (सरल)"; case .spanish: return "Colores de Tajweed (simplificado)"; case .bengali: return "তাজবীদের রং (সরলীকৃত)" }
    }
    var autoScrollLabel: String {
        switch self { case .korean: return "오디오 동기화 자동 스크롤"; case .urdu: return "آڈیو کے ساتھ خودکار اسکرول"; case .english: return "Auto-scroll on audio sync"; case .hindi: return "ऑडियो के साथ ऑटो-स्क्रॉल"; case .spanish: return "Desplazamiento automático"; case .bengali: return "অডিওর সাথে অটো স্ক্রল" }
    }
    var hidePlayerBarLabel: String {
        switch self { case .korean: return "하단 플레이어 숨기기"; case .urdu: return "نیچے والا پلیئر چھپائیں"; case .english: return "Hide bottom player bar"; case .hindi: return "नीचे वाला प्लेयर छिपाएँ"; case .spanish: return "Ocultar el reproductor inferior"; case .bengali: return "নিচের প্লেয়ার বার লুকান" }
    }
    // Build 8 — main Settings toggle: keep the screen on while reading
    // or reciting, instead of letting it sleep.
    var keepScreenOnLabel: String {
        switch self { case .korean: return "화면 켜짐 유지"; case .urdu: return "اسکرین آن رکھیں"; case .english: return "Keep screen on"; case .hindi: return "स्क्रीन चालू रखें"; case .spanish: return "Mantener la pantalla encendida"; case .bengali: return "স্ক্রিন চালু রাখুন" }
    }
    var showPlayerLabel: String {
        switch self { case .korean: return "플레이어 표시"; case .urdu: return "پلیئر دکھائیں"; case .english: return "Show player"; case .hindi: return "प्लेयर दिखाएँ"; case .spanish: return "Mostrar reproductor"; case .bengali: return "প্লেয়ার দেখান" }
    }
    var repeatLabel: String {
        switch self { case .korean: return "반복"; case .urdu: return "دہرائی"; case .english: return "Repeat"; case .hindi: return "दोहराएँ"; case .spanish: return "Repetir"; case .bengali: return "পুনরাবৃত্তি" }
    }
    var repeatTimesLabel: String {
        switch self { case .korean: return "반복 횟수"; case .urdu: return "دہرانے کی تعداد"; case .english: return "Repeat count"; case .hindi: return "दोहराने की संख्या"; case .spanish: return "Número de repeticiones"; case .bengali: return "পুনরাবৃত্তির সংখ্যা" }
    }
    var sleepTimerLabel: String {
        switch self { case .korean: return "수면 타이머"; case .urdu: return "نیند کا ٹائمر"; case .english: return "Sleep timer"; case .hindi: return "स्लीप टाइमर"; case .spanish: return "Temporizador de sueño"; case .bengali: return "স্লিপ টাইমার" }
    }
    var offLabel: String {
        switch self { case .korean: return "끔"; case .urdu: return "بند"; case .english: return "Off"; case .hindi: return "बंद"; case .spanish: return "Apagado"; case .bengali: return "বন্ধ" }
    }
    var minuteShortLabel: String {
        switch self { case .korean: return "분"; case .urdu: return "منٹ"; case .english: return "min"; case .hindi: return "मिनट"; case .spanish: return "min"; case .bengali: return "মিনিট" }
    }
    var shareLabel: String {
        switch self { case .korean: return "공유"; case .urdu: return "شیئر کریں"; case .english: return "Share"; case .hindi: return "शेयर करें"; case .spanish: return "Compartir"; case .bengali: return "শেয়ার করুন" }
    }
    var dailyReminderSection: String {
        switch self { case .korean: return "매일 알림"; case .urdu: return "روزانہ یاد دہانی"; case .english: return "Daily reminder"; case .hindi: return "दैनिक याद दिलाना"; case .spanish: return "Recordatorio diario"; case .bengali: return "দৈনিক অনুস্মারক" }
    }
    var dailyReminderLabel: String {
        switch self { case .korean: return "매일 꾸란 알림"; case .urdu: return "روزانہ قرآن یاد دہانی"; case .english: return "Daily Qur'an reminder"; case .hindi: return "दैनिक क़ुरआन याद दिलाना"; case .spanish: return "Recordatorio diario del Corán"; case .bengali: return "দৈনিক কুরআন অনুস্মারক" }
    }
    var timeLabel: String {
        switch self { case .korean: return "시간"; case .urdu: return "وقت"; case .english: return "Time"; case .hindi: return "समय"; case .spanish: return "Hora"; case .bengali: return "সময়" }
    }
    var portionLabel: String {
        switch self { case .korean: return "분량"; case .urdu: return "حصہ"; case .english: return "Portion"; case .hindi: return "हिस्सा"; case .spanish: return "Parte"; case .bengali: return "অংশ" }
    }
    var calculationMethodLabel: String {
        switch self { case .korean: return "계산 방법"; case .urdu: return "حساب کا طریقہ"; case .english: return "Calculation method"; case .hindi: return "गणना विधि"; case .spanish: return "Método de cálculo"; case .bengali: return "গণনার পদ্ধতি" }
    }
    var asrMethodLabel: String {
        switch self { case .korean: return "아스르 판정법"; case .urdu: return "عصر کا طریقہ"; case .english: return "Asr juristic method"; case .hindi: return "अस्र का फ़िक़ही तरीक़ा"; case .spanish: return "Método jurídico de Asr"; case .bengali: return "আসরের ফিকহি পদ্ধতি" }
    }
    var versionLabel: String {
        switch self { case .korean: return "버전"; case .urdu: return "ورژن"; case .english: return "Version"; case .hindi: return "संस्करण"; case .spanish: return "Versión"; case .bengali: return "সংস্করণ" }
    }
    var aboutText: String {
        switch self {
        case .korean: return "알-쿠란 코리안 — 아랍어 우스마니 본문과 한국어, 우르두어, 영어, 힌디어, 스페인어, 벵골어 번역, 동기화된 낭송. 안드로이드 앱에서 가져옴 (패키지 com.zubairahmed.quranrecitation.korea, v8.0)."
        case .urdu: return "القرآن کورین — عربی عثمانی متن، کورین، اردو، انگریزی، ہندی، ہسپانوی اور بنگالی تراجم، اور ہم آہنگ تلاوت۔ اینڈرائیڈ ایپ سے منتقل شدہ (پیکیج com.zubairahmed.quranrecitation.korea، v8.0)۔"
        case .english: return "Al Quran — Arabic Uthmani text with Korean, Urdu, English, Hindi, Spanish and Bengali translations, and synced recitation. Ported from the Android app (package com.zubairahmed.quranrecitation.korea, v8.0)."
        case .hindi: return "अल-क़ुरआन कोरियन — अरबी उस्मानी पाठ, कोरियाई, उर्दू, अंग्रेज़ी, हिंदी, स्पेनिश और बंगाली अनुवाद, और समकालिक तिलावत। एंड्रॉइड ऐप से लाया गया (पैकेज com.zubairahmed.quranrecitation.korea, v8.0)।"
        case .spanish: return "Al Quran — texto árabe uthmani con traducciones al coreano, urdu, inglés, hindi, español y bengalí, y recitación sincronizada. Portado de la app de Android (paquete com.zubairahmed.quranrecitation.korea, v8.0)."
        case .bengali: return "আল-কুরআন কোরিয়ান — আরবি উসমানী পাঠ, কোরীয়, উর্দু, ইংরেজি, হিন্দি, স্পেনীয় ও বাংলা অনুবাদ এবং সমন্বিত তিলাওয়াত। অ্যান্ড্রয়েড অ্যাপ থেকে আনা (প্যাকেজ com.zubairahmed.quranrecitation.korea, v8.0)।"
        }
    }
    var reminderSetPrefix: String {
        switch self { case .korean: return "알림 설정됨"; case .urdu: return "یاد دہانی مقرر"; case .english: return "Reminder set for"; case .hindi: return "याद दिलाना तय किया गया"; case .spanish: return "Recordatorio fijado para"; case .bengali: return "অনুস্মারক নির্ধারণ করা হয়েছে" }
    }
    var displayModeLabel: String {
        switch self { case .korean: return "표시 모드"; case .urdu: return "ڈسپلے موڈ"; case .english: return "Display mode"; case .hindi: return "प्रदर्शन मोड"; case .spanish: return "Modo de visualización"; case .bengali: return "প্রদর্শন মোড" }
    }
    var fontSizesLabel: String {
        switch self { case .korean: return "글꼴 크기"; case .urdu: return "فونٹ سائز"; case .english: return "Font sizes"; case .hindi: return "फ़ॉन्ट आकार"; case .spanish: return "Tamaños de fuente"; case .bengali: return "ফন্টের আকার" }
    }
    var arabicFontLabel: String {
        switch self { case .korean: return "아랍어"; case .urdu: return "عربی"; case .english: return "Arabic"; case .hindi: return "अरबी"; case .spanish: return "Árabe"; case .bengali: return "আরবি" }
    }
    var koreanFontLabel: String {
        switch self { case .korean: return "한국어"; case .urdu: return "کورین"; case .english: return "Korean"; case .hindi: return "कोरियाई"; case .spanish: return "Coreano"; case .bengali: return "কোরীয়" }
    }
    var urduFontLabel: String {
        switch self { case .korean: return "우르두어"; case .urdu: return "اردو"; case .english: return "Urdu"; case .hindi: return "उर्दू"; case .spanish: return "Urdu"; case .bengali: return "উর্দু" }
    }
    var englishFontLabel: String {
        switch self { case .korean: return "영어"; case .urdu: return "انگریزی"; case .english: return "English"; case .hindi: return "अंग्रेज़ी"; case .spanish: return "Inglés"; case .bengali: return "ইংরেজি" }
    }
    var translationsLabel: String {
        switch self { case .korean: return "번역"; case .urdu: return "تراجم"; case .english: return "Translations"; case .hindi: return "अनुवाद"; case .spanish: return "Traducciones"; case .bengali: return "অনুবাদ" }
    }
    var showUrduLabel: String {
        switch self { case .korean: return "우르두어 표시 (잘란드하리)"; case .urdu: return "اردو دکھائیں (جالندھری)"; case .english: return "Show Urdu (Jalandhry)"; case .hindi: return "उर्दू दिखाएँ (जालंधरी)"; case .spanish: return "Mostrar urdu (Jalandhry)"; case .bengali: return "উর্দু দেখান (জালন্ধরী)" }
    }
    var showEnglishLabel: String {
        switch self { case .korean: return "영어 표시 (무프티 타키 우스마니)"; case .urdu: return "انگریزی دکھائیں (مفتی تقی عثمانی)"; case .english: return "Show English (Mufti Taqi Usmani)"; case .hindi: return "अंग्रेज़ी दिखाएँ (मुफ़्ती तकी उस्मानी)"; case .spanish: return "Mostrar inglés (Mufti Taqi Usmani)"; case .bengali: return "ইংরেজি দেখান (মুফতি তাকি উসমানি)" }
    }
    var showFootnotesLabel: String {
        switch self { case .korean: return "각주 표시"; case .urdu: return "حواشی دکھائیں"; case .english: return "Show footnotes"; case .hindi: return "फ़ुटनोट दिखाएँ"; case .spanish: return "Mostrar notas al pie"; case .bengali: return "পাদটীকা দেখান" }
    }
    var readerSettingsTitle: String {
        switch self { case .korean: return "읽기 설정"; case .urdu: return "مطالعہ کی ترتیبات"; case .english: return "Reader settings"; case .hindi: return "पढ़ने की सेटिंग्स"; case .spanish: return "Ajustes de lectura"; case .bengali: return "পাঠকের সেটিংস" }
    }
    var doneLabel: String {
        switch self { case .korean: return "완료"; case .urdu: return "مکمل"; case .english: return "Done"; case .hindi: return "हो गया"; case .spanish: return "Listo"; case .bengali: return "সম্পন্ন" }
    }
    var retryLabel: String {
        switch self { case .korean: return "다시 시도"; case .urdu: return "دوبارہ کوشش کریں"; case .english: return "Retry"; case .hindi: return "फिर से कोशिश करें"; case .spanish: return "Reintentar"; case .bengali: return "আবার চেষ্টা করুন" }
    }
    var loadingPrefix: String {
        switch self { case .korean: return "불러오는 중"; case .urdu: return "لوڈ ہو رہا ہے"; case .english: return "Loading"; case .hindi: return "लोड हो रहा है"; case .spanish: return "Cargando"; case .bengali: return "লোড হচ্ছে" }
    }
    var speedLabel: String {
        switch self { case .korean: return "속도"; case .urdu: return "رفتار"; case .english: return "Speed"; case .hindi: return "गति"; case .spanish: return "Velocidad"; case .bengali: return "গতি" }
    }
    var stopLabel: String {
        switch self { case .korean: return "정지"; case .urdu: return "روکیں"; case .english: return "Stop"; case .hindi: return "रोकें"; case .spanish: return "Detener"; case .bengali: return "থামান" }
    }
    var translationAudioLabel: String {
        switch self { case .korean: return "번역 오디오"; case .urdu: return "ترجمے کی آڈیو"; case .english: return "translation audio"; case .hindi: return "अनुवाद ऑडियो"; case .spanish: return "audio de traducción"; case .bengali: return "অনুবাদের অডিও" }
    }
    // Mushaf view footer labels (build 3): these were hardcoded English —
    // the header language switch must change them too, like everything else.
    var playThisPageLabel: String {
        switch self { case .korean: return "이 페이지 재생"; case .urdu: return "یہ صفحہ چلائیں"; case .english: return "Play this page"; case .hindi: return "यह पृष्ठ चलाएँ"; case .spanish: return "Reproducir esta página"; case .bengali: return "এই পৃষ্ঠা চালান" }
    }
    func playingAyahLabel(_ ayah: Int) -> String {
        switch self { case .korean: return "재생 중인 아야 \(ayah)"; case .urdu: return "آیت \(ayah) چل رہی ہے"; case .english: return "Playing Ayah \(ayah)"; case .hindi: return "आयत \(ayah) चल रही है"; case .spanish: return "Reproduciendo la Ayah \(ayah)"; case .bengali: return "আয়াহ \(ayah) চলছে" }
    }
    func pageOfLabel(_ page: Int, total: Int) -> String {
        switch self { case .korean: return "\(page)/\(total) 페이지"; case .urdu: return "صفحہ \(page) از \(total)"; case .english: return "Page \(page) of \(total)"; case .hindi: return "पृष्ठ \(page) / \(total)"; case .spanish: return "Página \(page) de \(total)"; case .bengali: return "পৃষ্ঠা \(page)/\(total)" }
    }
    var bookmarksTitle: String {
        switch self { case .korean: return "책갈피"; case .urdu: return "نشانیاں"; case .english: return "Bookmarks"; case .hindi: return "बुकमार्क"; case .spanish: return "Favoritos"; case .bengali: return "বুকমার্ক" }
    }
    var noBookmarksLabel: String {
        switch self { case .korean: return "아직 책갈피가 없습니다"; case .urdu: return "ابھی کوئی نشانی نہیں ہے"; case .english: return "No bookmarks yet"; case .hindi: return "अभी कोई बुकमार्क नहीं है"; case .spanish: return "No tienes favoritos aún"; case .bengali: return "এখনও কোনো বুকমার্ক নেই" }
    }
    var bookmarksHint: String {
        switch self { case .korean: return "절 옆의 책갈피 아이콘을 눌러 여기에 저장하세요."; case .urdu: return "کسی آیت کے پاس نشانی کے نشان کو دبائیں تاکہ یہ یہاں محفوظ ہو۔"; case .english: return "Tap the bookmark icon beside a Verse to save it here."; case .hindi: return "किसी आयत के पास बुकमार्क आइकन दबाएँ ताकि वह यहाँ सहेजा जाए।"; case .spanish: return "Toca el icono de marcador junto a un Versículo para guardarlo aquí."; case .bengali: return "কোনো আয়াতের পাশে বুকমার্ক আইকনে ট্যাপ করুন, এটি এখানে সংরক্ষিত হবে।" }
    }
    var prayerQiblaTitle: String {
        switch self { case .korean: return "기도 및 키블라"; case .urdu: return "نماز اور قبلہ"; case .english: return "Prayer & Qibla"; case .hindi: return "नमाज़ और क़िबला"; case .spanish: return "Oración y Qibla"; case .bengali: return "নামাজ ও কিবলা" }
    }
    var cityLabel: String {
        switch self { case .korean: return "도시"; case .urdu: return "شہر"; case .english: return "City"; case .hindi: return "शहर"; case .spanish: return "Ciudad"; case .bengali: return "শহর" }
    }
    var qiblaDirectionLabel: String {
        switch self { case .korean: return "키블라 방향"; case .urdu: return "قبلے کی سمت"; case .english: return "Qibla direction"; case .hindi: return "क़िबले की दिशा"; case .spanish: return "Dirección de la Qibla"; case .bengali: return "কিবলার দিক" }
    }
    var fromTrueNorth: String {
        switch self { case .korean: return "북쪽 기준"; case .urdu: return "شمال سے"; case .english: return "from True North"; case .hindi: return "सच्चे उत्तर से"; case .spanish: return "desde el norte verdadero"; case .bengali: return "সত্যিকারের উত্তর থেকে" }
    }
    var nextPrayerPrefix: String {
        switch self { case .korean: return "다음 기도"; case .urdu: return "اگلی نماز"; case .english: return "Next prayer"; case .hindi: return "अगली नमाज़"; case .spanish: return "Próxima oración"; case .bengali: return "পরবর্তী নামাজ" }
    }
    var nextLabel: String {
        switch self { case .korean: return "다음"; case .urdu: return "اگلی"; case .english: return "Next"; case .hindi: return "अगली"; case .spanish: return "Siguiente"; case .bengali: return "পরবর্তী" }
    }
    var creditArabicText: String {
        switch self { case .korean: return "아랍어 우스마니 본문"; case .urdu: return "عربی عثمانی متن"; case .english: return "Arabic Uthmani text"; case .hindi: return "अरबी उस्मानी पाठ"; case .spanish: return "Texto árabe uthmani"; case .bengali: return "আরবি উসমানী পাঠ" }
    }
    var creditKoreanTranslation: String {
        switch self { case .korean: return "한국어 번역"; case .urdu: return "کورین ترجمہ"; case .english: return "Korean translation"; case .hindi: return "कोरियाई अनुवाद"; case .spanish: return "Traducción coreana"; case .bengali: return "কোরীয় অনুবাদ" }
    }
    var creditUrduTranslation: String {
        switch self { case .korean: return "우르두어 번역"; case .urdu: return "اردو ترجمہ"; case .english: return "Urdu translation"; case .hindi: return "उर्दू अनुवाद"; case .spanish: return "Traducción urdu"; case .bengali: return "উর্দু অনুবাদ" }
    }
    var creditEnglishTranslation: String {
        switch self { case .korean: return "영어 번역"; case .urdu: return "انگریزی ترجمہ"; case .english: return "English translation"; case .hindi: return "अंग्रेज़ी अनुवाद"; case .spanish: return "Traducción inglesa"; case .bengali: return "ইংরেজি অনুবাদ" }
    }
    var creditArabicRecitation: String {
        switch self { case .korean: return "아랍어 낭송"; case .urdu: return "عربی تلاوت"; case .english: return "Arabic recitation"; case .hindi: return "अरबी तिलावत"; case .spanish: return "Recitación árabe"; case .bengali: return "আরবি রেসিটেশন" }
    }
    var creditKoreanRecitation: String {
        switch self { case .korean: return "한국어 낭송"; case .urdu: return "کورین تلاوت"; case .english: return "Korean recitation"; case .hindi: return "कोरियाई तिलावत"; case .spanish: return "Recitación coreana"; case .bengali: return "কোরীয় রেসিটেশন" }
    }
    var creditFullSurah: String {
        switch self { case .korean: return "전체 수라 낭송"; case .urdu: return "مکمل سورہ تلاوت"; case .english: return "Full-Surah recitation"; case .hindi: return "पूरी सूरह की तिलावत"; case .spanish: return "Recitación de Surah completa"; case .bengali: return "সম্পূর্ণ সূরার রেসিটেশন" }
    }
    var creditKoreanStream: String {
        switch self { case .korean: return "한국어 오디오 스트림"; case .urdu: return "کورین آڈیو اسٹریم"; case .english: return "Korean audio stream"; case .hindi: return "कोरियाई ऑडियो स्ट्रीम"; case .spanish: return "Transmisión de audio coreano"; case .bengali: return "কোরীয় অডিও স্ট্রিম" }
    }
    // Build 5 acknowledgement rows (Table E, added 2026-12-05): every
    // open-source resource the app uses gets a credit line in Settings.
    var creditHindiTranslation: String {
        switch self { case .korean: return "힌디어 번역"; case .urdu: return "ہندی ترجمہ"; case .english: return "Hindi translation"; case .hindi: return "हिन्दी अनुवाद"; case .spanish: return "Traducción hindi"; case .bengali: return "হিন্দি অনুবাদ" }
    }
    var creditSpanishTranslation: String {
        switch self { case .korean: return "스페인어 번역"; case .urdu: return "ہسپانوی ترجمہ"; case .english: return "Spanish translation"; case .hindi: return "स्पेनिश अनुवाद"; case .spanish: return "Traducción española"; case .bengali: return "স্পেনীয় অনুবাদ" }
    }
    var creditBengaliTranslation: String {
        switch self { case .korean: return "벵골어 번역"; case .urdu: return "بنگالی ترجمہ"; case .english: return "Bengali translation"; case .hindi: return "बंगाली अनुवाद"; case .spanish: return "Traducción bengalí"; case .bengali: return "বাংলা অনুবাদ" }
    }
    var creditTransliteration: String {
        switch self { case .korean: return "로마자 표기"; case .urdu: return "رومن نقل حرفی"; case .english: return "Transliteration"; case .hindi: return "लिप्यंतरण"; case .spanish: return "Transliteración"; case .bengali: return "প্রতিবর্ণীকরণ" }
    }
    var creditTafsir: String {
        switch self { case .korean: return "타프시르"; case .urdu: return "تفسیر"; case .english: return "Tafsir"; case .hindi: return "तफ़सीर"; case .spanish: return "Tafsir"; case .bengali: return "তাফসির" }
    }
    var creditWordByWord: String {
        switch self { case .korean: return "단어별 번역"; case .urdu: return "لفظ بہ لفظ ترجمہ"; case .english: return "Word-by-word translation"; case .hindi: return "शब्द-दर-शब्द अर्थ"; case .spanish: return "Traducción palabra por palabra"; case .bengali: return "শব্দ দ্বারা শব্দ অনুবাদ" }
    }
    var creditTajweedGuide: String {
        switch self { case .korean: return "타지위드 규칙"; case .urdu: return "تجوید کے قواعد"; case .english: return "Tajweed guide"; case .hindi: return "तजवीद के नियम"; case .spanish: return "Reglas de Tajweed"; case .bengali: return "তাজবীদের নিয়ম" }
    }
    var creditTranslationAudio: String {
        switch self { case .korean: return "번역 오디오"; case .urdu: return "ترجمے کی آڈیو"; case .english: return "Translation audio"; case .hindi: return "अनुवाद ऑडियो"; case .spanish: return "Audio de traducción"; case .bengali: return "অনুবাদের অডিও" }
    }
    var creditPrayerTimes: String {
        switch self { case .korean: return "기도 시간"; case .urdu: return "نماز کے اوقات"; case .english: return "Prayer times"; case .hindi: return "नमाज़ के समय"; case .spanish: return "Horarios de oración"; case .bengali: return "নামাজের সময়" }
    }

    /// Translation voices offered for this interface language. Korean-only
    /// options (device TTS and the recorded Korean voice) are not shown
    /// for Urdu/English, and Urdu / English voices are not shown for
    /// Korean. Build 11 — the QuranEnc voice is never offered: it 404s.
    var availableTranslationVoices: [TranslationVoice] {
        switch self {
        case .korean: return [.device, .koreanRecorded]
        case .urdu: return [.device, .urduShamshad]
        case .english: return [.device, .englishIbrahimWalk]
        case .hindi: return [.device]
        case .spanish: return [.device]
        case .bengali: return [.device]
        }
    }

    /// Default translation voice for this interface language (build 8,
    /// build 11 for Korean): Shamshad for Urdu, Ibrahim Walk for
    /// English, device TTS for Korean (build 11 — QuranEnc 404s, so the
    /// recorded Korean voice is opt-in only) and for Hindi/Spanish/
    /// Bengali. Used when a stored voice is not offered in the new
    /// language after a language switch.
    var defaultTranslationVoice: TranslationVoice {
        switch self {
        case .urdu: return .urduShamshad
        case .english: return .englishIbrahimWalk
        case .korean: return .device
        case .hindi, .spanish, .bengali: return .device
        }
    }

    /// Default recitation mode for this interface language (build 11
    /// fix, audit M-M4 — mirroring defaultTranslationVoice):
    /// the paired Arabic + Korean mode for Korean, Arabic + Translation
    /// otherwise. .bilingualVerseSync is not offered in the Korean
    /// interface and .shatriKoreanVerseSync is not offered elsewhere,
    /// so a stored mode outside the new language's list falls back
    /// here instead of leaving the picker with no selection.
    var defaultRecitationMode: RecitationMode {
        self == .korean ? .shatriKoreanVerseSync : .bilingualVerseSync
    }

    /// Recitation modes offered for this interface language. Build 11 —
    /// the Korean interface offers exactly 5, in this order: Waheed +
    /// Korean, Saud + Korean, Arabic + Korean (paired, Settings reciter),
    /// Arabic only, translation only. Every Korean mode is Korean-only:
    /// non-Korean interfaces offer only Arabic + Translation and
    /// Arabic only.
    var availableRecitationModes: [RecitationMode] {
        switch self {
        case .korean: return [.aswatFullSurah, .saudAlShuraimFullSurah, .shatriKoreanVerseSync, .arabicVerseSync, .koreanVerseSync]
        case .urdu, .english, .hindi, .spanish, .bengali: return RecitationMode.allCases.filter { $0 != .aswatFullSurah && $0 != .saudAlShuraimFullSurah && $0 != .shatriKoreanVerseSync && $0 != .koreanVerseSync }
        }
    }
    var isRTL: Bool { self == .urdu }
    static func from(code: String?) -> AppLanguage {
        // Build 11 — an unrecognised code falls back to English (the
        // documented first-launch fallback), never Korean.
        AppLanguage(rawValue: code ?? "") ?? .english
    }
    /// Build 8 — first launch, nothing saved yet: the first of the
    /// iPhone's preferred languages (Locale.preferredLanguages, e.g.
    /// "ko-KR", "ur-PK", "en-US") that the app supports. The region
    /// subtag is stripped before matching; English when the list holds
    /// none of the six supported languages.
    static func fromPreferredLanguages(_ codes: [String]) -> AppLanguage {
        for code in codes {
            let base = code.split(separator: "-").first.map(String.init) ?? code
            if let language = AppLanguage(rawValue: base) { return language }
        }
        return .english
    }
}

enum DisplayMode: String, Codable, CaseIterable {
    case sideBySide, stacked, arabicOnly, translationOnly, mushaf

    func localizedTitle(language: AppLanguage) -> String {
        switch (self, language) {
        case (.sideBySide, .korean): return "나란히"
        case (.sideBySide, .urdu): return "ساتھ ساتھ"
        case (.sideBySide, .english): return "Side by side"
        case (.sideBySide, .hindi): return "साथ-साथ"
        case (.sideBySide, .spanish): return "Lado a lado"
        case (.sideBySide, .bengali): return "পাশাপাশি"
        case (.stacked, .korean): return "쌓기"
        case (.stacked, .urdu): return "اوپر نیچے"
        case (.stacked, .english): return "Stacked"
        case (.stacked, .hindi): return "ऊपर-नीचे"
        case (.stacked, .spanish): return "Apilado"
        case (.stacked, .bengali): return "উপরে-নিচে"
        case (.arabicOnly, .korean): return "아랍어만"
        case (.arabicOnly, .urdu): return "صرف عربی"
        case (.arabicOnly, .english): return "Arabic only"
        case (.arabicOnly, .hindi): return "केवल अरबी"
        case (.arabicOnly, .spanish): return "Solo árabe"
        case (.arabicOnly, .bengali): return "শুধু আরবি"
        case (.translationOnly, .korean): return "번역만"
        case (.translationOnly, .urdu): return "صرف ترجمہ"
        case (.translationOnly, .english): return "Translation only"
        case (.translationOnly, .hindi): return "केवल अनुवाद"
        case (.translationOnly, .spanish): return "Solo traducción"
        case (.translationOnly, .bengali): return "শুধু অনুবাদ"
        case (.mushaf, .korean): return "무스하프 (15행)"
        case (.mushaf, .urdu): return "مصحف (15 سطریں)"
        case (.mushaf, .english): return "Mushaf (15 lines)"
        case (.mushaf, .hindi): return "मुसहफ़ (15 पंक्तियाँ)"
        case (.mushaf, .spanish): return "Mushaf (15 líneas)"
        case (.mushaf, .bengali): return "মুসহাফ (15 লাইন)"
        }
    }
}

enum AppThemeMode: String, Codable, CaseIterable {
    case system, light, dark, emeraldBlack, sepiaSandstone
}

// MARK: - Build 8 theme palette
//
// The theme's own colours, so every screen paints from the same values.
// Day is pure white (no yellow/cream tint); Emerald Dark is a blackish
// dark green, not bright or saturated green; Emerald Black is blacker
// still, with the same gold accents and white text on both dark themes.
// Build 10 — Sepia Sandstone, ported from the Android app (review
// 2026-12-09): warm paper background (#F3E9D2), bronze accent
// (#9A6B26), espresso text (#2B2118). NOTE: adding this case means the
// exhaustive colorScheme switch in AlQuranKoreanApp.swift needs one
// more line — `case .sepiaSandstone: return .light` — or the build
// fails. That file is edited by another agent in this same turn; the
// line must land with the merge (see BUILD8-PROGRESS.md).
extension AppThemeMode {
    /// Screen background.
    var backgroundColor: Color {
        switch self {
        case .system: return Color(UIColor.systemBackground)
        case .light: return .white
        case .dark: return Color(red: 0.02, green: 0.10, blue: 0.08)
        case .emeraldBlack: return .black
        case .sepiaSandstone: return Color(red: 0.953, green: 0.914, blue: 0.824)
        }
    }
    /// Card / row surface (e.g. the Continue Reading card): one solid
    /// colour per theme, never multicoloured.
    var surfaceColor: Color {
        switch self {
        case .system: return Color(UIColor.secondarySystemBackground)
        case .light: return Color(red: 0.96, green: 0.96, blue: 0.96)
        case .dark: return Color(red: 0.05, green: 0.18, blue: 0.14)
        case .emeraldBlack: return Color(red: 0.04, green: 0.08, blue: 0.06)
        case .sepiaSandstone: return Color(red: 0.910, green: 0.859, blue: 0.753)
        }
    }
    /// Main text colour. Night ayah text is WHITE on both dark themes,
    /// never yellow or gold.
    var textColor: Color {
        switch self {
        case .system: return .primary
        case .light: return Color(red: 0.11, green: 0.11, blue: 0.11)
        case .dark, .emeraldBlack: return .white
        case .sepiaSandstone: return Color(red: 0.169, green: 0.129, blue: 0.094)
        }
    }
    /// Gold accent — the same on every theme except Sepia Sandstone,
    /// whose accent is bronze (Android's Sepia primary, #9A6B26).
    var accentColor: Color {
        switch self {
        case .sepiaSandstone: return Color(red: 0.604, green: 0.420, blue: 0.149)
        case .system, .light, .dark, .emeraldBlack: return .gold
        }
    }
    /// Display name in the interface language (theme swatch picker).
    func localizedTitle(language: AppLanguage) -> String {
        switch self {
        case .system: return language.themeSystemLabel
        case .light: return language.themeLightLabel
        case .dark: return language.themeDarkLabel
        case .emeraldBlack: return language.themeEmeraldBlackLabel
        case .sepiaSandstone: return language.themeSepiaLabel
        }
    }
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
        case .hindi, .spanish, .bengali: return transliteratedName
        }
    }

    func localizedSubtitle(language: AppLanguage) -> String {
        switch language {
        case .korean: return "\(koreanMeaning) · \(revelationType.localizedLabel(language: language)) · \(ayahCount)절"
        case .urdu: return "\(transliteratedName) · \(revelationType.localizedLabel(language: language)) · \(ayahCount) آیات"
        case .english: return "\(transliteratedName) · \(revelationType.localizedLabel(language: language)) · \(ayahCount) Verses"
        case .hindi: return "\(transliteratedName) · \(revelationType.localizedLabel(language: language)) · \(ayahCount) आयतें"
        case .spanish: return "\(transliteratedName) · \(revelationType.localizedLabel(language: language)) · \(ayahCount) Versículos"
        case .bengali: return "\(transliteratedName) · \(revelationType.localizedLabel(language: language)) · \(ayahCount) আয়াত"
        }
    }
}

/// One numbered footnote on a translation (build 8). Quran.com's
/// Saheeh International (resource 20) marks footnotes as
/// `<sup foot_note=ID>N</sup>`; `number` is the N shown in the reader,
/// `id` is the Quran.com footnote id used to fetch the text, and
/// `text` is empty until that text is loaded (on tap).
struct Footnote: Codable, Hashable, Identifiable {
    let id: Int
    let number: Int
    var text: String
}

struct AyahItem: Identifiable, Codable, Hashable {
    let surahNumber: Int
    let ayahNumber: Int
    var verseKey: String { "\(surahNumber):\(ayahNumber)" }
    var arabicUthmani: String
    var koreanTranslation: String
    var urduTranslation: String = ""
    var englishTranslation: String = ""
    var hindiTranslation: String = ""
    var spanishTranslation: String = ""
    var bengaliTranslation: String = ""
    /// Build 8 structured footnotes for this ayah (English / Saheeh
    /// International only). Empty when the edition has no footnotes.
    var footnoteList: [Footnote] = []
    var translationEdition: String

    var id: String { verseKey }

    func translation(for language: AppLanguage) -> String {
        switch language {
        case .korean: return koreanTranslation
        case .urdu: return urduTranslation
        case .english: return englishTranslation
        case .hindi: return hindiTranslation
        case .spanish: return spanishTranslation
        case .bengali: return bengaliTranslation
        }
    }
}

// Build 8 (D2) — per-language transliteration of this ayah's Arabic.
// Korean/Spanish/Hindi/Bengali are GENERATED by rule from the Uthmani
// text (TransliterationGenerator.swift); English keeps the fetched Roman
// line (AlQuran Cloud en.transliteration), passed in by the reader;
// Urdu is excluded by decision (2026-12-06/07) and returns "".
extension AyahItem {
    func transliteration(for language: AppLanguage, romanTransliteration: String = "") -> String {
        switch language {
        case .korean:
            return TransliterationGenerator.hangul(arabicUthmani)
        case .spanish:
            return TransliterationGenerator.spanish(arabicUthmani)
        case .hindi:
            return TransliterationGenerator.devanagari(arabicUthmani)
        case .bengali:
            return TransliterationGenerator.bengali(arabicUthmani)
        case .english:
            return romanTransliteration
        case .urdu:
            return ""
        }
    }
}

/// Arabic reciter for verse-sync playback. Sources verified live 2026-11-30:
/// EveryAyah per-ayah MP3s for Al-Shatri and Abdul Basit (HTTP 200), and
/// Quran.com chapter audio (quranicaudio) with per-ayah timestamps for
/// Mishari Al-Afasy and Saud Al-Shuraim (HTTP 200).
/// Build 10 — seven more per-ayah EveryAyah reciters from the Android
/// app (review 2026-12-09): Abdul Basit Mujawwad, Husary, Sudais,
/// Muaiqly, Ghamdi, Rifai, Dosari. Every folder verified live
/// 2026-12-09 (001001.mp3 HTTP 200 for all seven; folder names are the
/// Android app's, including its spellings "Ghamadi" and "Ad-Dussary").
enum QuranReciter: String, Codable, CaseIterable, Identifiable {
    case shatri = "SHATRI"
    case abdulBasit = "ABDUL_BASIT"
    case afasy = "AFASY"
    case saud = "SAUD"
    case noreenSiddiq = "NOREEN_SIDDIQ"
    case abdulBasitMujawwad = "ABDUL_BASIT_MUJAWWAD"
    case husary = "HUSARY"
    case sudais = "SUDAIS"
    case muaiqly = "MUAIQLY"
    case ghamdi = "GHAMDI"
    case rifai = "RIFAI"
    case dosari = "DOSARI"

    var id: String { rawValue }
    var title: String {
        switch self {
        case .shatri: return "Abu Bakr Al-Shatri"
        case .abdulBasit: return "Abdul Basit (Murattal)"
        case .afasy: return "Mishari Al-Afasy"
        case .saud: return "Saud Al-Shuraim"
        case .noreenSiddiq: return "Noreen Muhammad Siddiq"
        case .abdulBasitMujawwad: return "Abdul Basit (Mujawwad)"
        case .husary: return "Mahmoud Khalil Al-Husary"
        case .sudais: return "Abdul Rahman Al-Sudais"
        case .muaiqly: return "Maher Al-Muaiqly"
        case .ghamdi: return "Saad Al-Ghamdi"
        case .rifai: return "Hani Ar-Rifai"
        case .dosari: return "Yasser Al-Dosari"
        }
    }
    /// Quran.com recitation id (api.quran.com/api/v4/resources/recitations).
    /// Only used for chapter-audio timings, which per-ayah reciters never
    /// fetch. Noreen has no Quran.com recitation under this name (checked
    /// 2026-12-09), so hers is 0 — an invalid id, not a real recitation.
    /// (Build 11 fix, audit m-M8: 0 does NOT "fail loudly" — a future
    /// misuse would simply get an API error for recitation 0, not a crash
    /// or assertion. It is safe only because no per-ayah reciter ever
    /// passes it to fetchReciterVerseTimings.) The seven build-10
    /// reciters carry their real ids from the Android app
    /// (same Quran.com recitations list).
    var quranComId: Int {
        switch self {
        case .shatri: return 4
        case .abdulBasit: return 2
        case .afasy: return 7
        case .saud: return 10
        case .noreenSiddiq: return 0
        case .abdulBasitMujawwad: return 1
        case .husary: return 6
        case .sudais: return 3
        case .muaiqly: return 9
        case .ghamdi: return 5
        case .rifai: return 12
        case .dosari: return 97
        }
    }
    /// Chapter-audio reciters play one MP3 per surah and seek to each ayah's
    /// timestamp; per-ayah reciters play one MP3 file per ayah — EveryAyah
    /// for Shatri, Basit and the seven build-10 reciters, the R2 bucket
    /// for Noreen Muhammad Siddiq.
    var isChapterAudio: Bool { self == .afasy || self == .saud }
    var everyAyahFolder: String? {
        switch self {
        case .shatri: return "Abu_Bakr_Ash-Shaatree_128kbps"
        case .abdulBasit: return "Abdul_Basit_Murattal_192kbps"
        case .abdulBasitMujawwad: return "Abdul_Basit_Mujawwad_128kbps"
        case .husary: return "Husary_128kbps"
        case .sudais: return "Abdurrahmaan_As-Sudais_192kbps"
        case .muaiqly: return "MaherAlMuaiqly128kbps"
        case .ghamdi: return "Ghamadi_40kbps"
        case .rifai: return "Hani_Rifai_192kbps"
        case .dosari: return "Yasser_Ad-Dussary_128kbps"
        case .afasy, .saud, .noreenSiddiq: return nil
        }
    }
    /// 64kbps EveryAyah folder used for offline downloads and precache
    /// (build 10). Husary, Sudais and Rifai host one (verified live
    /// 2026-12-09); Mujawwad, Muaiqly, Ghamdi and Dosari do not, so they
    /// download the streaming folder itself (Ghamdi is already 40kbps).
    /// Nil for reciters with no per-ayah EveryAyah folder (Afasy, Saud)
    /// and for Noreen, whose files come from the R2 bucket instead.
    var downloadEveryAyahFolder: String? {
        switch self {
        case .shatri: return "Abu_Bakr_Ash-Shaatree_64kbps"
        case .abdulBasit: return "Abdul_Basit_Murattal_64kbps"
        case .husary: return "Husary_64kbps"
        case .sudais: return "Abdurrahmaan_As-Sudais_64kbps"
        case .rifai: return "Hani_Rifai_64kbps"
        case .abdulBasitMujawwad: return "Abdul_Basit_Mujawwad_128kbps"
        case .muaiqly: return "MaherAlMuaiqly128kbps"
        case .ghamdi: return "Ghamadi_40kbps"
        case .dosari: return "Yasser_Ad-Dussary_128kbps"
        case .afasy, .saud, .noreenSiddiq: return nil
        }
    }
    /// Per-ayah audio URL for this reciter (nil for chapter-audio
    /// reciters, who play one MP3 per surah): EveryAyah for Shatri,
    /// Basit and the seven build-10 reciters, the R2 bucket for Noreen
    /// Muhammad Siddiq (verified live 2026-12-09: 001001, 002005,
    /// 114006 all HTTP 200; the seven new folders verified the same
    /// day, 001001.mp3 HTTP 200 for each).
    func perAyahAudioURL(surahNumber: Int, ayahNumber: Int) -> URL? {
        if self == .noreenSiddiq {
            return URL(string: "https://pub-86d98bfd739d48929f38b0bb1bb687ae.r2.dev/noreen_ayahs/\(String(format: "%03d%03d", surahNumber, ayahNumber)).mp3")
        }
        guard let folder = everyAyahFolder else { return nil }
        return URL(string: "https://everyayah.com/data/\(folder)/\(String(format: "%03d%03d", surahNumber, ayahNumber)).mp3")
    }

    func chapterAudioURL(surahNumber: Int) -> URL? {
        switch self {
        case .afasy: return URL(string: "https://download.quranicaudio.com/qdc/mishari_al_afasy/murattal/\(surahNumber).mp3")
        case .saud: return URL(string: "https://download.quranicaudio.com/qdc/saud_ash-shuraym/murattal/\(String(format: "%03d", surahNumber)).mp3")
        case .shatri, .abdulBasit, .noreenSiddiq, .abdulBasitMujawwad, .husary, .sudais, .muaiqly, .ghamdi, .rifai, .dosari: return nil
        }
    }
}

/// Voice used to read the translation aloud after each Arabic ayah
/// (bilingual / translation modes). Recorded voices are real per-ayah
/// MP3s, verified live on 2026-11-30 — EveryAyah hosts Urdu and English
/// translation audio. Build 11 — the recorded Korean voice
/// (.koreanRecorded) is Zubair's own 2000 recording, served per ayah
/// from the Cloudflare Worker (QuranApiService.buildKoreanAyahAudioURL);
/// QuranEnc hosts NO Korean translation audio (404), so .koreanQuranEnc
/// is kept only so stored values still decode — it is never offered
/// anywhere and migrates to device TTS on load (AppSettings).
enum TranslationVoice: String, CaseIterable, Identifiable {
    case device = "device"               // device TTS, in the interface language
    case urduShamshad = "urdu_shamshad" // EveryAyah: Shamshad Ali Khan, 46kbps
    case englishIbrahimWalk = "english_ibrahim_walk" // EveryAyah: Ibrahim Walk, Saheeh Intl.
    case koreanQuranEnc = "korean_quranenc"          // QuranEnc (unavailable — kept for stored values only, never offered)
    case koreanRecorded = "korean_recorded"          // Cloudflare Worker: recorded Korean, per ayah

    var id: String { rawValue }

    var label: String { localizedLabel(language: .english) }

    func localizedLabel(language: AppLanguage) -> String {
        switch (self, language) {
        case (.device, .korean): return "기기 음성 (번역 읽기)"
        case (.device, .urdu): return "ڈیوائس کی آواز (ترجمہ پڑھیں)"
        case (.device, .english): return "Device voice (reads translation)"
        case (.device, .hindi): return "डिवाइस की आवाज़ (अनुवाद पढ़ती है)"
        case (.device, .spanish): return "Voz del dispositivo (lee la traducción)"
        case (.device, .bengali): return "ডিভাইসের কণ্ঠ (অনুবাদ পড়ে)"
        case (.urduShamshad, .korean): return "우르두어 — 샴샤드 알리 칸"
        case (.urduShamshad, .urdu): return "اردو — شمشاد علی خان"
        case (.urduShamshad, .english): return "Urdu — Shamshad Ali Khan"
        case (.urduShamshad, .hindi): return "उर्दू — शमशाद अली खान"
        case (.urduShamshad, .spanish): return "Urdu — Shamshad Ali Khan"
        case (.urduShamshad, .bengali): return "উর্দু — শামশাদ আলি খান"
        case (.englishIbrahimWalk, .korean): return "영어 — 이브라힘 워크 (사히흐 인터내셔널)"
        case (.englishIbrahimWalk, .urdu): return "انگریزی — ابراہیم واک (صحیح انٹرنیشنل)"
        case (.englishIbrahimWalk, .english): return "English — Ibrahim Walk (Saheeh Intl.)"
        case (.englishIbrahimWalk, .hindi): return "अंग्रेज़ी — इब्राहिम वॉक (सहीह इंटरनेशनल)"
        case (.englishIbrahimWalk, .spanish): return "Inglés — Ibrahim Walk (Saheeh Intl.)"
        case (.englishIbrahimWalk, .bengali): return "ইংরেজি — ইব্রাহিম ওয়াক (সহীহ ইন্টা.)"
        case (.koreanQuranEnc, .korean): return "한국어 — QuranEnc"
        case (.koreanQuranEnc, .urdu): return "کورین — QuranEnc"
        case (.koreanQuranEnc, .english): return "Korean — QuranEnc"
        case (.koreanQuranEnc, .hindi): return "कोरियाई — QuranEnc"
        case (.koreanQuranEnc, .spanish): return "Coreano — QuranEnc"
        case (.koreanQuranEnc, .bengali): return "কোরীয় — QuranEnc"
        case (.koreanRecorded, .korean): return "한국어 녹음"
        case (.koreanRecorded, .urdu): return "کورین — ریکارڈ شدہ"
        case (.koreanRecorded, .english): return "Korean — Recorded"
        case (.koreanRecorded, .hindi): return "कोरियाई — रिकॉर्डेड"
        case (.koreanRecorded, .spanish): return "Coreano — Grabado"
        case (.koreanRecorded, .bengali): return "কোরীয় — রেকর্ড করা"
        }
    }

    /// EveryAyah folder under https://everyayah.com/data/ (nil = QuranEnc / device).
    var everyAyahFolder: String? {
        switch self {
        case .urduShamshad: return "translations/urdu_shamshad_ali_khan_46kbps"
        case .englishIbrahimWalk: return "English/Sahih_Intnl_Ibrahim_Walk_192kbps"
        case .device, .koreanQuranEnc, .koreanRecorded: return nil
        }
    }

    /// Language of the translation this voice reads — for the TTS fallback.
    /// Build 11 — nil for .device: the device voice reads in the
    /// interface language, so there is no voice language to return
    /// (returning .korean was a trap for future callers). The only
    /// consumer (AudioService.voiceForTranslation) returns early for
    /// .device and compares this with ==, which still compiles with an
    /// Optional on the left-hand side.
    var language: AppLanguage? {
        switch self {
        case .urduShamshad: return .urdu
        case .englishIbrahimWalk: return .english
        case .koreanQuranEnc: return .korean
        case .koreanRecorded: return .korean
        case .device: return nil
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
        case (.off, .hindi): return "बंद"
        case (.off, .spanish): return "Apagado"
        case (.off, .bengali): return "বন্ধ"
        case (.oneAyah, .korean): return "이 구절 반복"
        case (.oneAyah, .urdu): return "یہی آیت دہرائیں"
        case (.oneAyah, .english): return "Repeat this Ayah"
        case (.oneAyah, .hindi): return "यह आयत दोहराएँ"
        case (.oneAyah, .spanish): return "Repetir esta Ayah"
        case (.oneAyah, .bengali): return "এই আয়াতটি পুনরাবৃত্তি করুন"
        case (.fromHere, .korean): return "여기부터 끝까지 반복"
        case (.fromHere, .urdu): return "یہاں سے آخر تک دہرائیں"
        case (.fromHere, .english): return "Repeat from here to end"
        case (.fromHere, .hindi): return "यहाँ से अंत तक दोहराएँ"
        case (.fromHere, .spanish): return "Repetir desde aquí hasta el final"
        case (.fromHere, .bengali): return "এখান থেকে শেষ পর্যন্ত পুনরাবৃত্তি করুন"
        case (.wholeSurah, .korean): return "수라 전체 반복"
        case (.wholeSurah, .urdu): return "پوری سورہ دہرائیں"
        case (.wholeSurah, .english): return "Repeat whole Surah"
        case (.wholeSurah, .hindi): return "पूरी सूरह दोहराएँ"
        case (.wholeSurah, .spanish): return "Repetir toda la Surah"
        case (.wholeSurah, .bengali): return "পুরো সূরা পুনরাবৃত্তি করুন"
        }
    }
}

enum RecitationMode: String, Codable, CaseIterable, Identifiable {
    case bilingualVerseSync = "BILINGUAL_VERSE_SYNC"
    case arabicVerseSync = "ARABIC_VERSE_SYNC"
    case koreanVerseSync = "KOREAN_VERSE_SYNC"
    case aswatFullSurah = "ASWAT_FULL_SURAH"
    case saudAlShuraimFullSurah = "SAUD_AL_SHURAIM_FULL_SURAH"
    case shatriKoreanVerseSync = "SHATRI_KOREAN_VERSE_SYNC"

    var id: String { rawValue }
    var supportsVerseSync: Bool {
        self == .bilingualVerseSync || self == .arabicVerseSync || self == .koreanVerseSync || self == .shatriKoreanVerseSync
    }
    var isFullSurahStreaming: Bool {
        self == .aswatFullSurah || self == .saudAlShuraimFullSurah
    }
    /// Short label for compact UI. Build 11 fix (audit M-M3): this was
    /// hardcoded Korean for every interface language, and the
    /// Arabic-only mode hardcoded "(알 샤트리)" even when Settings chose
    /// another reciter. It now takes the interface language, and the
    /// Arabic-only mode carries no reciter name at all — the reciter
    /// comes from Settings (see reciterLabel(for:language:)).
    func shortLabel(language: AppLanguage) -> String {
        // Arabic-only: no reciter name, so it can never name the
        // wrong reciter.
        if self == .arabicVerseSync { return language.arabicFontLabel }
        if language != .korean { return localizedTitle(language: language) }
        switch self {
        case .bilingualVerseSync: return "아랍어+번역"
        case .arabicVerseSync: return language.arabicFontLabel
        case .koreanVerseSync: return "번역 낭송"
        case .shatriKoreanVerseSync: return "아랍어+한국어"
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
        case (.bilingualVerseSync, .hindi): return "अरबी + अनुवाद"
        case (.bilingualVerseSync, .spanish): return "Árabe + traducción"
        case (.bilingualVerseSync, .bengali): return "আরবি + অনুবাদ"
        // Arabic-only carries no reciter name (same fix as shortLabel,
        // M-M3): the reciter comes from Settings, so naming Al-Shatri
        // here would be wrong whenever another reciter is chosen.
        case (.arabicVerseSync, .korean): return "아랍어"
        case (.arabicVerseSync, .urdu): return "عربی"
        case (.arabicVerseSync, .english): return "Arabic"
        case (.arabicVerseSync, .hindi): return "अरबी"
        case (.arabicVerseSync, .spanish): return "Árabe"
        case (.arabicVerseSync, .bengali): return "আরবি"
        case (.koreanVerseSync, .korean): return "번역 낭송"
        case (.koreanVerseSync, .urdu): return "ترجمہ کی تلاوت"
        case (.koreanVerseSync, .english): return "Translation · Verse Sync"
        case (.koreanVerseSync, .hindi): return "अनुवाद · वर्स सिंक"
        case (.koreanVerseSync, .spanish): return "Traducción · Sincronización de Versículos"
        case (.koreanVerseSync, .bengali): return "অনুবাদ · ভার্স সিঙ্ক"
        case (.aswatFullSurah, .korean): return "와히드 + 한국어"
        case (.aswatFullSurah, .urdu): return "وحید + کورین"
        case (.aswatFullSurah, .english): return "Waheed + Korean"
        case (.aswatFullSurah, .hindi): return "वहीद + कोरियाई"
        case (.aswatFullSurah, .spanish): return "Waheed + coreano"
        case (.aswatFullSurah, .bengali): return "ওয়াহিদ + কোরীয়"
        case (.saudAlShuraimFullSurah, .korean): return "사우드 + 한국어"
        case (.saudAlShuraimFullSurah, .urdu): return "سعود + کورین"
        case (.saudAlShuraimFullSurah, .english): return "Saud + Korean"
        case (.saudAlShuraimFullSurah, .hindi): return "सऊद + कोरियाई"
        case (.saudAlShuraimFullSurah, .spanish): return "Saud + coreano"
        case (.saudAlShuraimFullSurah, .bengali): return "সাউদ + কোরীয়"
        case (.shatriKoreanVerseSync, .korean): return "아랍어 + 한국어"
        case (.shatriKoreanVerseSync, .urdu): return "عربی + کورین"
        case (.shatriKoreanVerseSync, .english): return "Arabic + Korean"
        case (.shatriKoreanVerseSync, .hindi): return "अरबी + कोरियाई"
        case (.shatriKoreanVerseSync, .spanish): return "Árabe + coreano"
        case (.shatriKoreanVerseSync, .bengali): return "আরবি + কোরিয়ান"
        }
    }
    /// Build 11 — label shown in the player bar / Now Playing for this
    /// mode. The Arabic in the verse-sync modes (including the paired
    /// Arabic + Korean mode) is read by the reciter chosen in Settings,
    /// so those return that reciter's title — never a hardcoded Shatri.
    /// The full-surah modes keep their mode-specific labels (Saud /
    /// Waheed); translation-only has no Arabic reciter.
    /// Build 11 fix (audit m-M3): translation-only used to return
    /// hardcoded English "Translation voice" in every interface; it now
    /// returns the interface language's translation-voice label. The
    /// language defaults to English so existing call sites compile —
    /// pass settings.language to localise it.
    func reciterLabel(for reciter: QuranReciter, language: AppLanguage = .english) -> String {
        switch self {
        case .bilingualVerseSync, .arabicVerseSync, .shatriKoreanVerseSync: return reciter.title
        case .koreanVerseSync: return language.translationVoiceLabel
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

/// English translation edition (build 8). The default, Mufti Taqi
/// Usmani, is NOT on AlQuran Cloud — it comes from fawazahmed0 via
/// jsDelivr with a Quran.com fallback (the build-7 path, unchanged).
/// Every other case's raw value IS its AlQuran Cloud identifier
/// (verified live 2026-12-08: 17 text translations at
/// api.alquran.cloud/v1/edition/language/en; the transliteration and
/// audio editions are not offered here). Follows the KoreanEdition
/// pattern: stored as the raw value in AppSettings (`english_edition`).
enum EnglishEdition: String, Codable, CaseIterable, Identifiable {
    case taqiUsmani = "english_taqiusmani"
    case sahih = "en.sahih"
    case yusufAli = "en.yusufali"
    case maududi = "en.maududi"
    case pickthall = "en.pickthall"
    case asad = "en.asad"
    case ahmedAli = "en.ahmedali"
    case ahmedRazaKhan = "en.ahmedraza"
    case arberry = "en.arberry"
    case daryabadi = "en.daryabadi"
    case hilaliKhan = "en.hilali"
    case itani = "en.itani"
    case mubarakpuri = "en.mubarakpuri"
    case qarai = "en.qarai"
    case qaribullahDarwish = "en.qaribullah"
    case sarwar = "en.sarwar"
    case shakir = "en.shakir"
    case wahiduddinKhan = "en.wahiduddin"

    var id: String { rawValue }
    /// AlQuran Cloud identifier, or nil for Taqi Usmani (not on
    /// AlQuran Cloud — use the jsDelivr / Quran.com path instead).
    var alQuranCloudIdentifier: String? { self == .taqiUsmani ? nil : rawValue }
    var title: String {
        switch self {
        case .taqiUsmani: return "Mufti Taqi Usmani"
        case .sahih: return "Saheeh International"
        case .yusufAli: return "Abdullah Yusuf Ali"
        case .maududi: return "Abul Ala Maududi"
        case .pickthall: return "Mohammed Marmaduke William Pickthall"
        case .asad: return "Muhammad Asad"
        case .ahmedAli: return "Ahmed Ali"
        case .ahmedRazaKhan: return "Ahmed Raza Khan"
        case .arberry: return "A. J. Arberry"
        case .daryabadi: return "Abdul Majid Daryabadi"
        case .hilaliKhan: return "Hilali & Khan"
        case .itani: return "Talal Itani (Clear Qur'an)"
        case .mubarakpuri: return "Mubarakpuri"
        case .qarai: return "Qarai"
        case .qaribullahDarwish: return "Qaribullah & Darwish"
        case .sarwar: return "Muhammad Sarwar"
        case .shakir: return "Mohammad Habib Shakir"
        case .wahiduddinKhan: return "Wahiduddin Khan"
        }
    }
    var subtitle: String {
        switch self {
        case .taqiUsmani: return "Mufti Taqi Usmani · via fawazahmed0 (jsDelivr), fallback Quran.com"
        case .sahih: return "Saheeh International · via AlQuran Cloud"
        case .yusufAli: return "Abdullah Yusuf Ali · via AlQuran Cloud"
        case .maududi: return "Abul Ala Maududi · via AlQuran Cloud"
        case .pickthall: return "Mohammed Marmaduke William Pickthall · via AlQuran Cloud"
        case .asad: return "Muhammad Asad · via AlQuran Cloud"
        case .ahmedAli: return "Ahmed Ali · via AlQuran Cloud"
        case .ahmedRazaKhan: return "Ahmed Raza Khan · via AlQuran Cloud"
        case .arberry: return "A. J. Arberry · via AlQuran Cloud"
        case .daryabadi: return "Abdul Majid Daryabadi · via AlQuran Cloud"
        case .hilaliKhan: return "Hilali & Khan · via AlQuran Cloud"
        case .itani: return "Talal Itani (Clear Qur'an) · via AlQuran Cloud"
        case .mubarakpuri: return "Mubarakpuri · via AlQuran Cloud"
        case .qarai: return "Qarai · via AlQuran Cloud"
        case .qaribullahDarwish: return "Qaribullah & Darwish · via AlQuran Cloud"
        case .sarwar: return "Muhammad Sarwar · via AlQuran Cloud"
        case .shakir: return "Mohammad Habib Shakir · via AlQuran Cloud"
        case .wahiduddinKhan: return "Wahiduddin Khan · via AlQuran Cloud"
        }
    }
    /// Quran.com resource id for the matching translation, when one is
    /// known. Only Saheeh International (20) is used: it is the one
    /// edition whose Quran.com text carries numbered footnotes.
    var quranComTranslationId: Int? {
        switch self {
        case .sahih: return 20
        case .taqiUsmani, .yusufAli, .maududi, .pickthall, .asad, .ahmedAli, .ahmedRazaKhan, .arberry, .daryabadi, .hilaliKhan, .itani, .mubarakpuri, .qarai, .qaribullahDarwish, .sarwar, .shakir, .wahiduddinKhan: return nil
        }
    }
    static func from(key: String?) -> EnglishEdition {
        EnglishEdition(rawValue: key ?? "") ?? .taqiUsmani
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
        case (.tenVerses, .english): return "10 Verses"
        case (.tenVerses, .hindi): return "10 आयतें"
        case (.tenVerses, .spanish): return "10 Versículos"
        case (.tenVerses, .bengali): return "10 আয়াত"
        case (.oneRuku, .korean): return "1루쿠"
        case (.oneRuku, .urdu): return "1 رکوع"
        case (.oneRuku, .english): return "1 Ruku"
        case (.oneRuku, .hindi): return "1 रुकू"
        case (.oneRuku, .spanish): return "1 Ruku"
        case (.oneRuku, .bengali): return "1 রুকু"
        case (.halfJuz, .korean): return "반 주즈"
        case (.halfJuz, .urdu): return "نصف پارہ"
        case (.halfJuz, .english): return "Half Juzz"
        case (.halfJuz, .hindi): return "आधा पारा"
        case (.halfJuz, .spanish): return "Medio Juzz"
        case (.halfJuz, .bengali): return "অর্ধেক জুজ"
        case (.oneSurah, .korean): return "1수라"
        case (.oneSurah, .urdu): return "1 سورہ"
        case (.oneSurah, .english): return "1 Surah"
        case (.oneSurah, .hindi): return "1 सूरह"
        case (.oneSurah, .spanish): return "1 Surah"
        case (.oneSurah, .bengali): return "1 সূরা"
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
    // English-only; kept for existing call sites. Prefer
    // localizedTitle(language:) for anything shown in the UI
    // (build 11 fix, audit m-M2).
    var title: String {
        switch self {
        case .muslimWorldLeague: return "Muslim World League"
        case .isna: return "ISNA (North America)"
        case .karachi: return "Karachi"
        case .ummAlQura: return "Umm al-Qura"
        }
    }
    /// Name in the interface language (build 11 fix, audit m-M2 —
    /// title was English-only). Proper nouns stay as-is.
    func localizedTitle(language: AppLanguage) -> String {
        switch (self, language) {
        case (.muslimWorldLeague, .korean): return "무슬림 세계 연맹"
        case (.muslimWorldLeague, .urdu): return "مسلم ورلڈ لیگ"
        case (.muslimWorldLeague, .english): return "Muslim World League"
        case (.muslimWorldLeague, .hindi): return "मुस्लिम वर्ल्ड लीग"
        case (.muslimWorldLeague, .spanish): return "Liga Mundial Musulmana"
        case (.muslimWorldLeague, .bengali): return "মুসলিম ওয়ার্ল্ড লিগ"
        case (.isna, .korean): return "ISNA (북미)"
        case (.isna, .urdu): return "ISNA (شمالی امریکہ)"
        case (.isna, .english): return "ISNA (North America)"
        case (.isna, .hindi): return "ISNA (उत्तरी अमेरिका)"
        case (.isna, .spanish): return "ISNA (Norteamérica)"
        case (.isna, .bengali): return "ISNA (উত্তর আমেরিকা)"
        case (.karachi, .korean): return "카라치"
        case (.karachi, .urdu): return "کراچی"
        case (.karachi, .english): return "Karachi"
        case (.karachi, .hindi): return "कराची"
        case (.karachi, .spanish): return "Karachi"
        case (.karachi, .bengali): return "করাচি"
        case (.ummAlQura, .korean): return "움 알쿠라"
        case (.ummAlQura, .urdu): return "ام القریٰ"
        case (.ummAlQura, .english): return "Umm al-Qura"
        case (.ummAlQura, .hindi): return "उम्म अल-क़ुरा"
        case (.ummAlQura, .spanish): return "Umm al-Qura"
        case (.ummAlQura, .bengali): return "উম্ম আল-কুরা"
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
    // English-only; kept for existing call sites. Prefer
    // localizedTitle(language:) for anything shown in the UI
    // (build 11 fix, audit m-M1).
    var title: String { rawValue.capitalized }

    /// Prayer name in the interface language (build 11 fix, audit m-M1
    /// — title was English-only in every interface).
    func localizedTitle(language: AppLanguage) -> String {
        switch (self, language) {
        case (.fajr, .korean): return "파즈르"
        case (.fajr, .urdu): return "فجر"
        case (.fajr, .english): return "Fajr"
        case (.fajr, .hindi): return "फ़ज्र"
        case (.fajr, .spanish): return "Fajr"
        case (.fajr, .bengali): return "ফজর"
        case (.sunrise, .korean): return "일출"
        case (.sunrise, .urdu): return "طلوعِ آفتاب"
        case (.sunrise, .english): return "Sunrise"
        case (.sunrise, .hindi): return "सूर्योदय"
        case (.sunrise, .spanish): return "Amanecer"
        case (.sunrise, .bengali): return "সূর্যোদয়"
        case (.dhuhr, .korean): return "주흐르"
        case (.dhuhr, .urdu): return "ظہر"
        case (.dhuhr, .english): return "Dhuhr"
        case (.dhuhr, .hindi): return "ज़ुहर"
        case (.dhuhr, .spanish): return "Dhuhr"
        case (.dhuhr, .bengali): return "যোহর"
        case (.asr, .korean): return "아스르"
        case (.asr, .urdu): return "عصر"
        case (.asr, .english): return "Asr"
        case (.asr, .hindi): return "अस्र"
        case (.asr, .spanish): return "Asr"
        case (.asr, .bengali): return "আসর"
        case (.maghrib, .korean): return "마그리브"
        case (.maghrib, .urdu): return "مغرب"
        case (.maghrib, .english): return "Maghrib"
        case (.maghrib, .hindi): return "मग़रिब"
        case (.maghrib, .spanish): return "Maghrib"
        case (.maghrib, .bengali): return "মাগরিব"
        case (.isha, .korean): return "이샤"
        case (.isha, .urdu): return "عشاء"
        case (.isha, .english): return "Isha"
        case (.isha, .hindi): return "इशा"
        case (.isha, .spanish): return "Isha"
        case (.isha, .bengali): return "এশা"
        }
    }
}

struct PrayerCityPreset: Identifiable, Codable, Hashable {
    let id: String
    let englishName: String
    let koreanName: String
    let urduName: String
    let hindiName: String
    let spanishName: String
    let bengaliName: String
    let latitude: Double
    let longitude: Double

    func localizedName(language: AppLanguage) -> String {
        switch language { case .korean: return koreanName; case .urdu: return urduName; case .english: return englishName; case .hindi: return hindiName; case .spanish: return spanishName; case .bengali: return bengaliName }
    }
}

enum PrayerCityPresets {
    // Lat/lon copied exactly from Android PrayerModels.kt.
    static let defaultCities: [PrayerCityPreset] = [
        PrayerCityPreset(id: "seoul", englishName: "Seoul", koreanName: "서울", urduName: "سیئول", hindiName: "सियोल", spanishName: "Seúl", bengaliName: "সিউল", latitude: 37.5665, longitude: 126.9780),
        PrayerCityPreset(id: "busan", englishName: "Busan", koreanName: "부산", urduName: "بوسان", hindiName: "बुसान", spanishName: "Busán", bengaliName: "বুসান", latitude: 35.1796, longitude: 129.0756),
        PrayerCityPreset(id: "ansan", englishName: "Ansan", koreanName: "안산", urduName: "انسان", hindiName: "अंसान", spanishName: "Ansan", bengaliName: "আনসান", latitude: 37.3219, longitude: 126.8309),
        PrayerCityPreset(id: "incheon", englishName: "Incheon", koreanName: "인천", urduName: "انچون", hindiName: "इंचियोन", spanishName: "Incheon", bengaliName: "ইনচিয়ন", latitude: 37.4563, longitude: 126.7052),
        PrayerCityPreset(id: "fort_mcmurray", englishName: "Fort McMurray", koreanName: "포트맥머리", urduName: "فورٹ مکمرے", hindiName: "फ़ोर्ट मैकमरे", spanishName: "Fort McMurray", bengaliName: "ফোর্ট ম্যাকমারি", latitude: 56.7267, longitude: -111.3790),
        PrayerCityPreset(id: "toronto", englishName: "Toronto", koreanName: "토론토", urduName: "ٹورنٹو", hindiName: "टोरंटो", spanishName: "Toronto", bengaliName: "টরন্টো", latitude: 43.6532, longitude: -79.3832),
        PrayerCityPreset(id: "karachi", englishName: "Karachi", koreanName: "카라치", urduName: "کراچی", hindiName: "कराची", spanishName: "Karachi", bengaliName: "করাচি", latitude: 24.8607, longitude: 67.0011),
        PrayerCityPreset(id: "makkah", englishName: "Makkah", koreanName: "메카", urduName: "مکہ مکرمہ", hindiName: "मक्का", spanishName: "La Meca", bengaliName: "মক্কা", latitude: 21.4225, longitude: 39.8262)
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
