// ReminderScheduler.swift
// Port of Android DailyQuranReminderScheduler (AlarmManager -> UNUserNotificationCenter).
// Schedules a daily local notification at the chosen time, for the chosen portion,
// starting at the user's last-read position (or Surah 1, Ayah 1).

import Foundation
import UserNotifications

/// Outcome of "Send test notification", so the caller can surface it
/// instead of the tap silently doing nothing (M-P7).
enum TestNotificationResult {
    /// The test notification was scheduled and will fire in ~1 second.
    case sent
    /// The daily reminder is off, so there is nothing to test.
    case remindersDisabled
    /// Notification permission is denied (or not granted) — the caller
    /// should show an alert directing the user to Settings → Notifications.
    case permissionDenied
    /// Scheduling the request itself failed.
    case failed
}

@MainActor
final class ReminderScheduler {
    static let shared = ReminderScheduler()
    private let identifier = "daily-quran-reminder"
    private let testIdentifier = "daily-quran-reminder-test"

    func requestAuthorization() async -> Bool {
        do {
            return try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
        } catch {
            return false
        }
    }

    /// Builds the reminder notification content from the current AppSettings.
    /// Shared by the scheduled daily reminder and the immediate test notification
    /// so both always carry the same title and body.
    private func makeContent(settings: AppSettings) -> UNMutableNotificationContent {
        // m-P6: never subscript allSurahs[0] — a (hypothetically) empty
        // catalogue must not crash; fall back to a generic title.
        let surahTitle = SurahCatalog.surah(number: settings.lastSurahNumber)?.localizedTitle(language: settings.language)
            ?? SurahCatalog.allSurahs.first?.localizedTitle(language: settings.language)
            ?? "Al Quran"
        let portionText: String
        switch settings.dailyReminderPortion {
        case .tenVerses: portionText = "10 verses · \(surahTitle)"
        case .oneRuku: portionText = "1 ruku · \(surahTitle)"
        case .halfJuz: portionText = "Half juz · starting \(surahTitle)"
        case .oneSurah: portionText = "1 surah · \(surahTitle)"
        }

        let content = UNMutableNotificationContent()
        content.title = "Al Quran · daily reading"
        content.body = "Time for your daily Qur'an: \(portionText)."
        content.sound = .default
        return content
    }

    /// Fires the same reminder notification immediately, for the "Send test notification"
    /// button in Settings. Uses its own identifier so the scheduled daily request is
    /// untouched. Only fires when the reminder is on (the button is disabled otherwise).
    /// M-P7: returns the outcome — the caller (SettingsScreen) must surface
    /// `.permissionDenied` with an alert directing the user to
    /// Settings → Notifications, and may surface `.failed` / `.remindersDisabled`
    /// too. See the caller note in the fix report; SettingsScreen is owned
    /// by another file-owner agent in this round and was not edited here.
    func sendTestNotification(settings: AppSettings) async -> TestNotificationResult {
        guard settings.dailyReminderEnabled else { return .remindersDisabled }
        let granted = await requestAuthorization()
        guard granted else { return .permissionDenied }
        let content = makeContent(settings: settings)
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)
        let request = UNNotificationRequest(identifier: testIdentifier, content: content, trigger: trigger)
        do {
            try await UNUserNotificationCenter.current().add(request)
            return .sent
        } catch {
            print("ReminderScheduler: failed to send test notification: \(error)")
            return .failed
        }
    }

    /// (Re)schedules the daily reminder from the current AppSettings. Call whenever the
    /// toggle, time, or portion changes; disabling removes the pending request.
    func apply(settings: AppSettings) async {
        let center = UNUserNotificationCenter.current()
        // M-P6: permission and the toggle are checked BEFORE the working
        // reminder is touched. Disabling still removes the pending request
        // (that is the point of disabling); a denied permission leaves the
        // existing reminder in place instead of deleting it and scheduling
        // nothing. Only once the new request is fully built is the old one
        // removed and the new one added.
        guard settings.dailyReminderEnabled else {
            center.removePendingNotificationRequests(withIdentifiers: [identifier])
            return
        }
        let granted = await requestAuthorization()
        guard granted else { return }

        let content = makeContent(settings: settings)

        // M-P8: clamp to valid ranges and pin the second, so an
        // out-of-range stored value can never make a trigger that never fires.
        var components = DateComponents()
        components.hour = max(0, min(23, settings.dailyReminderHour))
        components.minute = max(0, min(59, settings.dailyReminderMinute))
        components.second = 0
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: true)
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)
        center.removePendingNotificationRequests(withIdentifiers: [identifier])
        do {
            try await center.add(request)
        } catch {
            print("ReminderScheduler: failed to schedule: \(error)")
        }
    }
}
