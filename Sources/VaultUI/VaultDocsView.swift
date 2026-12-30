import SwiftUI
import UniformTypeIdentifiers
import UIKit

struct VaultDocsView: View {
    @EnvironmentObject var vault: VaultStore
    @ObservedObject private var theme = LiquidThemeManager.shared

    @State private var segment: Int = 0
    @State private var showNewNoteSheet: Bool = false
    @State private var editingNote: VaultNote? = nil
    @State private var showPDFImporter: Bool = false
    @State private var viewingDoc: VaultDocument? = nil
    @State private var statusBanner: String? = nil

    private var sortedNotes: [VaultNote] {
        vault.manifest.notes.sorted { lhs, rhs in
            if lhs.isPinned != rhs.isPinned { return lhs.isPinned }
            return lhs.updatedAt > rhs.updatedAt
        }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                LiquidBackground()
                VStack(spacing: 0) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        toolPill("Notes (\(vault.manifest.notes.count))", index: 0, icon: "note.text")
                        toolPill("PDFs (\(vault.manifest.documents.count))", index: 1, icon: "doc.richtext")
                        toolPill("Music", index: 2, icon: "music.note")
                        toolPill("Calendar (\(vault.manifest.calendarEvents.count))", index: 3, icon: "calendar.badge.clock")
                        toolPill("Download", index: 4, icon: "arrow.down.circle.fill")
                        toolPill("Audio (\(vault.manifest.voiceMemos.count))", index: 5, icon: "mic.fill")
                        toolPill("Contacts (\(vault.manifest.contacts.count))", index: 6, icon: "person.2.fill")
                        toolPill("Browser", index: 7, icon: "globe")
                    }
                    .padding(.horizontal)
                    .padding(.vertical, 8)
                }

                if let banner = statusBanner {
                    Text(banner)
                        .font(.caption.weight(.medium))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .background(Color.blue.opacity(0.14))
                        .clipShape(Capsule())
                        .padding(.bottom, 6)
                }

                if segment == 0 {
                    notesListView
                } else if segment == 1 {
                    documentsListView
                } else if segment == 2 {
                    VaultMusicView()
                        .environmentObject(vault)
                } else if segment == 3 {
                    VaultCalendarView()
                        .environmentObject(vault)
                } else if segment == 4 {
                    MediaDownloaderView()
                        .environmentObject(vault)
                } else if segment == 5 {
                    VaultVoiceMemosView()
                        .environmentObject(vault)
                } else if segment == 6 {
                    VaultContactsView()
                        .environmentObject(vault)
                } else {
                    PrivateBrowserView()
                        .environmentObject(vault)
                }
                Spacer().frame(height: 74)
            }
            }
            .navigationTitle("Vault+")
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if segment == 0 || segment == 1 {
                        Button {
                            if segment == 0 {
                                showNewNoteSheet = true
                            } else {
                                showPDFImporter = true
                            }
                        } label: {
                            Image(systemName: "plus")
                        }
                    }
                    Button {
                        vault.lock()
                    } label: {
                        Image(systemName: "lock.fill")
                    }
                }
            }
            .sheet(isPresented: $showNewNoteSheet) {
                NoteEditorSheet(note: nil)
                    .environmentObject(vault)
            }
            .sheet(item: $editingNote) { note in
                NoteEditorSheet(note: note)
                    .environmentObject(vault)
            }
            .sheet(isPresented: $showPDFImporter) {
                PDFDocumentImportPicker(
                    onPick: { url in
                        showPDFImporter = false
                        importPDF(from: url)
                    },
                    onCancel: {
                        showPDFImporter = false
                    }
                )
            }
            .fullScreenCover(item: $viewingDoc) { doc in
                EncryptedPDFViewerSheet(doc: doc)
                    .environmentObject(vault)
            }
        }
    }

    private func toolPill(_ title: String, index: Int, icon: String) -> some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            withAnimation(.spring(response: 0.28, dampingFraction: 0.8)) {
                segment = index
            }
        } label: {
            Label(title, systemImage: icon)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 13)
                .padding(.vertical, 8)
                .background {
                    if segment == index {
                        Capsule()
                            .fill(LinearGradient(colors: [theme.accent.primary, theme.accent.secondary], startPoint: .leading, endPoint: .trailing))
                            .shadow(color: theme.accent.primary.opacity(0.35), radius: 6, y: 2)
                    } else {
                        Capsule().fill(.ultraThinMaterial)
                    }
                }
                .overlay(
                    Capsule().strokeBorder(Color.white.opacity(segment == index ? 0.35 : 0.22), lineWidth: 0.8)
                )
                .foregroundColor(segment == index ? .white : .primary)
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var notesListView: some View {
        if sortedNotes.isEmpty {
            Spacer()
            VStack(spacing: 10) {
                Image(systemName: "note.text")
                    .font(.system(size: 46))
                    .foregroundColor(.secondary)
                Text("No Encrypted Notes")
                    .font(.headline)
                Text("Store private passwords, recovery codes, or sensitive notes encrypted with AES-256-GCM.")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 36)
                Button("New Note") { showNewNoteSheet = true }
                    .buttonStyle(.borderedProminent)
            }
            Spacer()
        } else {
            List {
                ForEach(sortedNotes) { note in
                    Button {
                        editingNote = note
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                if note.isPinned {
                                    Image(systemName: "pin.fill")
                                        .font(.caption)
                                        .foregroundColor(.orange)
                                }
                                Text(note.title.isEmpty ? "Untitled Note" : note.title)
                                    .font(.headline)
                                    .foregroundColor(.primary)
                            }
                            Text(note.body)
                                .font(.subheadline)
                                .foregroundColor(.secondary)
                                .lineLimit(2)
                            Text(note.updatedAt.formatted(date: .abbreviated, time: .shortened))
                                .font(.caption2)
                                .foregroundColor(.secondary)
                        }
                        .padding(.vertical, 2)
                    }
                    .swipeActions(edge: .leading) {
                        Button {
                            vault.togglePinNote(note)
                        } label: {
                            Label(note.isPinned ? "Unpin" : "Pin", systemImage: "pin")
                        }
                        .tint(.orange)
                    }
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) {
                            vault.deleteNote(note)
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
        }
    }

    @ViewBuilder
    private var documentsListView: some View {
        if vault.manifest.documents.isEmpty {
            Spacer()
            VStack(spacing: 10) {
                Image(systemName: "doc.richtext")
                    .font(.system(size: 46))
                    .foregroundColor(.secondary)
                Text("No Encrypted PDFs")
                    .font(.headline)
                Text("Import IDs, passports, or confidential PDFs. Viewed 100% in memory with zero temp files.")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 36)
                Button("Import PDF") { showPDFImporter = true }
                    .buttonStyle(.borderedProminent)
            }
            Spacer()
        } else {
            List {
                ForEach(vault.manifest.documents) { doc in
                    Button {
                        viewingDoc = doc
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "doc.fill")
                                .font(.title2)
                                .foregroundColor(.red)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(doc.filename)
                                    .font(.headline)
                                    .foregroundColor(.primary)
                                    .lineLimit(1)
                                Text("\(ByteCountFormatter.string(fromByteCount: doc.byteSize, countStyle: .file)) • \(doc.importedAt.formatted(date: .abbreviated, time: .omitted))")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) {
                            vault.deleteDocument(doc)
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
        }
    }

    private func importPDF(from url: URL) {
        let accessed = url.startAccessingSecurityScopedResource()
        defer {
            if accessed { url.stopAccessingSecurityScopedResource() }
            try? FileManager.default.removeItem(at: url)
        }
        guard let data = try? Data(contentsOf: url) else {
            statusBanner = "Could not read selected PDF."
            return
        }
        let filename = url.lastPathComponent
        Task {
            if let ok = try? await vault.importDocumentDataAsync(data, filename: filename) {
                statusBanner = ok ? "Encrypted & imported \(filename)" : "Skipped duplicate PDF"
            }
        }
    }
}

