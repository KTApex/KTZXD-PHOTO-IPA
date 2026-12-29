import SwiftUI
import UniformTypeIdentifiers
import UIKit

/// Disk-backed FileDocument so multi-GB streamed ZIP backups export without loading the entire file into RAM.
struct StreamedZipDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.zip, .archive, .data] }
    var fileURL: URL

    init(fileURL: URL) {
        self.fileURL = fileURL
    }

    init(configuration: ReadConfiguration) throws {
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent("pb_read_\(UUID().uuidString).zip")
        if let data = configuration.file.regularFileContents {
            try data.write(to: temp)
        }
        self.fileURL = temp
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        try FileWrapper(url: fileURL, options: .immediate)
    }
}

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
            if let url = urls.first { parent.onPick(url) } else { parent.onCancel() }
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            parent.onCancel()
        }
    }
}

struct VaultBackupView: View {
    @EnvironmentObject var vault: VaultStore
    @StateObject private var wifiServer = WiFiTransferServer()

    @State private var exportPassword: String = ""
    @State private var confirmExportPassword: String = ""
    @State private var exportDocument: StreamedZipDocument? = nil
    @State private var exportTempURL: URL? = nil
    @State private var showExporter: Bool = false

    @State private var showFilePicker: Bool = false
    @State private var pendingImportURL: URL? = nil
    @State private var pendingImportSize: Int64 = 0
    @State private var importPassword: String = ""

    @State private var statusMessage: String? = nil
    @State private var isError: Bool = false
    @State private var isProcessing: Bool = false

    @State private var webdavURL: String = UserDefaults.standard.string(forKey: "pb_webdav_url") ?? ""
    @State private var webdavUser: String = UserDefaults.standard.string(forKey: "pb_webdav_user") ?? ""
    @State private var webdavPass: String = ""
    @State private var webdavBackupPass: String = ""

