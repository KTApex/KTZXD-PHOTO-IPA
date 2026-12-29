import SwiftUI
import UniformTypeIdentifiers
import UIKit

struct ZipBackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.zip, .archive, .data] }
    var data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        self.data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

/// Native UIDocumentPickerViewController wrapper with `asCopy: true` so iCloud/Files/USB backups
/// are always selectable (never greyed out) and readable without security-scope failures.
struct BackupFilePicker: UIViewControllerRepresentable {
    let onPick: (URL) -> Void
    let onCancel: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let types: [UTType] = [.zip, .archive, .data, .item]
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: true)
        picker.allowsMultipleSelection = false
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let parent: BackupFilePicker
        init(_ parent: BackupFilePicker) { self.parent = parent }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            if let url = urls.first {
                parent.onPick(url)
            } else {
                parent.onCancel()
            }
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            parent.onCancel()
        }
    }
}

struct VaultBackupView: View {
    @EnvironmentObject var vault: VaultStore

    @State private var exportPassword: String = ""
    @State private var confirmExportPassword: String = ""
    @State private var exportDocument: ZipBackupDocument? = nil
    @State private var showExporter: Bool = false

    @State private var showFilePicker: Bool = false
    @State private var pendingImportData: Data? = nil
    @State private var pendingImportName: String? = nil
    @State private var importPassword: String = ""

    @State private var statusMessage: String? = nil
    @State private var isError: Bool = false
    @State private var isProcessing: Bool = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Vault Storage") {
                    let stats = vault.storageStats
                    LabeledContent("Photos", value: "\(stats.photoCount) (\(formatBytes(stats.photoBytes)))")
                    LabeledContent("Videos", value: "\(stats.videoCount) (\(formatBytes(stats.videoBytes)))")
                    LabeledContent("Recently Deleted", value: "\(stats.trashCount) (\(formatBytes(stats.trashBytes)))")
                    LabeledContent("Total Encrypted", value: formatBytes(stats.totalBytes))
                        .fontWeight(.semibold)
                }

                Section {
                    SecureField("Backup Password (min 6 chars)", text: $exportPassword)
                    SecureField("Confirm Backup Password", text: $confirmExportPassword)

                    Button {
                        prepareEncryptedExport()
                    } label: {
                        HStack {
                            Image(systemName: "arrow.down.doc.fill")
                            Text("Create Encrypted ZIP Backup")
                            Spacer()
                            if isProcessing { ProgressView() }
                        }
                    }
                    .disabled(isProcessing || vault.manifest.items.isEmpty)
                    .fileExporter(
                        isPresented: $showExporter,
                        document: exportDocument,
                        contentType: .zip,
                        defaultFilename: defaultBackupFilename()
                    ) { result in
                        switch result {
                        case .success(let url):
                            statusMessage = "Encrypted backup saved: \(url.lastPathComponent)"
                            isError = false
                            exportPassword = ""
                            confirmExportPassword = ""
                        case .failure(let error):
                            statusMessage = "Save cancelled or failed: \(error.localizedDescription)"
                            isError = true
                        }
                        exportDocument = nil
                    }
                } header: {
                    Text("Local Export (.zip)")
                } footer: {
                    Text("Exports all vault albums, photos, and videos into a .zip archive with AES-256-GCM encrypted contents. Save to iPhone Files, USB, or SD card.")
                }

                Section {
                    Button {
                        statusMessage = nil
                        showFilePicker = true
                    } label: {
                        Label(
                            pendingImportName == nil ? "Select ZIP Backup File" : "Change Selected ZIP File",
                            systemImage: "arrow.up.doc.fill"
                        )
                    }
                    .disabled(isProcessing)

                    if let filename = pendingImportName, let data = pendingImportData {
                        HStack {
                            Image(systemName: "doc.zipper")
                                .foregroundColor(.blue)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(filename)
                                    .font(.subheadline.weight(.medium))
                                    .lineLimit(1)
                                Text(formatBytes(Int64(data.count)))
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                            Spacer()
                            Button {
                                clearPendingImport()
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundColor(.secondary)
                            }
                            .buttonStyle(.plain)
                        }

                        SecureField("Enter Backup Password", text: $importPassword)

                        Button {
                            performRestore()
                        } label: {
                            HStack {
                                Image(systemName: "lock.open.fill")
                                Text("Decrypt & Restore Backup")
                                Spacer()
                                if isProcessing { ProgressView() }
                            }
                        }
                        .disabled(importPassword.isEmpty || isProcessing)
                    }
                } header: {
                    Text("Local Restore (.zip)")
                } footer: {
                    Text("Select a PocketBooks .zip backup, enter its backup password, and tap Decrypt & Restore. Existing items are skipped automatically using SHA-256 deduplication.")
                }

                if let message = statusMessage {
                    Section("Status") {
                        Text(message)
                            .foregroundColor(isError ? .red : .green)
                            .font(.subheadline)
                    }
                }
            }
            .navigationTitle("Local Backup")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        vault.lock()
                    } label: {
                        Image(systemName: "lock.fill")
                    }
                }
            }
            .sheet(isPresented: $showFilePicker) {
                BackupFilePicker(
                    onPick: { url in
                        showFilePicker = false
                        loadPickedBackup(from: url)
                    },
                    onCancel: {
                        showFilePicker = false
                    }
                )
            }
        }
    }

    private func loadPickedBackup(from url: URL) {
        let accessed = url.startAccessingSecurityScopedResource()
        defer {
            if accessed { url.stopAccessingSecurityScopedResource() }
            try? FileManager.default.removeItem(at: url)
        }

        do {
            let data = try Data(contentsOf: url)
            pendingImportData = data
            pendingImportName = url.lastPathComponent
            importPassword = ""
            statusMessage = "Backup selected (\(url.lastPathComponent)). Enter password below to restore."
            isError = false
        } catch {
            statusMessage = "Could not read selected file: \(error.localizedDescription)"
            isError = true
        }
    }

    private func clearPendingImport() {
        pendingImportData = nil
        pendingImportName = nil
        importPassword = ""
    }

    private func prepareEncryptedExport() {
        statusMessage = nil
        guard exportPassword.count >= 6 else {
            statusMessage = "Backup password must be at least 6 characters."
            isError = true
            return
        }
        guard exportPassword == confirmExportPassword else {
            statusMessage = "Backup passwords do not match."
            isError = true
            return
        }

        isProcessing = true
        do {
            let zipData = try vault.buildEncryptedZipBackup(password: exportPassword)
            exportDocument = ZipBackupDocument(data: zipData)
            showExporter = true
        } catch {
            statusMessage = error.localizedDescription
            isError = true
        }
        isProcessing = false
    }

    private func performRestore() {
        guard let zipData = pendingImportData else { return }
        isProcessing = true
        do {
            let summary = try vault.restoreFromEncryptedZip(zipData: zipData, password: importPassword)
            statusMessage = "Restored \(summary.restoredItems) item(s) and \(summary.restoredAlbums) album(s). Skipped \(summary.skippedDuplicates) duplicate(s)."
            isError = false
            clearPendingImport()
        } catch {
            statusMessage = error.localizedDescription
            isError = true
        }
        isProcessing = false
    }

    private func defaultBackupFilename() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd_HHmm"
        return "PocketBooks_Backup_\(formatter.string(from: Date())).zip"
    }

    private func formatBytes(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}
