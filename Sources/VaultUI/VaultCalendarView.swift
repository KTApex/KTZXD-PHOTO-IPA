import SwiftUI

struct VaultCalendarView: View {
    @EnvironmentObject var vault: VaultStore
    @ObservedObject private var theme = LiquidThemeManager.shared

    @State private var selectedDate: Date = Date()
    @State private var showAddSheet: Bool = false
    @State private var showOnlySelectedDay: Bool = false
    @State private var statusBanner: String? = nil

    private var filteredEvents: [VaultCalendarEvent] {
        let sorted = vault.manifest.calendarEvents.sorted { $0.nextOccurrenceDate < $1.nextOccurrenceDate }
        if showOnlySelectedDay {
            let cal = Calendar.current
            let selMonth = cal.component(.month, from: selectedDate)
            let selDay = cal.component(.day, from: selectedDate)
            return sorted.filter { evt in
                if evt.repeatYearly {
                    return cal.component(.month, from: evt.eventDate) == selMonth
                        && cal.component(.day, from: evt.eventDate) == selDay
                }
                return cal.isDate(evt.eventDate, inSameDayAs: selectedDate)
            }
        }
        return sorted
    }

    var body: some View {
        VStack(spacing: 0) {
            if let banner = statusBanner {
                Text(banner)
                    .font(.caption.weight(.medium))
                    .foregroundColor(theme.accent.primary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                    .background(.ultraThinMaterial)
                    .clipShape(Capsule())
                    .padding(.bottom, 4)
            }

            List {
                Section {
                    DatePicker(
                        "Calendar",
                        selection: $selectedDate,
                        displayedComponents: [.date]
                    )
                    .datePickerStyle(.graphical)

                    Toggle("Filter by Selected Date", isOn: $showOnlySelectedDay)
                }

                Section {
                    Button {
                        showAddSheet = true
                    } label: {
                        Label("Add Birthday / Private Reminder", systemImage: "bell.badge.fill")
                            .fontWeight(.semibold)
                    }

                    Button {
                        Task {
                            let ok = await ReminderNotificationService.sendTestNotification(stealth: false)
                            statusBanner = ok
                                ? "Test alert scheduled — lock screen or wait 5 seconds!"
                                : "Allow Notifications in iPhone Settings first."
                        }
                    } label: {
                        Label("Send Test Notification (5s)", systemImage: "paperplane.fill")
                            .font(.subheadline)
                    }

                    if filteredEvents.isEmpty {
                        Text(showOnlySelectedDay ? "No events on this date." : "No birthdays or reminders added yet.")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    } else {
                        ForEach(filteredEvents) { event in
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(categoryIcon(event.category) + " " + event.title)
                                        .font(.headline)
                                    Spacer()
                                    countdownPill(days: event.daysUntilNextOccurrence)
                                }

                                HStack(spacing: 6) {
                                    Text(event.repeatYearly
                                         ? event.eventDate.formatted(.dateTime.month(.wide).day().hour().minute())
                                         : event.eventDate.formatted(date: .abbreviated, time: .shortened))
                                        .font(.subheadline)
                                        .foregroundColor(theme.accent.primary)
                                    if event.stealthNotification {
                                        Image(systemName: "eye.slash.fill")
                                            .font(.caption2)
                                            .foregroundColor(.purple)
                                    }
                                }

                                if !event.notes.isEmpty {
                                    Text(event.notes)
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }

                                HStack(spacing: 6) {
                                    if event.repeatYearly {
                                        reminderBadge("Yearly", color: .purple)
                                    }
                                    if event.remindWeekBefore {
                                        reminderBadge("1w before", color: theme.accent.primary)
                                    }
                                    if event.remindDayBefore {
                                        reminderBadge("1d before", color: theme.accent.primary)
                                    }
                                    if event.remindAtTime {
                                        reminderBadge("On day", color: .green)
                                    }
                                }
                            }
                            .padding(.vertical, 4)
                            .swipeActions {
                                Button(role: .destructive) {
                                    vault.deleteCalendarEvent(event)
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                        }
                    }
                } header: {
                    Text(showOnlySelectedDay ? "Events on \(selectedDate.formatted(date: .abbreviated, time: .omitted))" : "Upcoming Birthdays & Reminders")
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
        }
        .sheet(isPresented: $showAddSheet) {
            AddCalendarEventSheet(defaultDate: selectedDate) { granted in
                statusBanner = granted
                    ? "Reminder saved & notifications scheduled (1w + 1d before)!"
                    : "Saved, but enable Notifications in iPhone Settings to get alerts."
            }
            .environmentObject(vault)
        }
    }

    private func categoryIcon(_ category: String) -> String {
        switch category {
        case "Birthday": return "🎂"
        case "Anniversary": return "❤️"
        case "Bill": return "💳"
        default: return "🔔"
        }
    }

    private func countdownPill(days: Int) -> some View {
        let text: String
        let color: Color
        if days == 0 {
            text = "Today!"
            color = .green
        } else if days == 1 {
            text = "Tomorrow"
            color = .orange
        } else if days < 0 {
            text = "Passed"
            color = .secondary
        } else {
            text = "In \(days)d"
            color = theme.accent.primary
        }
        return Text(text)
            .font(.caption2.weight(.bold))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(color.opacity(0.16))
            .foregroundColor(color)
            .clipShape(Capsule())
    }

    private func reminderBadge(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(color.opacity(0.14))
            .foregroundColor(color)
            .clipShape(Capsule())
    }
}

private struct AddCalendarEventSheet: View {
    @EnvironmentObject var vault: VaultStore
    @Environment(\.dismiss) private var dismiss

    let defaultDate: Date
    let onSaved: (Bool) -> Void

    private let categories = ["Birthday", "Anniversary", "Reminder", "Bill"]

    @State private var title: String = ""
    @State private var notes: String = ""
    @State private var category: String = "Birthday"
    @State private var eventDate: Date = Date()
    @State private var repeatYearly: Bool = true
    @State private var remindWeekBefore: Bool = true
    @State private var remindDayBefore: Bool = true
    @State private var remindAtTime: Bool = true
    @State private var stealthNotification: Bool = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Event Details") {
                    Picker("Type", selection: $category) {
                        ForEach(categories, id: \.self) { cat in
                            Text(cat).tag(cat)
                        }
                    }
                    TextField("Title (e.g. My Birthday)", text: $title)
                    TextField("Notes (optional)", text: $notes)
                    DatePicker("Date & Alert Time", selection: $eventDate, displayedComponents: [.date, .hourAndMinute])
                    Toggle("Repeat Every Year", isOn: $repeatYearly)
                }

                Section {
                    Toggle("1 Week Before (7 days prior)", isOn: $remindWeekBefore)
                    Toggle("1 Day Before (24 hours prior)", isOn: $remindDayBefore)
                    Toggle("On Event Day & Time", isOn: $remindAtTime)
                } header: {
                    Text("Notification Schedule")
                } footer: {
                    Text("Example: Birthday on Nov 13 with Repeat Every Year ON will notify you every Nov 6 (1 week before), Nov 12 (1 day before), and Nov 13.")
                }

                Section {
                    Toggle("Stealth Lock-Screen Alert", isOn: $stealthNotification)
                } header: {
                    Text("Privacy")
                } footer: {
                    Text("When ON, lock-screen alerts appear as a harmless 'Reading Reminder'. Turn OFF to see the actual birthday/event title.")
                }
            }
            .navigationTitle("New Reminder")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Save") {
                        Task {
                            let granted = await vault.addCalendarEvent(
                                title: title,
                                notes: notes,
                                eventDate: eventDate,
                                category: category,
                                repeatYearly: repeatYearly,
                                remindWeekBefore: remindWeekBefore,
                                remindDayBefore: remindDayBefore,
                                remindAtTime: remindAtTime,
                                stealthNotification: stealthNotification
                            )
                            onSaved(granted)
                            dismiss()
                        }
                    }
                    .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .onAppear {
                let cal = Calendar.current
                var comps = cal.dateComponents([.year, .month, .day], from: defaultDate)
                comps.hour = 9
                comps.minute = 0
                eventDate = cal.date(from: comps) ?? defaultDate
            }
        }
    }
}