    var body: some View {
        NavigationStack {
            ZStack {
                LiquidBackground()
                Form {
                Section("Vault Storage") {
                    let stats = vault.storageStats
                    LabeledContent("Photos", value: "\(stats.photoCount) (\(formatBytes(stats.photoBytes)))")
                    LabeledContent("Videos", value: "\(stats.videoCount) (\(formatBytes(stats.videoBytes)))")
                    LabeledContent("PDF Docs", value: "\(stats.docCount) (\(formatBytes(stats.docBytes)))")
                    LabeledContent("Recently Deleted", value: "\(stats.trashCount) (\(formatBytes(stats.trashBytes)))")
                    LabeledContent("Total Encrypted", value: formatBytes(stats.totalBytes))
                        .fontWeight(.semibold)
                    NavigationLink {
                        VaultCleanerView()
                            .environmentObject(vault)
                    } label: {
                        Label("Storage Cleaner, HEVC & Integrity Check", systemImage: "sparkles")
                    }
                }

                // Wi-Fi Local Transfer (PC Browser <-> iPhone)
                Section {
                    if wifiServer.isRunning {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Image(systemName: "wifi")
                                    .foregroundColor(.green)
                                Text("Server Running")
                                    .font(.headline)
                                    .foregroundColor(.green)
                            }
                            LabeledContent("Open in PC Browser", value: wifiServer.serverURL)
                                .font(.system(.subheadline, design: .monospaced))
                            LabeledContent("Session PIN", value: wifiServer.sessionPin)
                                .font(.system(.headline, design: .monospaced))
                            if !wifiServer.lastEvent.isEmpty {
                                Text(wifiServer.lastEvent)
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                        .padding(.vertical, 4)

                        Button("Stop Wi-Fi Transfer", role: .destructive) {
                            wifiServer.stop()
                        }
                    } else {
                        Button {
                            wifiServer.start(vault: vault)
                        } label: {
                            Label("Start Wi-Fi Local Transfer", systemImage: "wifi")
                        }
                    }
                } header: {
                    Text("Wi-Fi Local Transfer (PC ↔ iPhone)")
                } footer: {
                    Text("Transfer photos, videos, PDFs, or download encrypted ZIP backups directly over your local Wi-Fi from any PC browser — 100% offline LAN.")
                }

                // Disk-Streaming Encrypted ZIP Export
                Section {
                    SecureField("Backup Password (min 6 chars)", text: $exportPassword)
                    SecureField("Confirm Backup Password", text: $confirmExportPassword)

                    Button {
                        Task { await prepareEncryptedExport() }
                    } label: {
                        HStack {
                            Image(systemName: "arrow.down.doc.fill")
                            Text("Create Encrypted ZIP Backup")
                            Spacer()
                            if isProcessing { ProgressView() }
                        }
                    }
                    .disabled(isProcessing || (vault.manifest.items.isEmpty && vault.manifest.notes.isEmpty && vault.manifest.documents.isEmpty))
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
                        if let temp = exportTempURL {
                            try? FileManager.default.removeItem(at: temp)
                            exportTempURL = nil
                        }
                        exportDocument = nil
                    }
                } header: {
                    Text("Local Export (.zip — Disk Streamed)")
                } footer: {
                    Text("Streams photos, videos, notes, and PDFs directly to disk with AES-256-GCM encryption so multi-GB libraries never exhaust memory.")
                }

                // Disk-Streaming Local Restore
                Section {
                    Button {
                        statusMessage = nil
                        showFilePicker = true
                    } label: {
                        Label(
                            pendingImportURL == nil ? "Select ZIP Backup File" : "Change Selected ZIP File",
                            systemImage: "arrow.up.doc.fill"
                        )
                    }
                    .disabled(isProcessing)

                    if let url = pendingImportURL {
                        HStack {
                            Image(systemName: "doc.zipper")
                                .foregroundColor(.blue)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(url.lastPathComponent)
                                    .font(.subheadline.weight(.medium))
                                    .lineLimit(1)
                                Text(formatBytes(pendingImportSize))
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
                            Task { await performRestore() }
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
                    Text("Select a PocketBooks .zip backup, enter its password, and tap Decrypt & Restore. Duplicates are automatically skipped via SHA-256.")
                }

                // Custom WebDAV / NAS Encrypted Sync
                Section {
                    TextField("WebDAV URL (https://nas/dav/vault)", text: $webdavURL)
                        .autocorrectionDisabled(true)
                        .textInputAutocapitalization(.never)
                        .keyboardType(.URL)
                    TextField("Username (optional)", text: $webdavUser)
                        .autocorrectionDisabled(true)
                        .textInputAutocapitalization(.never)
                    SecureField("Server Password (optional)", text: $webdavPass)
                    SecureField("ZIP Encryption Password (min 6 chars)", text: $webdavBackupPass)

                    Button {
                        Task { await uploadToWebDAV() }
                    } label: {
                        HStack {
                            Image(systemName: "externaldrive.badge.icloud")
                            Text("Upload Encrypted ZIP to WebDAV / NAS")
                            Spacer()
                            if isProcessing { ProgressView() }
                        }
                    }
                    .disabled(isProcessing || webdavURL.isEmpty || webdavBackupPass.count < 6)
                } header: {
                    Text("WebDAV / NAS Sync")
                } footer: {
                    Text("Uploads an AES-256 encrypted .zip archive directly to your own Nextcloud, Synology, or WebDAV server.")
                }

                if let message = statusMessage {
                    Section("Status") {
                        Text(message)
                            .foregroundColor(isError ? .red : .green)
                            .font(.subheadline)
                    }
                }

                Section {
                    Color.clear.frame(height: 64)
                }
                .listRowBackground(Color.clear)
            }
            .scrollContentBackground(.hidden)
            }
            .navigationTitle("Backup & Wi-Fi")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        wifiServer.stop()
                        vault.lock()
                    } label: {
                        Image(systemName: "lock.fill")
                    }
                }
            }
            .onDisappear {
                wifiServer.stop()
            }
            .sheet(isPresented: $showFilePicker) {
                BackupFilePicker(
                    onPick: { url in
                        showFilePicker = false
                        stagePickedBackup(from: url)
                    },
                    onCancel: {
                        showFilePicker = false
                    }
                )
            }
        }
    }

    private func stagePickedBackup(from url: URL) {
        clearPendingImport()
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }

        let staged = FileManager.default.temporaryDirectory.appendingPathComponent("pb_stage_\(url.lastPathComponent)")
        try? FileManager.default.removeItem(at: staged)
        do {
            try FileManager.default.copyItem(at: url, to: staged)
            let attrs = try? FileManager.default.attributesOfItem(atPath: staged.path)
            pendingImportSize = (attrs?[.size] as? Int64) ?? 0
            pendingImportURL = staged
            importPassword = ""
            statusMessage = "Selected \(url.lastPathComponent). Enter backup password below."
            isError = false
        } catch {
            statusMessage = "Could not stage selected file: \(error.localizedDescription)"
            isError = true
        }
    }

    private func clearPendingImport() {
        if let staged = pendingImportURL {
            try? FileManager.default.removeItem(at: staged)
        }
        pendingImportURL = nil
        pendingImportSize = 0
        importPassword = ""
    }

    private func prepareEncryptedExport() async {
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
            let fileURL = try await vault.buildEncryptedZipBackupFileAsync(password: exportPassword)
            exportTempURL = fileURL
            exportDocument = StreamedZipDocument(fileURL: fileURL)
            showExporter = true
        } catch {
            statusMessage = error.localizedDescription
            isError = true
        }
        isProcessing = false
    }

    private func performRestore() async {
        guard let url = pendingImportURL else { return }
        isProcessing = true
        do {
            let summary = try await vault.restoreFromEncryptedZipFileAsync(at: url, password: importPassword)
            statusMessage = "Restored \(summary.restoredItems) media, \(summary.restoredAlbums) album(s), \(summary.restoredNotes) note(s), \(summary.restoredDocs) PDF(s). Skipped \(summary.skippedDuplicates) duplicate(s)."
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

    private func uploadToWebDAV() async {
        statusMessage = nil
        isProcessing = true
        UserDefaults.standard.set(webdavURL, forKey: "pb_webdav_url")
        UserDefaults.standard.set(webdavUser, forKey: "pb_webdav_user")
        do {
            let uploadedName = try await vault.uploadBackupToWebDAVAsync(
                endpointURLString: webdavURL,
                username: webdavUser,
                webdavPassword: webdavPass,
                backupPassword: webdavBackupPass
            )
            statusMessage = "Uploaded encrypted backup to WebDAV: \(uploadedName)"
            isError = false
            webdavBackupPass = ""
        } catch {
            statusMessage = "WebDAV upload failed: \(error.localizedDescription)"
            isError = true
        }
        isProcessing = false
    }
}
