import SwiftUI

struct VaultCleanerView: View {
    @EnvironmentObject var vault: VaultStore

    @State private var report: VaultIntegrityReport? = nil
    @State private var compressingId: UUID? = nil
    @State private var message: String? = nil

    private var largestItems: [VaultItem] {
        vault.activeItems
            .sorted { $0.byteSize > $1.byteSize }
            .prefix(20)
            .map { $0 }
    }

    var body: some View {
        List {
            Section("Vault Integrity & Orphan Sweep") {
                Button {
                    report = vault.runIntegrityScanAndCleanOrphans()
                } label: {
                    Label("Run Integrity Check & Clean Orphans", systemImage: "checkmark.shield.fill")
                }

                if let r = report {
                    LabeledContent("Items Verified", value: "\(r.totalChecked)")
                    LabeledContent("Missing Blobs", value: "\(r.missingBlobs)")
                        .foregroundColor(r.missingBlobs == 0 ? .green : .red)
                    LabeledContent("Orphan Files Swept", value: "\(r.orphanFilesRemoved) (\(ByteCountFormatter.string(fromByteCount: r.orphanBytesReclaimed, countStyle: .file)))")
                }
            }

            if let msg = message {
                Section {
                    Text(msg)
                        .font(.caption)
                        .foregroundColor(.blue)
                }
            }

            Section("Largest Media & HEVC Video Compression") {
                if largestItems.isEmpty {
                    Text("No media files in vault.")
                        .foregroundColor(.secondary)
                } else {
                    ForEach(largestItems) { item in
                        HStack {
                            Image(systemName: item.mediaType == .video ? "video.fill" : "photo.fill")
                                .foregroundColor(item.mediaType == .video ? .purple : .blue)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.originalFilename)
                                    .font(.subheadline.weight(.medium))
                                    .lineLimit(1)
                                Text(ByteCountFormatter.string(fromByteCount: item.byteSize, countStyle: .file))
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                            Spacer()
                            if item.mediaType == .video {
                                if compressingId == item.id {
                                    ProgressView()
                                } else {
                                    Button("HEVC") {
                                        Task { await compress(item) }
                                    }
                                    .buttonStyle(.bordered)
                                    .font(.caption.weight(.semibold))
                                }
                            }
                        }
                        .swipeActions {
                            Button(role: .destructive) {
                                vault.softDelete([item.id])
                            } label: {
                                Label("Trash", systemImage: "trash")
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Storage Cleaner")
    }

    private func compress(_ item: VaultItem) async {
        compressingId = item.id
        message = nil
        do {
            let saved = try await vault.compressVideoToHEVCAsync(item)
            if saved > 0 {
                message = "Compressed \(item.originalFilename) — saved \(ByteCountFormatter.string(fromByteCount: saved, countStyle: .file))."
            } else {
                message = "\(item.originalFilename) is already optimally compressed."
            }
        } catch {
            message = "Compression failed: \(error.localizedDescription)"
        }
        compressingId = nil
    }
}
