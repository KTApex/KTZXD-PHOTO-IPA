import Foundation
import UserNotifications

/// Schedules local iOS notifications for private calendar events (1 week before, 1 day before, and at event time).
/// Supports Stealth Notification Mode so lock-screen alerts look like harmless reading reminders.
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
        let now = Date()

        func schedule(suffix: String, triggerDate: Date, normalTitle: String, normalBody: String, stealthBody: String) {
            guard triggerDate > now else { return }
            let content = UNMutableNotificationContent()
            content.sound = .default
            if event.stealthNotification {
                content.title = "Reading Reminder"
                content.body = stealthBody
            } else {
                content.title = normalTitle
                content.body = normalBody
            }

            let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: triggerDate)
            let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
            let request = UNNotificationRequest(
                identifier: "pb_evt_\(event.id.uuidString)_\(suffix)",
                content: content,
                trigger: trigger
            )
            center.add(request)
        }

        // 1 Week Before (7 days)
        if event.remindWeekBefore,
           let weekBefore = Calendar.current.date(byAdding: .day, value: -7, to: event.eventDate) {
            schedule(
                suffix: "1w",
                triggerDate: weekBefore,
                normalTitle: "In 1 Week: \(event.title)",
                normalBody: event.notes.isEmpty ? "Scheduled for \(event.eventDate.formatted(date: .abbreviated, time: .shortened))." : event.notes,
                stealthBody: "Weekly reading goal check-in (7 days left in chapter)."
            )
        }

        // 1 Day Before (24 hours)
        if event.remindDayBefore,
           let dayBefore = Calendar.current.date(byAdding: .day, value: -1, to: event.eventDate) {
            schedule(
                suffix: "1d",
                triggerDate: dayBefore,
                normalTitle: "Tomorrow: \(event.title)",
                normalBody: event.notes.isEmpty ? "Scheduled for tomorrow at \(event.eventDate.formatted(date: .omitted, time: .shortened))." : event.notes,
                stealthBody: "Tomorrow's reading milestone is coming up."
            )
        }

        // Exact Event Time
        if event.remindAtTime {
            schedule(
                suffix: "0d",
                triggerDate: event.eventDate,
                normalTitle: event.title,
                normalBody: event.notes.isEmpty ? "Scheduled reminder now." : event.notes,
                stealthBody: "Time for your scheduled reading session."
            )
        }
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
