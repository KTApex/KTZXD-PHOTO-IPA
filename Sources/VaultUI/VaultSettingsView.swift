import SwiftUI

struct VaultSettingsView: View {
    @EnvironmentObject var vault: VaultStore

    @State private var newPin: String = ""
    @State private var decoyPinInput: String = ""
    @State private var newSearchCode: String = ""
    @State private var feedbackMessage: String? = nil
    @State private var showWipeConfirm: Bool = false
    @State private var viewingIntruderAttempt: BreakInAttempt? = nil

    var body: some View {
        NavigationStack {
            Form {
                if !vault.isDecoySession {
                    Section {
                        Picker("Outer App Disguise", selection: Binding(
                            get: { vault.activeDisguise },
                            set: { newShell in
                                vault.setDisguiseShell(newShell, applyAppIcon: true)
                                feedbackMessage = "Disguise switched to \(newShell.rawValue) (+ matching App Icon)."
                            }
                        )) {
                            ForEach(DisguiseShell.allCases) { shell in
                                Text(shell.rawValue).tag(shell)
                            }
                        }
                    } header: {
                        Text("Multi-Disguise Shell & App Icon")
                    } footer: {
                        Text("Books: 5-tap 'Reading Now' or search code. Calculator: type PIN then '='. Notes: 5-tap 'Notes' or search code.")
                    }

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
                            SecureField("New Real PIN (4–6 digits)", text: $newPin)
                                .keyboardType(.numberPad)
                            Button("Update") {
                                guard newPin.count >= 4, newPin.count <= 6, newPin.allSatisfy(\.isNumber) else {
                                    feedbackMessage = "PIN must be 4–6 numeric digits."
                                    return
                                }
                                do {
                                    try vault.updatePin(to: newPin)
                                    newPin = ""
                                    feedbackMessage = "Real PIN updated."
                                } catch {
                                    feedbackMessage = error.localizedDescription
                                }
                            }
                            .disabled(newPin.count < 4)
                        }
                    }

                    Section {
                        HStack {
                            Text("Decoy Vault PIN")
                            Spacer()
                            Text(vault.hasDecoyPin ? "Active" : "Not Set")
                                .foregroundColor(vault.hasDecoyPin ? .green : .secondary)
                        }

                        HStack {
                            SecureField("Set Decoy PIN (4–6 digits)", text: $decoyPinInput)
                                .keyboardType(.numberPad)
                            Button("Save") {
                                guard decoyPinInput.count >= 4, decoyPinInput.count <= 6, decoyPinInput.allSatisfy(\.isNumber) else {
                                    feedbackMessage = "Decoy PIN must be 4–6 numeric digits."
                                    return
                                }
                                do {
                                    try vault.configureDecoyPin(decoyPinInput)
                                    decoyPinInput = ""
                                    feedbackMessage = "Decoy Vault PIN saved."
                                } catch {
                                    feedbackMessage = error.localizedDescription
                                }
                            }
                            .disabled(decoyPinInput.count < 4)
                        }

                        if vault.hasDecoyPin {
                            Button {
                                Task {
                                    do {
                                        let added = try await vault.populateDecoyVaultWithHarmlessSamplesAsync()
                                        feedbackMessage = added > 0
                                            ? "Added \(added) harmless scenic wallpapers to Decoy Vault."
                                            : "Decoy Vault already has sample wallpapers."
                                    } catch {
                                        feedbackMessage = error.localizedDescription
                                    }
                                }
                            } label: {
                                Label("Auto-Populate Decoy Vault (6 Wallpapers)", systemImage: "photo.stack")
                            }

                            Button("Disable Decoy PIN", role: .destructive) {
                                vault.removeDecoyPin()
                                feedbackMessage = "Decoy PIN disabled."
                            }
                        }
                    } header: {
                        Text("Dual-PIN Decoy Vault")
                    } footer: {
                        Text("Entering your Decoy PIN opens a completely separate isolated gallery. Turn off Face ID below for strict Dual-PIN protection.")
                    }
                }

                if let msg = feedbackMessage {
                    Section {
                        Text(msg)
                            .font(.caption)
                            .foregroundColor(.blue)
                    }
                }

                Section("Security & Panic Controls") {
                    if !vault.isDecoySession {
                        Toggle("Face ID Unlock", isOn: binding(\.faceIDEnabled))
                        Toggle("Intruder Selfie (2+ Fails)", isOn: binding(\.intruderSelfieEnabled))
                    }
                    Toggle("Block Screen Recording / AirPlay", isOn: binding(\.blockScreenRecording))
                    Toggle("Auto-Lock on Background", isOn: binding(\.autoLockOnBackground))
                    Picker("Inactivity Auto-Lock", selection: binding(\.inactivityLockMinutes)) {
                        Text("Off").tag(0)
                        Text("1 Minute").tag(1)
                        Text("3 Minutes").tag(3)
                        Text("5 Minutes").tag(5)
                    }
                    Toggle("Shake Phone to Lock", isOn: binding(\.shakeToLock))
                    Toggle("Flip Face-Down to Lock", isOn: binding(\.flipFaceDownToLock))
                    Toggle("Strip EXIF & GPS on Import", isOn: binding(\.stripExifOnImport))
                    Toggle("Failed Attempt Cooldown", isOn: binding(\.lockoutEnabled))
                }

                if !vault.isDecoySession {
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

                if !vault.isDecoySession && !vault.manifest.breakInAttempts.isEmpty {
                    Section("Security & Break-in Log") {
                        ForEach(vault.manifest.breakInAttempts.prefix(15)) { attempt in
                            Button {
                                if attempt.hasPhoto {
                                    viewingIntruderAttempt = attempt
                                }
                            } label: {
                                HStack {
                                    Image(systemName: attempt.hasPhoto ? "camera.fill" : "exclamationmark.triangle.fill")
                                        .foregroundColor(attempt.hasPhoto ? .red : .orange)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(attempt.timestamp.formatted(date: .abbreviated, time: .shortened))
                                            .font(.subheadline)
                                            .foregroundColor(.primary)
                                        if attempt.hasPhoto {
                                            Text("Tap to view intruder selfie")
                                                .font(.caption2)
                                                .foregroundColor(.red)
                                        }
                                    }
                                    Spacer()
                                    Text(attempt.enteredCode)
                                        .font(.caption.monospaced())
                                        .foregroundColor(.secondary)
                                }
                            }
                            .buttonStyle(.plain)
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
            .sheet(item: $viewingIntruderAttempt) { attempt in
                NavigationStack {
                    VStack(spacing: 16) {
                        if let img = vault.intruderImage(for: attempt) {
                            Image(uiImage: img)
                                .resizable()
                                .scaledToFit()
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                                .padding()
                        } else {
                            Text("Intruder photo unavailable.")
                                .foregroundColor(.secondary)
                        }
                        Text("Captured: \(attempt.timestamp.formatted(date: .abbreviated, time: .standard))")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    .navigationTitle("Intruder Capture")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .topBarLeading) {
                            Button("Done") { viewingIntruderAttempt = nil }
                        }
                    }
                }
            }
            .alert("Wipe Entire Vault?", isPresented: $showWipeConfirm) {
                Button("Cancel", role: .cancel) {}
                Button("Wipe Everything", role: .destructive) {
                    vault.wipeVaultCompletely()
                }
            } message: {
                Text("All encrypted photos, videos, notes, PDFs, albums, and keys will be permanently destroyed.")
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
