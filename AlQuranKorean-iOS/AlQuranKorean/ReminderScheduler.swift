// ReminderScheduler.swift
// Port of Android DailyQuranReminderScheduler (AlarmManager -> UNUserNotificationCenter).
// Schedules a daily local notification at the chosen time, for the chosen portion,
// starting at the user's last-read position (or Surah 1, Ayah 1).

import Foundation
import UserNotifications

@MainActor
final class ReminderScheduler {
    static let shared = ReminderScheduler()
    private let identifier = "daily-quran-reminder"

    func requestAuthorization() async -> Bool {
        do {
            return try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
        } catch {
            return false
        }
    }

    /// (Re)schedules the daily reminder from the current AppSettings. Call whenever the
    /// toggle, time, or portion changes; disabling removes the pending request.
    func apply(settings: AppSettings) async {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [identifier])
        guard settings.dailyReminderEnabled else { return }
        let granted = await requestAuthorization()
        guard granted else { return }

        let surah = SurahCatalog.surah(number: settings.lastSurahNumber) ?? SurahCatalog.allSurahs[0]
        let portionText: String
        switch settings.dailyReminderPortion {
        case .tenVerses: portionText = "10 verses · \(surah.localizedTitle(language: settings.language))"
        case .oneRuku: portionText = "1 ruku · \(surah.localizedTitle(language: settings.language))"
        case .halfJuz: portionText = "Half juz · starting \(surah.localizedTitle(language: settings.language))"
        case .oneSurah: portionText = "1 surah · \(surah.localizedTitle(language: settings.language))"
        }

        let content = UNMutableNotificationContent()
        content.title = "Al-Quran Korean · daily reading"
        content.body = "Time for your daily Qur'an: \(portionText)."
        content.sound = .default

        var components = DateComponents()
        components.hour = settings.dailyReminderHour
        components.minute = settings.dailyReminderMinute
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: true)
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)
        do {
            try await center.add(request)
        } catch {
            print("ReminderScheduler: failed to schedule: \(error)")
        }
    }
}
