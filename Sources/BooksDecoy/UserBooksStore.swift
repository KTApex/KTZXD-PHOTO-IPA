import Foundation
import SwiftUI
import PDFKit
import UniformTypeIdentifiers
import UIKit

enum ImportedBookKind: String, Codable {
    case pdf
    case text
}

struct ImportedBook: Identifiable, Codable, Hashable {
    let id: UUID
    let title: String
    let filename: String
    let kind: ImportedBookKind
    let addedAt: Date
}

@MainActor
final class UserBooksStore: ObservableObject {
    @Published var importedBooks: [ImportedBook] = []

    private let fm = FileManager.default

    private var booksDir: URL {
        let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("PocketBooksReaderLibrary", isDirectory: true)
    }

    private var indexURL: URL {
        booksDir.appendingPathComponent("index.json")
    }

    init() {
        if !fm.fileExists(atPath: booksDir.path) {
            try? fm.createDirectory(at: booksDir, withIntermediateDirectories: true)
        }
        loadIndex()
    }

    func importBook(from pickedURL: URL) {
        let accessed = pickedURL.startAccessingSecurityScopedResource()
        defer {
            if accessed { pickedURL.stopAccessingSecurityScopedResource() }
            try? fm.removeItem(at: pickedURL)
        }

        let ext = pickedURL.pathExtension.lowercased()
        let kind: ImportedBookKind = (ext == "pdf") ? .pdf : .text
        let id = UUID()
        let storedFilename = "\(id.uuidString).\(ext.isEmpty ? "txt" : ext)"
        let destURL = booksDir.appendingPathComponent(storedFilename)

        guard let data = try? Data(contentsOf: pickedURL) else { return }
        do {
            try data.write(to: destURL, options: .atomic)
            let title = pickedURL.deletingPathExtension().lastPathComponent
            let book = ImportedBook(id: id, title: title, filename: storedFilename, kind: kind, addedAt: Date())
            importedBooks.insert(book, at: 0)
            saveIndex()
        } catch {}
    }

    func fileURL(for book: ImportedBook) -> URL {
        booksDir.appendingPathComponent(book.filename)
    }

    func textContent(for book: ImportedBook) -> String {
        (try? String(contentsOf: fileURL(for: book), encoding: .utf8)) ?? "Unable to read text file."
    }

    func deleteBook(_ book: ImportedBook) {
        try? fm.removeItem(at: fileURL(for: book))
        importedBooks.removeAll { $0.id == book.id }
        saveIndex()
    }

    private func loadIndex() {
        guard let data = try? Data(contentsOf: indexURL),
              let decoded = try? JSONDecoder().decode([ImportedBook].self, from: data) else {
            return
        }
        importedBooks = decoded
    }

    private func saveIndex() {
        if let data = try? JSONEncoder().encode(importedBooks) {
            try? data.write(to: indexURL, options: .atomic)
        }
    }
}

struct PDFDataViewer: UIViewRepresentable {
    let data: Data

    func makeUIView(context: Context) -> PDFView {
        let pdfView = PDFView()
        pdfView.autoScales = true
        pdfView.displayMode = .singlePageContinuous
        pdfView.displayDirection = .vertical
        pdfView.document = PDFDocument(data: data)
        return pdfView
    }

    func updateUIView(_ uiView: PDFView, context: Context) {}
}

struct ImportedBookReaderSheet: View {
    let book: ImportedBook
    let store: UserBooksStore
    @Environment(\.dismiss) private var dismiss
    @State private var fontSize: CGFloat = 18
    @State private var theme: ReaderTheme = .sepia

    var body: some View {
        NavigationStack {
            Group {
                if book.kind == .pdf {
                    if let data = try? Data(contentsOf: store.fileURL(for: book)) {
                        PDFDataViewer(data: data)
                            .ignoresSafeArea(edges: .bottom)
                    } else {
                        Text("Could not open PDF.")
                    }
                } else {
                    ZStack {
                        theme.background.ignoresSafeArea()
                        ScrollView {
                            Text(store.textContent(for: book))
                                .font(.system(size: fontSize, design: .serif))
                                .lineSpacing(7)
                                .foregroundColor(theme.foreground)
                                .padding(24)
                        }
                    }
                }
            }
            .navigationTitle(book.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Done") { dismiss() }
                }
                if book.kind == .text {
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu {
                            Picker("Theme", selection: $theme) {
                                ForEach(ReaderTheme.allCases) { t in
                                    Text(t.rawValue).tag(t)
                                }
                            }
                            Button("Larger Text") { fontSize = min(28, fontSize + 2) }
                            Button("Smaller Text") { fontSize = max(13, fontSize - 2) }
                        } label: {
                            Image(systemName: "textformat.size")
                        }
                    }
                }
            }
        }
    }
}

struct BookImportPicker: UIViewControllerRepresentable {
    let onPick: (URL) -> Void
    let onCancel: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.pdf, .plainText, .text], asCopy: true)
        picker.allowsMultipleSelection = false
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let parent: BookImportPicker
        init(_ parent: BookImportPicker) { self.parent = parent }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            if let url = urls.first { parent.onPick(url) } else { parent.onCancel() }
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            parent.onCancel()
        }
    }
}
