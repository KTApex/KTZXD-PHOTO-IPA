import SwiftUI

private struct DecoyChecklistItem: Identifiable, Codable, Equatable {
    let id: UUID
    var title: String
    var body: String
    var isDone: Bool
    var updatedAt: Date
}

/// Real working iOS-style Notes & Checklist disguise shell.
/// Tapping the "Notes" title 5 times or searching the secret code unlocks the vault.
struct NotesShellView: View {
    @EnvironmentObject var vault: VaultStore

    @State private var notes: [DecoyChecklistItem] = []
    @State private var searchText: String = ""
    @State private var showNewNote: Bool = false
    @State private var newTitle: String = ""
    @State private var newBody: String = ""
    @State private var tapCount: Int = 0
    @State private var lastTap: Date = .distantPast
    @State private var showPasscodeSheet: Bool = false
    @State private var showSetupWizard: Bool = false

    private let storageKey = "pb_decoy_notes_v1"

    private var filtered: [DecoyChecklistItem] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if q.isEmpty { return notes }
        return notes.filter {
            $0.title.localizedCaseInsensitiveContains(q) || $0.body.localizedCaseInsensitiveContains(q)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(filtered) { item in
                    HStack(alignment: .top, spacing: 12) {
                        Button {
                            toggleDone(item)
                        } label: {
                            Image(systemName: item.isDone ? "checkmark.circle.fill" : "circle")
                                .foregroundColor(item.isDone ? .yellow : .secondary)
                                .font(.title3)
                        }
                        .buttonStyle(.plain)

                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.title)
                                .font(.headline)
                                .strikethrough(item.isDone)
                            if !item.body.isEmpty {
                                Text(item.body)
                                    .font(.subheadline)
                                    .foregroundColor(.secondary)
                                    .lineLimit(2)
                            }
                            Text(item.updatedAt.formatted(date: .abbreviated, time: .shortened))
                                .font(.caption2)
                                .foregroundColor(.secondary)
                        }
                    }
                    .padding(.vertical, 2)
                }
                .onDelete { offsets in
                    let ids = offsets.map { filtered[$0].id }
                    notes.removeAll { ids.contains($0.id) }
                    saveNotes()
                }
            }
            .listStyle(.insetGrouped)
            .searchable(text: $searchText, prompt: "Search Notes")
            .onSubmit(of: .search) {
                handleSearchSubmit()
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text("Notes")
                        .font(.headline.weight(.bold))
                        .onTapGesture {
                            handleSecretTap()
                        }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        newTitle = ""
                        newBody = ""
                        showNewNote = true
                    } label: {
                        Image(systemName: "square.and.pencil")
                            .foregroundColor(.orange)
                    }
                }
            }
            .sheet(isPresented: $showNewNote) {
                NavigationStack {
                    Form {
                        TextField("Title", text: $newTitle)
                        TextEditor(text: $newBody)
                            .frame(minHeight: 160)
                    }
                    .navigationTitle("New Note")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .topBarLeading) {
                            Button("Cancel") { showNewNote = false }
                        }
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("Save") {
                                let t = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                                guard !t.isEmpty else { return }
                                notes.insert(DecoyChecklistItem(id: UUID(), title: t, body: newBody, isDone: false, updatedAt: Date()), at: 0)
                                saveNotes()
                                showNewNote = false
                            }
                        }
                    }
                }
            }
            .sheet(isPresented: $showPasscodeSheet) {
                PasscodeSheetView()
                    .environmentObject(vault)
            }
            .sheet(isPresented: $showSetupWizard) {
                VaultSetupWizardView()
                    .environmentObject(vault)
            }
            .onAppear {
                loadNotes()
            }
        }
        .tint(.orange)
    }

    private func handleSecretTap() {
        let now = Date()
        tapCount = now.timeIntervalSince(lastTap) > 2.0 ? 1 : tapCount + 1
        lastTap = now
        if tapCount >= 5 {
            tapCount = 0
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            if vault.isConfigured {
                showPasscodeSheet = true
            } else {
                showSetupWizard = true
            }
        }
    }

    private func handleSearchSubmit() {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !vault.isConfigured && (q == "#1234" || q == "#0000") {
            searchText = ""
            showSetupWizard = true
            return
        }
        if vault.verifySearchCodeAndUnlock(q) {
            searchText = ""
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        }
    }

    private func toggleDone(_ item: DecoyChecklistItem) {
        if let idx = notes.firstIndex(where: { $0.id == item.id }) {
            notes[idx].isDone.toggle()
            saveNotes()
        }
    }

    private func loadNotes() {
        if let data = UserDefaults.standard.data(forKey: storageKey),
           let decoded = try? JSONDecoder().decode([DecoyChecklistItem].self, from: data),
           !decoded.isEmpty {
            notes = decoded
        } else {
            notes = [
                DecoyChecklistItem(id: UUID(), title: "Groceries", body: "Milk, eggs, coffee beans, brown bread", isDone: false, updatedAt: Date().addingTimeInterval(-3600 * 5)),
                DecoyChecklistItem(id: UUID(), title: "Weekend Reading", body: "Finish Meditations Book II and take notes", isDone: true, updatedAt: Date().addingTimeInterval(-86400)),
                DecoyChecklistItem(id: UUID(), title: "Car Service Reminder", body: "Check tire pressure and oil change next Monday", isDone: false, updatedAt: Date().addingTimeInterval(-86400 * 3))
            ]
        }
    }

    private func saveNotes() {
        if let data = try? JSONEncoder().encode(notes) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
    }
}
