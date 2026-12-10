// AppSettings.swift
// Port of Android PreferencesRepository defaults (DataStore "quran_korea_prefs").
// Stored in UserDefaults; keys mirror the Android preference keys where practical.

import Foundation
import Combine

@MainActor
final class AppSettings: ObservableObject {
    static let shared = AppSettings()

    @Published var language: AppLanguage = .korean {
        didSet {
            defaults.set(language.rawValue, forKey: "app_language")
            // A saved voice must not survive a switch to a language that
            // does not offer it (and vice versa): reset it to that
            // language's default. Build 8 — the reset target is the
            // language default, not .device: resetting to .device would
            // be indistinguishable from an explicit TTS pick and would
            // silently lose the Shamshad default on a round trip.
            if !language.availableTranslationVoices.contains(translationVoice) {
                translationVoice = language.defaultTranslationVoice
            }
            if !language.availableRecitationModes.contains(recitationMode) {
                recitationMode = (language == .korean) ? .shatriKoreanVerseSync : .bilingualVerseSync
            }
        }
    }
    /// Build 10 — one-time language prompt after an update: true only
    /// on the first launch after updating to build 10, when a language
    /// was already saved. ContentView presents the picker sheet from it.
    @Published var showLanguagePrompt = false
    @Published var displayMode: DisplayMode = .stacked {
        didSet { defaults.set(displayMode.rawValue, forKey: "display_mode") }
    }
    @Published var arabicFontSize: Double = 26 { // 20–40, Android default 26sp
        didSet { defaults.set(arabicFontSize, forKey: "arabic_font_sp") }
    }
    @Published var koreanFontSize: Double = 15 { // 13–22, default 15sp
        didSet { defaults.set(koreanFontSize, forKey: "korean_font_sp") }
    }
    @Published var urduFontSize: Double = 17 { // 14–26, default 17sp
        didSet { defaults.set(urduFontSize, forKey: "urdu_font_sp") }
    }
    @Published var englishFontSize: Double = 15 { // 13–22, default 15sp
        didSet { defaults.set(englishFontSize, forKey: "english_font_sp") }
    }
    @Published var hindiFontSize: Double = 15 { // 13–22, default 15sp
        didSet { defaults.set(hindiFontSize, forKey: "hindi_font_sp") }
    }
    @Published var spanishFontSize: Double = 15 { // 13–22, default 15sp
        didSet { defaults.set(spanishFontSize, forKey: "spanish_font_sp") }
    }
    @Published var bengaliFontSize: Double = 15 { // 13–22, default 15sp
        didSet { defaults.set(bengaliFontSize, forKey: "bengali_font_sp") }
    }
    @Published var koreanEdition: KoreanEdition = .rowwad {
        didSet { defaults.set(koreanEdition.rawValue, forKey: "korean_edition") }
    }
    /// Build 8 — English translation edition (default Mufti Taqi Usmani).
    /// Same storage pattern as koreanEdition above.
    @Published var englishEdition: EnglishEdition = .taqiUsmani {
        didSet { defaults.set(englishEdition.rawValue, forKey: "english_edition") }
    }
    @Published var playbackSpeed: Double = 1.0 { // 0.5–2.0, default 1.0
        didSet { defaults.set(playbackSpeed, forKey: "playback_speed") }
    }
    @Published var themeMode: AppThemeMode = .dark { // Android default: Emerald Dark
        didSet { defaults.set(themeMode.rawValue, forKey: "app_theme_mode") }
    }
    @Published var showFootnotes: Bool = true {
        didSet { defaults.set(showFootnotes, forKey: "show_footnotes") }
    }
    /// Roman transliteration line under each ayah (AlQuran Cloud
    /// en.transliteration). Off by default; toggled in Reader settings.
    @Published var showTransliteration: Bool = false {
        didSet { defaults.set(showTransliteration, forKey: "show_transliteration") }
    }
    @Published var quranReciter: QuranReciter = .shatri {
        didSet { defaults.set(quranReciter.rawValue, forKey: "quran_reciter") }
    }
    /// Build 8 — default is Shamshad Ali Khan (Urdu): voiceForTranslation
    /// resolves every other language from its own default, and an
    /// explicit .device pick is honored as TTS, so .device in storage
    /// now means "user chose TTS". Only fresh installs get this default;
    /// saved values in UserDefaults are untouched.
    @Published var translationVoice: TranslationVoice = .urduShamshad {
        didSet { defaults.set(translationVoice.rawValue, forKey: "translation_voice") }
    }
    /// Default is Shatri (Arabic) + Korean (R2 ayah audio) — the paired
    /// mode (build 8). Only fresh installs get this: saved values in
    /// UserDefaults are untouched, and the language didSet above resets
    /// it to .bilingualVerseSync for non-Korean interfaces, where the
    /// Korean-only modes are not offered. Build 11 — init applies the
    /// same reset, since didSet does not run inside init.
    @Published var recitationMode: RecitationMode = .shatriKoreanVerseSync {
        didSet { defaults.set(recitationMode.rawValue, forKey: "recitation_mode") }
    }
    @Published var autoScrollOnAudioSync: Bool = true {
        didSet { defaults.set(autoScrollOnAudioSync, forKey: "auto_scroll_audio_sync") }
    }
    /// Hide the bottom playback bar so only the Quran text is visible.
    /// The player is brought back with the music-note button in the top
    /// bar, or by turning this off in Settings / the reader sheet.
    @Published var hidePlayerBar: Bool = false {
        didSet { defaults.set(hidePlayerBar, forKey: "hide_player_bar") }
    }
    /// Build 8 — keep the screen on during recitation / reading (main
    /// Settings toggle, default off). Applied by AudioService while
    /// playback is active and by ReaderScreen while reading.
    @Published var keepScreenOn: Bool = false {
        didSet { defaults.set(keepScreenOn, forKey: "keep_screen_on") }
    }
    /// Hifz repeat: which stretch repeats, and how many times (0 = loop
    /// forever until stopped). See RepeatScope in Models.swift.
    @Published var repeatScope: RepeatScope = .off {
        didSet { defaults.set(repeatScope.rawValue, forKey: "repeat_scope") }
    }
    @Published var repeatTimes: Int = 3 {
        didSet { defaults.set(repeatTimes, forKey: "repeat_times") }
    }
    /// Sleep timer in minutes (0 = off). AudioService stops playback
    /// when it fires; the timer is armed from the three-dots menu.
    @Published var sleepTimerMinutes: Int = 0 {
        didSet { defaults.set(sleepTimerMinutes, forKey: "sleep_timer_minutes") }
    }
    @Published var showTajweedColors: Bool = true {
        didSet { defaults.set(showTajweedColors, forKey: "show_tajweed_colors") }
    }
    @Published var prayerMethod: PrayerCalculationMethod = .muslimWorldLeague {
        didSet { defaults.set(prayerMethod.rawValue, forKey: "prayer_calc_method") }
    }
    @Published var asrMethod: AsrJuristicMethod = .shafi {
        didSet { defaults.set(asrMethod.rawValue, forKey: "asr_juristic_method") }
    }
    @Published var selectedPrayerCityId: String = "seoul" {
        didSet { defaults.set(selectedPrayerCityId, forKey: "selected_prayer_city_id") }
    }
    @Published var simpleMode: Bool = false {
        didSet { defaults.set(simpleMode, forKey: "is_simple_mode") }
    }

