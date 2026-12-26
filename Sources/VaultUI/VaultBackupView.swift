import SwiftUI
import UniformTypeIdentifiers

struct ZipBackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.zip] }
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

struct VaultBackupView: View {
    @EnvironmentObject var vault: VaultStore

    @State private var exportPassword: String = ""
    @State private var confirmExportPassword: String = ""
    @State private var exportDocument: ZipBackupDocument? = nil
    @State private var showExporter: Bool = false

    @State private var showImporter: Bool = false
    @State private var pendingImportData: Data? = nil
    @State private var importPassword: String = ""
    @State private var showImportPasswordSheet: Bool = false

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
                } header: {
                    Text("Local Export (.zip)")
                } footer: {
                    Text("Exports all vault albums, photos, and videos into a standard .zip archive with AES-256-GCM encrypted contents. Save to iPhone Files, USB, or SD card.")
                }

                Section {
                    Button {
                        showImporter = true
                    } label: {
                        Label("Import & Restore from ZIP Backup", systemImage: "arrow.up.doc.fill")
                    }
                    .disabled(isProcessing)
                } header: {
                    Text("Local Restore (.zip)")
                } footer: {
                    Text("Restores albums and media from an encrypted PocketBooks ZIP backup. Existing items are automatically skipped using SHA-256 deduplication.")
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
            .fileImporter(
                isPresented: $showImporter,
                allowedContentTypes: [.zip],
                allowsMultipleSelection: false
            ) { result in
                switch result {
                case .success(let urls):
                    guard let url = urls.first else { return }
                    let granted = url.startAccessingSecurityScopedResource()
                    defer { if granted { url.stopAccessingSecurityScopedResource() } }
                    if let data = try? Data(contentsOf: url) {
                        pendingImportData = data
                        importPassword = ""
                        showImportPasswordSheet = true
                    } else {
                        statusMessage = "Could not read selected ZIP file."
                        isError = true
                    }
                case .failure(let error):
                    statusMessage = "Import failed: \(error.localizedDescription)"
                    isError = true
                }
            }
            .sheet(isPresented: $showImportPasswordSheet) {
                NavigationStack {
                    Form {
                        Section("Enter Backup Password") {
                            SecureField("Backup Password", text: $importPassword)
                        }
                        Button("Decrypt & Restore") {
                            performRestore()
                        }
                        .disabled(importPassword.isEmpty)
                    }
                    .navigationTitle("Restore Backup")
                    .toolbar {
                        ToolbarItem(placement: .topBarLeading) {
                            Button("Cancel") {
                                pendingImportData = nil
                                showImportPasswordSheet = false
                            }
                        }
                    }
                }
                .presentationDetents([.medium])
            }
        }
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
        showImportPasswordSheet = false
        isProcessing = true
        do {
            let summary = try vault.restoreFromEncryptedZip(zipData: zipData, password: importPassword)
            statusMessage = "Restored \(summary.restoredItems) item(s) and \(summary.restoredAlbums) album(s). Skipped \(summary.skippedDuplicates) duplicate(s)."
            isError = false
        } catch {
            statusMessage = error.localizedDescription
            isError = true
        }
        pendingImportData = nil
        importPassword = ""
        isProcessing = false
    }

    private func defaultBackupFilename() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd_HHmm"
        return "PocketBooks_Backup_\(formatter.string(from: Date()))"
    }

    private func formatBytes(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}
