// SettingsScreen.swift
// Port of Android SettingsScreen.kt: language, theme, Korean edition, recitation mode,
// playback speed, daily reminder, prayer method, credits/attribution.

import SwiftUI

struct SettingsScreen: View {
    @EnvironmentObject private var settings: AppSettings
    @State private var reminderStatus: String?

    var body: some View {
        NavigationStack {
            Form {
                Section(settings.language.readingSection) {
                    Toggle(settings.language.autoScrollLabel, isOn: $settings.autoScrollOnAudioSync)
                    Toggle(settings.language.hidePlayerBarLabel, isOn: $settings.hidePlayerBar)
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
                    Picker(settings.language.themeLabel, selection: $settings.themeMode) {
                        Text(settings.language.themeSystemLabel).tag(AppThemeMode.system)
                        Text(settings.language.themeLightLabel).tag(AppThemeMode.light)
                        Text(settings.language.themeDarkLabel).tag(AppThemeMode.dark)
                    }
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
                    creditRow(settings.language.creditKoreanTranslation, "Rowwad Translation Center · Dr. Hamid Choi")
                    creditRow(settings.language.creditUrduTranslation, "Fateh Muhammad Jalandhry")
                    creditRow(settings.language.creditEnglishTranslation, "Mufti Taqi Usmani")
                    creditRow(settings.language.creditArabicRecitation, "Qari Abu Bakr Al-Shatri · EveryAyah")
                    creditRow(settings.language.creditKoreanRecitation, "Qari Waheed Zafar Qasmi · Aswat Al-Islam")
                    creditRow(settings.language.creditFullSurah, "Sheikh Saud Al-Shuraim")
                    creditRow(settings.language.creditKoreanStream, "Recorded 2000 · streamed from the app's R2 URL, as in the Android build")
                }

                Section(settings.language.aboutSection) {
                    HStack {
                        Text(settings.language.versionLabel)
                        Spacer()
                        Text("1.0 (1)")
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
