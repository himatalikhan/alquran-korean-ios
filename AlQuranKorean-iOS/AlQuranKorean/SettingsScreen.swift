// SettingsScreen.swift
// Port of Android SettingsScreen.kt: language, theme, Korean edition, recitation mode,
// playback speed, daily reminder, prayer method, credits/attribution.

import SwiftUI

struct SettingsScreen: View {
    @EnvironmentObject private var settings: AppSettings
    /// Build 5 — offline downloads (DownloadStore lives in AudioService.swift).
    @StateObject private var downloads = DownloadStore.shared
    @State private var reminderStatus: String?

    var body: some View {
        NavigationStack {
            Form {
                Section(settings.language.readingSection) {
                    // Build 8 — the five layout choices also live in main
                    // Settings (they stay in the reader ••• menu and the
                    // reader settings sheet too; this is an extra place,
                    // not a move). Uses the existing displayMode setting.
                    Picker(settings.language.displayModeLabel, selection: $settings.displayMode) {
                        ForEach(DisplayMode.allCases, id: \.self) { mode in
                            Text(mode.localizedTitle(language: settings.language)).tag(mode)
                        }
                    }
                    Toggle(settings.language.autoScrollLabel, isOn: $settings.autoScrollOnAudioSync)
                    Toggle(settings.language.hidePlayerBarLabel, isOn: $settings.hidePlayerBar)
                    // Build 8 — keep the screen on during recitation /
                    // reading; applied by AudioService / ReaderScreen.
                    Toggle(settings.language.keepScreenOnLabel, isOn: $settings.keepScreenOn)
                }

                Section(settings.language.languageSection) {
                    Picker(settings.language.appLanguageLabel, selection: $settings.language) {
                        ForEach(AppLanguage.allCases) { lang in
                            Text(lang.nativeLabel).tag(lang)
                        }
                    }
                    Toggle(settings.language.simpleModeLabel, isOn: $settings.simpleMode)
                }

                Section(settings.language.appearanceSection) {
                    // Build 10 — visual swatch picker (Android's
                    // ThemeSwatchSelector parity) instead of the plain
                    // text Picker: each theme shows as a card in its own
                    // colours, with a checkmark on the selected one.
                    ThemeSwatchPicker()
                }

                // Korean-only setting: hidden when the interface is Urdu or English.
                if settings.language == .korean {
                    Section(settings.language.koreanEditionSection) {
                    Picker(settings.language.editionLabel, selection: $settings.koreanEdition) {
                        ForEach(KoreanEdition.allCases) { edition in
                            VStack(alignment: .leading) {
                                Text(edition.title)
                                Text(edition.subtitle).font(.caption).foregroundStyle(.secondary)
                            }.tag(edition)
                        }
                    }
                    }
                }

                // Build 8 — English-only setting: Mufti Taqi Usmani is the
                // default; the other editions come from AlQuran Cloud.
                // Hidden when the interface is not English.
                if settings.language == .english {
                    Section(settings.language.englishEditionSection) {
                        Picker(settings.language.editionLabel, selection: $settings.englishEdition) {
                            ForEach(EnglishEdition.allCases) { edition in
                                VStack(alignment: .leading) {
                                    Text(edition.title)
                                    Text(edition.subtitle).font(.caption).foregroundStyle(.secondary)
                                }.tag(edition)
                            }
                        }
                    }
                }

                Section(settings.language.recitationSection) {
                    Picker(settings.language.arabicReciterLabel, selection: $settings.quranReciter) {
                        ForEach(QuranReciter.allCases) { reciter in
                            Text(reciter.title).tag(reciter)
                        }
                    }
                    Picker(settings.language.translationVoiceLabel, selection: $settings.translationVoice) {
                        ForEach(settings.language.availableTranslationVoices) { voice in
                            Text(voice.localizedLabel(language: settings.language)).tag(voice)
                        }
                    }
                    Picker(settings.language.modeLabel, selection: $settings.recitationMode) {
                        ForEach(settings.language.availableRecitationModes) { mode in
                            Text(mode.localizedTitle(language: settings.language)).tag(mode)
                        }
                    }
                    VStack(alignment: .leading) {
                        Text("\(settings.language.playbackSpeedLabel) · \(settings.playbackSpeed, specifier: "%.2g")×")
                        Slider(value: $settings.playbackSpeed, in: 0.5...2.0, step: 0.25)
                    }
                    Toggle(settings.language.tajweedLabel, isOn: $settings.showTajweedColors)
                }

                // Build 5 — offline downloads: downloaded surahs, storage
                // used, delete per surah, clear all. Downloads are per
                // reciter and live in Application Support (see DownloadStore).
                Section(downloadsSectionTitle) {
                    if downloads.downloadedSurahs.isEmpty {
                        Text(noDownloadsLabel)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    } else {
                        Text(downloadedStorageLabel)
                            .font(.subheadline)
                        ForEach(downloads.downloadedSurahs.sorted(), id: \.self) { number in
                            HStack {
                                if let surah = SurahCatalog.surah(number: number) {
                                    Text(surah.localizedTitle(language: settings.language))
                                } else {
                                    Text("Surah \(number)")
                                }
                                Spacer()
                                Text(downloadedStateLabel)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Button(role: .destructive) {
                                    downloads.deleteDownload(surah: number)
                                } label: {
                                    Image(systemName: "trash")
                                }
                                .buttonStyle(.borderless)
                                .accessibilityLabel(deleteDownloadLabel)
                            }
                        }
                        Button(clearAllDownloadsLabel, role: .destructive) {
                            downloads.deleteAll()
                        }
                    }
                }

                Section(settings.language.dailyReminderSection) {
                    Toggle(settings.language.dailyReminderLabel, isOn: $settings.dailyReminderEnabled)
                        .onChange(of: settings.dailyReminderEnabled) { _, _ in Task { await applyReminder() } }
                    if settings.dailyReminderEnabled {
                        DatePicker(
                            settings.language.timeLabel,
                            selection: Binding(
                                get: {
                                    var comps = DateComponents()
                                    comps.hour = settings.dailyReminderHour
                                    comps.minute = settings.dailyReminderMinute
                                    return Calendar.current.date(from: comps) ?? Date()
                                },
                                set: { date in
                                    let comps = Calendar.current.dateComponents([.hour, .minute], from: date)
                                    settings.dailyReminderHour = comps.hour ?? 7
                                    settings.dailyReminderMinute = comps.minute ?? 0
                                    Task { await applyReminder() }
                                }
                            ),
                            displayedComponents: .hourAndMinute
                        )
                        Picker(settings.language.portionLabel, selection: $settings.dailyReminderPortion) {
                            ForEach(ReminderPortion.allCases) { portion in
                                Text(portion.localizedTitle(language: settings.language)).tag(portion)
                            }
                        }
                        .onChange(of: settings.dailyReminderPortion) { _, _ in Task { await applyReminder() } }
                        if let reminderStatus {
                            Text(reminderStatus).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    // Build 8 — daily reminder test: fires the same reminder notification
                    // immediately. Time (dailyReminderHour/Minute) and portion always have
                    // values (defaults 7:00 / half juz), so the toggle is the gating condition.
                    // Build 11 (C7) — localised in all six languages
                    // (was hardcoded English); drafted inline like the
                    // other SettingsScreen labels.
                    Button(sendTestNotificationLabel) {
                        Task { await ReminderScheduler.shared.sendTestNotification(settings: settings) }
                    }
                    .disabled(!settings.dailyReminderEnabled)
                }

                Section(settings.language.prayerSection) {
                    Picker(settings.language.calculationMethodLabel, selection: $settings.prayerMethod) {
                        ForEach(PrayerCalculationMethod.allCases) { method in
                            Text(method.title).tag(method)
                        }
                    }
                    Picker(settings.language.asrMethodLabel, selection: $settings.asrMethod) {
                        ForEach(AsrJuristicMethod.allCases) { method in
                            Text(method.title).tag(method)
                        }
                    }
                }

                Section(settings.language.creditsSection) {
                    creditRow(settings.language.creditArabicText, "King Fahd Complex (KFGQPC), via Quran.com / AlQuran Cloud")
                    creditRow(settings.language.creditKoreanTranslation, "Rowwad Translation Center · Dr. Hamid Choi · via QuranEnc")
                    creditRow(settings.language.creditUrduTranslation, "Fateh Muhammad Jalandhry · via AlQuran Cloud")
                    creditRow(settings.language.creditEnglishTranslation, "Mufti Taqi Usmani · via fawazahmed0 quran-api (jsDelivr)")
                    creditRow(settings.language.creditHindiTranslation, "Suhel Farooq Khan and Saifur Rahman Nadwi · via AlQuran Cloud")
                    creditRow(settings.language.creditSpanishTranslation, "Julio Cortes · via AlQuran Cloud")
                    creditRow(settings.language.creditBengaliTranslation, "Muhiuddin Khan · via AlQuran Cloud")
                    creditRow(settings.language.creditTransliteration, "English Transliteration edition · via AlQuran Cloud")
                    creditRow(settings.language.creditTafsir, "Ibn Kathir (Urdu, English) · Fathul Majid (Bengali) via Quran.com · Mokhtasar (Hindi, Spanish, Bengali) via spa5k")
                    creditRow(settings.language.creditWordByWord, "Word meanings and transliteration · Quran.com API")
                    creditRow(settings.language.creditTajweedGuide, "Guide checked against Suffah Quran, surahquran.com and equranschool.com")
                    // Build 11 (C8) — all 12 reciters credited, including
                    // the seven added in build 10.
                    creditRow(settings.language.creditArabicRecitation, "Abu Bakr Al-Shatri · Abdul Basit (Murattal) · Abdul Basit (Mujawwad) · Mishari Al-Afasy · Saud Al-Shuraim · Noreen Muhammad Siddiq · Mahmoud Khalil Al-Husary · Abdul Rahman Al-Sudais · Maher Al-Muaiqly · Saad Al-Ghamdi · Hani Ar-Rifai · Yasser Al-Dosari — EveryAyah / Quran.com · Noreen Muhammad Siddiq — R2")
                    creditRow(settings.language.creditTranslationAudio, "Shamshad Ali Khan (Urdu) · Ibrahim Walk (English) · EveryAyah")
                    creditRow(settings.language.creditKoreanRecitation, "Qari Waheed Zafar Qasmi + Korean · Aswat Al-Islam")
                    creditRow(settings.language.creditFullSurah, "Sheikh Saud Al-Shuraim + Korean · Cloudflare R2 stream")
                    creditRow(settings.language.creditKoreanStream, "Korean translation voice, recorded by Zubair Ahmed in 2000")
                    creditRow(settings.language.creditPrayerTimes, "Prayer times · Aladhan API (aladhan.com)")
                }

                Section(settings.language.aboutSection) {
                    HStack {
                        Text(settings.language.versionLabel)
                        Spacer()
                        Text("1.0 (11)")
                            .foregroundStyle(.secondary)
                    }
                    Text(settings.language.aboutText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle(settings.language.settingsTitle)
        }
    }

    /// Build 5 — Downloads labels. D17/D18/D20 are the approved Table D
    /// wording (EN/HI/ES/BN); KO/UR follow the app's existing vocabulary
    /// (the table never drafted them). The section title, clear-all and
    /// empty state have no table row at all and are drafted here.
    /// Build 11 (C7) — "Send test notification" in all six languages,
    /// drafted inline like the other SettingsScreen labels.
    private var sendTestNotificationLabel: String {
        switch settings.language {
        case .korean: return "테스트 알림 보내기"
        case .urdu: return "ٹیسٹ نوٹیفکیشن بھیجیں"
        case .english: return "Send test notification"
        case .hindi: return "टेस्ट नोटिफिकेशन भेजें"
        case .spanish: return "Enviar notificación de prueba"
        case .bengali: return "পরীক্ষামূলক বিজ্ঞপ্তি পাঠান"
        }
    }

    private var downloadsSectionTitle: String {
        switch settings.language {
        case .korean: return "다운로드"
        case .urdu: return "ڈاؤن لوڈ"
        case .english: return "Downloads"
        case .hindi: return "डाउनलोड"
        case .spanish: return "Descargas"
        case .bengali: return "ডাউনলোড"
        }
    }

    private var noDownloadsLabel: String {
        switch settings.language {
        case .korean: return "다운로드한 수라가 없습니다"
        case .urdu: return "کوئی ڈاؤن لوڈ شدہ سورہ نہیں ہے"
        case .english: return "No surahs downloaded yet"
        case .hindi: return "अभी तक कोई सूरह डाउनलोड नहीं हुई है"
        case .spanish: return "Aún no hay suras descargadas"
        case .bengali: return "এখনো কোনো সূরা ডাউনলোড হয়নি"
        }
    }

    /// Table D, D20 ("Downloaded: X MB") with the total size filled in.
    private var downloadedStorageLabel: String {
        let size = String(format: "%.1f", downloads.totalSizeMB)
        switch settings.language {
        case .korean: return "다운로드: \(size) MB"
        case .urdu: return "ڈاؤن لوڈ: \(size) MB"
        case .english: return "Downloaded: \(size) MB"
        case .hindi: return "डाउनलोड: \(size) MB"
        case .spanish: return "Descargado: \(size) MB"
        case .bengali: return "ডাউনলোড করা: \(size) MB"
        }
    }

    /// Table D, D17 ("Downloaded").
    private var downloadedStateLabel: String {
        switch settings.language {
        case .korean: return "다운로드됨"
        case .urdu: return "ڈاؤن لوڈ ہو گیا"
        case .english: return "Downloaded"
        case .hindi: return "डाउनलोड हो गया"
        case .spanish: return "Descargado"
        case .bengali: return "ডাউনলোড হয়েছে"
        }
    }

    /// Table D, D18 ("Delete download").
    private var deleteDownloadLabel: String {
        switch settings.language {
        case .korean: return "다운로드 삭제"
        case .urdu: return "ڈاؤن لوڈ حذف کریں"
        case .english: return "Delete download"
        case .hindi: return "डाउनलोड हटाएँ"
        case .spanish: return "Eliminar descarga"
        case .bengali: return "ডাউনলোড মুছে ফেলুন"
        }
    }

    private var clearAllDownloadsLabel: String {
        switch settings.language {
        case .korean: return "모두 삭제"
        case .urdu: return "سب حذف کریں"
        case .english: return "Clear all downloads"
        case .hindi: return "सभी डाउनलोड हटाएँ"
        case .spanish: return "Eliminar todas las descargas"
        case .bengali: return "সব ডাউনলোড মুছে ফেলুন"
        }
    }

    private func creditRow(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.subheadline.weight(.semibold))
            Text(detail).font(.caption).foregroundStyle(.secondary)
                .lineLimit(nil)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func applyReminder() async {
        await ReminderScheduler.shared.apply(settings: settings)
        reminderStatus = settings.dailyReminderEnabled
            ? "\(settings.language.reminderSetPrefix) \(String(format: "%02d:%02d", settings.dailyReminderHour, settings.dailyReminderMinute)) · \(settings.dailyReminderPortion.localizedTitle(language: settings.language))."
            : nil
    }
}

/// Build 10 — visual theme picker (Android's ThemeSwatchSelector
/// parity): each theme is a row painted in its own colours — real
/// background, a surface strip and an accent dot — with a checkmark on
/// the selected one, instead of the plain text Picker. The row label
/// stays in the app's own colours (.primary), never the previewed
/// theme's text colour, or a dark theme's white label would vanish on
/// a light row.
struct ThemeSwatchPicker: View {
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        VStack(spacing: 10) {
            ForEach(AppThemeMode.allCases, id: \.self) { mode in
                Button {
                    settings.themeMode = mode
                } label: {
                    HStack(spacing: 12) {
                        // Mini preview in the theme's own colours.
                        ZStack {
                            RoundedRectangle(cornerRadius: 8)
                                .fill(mode.backgroundColor)
                            VStack {
                                Spacer()
                                RoundedRectangle(cornerRadius: 3)
                                    .fill(mode.surfaceColor)
                                    .frame(height: 10)
                            }
                            .padding(5)
                            Circle()
                                .fill(mode.accentColor)
                                .frame(width: 9, height: 9)
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                                .padding(6)
                        }
                        .frame(width: 52, height: 36)
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(Color.primary.opacity(0.25), lineWidth: 1)
                        )
                        Text(mode.localizedTitle(language: settings.language))
                        Spacer()
                        if settings.themeMode == mode {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(mode.accentColor)
                        }
                    }
                }
                .buttonStyle(.plain)
            }
        }
    }
}