private struct NoteEditorSheet: View {
    @EnvironmentObject var vault: VaultStore
    @Environment(\.dismiss) private var dismiss

    let note: VaultNote?
    @State private var title: String = ""
    @State private var bodyText: String = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("Title") {
                    TextField("Note Title", text: $title)
                }
                Section("Content (AES-256 Encrypted)") {
                    TextEditor(text: $bodyText)
                        .frame(minHeight: 240)
                }
            }
            .navigationTitle(note == nil ? "New Note" : "Edit Note")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Save") {
                        if var existing = note {
                            existing.title = title
                            existing.body = bodyText
                            vault.updateNote(existing)
                        } else {
                            vault.addNote(title: title, body: bodyText)
                        }
                        dismiss()
                    }
                    .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .onAppear {
                if let existing = note {
                    title = existing.title
                    bodyText = existing.body
                }
            }
        }
    }
}

private struct EncryptedPDFViewerSheet: View {
    @EnvironmentObject var vault: VaultStore
    @Environment(\.dismiss) private var dismiss
    let doc: VaultDocument
    @State private var pdfData: Data? = nil

    var body: some View {
        NavigationStack {
            Group {
                if let data = pdfData {
                    PDFDataViewer(data: data)
                        .ignoresSafeArea(edges: .bottom)
                } else {
                    ProgressView("Decrypting PDF…")
                }
            }
            .navigationTitle(doc.filename)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Done") { dismiss() }
                }
            }
            .task {
                pdfData = await vault.loadDocumentDataAsync(for: doc)
            }
            .onDisappear {
                pdfData = nil
            }
        }
    }
}

private struct PDFDocumentImportPicker: UIViewControllerRepresentable {
    let onPick: (URL) -> Void
    let onCancel: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.pdf], asCopy: true)
        picker.allowsMultipleSelection = false
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let parent: PDFDocumentImportPicker
        init(_ parent: PDFDocumentImportPicker) { self.parent = parent }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            if let url = urls.first { parent.onPick(url) } else { parent.onCancel() }
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            parent.onCancel()
        }
    }
}
