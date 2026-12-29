import Foundation
import UserNotifications

/// Schedules local iOS notifications for private calendar events (1 week before, 1 day before, and at event time).
/// Supports yearly repeating events (e.g., birthdays on 11/13) and Stealth Lock-Screen Mode.
struct ReminderNotificationService {
    static func requestPermissionIfNeeded() async -> Bool {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        if settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional {
            return true
        }
        return (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    static func scheduleReminders(for event: VaultCalendarEvent) {
        cancelReminders(for: event.id)
        let center = UNUserNotificationCenter.current()
        let cal = Calendar.current
        let baseDate = event.repeatYearly ? event.nextOccurrenceDate : event.eventDate
        let now = Date()

        func schedule(suffix: String, triggerDate: Date, normalTitle: String, normalBody: String, stealthBody: String) {
            if !event.repeatYearly && triggerDate <= now { return }
            let content = UNMutableNotificationContent()
            content.sound = .default
            if event.stealthNotification {
                content.title = "Reading Reminder"
                content.body = stealthBody
            } else {
                content.title = normalTitle
                content.body = normalBody
            }

            let comps: DateComponents
            if event.repeatYearly {
                // Repeat every year on the exact month/day/hour/minute!
                comps = cal.dateComponents([.month, .day, .hour, .minute], from: triggerDate)
            } else {
                comps = cal.dateComponents([.year, .month, .day, .hour, .minute], from: triggerDate)
            }

            let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: event.repeatYearly)
            let request = UNNotificationRequest(
                identifier: "pb_evt_\(event.id.uuidString)_\(suffix)",
                content: content,
                trigger: trigger
            )
            center.add(request)
        }

        // 1 Week Before (7 days)
        if event.remindWeekBefore,
           let weekBefore = cal.date(byAdding: .day, value: -7, to: baseDate) {
            schedule(
                suffix: "1w",
                triggerDate: weekBefore,
                normalTitle: "In 1 Week: \(event.title)",
                normalBody: event.notes.isEmpty ? "Coming up on \(baseDate.formatted(.dateTime.month().day()))." : event.notes,
                stealthBody: "Weekly reading check-in (7 days until next chapter milestone)."
            )
        }

        // 1 Day Before (24 hours)
        if event.remindDayBefore,
           let dayBefore = cal.date(byAdding: .day, value: -1, to: baseDate) {
            schedule(
                suffix: "1d",
                triggerDate: dayBefore,
                normalTitle: "Tomorrow: \(event.title)",
                normalBody: event.notes.isEmpty ? "Reminder: \(event.title) is tomorrow!" : event.notes,
                stealthBody: "Tomorrow's reading milestone is coming up."
            )
        }

        // Exact Event Date & Time
        if event.remindAtTime {
            schedule(
                suffix: "0d",
                triggerDate: baseDate,
                normalTitle: event.title,
                normalBody: event.notes.isEmpty ? "Today: \(event.title)" : event.notes,
                stealthBody: "Time for your scheduled reading session."
            )
        }
    }

    static func sendTestNotification(stealth: Bool) async -> Bool {
        let granted = await requestPermissionIfNeeded()
        guard granted else { return false }
        let content = UNMutableNotificationContent()
        content.sound = .default
        if stealth {
            content.title = "Reading Reminder"
            content.body = "Test stealth alert — your 1-week & 1-day reminders are working!"
        } else {
            content.title = "Calendar Reminder Test"
            content.body = "Your 1-week & 1-day notifications are active on this iPhone!"
        }
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 5, repeats: false)
        let req = UNNotificationRequest(identifier: "pb_test_\(UUID().uuidString)", content: content, trigger: trigger)
        try? await UNUserNotificationCenter.current().add(req)
        return true
    }

    static func cancelReminders(for eventId: UUID) {
        let ids = [
            "pb_evt_\(eventId.uuidString)_1w",
            "pb_evt_\(eventId.uuidString)_1d",
            "pb_evt_\(eventId.uuidString)_0d"
        ]
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ids)
    }

    static func cancelAllReminders() {
        UNUserNotificationCenter.current().removeAllPendingNotificationRequests()
    }
}