    // Daily reminder (Android DailyQuranReminderScheduler defaults: off, 07:00, half juz)
    @Published var dailyReminderEnabled: Bool = false {
        didSet { defaults.set(dailyReminderEnabled, forKey: "daily_reminder_enabled") }
    }
    @Published var dailyReminderHour: Int = 7 {
        didSet { defaults.set(dailyReminderHour, forKey: "daily_reminder_hour") }
    }
    @Published var dailyReminderMinute: Int = 0 {
        didSet { defaults.set(dailyReminderMinute, forKey: "daily_reminder_minute") }
    }
    @Published var dailyReminderPortion: ReminderPortion = .halfJuz {
        didSet { defaults.set(dailyReminderPortion.rawValue, forKey: "daily_reminder_portion") }
    }

    // Continue reading (Android LAST_SURAH / LAST_AYAH, defaults 1 / 1)
    @Published var lastSurahNumber: Int = 1 {
        didSet { defaults.set(lastSurahNumber, forKey: "last_surah") }
    }
    @Published var lastAyahNumber: Int = 1 {
        didSet { defaults.set(lastAyahNumber, forKey: "last_ayah") }
    }

    private let defaults = UserDefaults.standard

    private init() {
        if let raw = defaults.string(forKey: "app_language") {
            language = AppLanguage.from(code: raw)
        } else {
            // Build 8 — first launch, no language saved yet: take the
            // first supported language from the iPhone's preferred-
            // language list (Locale.preferredLanguages); English when
            // none of the six is in the list. Once the user picks a
            // language in-app, language's didSet saves it and this
            // branch never runs again, so the saved choice stays.
            language = AppLanguage.fromPreferredLanguages(Locale.preferredLanguages)
            // m-A1 — persist the first-launch choice: didSet does not
            // run inside init, so without this the app would follow a
            // later device-language change until the user picks in-app.
            defaults.set(language.rawValue, forKey: "app_language")
        }
        // Build 10 — one-time language prompt after an update: phones
        // that already had a language saved get asked once which of
        // the six languages to use (current one pre-selected). Fresh
        // installs do not see it — the first launch already picked
        // the iPhone's own language above. The flag is set here so it
        // can only ever fire once; didSet does not run inside init,
        // so app_language still holds the pre-update value here.
        if defaults.object(forKey: "language_prompt_shown_v10") == nil {
            defaults.set(true, forKey: "language_prompt_shown_v10")
            if defaults.object(forKey: "app_language") != nil {
                showLanguagePrompt = true
            }
        }
        if let raw = defaults.string(forKey: "display_mode"), let m = DisplayMode(rawValue: raw) { displayMode = m }
        if defaults.object(forKey: "arabic_font_sp") != nil { arabicFontSize = min(max(defaults.double(forKey: "arabic_font_sp"), 20), 40) }
        if defaults.object(forKey: "korean_font_sp") != nil { koreanFontSize = min(max(defaults.double(forKey: "korean_font_sp"), 13), 22) }
        if defaults.object(forKey: "urdu_font_sp") != nil { urduFontSize = min(max(defaults.double(forKey: "urdu_font_sp"), 14), 26) }
        if defaults.object(forKey: "english_font_sp") != nil { englishFontSize = min(max(defaults.double(forKey: "english_font_sp"), 13), 22) }
        if defaults.object(forKey: "hindi_font_sp") != nil { hindiFontSize = min(max(defaults.double(forKey: "hindi_font_sp"), 13), 22) }
        if defaults.object(forKey: "spanish_font_sp") != nil { spanishFontSize = min(max(defaults.double(forKey: "spanish_font_sp"), 13), 22) }
        if defaults.object(forKey: "bengali_font_sp") != nil { bengaliFontSize = min(max(defaults.double(forKey: "bengali_font_sp"), 13), 22) }
        if let raw = defaults.string(forKey: "korean_edition") { koreanEdition = KoreanEdition.from(key: raw) }
        if let raw = defaults.string(forKey: "english_edition") { englishEdition = EnglishEdition.from(key: raw) }
        if defaults.object(forKey: "playback_speed") != nil { playbackSpeed = min(max(defaults.double(forKey: "playback_speed"), 0.5), 2.0) }
        if let raw = defaults.string(forKey: "app_theme_mode"), let m = AppThemeMode(rawValue: raw) { themeMode = m }
        if defaults.object(forKey: "show_footnotes") != nil { showFootnotes = defaults.bool(forKey: "show_footnotes") }
        if defaults.object(forKey: "show_transliteration") != nil { showTransliteration = defaults.bool(forKey: "show_transliteration") }
        if let raw = defaults.string(forKey: "recitation_mode"), let m = RecitationMode(rawValue: raw) { recitationMode = m }
        if let raw = defaults.string(forKey: "quran_reciter"), let r = QuranReciter(rawValue: raw) { quranReciter = r }
        if let raw = defaults.string(forKey: "translation_voice") {
            if raw == "urdu_farhat" { translationVoice = .urduShamshad; defaults.set(TranslationVoice.urduShamshad.rawValue, forKey: "translation_voice") }
            // Build 11 — a stored QuranEnc voice points at a 404 and is
            // never offered any more: migrate it to device TTS.
            else if raw == TranslationVoice.koreanQuranEnc.rawValue { translationVoice = .device; defaults.set(TranslationVoice.device.rawValue, forKey: "translation_voice") }
            else if let v = TranslationVoice(rawValue: raw) { translationVoice = v }
        }
        if defaults.object(forKey: "auto_scroll_audio_sync") != nil { autoScrollOnAudioSync = defaults.bool(forKey: "auto_scroll_audio_sync") }
        if defaults.object(forKey: "hide_player_bar") != nil { hidePlayerBar = defaults.bool(forKey: "hide_player_bar") }
        if defaults.object(forKey: "keep_screen_on") != nil { keepScreenOn = defaults.bool(forKey: "keep_screen_on") }
        if let raw = defaults.string(forKey: "repeat_scope"), let s = RepeatScope(rawValue: raw) { repeatScope = s }
        if defaults.object(forKey: "repeat_times") != nil { repeatTimes = min(max(defaults.integer(forKey: "repeat_times"), 0), 4) }
        if defaults.object(forKey: "sleep_timer_minutes") != nil { sleepTimerMinutes = min(max(defaults.integer(forKey: "sleep_timer_minutes"), 0), 180) }
        if defaults.object(forKey: "show_tajweed_colors") != nil { showTajweedColors = defaults.bool(forKey: "show_tajweed_colors") }
        if let raw = defaults.string(forKey: "prayer_calc_method"), let m = PrayerCalculationMethod(rawValue: raw) { prayerMethod = m }
        if let raw = defaults.string(forKey: "asr_juristic_method"), let m = AsrJuristicMethod(rawValue: raw) { asrMethod = m }
        // m-A3 — a stored id outside the known catalogue (e.g. from
        // an older build) falls back to Seoul, the default city.
        if let raw = defaults.string(forKey: "selected_prayer_city_id") {
            selectedPrayerCityId = PrayerCityPresets.findById(raw).id
            defaults.set(selectedPrayerCityId, forKey: "selected_prayer_city_id")
        }
        if defaults.object(forKey: "is_simple_mode") != nil { simpleMode = defaults.bool(forKey: "is_simple_mode") }
        if defaults.object(forKey: "daily_reminder_enabled") != nil { dailyReminderEnabled = defaults.bool(forKey: "daily_reminder_enabled") }
        if defaults.object(forKey: "daily_reminder_hour") != nil { dailyReminderHour = min(max(defaults.integer(forKey: "daily_reminder_hour"), 0), 23) }
        if defaults.object(forKey: "daily_reminder_minute") != nil { dailyReminderMinute = min(max(defaults.integer(forKey: "daily_reminder_minute"), 0), 59) }
        if let raw = defaults.string(forKey: "daily_reminder_portion"), let p = ReminderPortion(rawValue: raw) { dailyReminderPortion = p }
        if defaults.object(forKey: "last_surah") != nil { lastSurahNumber = max(1, min(114, defaults.integer(forKey: "last_surah"))) }
        // Build 11 — clamp the saved ayah to the surah's own ayah count
        // as well as to 1 (lastSurahNumber is already clamped above).
        if defaults.object(forKey: "last_ayah") != nil { lastAyahNumber = max(1, min(SurahCatalog.surah(number: lastSurahNumber)?.ayahCount ?? 1, defaults.integer(forKey: "last_ayah"))) }
        // Build 8 — property observers do not fire inside init, so the
        // language didSet above cannot fix a voice the current language
        // does not offer. Fresh installs default to .urduShamshad, which
        // Korean does not offer — without this the voice Pickers would
        // show no selection until the user taps a voice.
        if !language.availableTranslationVoices.contains(translationVoice) {
            translationVoice = language.defaultTranslationVoice
        }
        // Build 10 — one-time migration: before build 8 the stored
        // default translation voice was the device voice (TTS), so
        // phones that installed an early build still have "device"
        // saved and hear TTS even in Urdu, where the default is
        // Shamshad Ali Khan. The build-8 default change only reached
        // fresh installs. Migrate once: a stored device voice becomes
        // the current language's default (Shamshad for Urdu, Ibrahim
        // Walk for English, device voice for Korean — build 11 changed
        // the Korean default from QuranEnc to .device, so this is a
        // no-op for Korean and can never convert a stored .device to
        // QuranEnc). Anyone who wants the device voice can still pick
        // it in Settings afterwards.
        // Known trade-off (cold audit M-A2, build 11): this cannot tell
        // a pre-build-8 default .device from an explicit .device pick
        // made in builds 8–10, so an explicit TTS pick is also
        // migrated once. Re-picking TTS in Settings restores it.
        if defaults.object(forKey: "translation_voice_migrated_v10") == nil {
            defaults.set(true, forKey: "translation_voice_migrated_v10")
            if translationVoice == .device {
                translationVoice = language.defaultTranslationVoice
                defaults.set(translationVoice.rawValue, forKey: "translation_voice")
            }
        }
        // Build 11 — a stored mode the current language does not offer
        // must not survive launch, in either direction: a Korean-only
        // mode under a non-Korean language, or .bilingualVerseSync
        // under Korean. didSet does not run inside init, so fix it
        // here. The language didSet does the same fix on later
        // language switches (it resets any mode the new language does
        // not offer to that language's default — .shatriKoreanVerseSync
        // for Korean, .bilingualVerseSync otherwise).
        if !language.availableRecitationModes.contains(recitationMode) {
            recitationMode = (language == .korean) ? .shatriKoreanVerseSync : .bilingualVerseSync
            defaults.set(recitationMode.rawValue, forKey: "recitation_mode")
        }
    }

