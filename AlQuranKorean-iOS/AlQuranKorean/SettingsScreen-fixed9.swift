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
                    Toggle("Auto-scroll on audio sync", isOn: $settings.autoScrollOnAudioSync)
                }

                Section(settings.language.languageSection) {
                    Picker("App language", selection: $settings.language) {
                        ForEach(AppLanguage.allCases) { lang in
                            Text(lang.nativeLabel).tag(lang)
                        }
                    }
                    Toggle("Simple mode", isOn: $settings.simpleMode)
                }

                Section(settings.language.appearanceSection) {
                    Picker("Theme", selection: $settings.themeMode) {
                        Text("System").tag(AppThemeMode.system)
                        Text("Parchment Light").tag(AppThemeMode.light)
                        Text("Emerald Dark").tag(AppThemeMode.dark)
                    }
                }

                Section("Korean translation edition") {
                    Picker("Edition", selection: $settings.koreanEdition) {
                        ForEach(KoreanEdition.allCases) { edition in
                            VStack(alignment: .leading) {
                                Text(edition.title)
                                Text(edition.subtitle).font(.caption).foregroundStyle(.secondary)
                            }.tag(edition)
                        }
                    }
                }

                Section(settings.language.recitationSection) {
                    Picker("Arabic reciter", selection: $settings.quranReciter) {
                        ForEach(QuranReciter.allCases) { reciter in
                            Text(reciter.title).tag(reciter)
                        }
                    }
                    Picker("Mode", selection: $settings.recitationMode) {
                        ForEach(RecitationMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    VStack(alignment: .leading) {
                        Text("Playback speed · \(settings.playbackSpeed, specifier: "%.2g")×")
                        Slider(value: $settings.playbackSpeed, in: 0.5...2.0, step: 0.25)
                    }
                    Toggle("Tajweed colours (simplified)", isOn: $settings.showTajweedColors)
                }

                Section("Daily reminder") {
                    Toggle("Daily Qur'an reminder", isOn: $settings.dailyReminderEnabled)
                        .onChange(of: settings.dailyReminderEnabled) { _, _ in Task { await applyReminder() } }
                    if settings.dailyReminderEnabled {
                        DatePicker(
                            "Time",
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
                        Picker("Portion", selection: $settings.dailyReminderPortion) {
                            ForEach(ReminderPortion.allCases) { portion in
                                Text(portion.title).tag(portion)
                            }
                        }
                        .onChange(of: settings.dailyReminderPortion) { _, _ in Task { await applyReminder() } }
                        if let reminderStatus {
                            Text(reminderStatus).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }

                Section(settings.language.prayerSection) {
                    Picker("Calculation method", selection: $settings.prayerMethod) {
                        ForEach(PrayerCalculationMethod.allCases) { method in
                            Text(method.title).tag(method)
                        }
                    }
                    Picker("Asr juristic method", selection: $settings.asrMethod) {
                        ForEach(AsrJuristicMethod.allCases) { method in
                            Text(method.title).tag(method)
                        }
                    }
                }

                Section(settings.language.creditsSection) {
                    creditRow("Arabic Uthmani text", "King Fahd Complex (KFGQPC), via Quran.com / AlQuran Cloud")
                    creditRow("Korean translation", "Rowwad Translation Center · Dr. Hamid Choi")
                    creditRow("Urdu translation", "Fateh Muhammad Jalandhry")
                    creditRow("English translation", "Mufti Taqi Usmani")
                    creditRow("Arabic recitation", "Qari Abu Bakr Al-Shatri · EveryAyah")
                    creditRow("Korean recitation", "Qari Waheed Zafar Qasmi · Aswat Al-Islam")
                    creditRow("Full-surah recitation", "Sheikh Saud Al-Shuraim")
                    creditRow("Korean audio stream", "Recorded 2000 · streamed from the app's R2 URL, as in the Android build")
                }

                Section(settings.language.aboutSection) {
                    HStack {
                        Text("Version")
                        Spacer()
                        Text("1.0 (1)")
                            .foregroundStyle(.secondary)
                    }
                    Text("Al-Quran Korean — Arabic Uthmani text with Korean, Urdu and English translations, and synced recitation. Ported from the Android app (package com.zubairahmed.quranrecitation.korea, v8.0).")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Settings")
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
            ? "Reminder set for \(String(format: "%02d:%02d", settings.dailyReminderHour, settings.dailyReminderMinute)) · \(settings.dailyReminderPortion.title)."
            : nil
    }
}
