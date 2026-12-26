import SwiftUI

struct VaultSettingsView: View {
    @EnvironmentObject var vault: VaultStore

    @State private var newPin: String = ""
    @State private var newSearchCode: String = ""
    @State private var feedbackMessage: String? = nil
    @State private var showWipeConfirm: Bool = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Access & Stealth Triggers") {
                    HStack {
                        Text("Books Search Code")
                        Spacer()
                        Text(vault.secretSearchCode)
                            .font(.system(.body, design: .monospaced))
                            .foregroundColor(.secondary)
                    }

                    HStack {
                        TextField("New Search Code (e.g. #4829)", text: $newSearchCode)
                            .autocorrectionDisabled(true)
                            .textInputAutocapitalization(.never)
                        Button("Save") {
                            vault.updateSecretSearchCode(to: newSearchCode)
                            newSearchCode = ""
                            feedbackMessage = "Secret search code updated."
                        }
                        .disabled(newSearchCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }

                    HStack {
                        SecureField("New PIN (4–6 digits)", text: $newPin)
                            .keyboardType(.numberPad)
                        Button("Update") {
                            guard newPin.count >= 4, newPin.count <= 6, newPin.allSatisfy(\.isNumber) else {
                                feedbackMessage = "PIN must be 4–6 numeric digits."
                                return
                            }
                            do {
                                try vault.updatePin(to: newPin)
                                newPin = ""
                                feedbackMessage = "PIN updated."
                            } catch {
                                feedbackMessage = error.localizedDescription
                            }
                        }
                        .disabled(newPin.count < 4)
                    }

                    if let msg = feedbackMessage {
                        Text(msg)
                            .font(.caption)
                            .foregroundColor(.blue)
                    }
                }

                Section("Security & Privacy") {
                    Toggle("Face ID Unlock", isOn: binding(\.faceIDEnabled))
                    Toggle("Auto-Lock on Background", isOn: binding(\.autoLockOnBackground))
                    Toggle("Shake Phone to Lock", isOn: binding(\.shakeToLock))
                    Toggle("Strip EXIF & GPS on Import", isOn: binding(\.stripExifOnImport))
                    Toggle("Failed Attempt Cooldown", isOn: binding(\.lockoutEnabled))
                }

                Section {
                    Toggle("Self-Destruct on Failed PINs", isOn: binding(\.selfDestructEnabled))
                    if vault.manifest.settings.selfDestructEnabled {
                        Stepper(
                            "Wipe after \(vault.manifest.settings.selfDestructLimit) fails",
                            value: binding(\.selfDestructLimit),
                            in: 5...20
                        )
                    }
                } header: {
                    Text("Anti-Tamper")
                } footer: {
                    Text("When enabled, consecutive wrong PIN entries permanently destroy the encryption key and vault data.")
                }

                Section("Slideshow Defaults") {
                    Picker("Transition", selection: binding(\.slideshowTransition)) {
                        ForEach(SlideshowTransition.allCases) { style in
                            Text(style.rawValue).tag(style)
                        }
                    }
                    Picker("Speed", selection: binding(\.slideshowInterval)) {
                        Text("Fast (2s)").tag(2.0)
                        Text("Medium (4s)").tag(4.0)
                        Text("Slow (6s)").tag(6.0)
                    }
                    Toggle("Shuffle by Default", isOn: binding(\.slideshowShuffle))
                    Toggle("Loop Slideshow", isOn: binding(\.slideshowLoop))
                }

                if !vault.manifest.breakInAttempts.isEmpty {
                    Section("Failed Passcode Log") {
                        ForEach(vault.manifest.breakInAttempts.prefix(10)) { attempt in
                            HStack {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .foregroundColor(.orange)
                                Text(attempt.timestamp.formatted(date: .abbreviated, time: .shortened))
                                    .font(.subheadline)
                                Spacer()
                                Text(attempt.enteredCode)
                                    .font(.caption.monospaced())
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                }

                Section {
                    Button("Lock & Return to Books") {
                        vault.lock()
                    }
                    Button("Wipe Vault Completely", role: .destructive) {
                        showWipeConfirm = true
                    }
                }
            }
            .navigationTitle("Settings")
            .alert("Wipe Entire Vault?", isPresented: $showWipeConfirm) {
                Button("Cancel", role: .cancel) {}
                Button("Wipe Everything", role: .destructive) {
                    vault.wipeVaultCompletely()
                }
            } message: {
                Text("All encrypted photos, videos, albums, and keys will be permanently destroyed.")
            }
        }
    }

    private func binding<T>(_ keyPath: WritableKeyPath<VaultSettings, T>) -> Binding<T> {
        Binding(
            get: { vault.manifest.settings[keyPath: keyPath] },
            set: { newValue in
                vault.manifest.settings[keyPath: keyPath] = newValue
                try? vault.saveManifest()
            }
        )
    }
}