    func markReading(surah: Int, ayah: Int) {
        lastSurahNumber = surah
        // Build 11 — clamp the ayah to the surah's own ayah count, so a
        // stored or passed ayah beyond the surah can never persist.
        let ayahCount = SurahCatalog.surah(number: surah)?.ayahCount ?? 1
        lastAyahNumber = max(1, min(ayahCount, ayah))
    }
}

// MARK: - Bookmarks store (Android Room -> UserDefaults JSON; small data set)

@MainActor
final class BookmarkStore: ObservableObject {
    static let shared = BookmarkStore()
    @Published private(set) var bookmarks: [Bookmark] = []
    /// Build 11 (C18) — set when the stored bookmarks JSON fails to
    /// decode. While set, save() never writes, so a corrupt stored file
    /// stays intact for a future build to recover instead of being
    /// overwritten with the (empty) in-memory list. In-memory toggles
    /// still work during the session; they are just not persisted
    /// until the stored data can be read again.
    private var bookmarksLoadFailed = false
    private let key = "bookmarks_json"
    private let defaults = UserDefaults.standard

    private init() {
        if let data = defaults.data(forKey: key) {
            if let decoded = try? JSONDecoder().decode([Bookmark].self, from: data) {
                bookmarks = decoded
            } else {
                bookmarksLoadFailed = true
            }
        }
    }

    func isBookmarked(surah: Int, ayah: Int) -> Bool {
        bookmarks.contains { $0.surahNumber == surah && $0.ayahNumber == ayah }
    }

    func toggle(surah: Int, ayah: Int, arabicText: String) {
        if let idx = bookmarks.firstIndex(where: { $0.surahNumber == surah && $0.ayahNumber == ayah }) {
            bookmarks.remove(at: idx)
        } else {
            bookmarks.append(Bookmark(surahNumber: surah, ayahNumber: ayah, arabicText: arabicText, savedAt: Date()))
        }
        save()
    }

    private func save() {
        // Build 11 (C18) — never overwrite the stored bookmarks after
        // a failed load: the stored JSON may still be recoverable.
        guard !bookmarksLoadFailed else { return }
        if let data = try? JSONEncoder().encode(bookmarks) {
            defaults.set(data, forKey: key)
        }
    }
}
