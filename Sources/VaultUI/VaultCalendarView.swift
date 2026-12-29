import SwiftUI

struct VaultCalendarView: View {
    @EnvironmentObject var vault: VaultStore

    @State private var selectedDate: Date = Date()
    @State private var showAddSheet: Bool = false
    @State private var showOnlySelectedDay: Bool = false
    @State private var permissionWarning: String? = nil

    private var filteredEvents: [VaultCalendarEvent] {
        let sorted = vault.manifest.calendarEvents.sorted { $0.eventDate < $1.eventDate }
        if showOnlySelectedDay {
            return sorted.filter { Calendar.current.isDate($0.eventDate, inSameDayAs: selectedDate) }
        }
        return sorted
    }

    var body: some View {
        VStack(spacing: 0) {
            if let warn = permissionWarning {
                Text(warn)
                    .font(.caption)
                    .foregroundColor(.orange)
                    .padding(.horizontal)
                    .padding(.vertical, 4)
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
                        Label("Add Private Event & Reminder", systemImage: "bell.badge.fill")
                    }

                    if filteredEvents.isEmpty {
                        Text(showOnlySelectedDay ? "No events on this date." : "No private reminders scheduled.")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    } else {
                        ForEach(filteredEvents) { event in
                            VStack(alignment: .leading, spacing: 5) {
                                HStack {
                                    Text(event.title)
                                        .font(.headline)
                                    Spacer()
                                    if event.stealthNotification {
                                        Image(systemName: "eye.slash.fill")
                                            .font(.caption)
                                            .foregroundColor(.purple)
                                    }
                                }

                                Text(event.eventDate.formatted(date: .abbreviated, time: .shortened))
                                    .font(.subheadline)
                                    .foregroundColor(event.eventDate < Date() ? .secondary : .blue)

                                if !event.notes.isEmpty {
                                    Text(event.notes)
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }

                                HStack(spacing: 6) {
                                    if event.remindWeekBefore {
                                        reminderBadge("1w before")
                                    }
                                    if event.remindDayBefore {
                                        reminderBadge("1d before")
                                    }
                                    if event.remindAtTime {
                                        reminderBadge("At time")
                                    }
                                }
                            }
                            .padding(.vertical, 3)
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
                    Text(showOnlySelectedDay ? "Events on \(selectedDate.formatted(date: .abbreviated, time: .omitted))" : "All Private Reminders")
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
        }
        .sheet(isPresented: $showAddSheet) {
            AddCalendarEventSheet(defaultDate: selectedDate) { granted in
                if !granted {
                    permissionWarning = "Enable Notifications in iPhone Settings to receive reminder alerts."
                } else {
                    permissionWarning = nil
                }
            }
            .environmentObject(vault)
        }
    }

    private func reminderBadge(_ text: String) -> some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(Color.blue.opacity(0.14))
            .foregroundColor(.blue)
            .clipShape(Capsule())
    }
}

private struct AddCalendarEventSheet: View {
    @EnvironmentObject var vault: VaultStore
    @Environment(\.dismiss) private var dismiss

    let defaultDate: Date
    let onSaved: (Bool) -> Void

    @State private var title: String = ""
    @State private var notes: String = ""
    @State private var eventDate: Date = Date()
    @State private var remindWeekBefore: Bool = true
    @State private var remindDayBefore: Bool = true
    @State private var remindAtTime: Bool = true
    @State private var stealthNotification: Bool = true

    var body: some View {
        NavigationStack {
            Form {
                Section("Event Details") {
                    TextField("Title", text: $title)
                    TextField("Notes (optional)", text: $notes)
                    DatePicker("Date & Time", selection: $eventDate, displayedComponents: [.date, .hourAndMinute])
                }

                Section {
                    Toggle("1 Week Before (7 days)", isOn: $remindWeekBefore)
                    Toggle("1 Day Before (24 hours)", isOn: $remindDayBefore)
                    Toggle("At Event Time", isOn: $remindAtTime)
                } header: {
                    Text("Notification Reminders")
                }

                Section {
                    Toggle("Stealth Lock-Screen Alert", isOn: $stealthNotification)
                } header: {
                    Text("Privacy")
                } footer: {
                    Text("When ON, lock-screen notifications appear as a harmless 'Reading Reminder' instead of showing your private event title.")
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
                // Default to selected day at next hour or 9:00 AM
                let cal = Calendar.current
                var comps = cal.dateComponents([.year, .month, .day], from: defaultDate)
                let nowComps = cal.dateComponents([.hour, .minute], from: Date())
                comps.hour = nowComps.hour
                comps.minute = nowComps.minute
                eventDate = cal.date(from: comps) ?? defaultDate
            }
        }
    }
}
