import SwiftUI

struct PasscodeSheetView: View {
    @EnvironmentObject var vault: VaultStore
    @ObservedObject private var theme = LiquidThemeManager.shared
    @Environment(\.dismiss) private var dismiss

    @State private var enteredPin: String = ""
    @State private var errorMessage: String? = nil
    @State private var showRecovery: Bool = false
    @State private var recoveryPhrase: String = ""
    @State private var newPin: String = ""

    private let maxDigits = 6

    var body: some View {
        NavigationStack {
            ZStack {
                LiquidBackground()
                VStack(spacing: 24) {
                    if showRecovery {
                        recoveryView
                    } else {
                        passcodeView
                    }
                }
                .padding()
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(showRecovery ? "PIN" : "Recover") {
                        showRecovery.toggle()
                        errorMessage = nil
                    }
                }
            }
        }
    }

    private var passcodeView: some View {
        VStack(spacing: 20) {
            Image(systemName: "lock.shield.fill")
                .font(.system(size: 44))
                .foregroundColor(.accentColor)
                .padding(.top, 12)

            Text("Enter Passcode")
                .font(.title2.weight(.semibold))

            if vault.isLockedOut {
                Text("Locked out. Try again in \(vault.remainingLockoutSeconds)s.")
                    .font(.subheadline)
                    .foregroundColor(.red)
            } else if let err = errorMessage {
                Text(err)
                    .font(.subheadline)
                    .foregroundColor(.red)
            }

            HStack(spacing: 14) {
                ForEach(0..<maxDigits, id: \.self) { idx in
                    Circle()
                        .fill(idx < enteredPin.count ? theme.accent.primary : Color.secondary.opacity(0.25))
                        .frame(width: 14, height: 14)
                        .shadow(color: idx < enteredPin.count ? theme.accent.primary.opacity(0.55) : .clear, radius: 6)
                        .scaleEffect(idx < enteredPin.count ? 1.15 : 1.0)
                        .animation(.spring(response: 0.2, dampingFraction: 0.65), value: enteredPin.count)
                }
            }
            .padding(.vertical, 8)

            // Numeric Keypad
            let rows = [["1", "2", "3"], ["4", "5", "6"], ["7", "8", "9"]]
            VStack(spacing: 14) {
                ForEach(rows, id: \.self) { row in
                    HStack(spacing: 22) {
                        ForEach(row, id: \.self) { digit in
                            keypadButton(digit)
                        }
                    }
                }
                HStack(spacing: 22) {
                    if vault.isBiometricsAllowed {
                        Button {
                            Task {
                                if await vault.unlockWithBiometrics() {
                                    dismiss()
                                }
                            }
                        } label: {
                            Image(systemName: "faceid")
                                .font(.title2)
                                .frame(width: 72, height: 72)
                        }
                    } else {
                        Color.clear.frame(width: 72, height: 72)
                    }
                    keypadButton("0")
                    Button {
                        if !enteredPin.isEmpty { enteredPin.removeLast() }
                    } label: {
                        Image(systemName: "delete.left")
                            .font(.title2)
                            .frame(width: 72, height: 72)
                    }
                }
            }

            Button {
                submitPin()
            } label: {
                Text("Unlock")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(
                        Group {
                            if enteredPin.count >= 4 {
                                LinearGradient(colors: [theme.accent.primary, theme.accent.secondary], startPoint: .leading, endPoint: .trailing)
                            } else {
                                Color.secondary.opacity(0.25)
                            }
                        }
                    )
                    .foregroundColor(.white)
                    .clipShape(Capsule())
                    .shadow(color: enteredPin.count >= 4 ? theme.accent.primary.opacity(0.35) : .clear, radius: 10, y: 4)
            }
            .disabled(enteredPin.count < 4 || vault.isLockedOut)
            .padding(.horizontal)

            Spacer()
        }
    }

    private func keypadButton(_ digit: String) -> some View {
        Button {
            guard enteredPin.count < maxDigits, !vault.isLockedOut else { return }
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            enteredPin.append(digit)
        } label: {
            Text(digit)
                .font(.title.weight(.medium))
                .frame(width: 74, height: 74)
                .background(.ultraThinMaterial)
                .clipShape(Circle())
                .overlay(
                    Circle()
                        .strokeBorder(
                            LinearGradient(
                                colors: [Color.white.opacity(0.45), Color.white.opacity(0.08)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 1
                        )
                )
                .shadow(color: .black.opacity(0.12), radius: 8, y: 4)
        }
        .buttonStyle(.plain)
    }

    private func submitPin() {
        if vault.verifyPinAndUnlock(enteredPin) {
            dismiss()
        } else {
            UINotificationFeedbackGenerator().notificationOccurred(.error)
            enteredPin = ""
            errorMessage = vault.isLockedOut
                ? "Too many attempts. Locked out."
                : "Incorrect passcode."
        }
    }

    private var recoveryView: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Recover with 12-Word Phrase")
                .font(.title3.weight(.bold))
            TextEditor(text: $recoveryPhrase)
                .frame(height: 110)
                .padding(8)
                .background(Color(.secondarySystemBackground))
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .autocorrectionDisabled(true)
                .textInputAutocapitalization(.never)

            SecureField("New Passcode (4-6 digits)", text: $newPin)
                .keyboardType(.numberPad)
                .padding()
                .background(Color(.secondarySystemBackground))
                .clipShape(RoundedRectangle(cornerRadius: 10))

            if let err = errorMessage {
                Text(err).foregroundColor(.red).font(.caption)
            }

            Button("Reset Passcode & Unlock") {
                guard newPin.count >= 4, newPin.count <= 6 else {
                    errorMessage = "New passcode must be 4 to 6 digits."
                    return
                }
                if vault.recoverVault(with: recoveryPhrase, newPin: newPin) {
                    dismiss()
                } else {
                    errorMessage = "Recovery phrase does not match."
                }
            }
            .buttonStyle(.borderedProminent)
            .frame(maxWidth: .infinity)

            Spacer()
        }
    }
}

struct VaultSetupWizardView: View {
    @EnvironmentObject var vault: VaultStore
    @Environment(\.dismiss) private var dismiss

    @State private var step: Int = 0
    @State private var pin: String = ""
    @State private var confirmPin: String = ""
    @State private var secretCode: String = "#1234"
    @State private var recoveryPhrase: String = CryptoService.generateRecoveryPhrase()
    @State private var savedPhraseConfirmed: Bool = false
    @State private var errorMessage: String? = nil

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                ProgressView(value: Double(step + 1), total: 3)
                    .padding(.horizontal)

                if step == 0 {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("Step 1: Set Private PIN")
                            .font(.title2.weight(.bold))
                        Text("Choose a 4–6 digit PIN to protect your encrypted photo vault.")
                            .font(.subheadline)
                            .foregroundColor(.secondary)

                        SecureField("Enter PIN (4–6 digits)", text: $pin)
                            .keyboardType(.numberPad)
                            .padding()
                            .background(Color(.secondarySystemBackground))
                            .clipShape(RoundedRectangle(cornerRadius: 10))

                        SecureField("Confirm PIN", text: $confirmPin)
                            .keyboardType(.numberPad)
                            .padding()
                            .background(Color(.secondarySystemBackground))
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                    .padding()
                } else if step == 1 {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("Step 2: Secret Search Code")
                            .font(.title2.weight(.bold))
                        Text("Typing this code into the Books Search bar unlocks your private library instantly.")
                            .font(.subheadline)
                            .foregroundColor(.secondary)

                        TextField("Secret Search Code (e.g. #1234)", text: $secretCode)
                            .autocorrectionDisabled(true)
                            .textInputAutocapitalization(.never)
                            .padding()
                            .background(Color(.secondarySystemBackground))
                            .clipShape(RoundedRectangle(cornerRadius: 10))

                        Text("Tip: You can also unlock anytime by tapping 'Reading Now' 5 times or long-pressing the featured book cover.")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    .padding()
                } else {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("Step 3: Recovery Phrase")
                            .font(.title2.weight(.bold))
                        Text("Write down these 12 words safely. They are the only way to reset your PIN if forgotten.")
                            .font(.subheadline)
                            .foregroundColor(.secondary)

                        Text(recoveryPhrase)
                            .font(.system(.body, design: .monospaced))
                            .padding()
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color(.secondarySystemBackground))
                            .clipShape(RoundedRectangle(cornerRadius: 12))

                        Button {
                            UIPasteboard.general.string = recoveryPhrase
                        } label: {
                            Label("Copy Phrase", systemImage: "doc.on.doc")
                        }

                        Toggle("I have saved my 12-word recovery phrase", isOn: $savedPhraseConfirmed)
                            .padding(.top, 8)
                    }
                    .padding()
                }

                if let err = errorMessage {
                    Text(err).font(.caption).foregroundColor(.red)
                }

                Spacer()

                HStack {
                    if step > 0 {
                        Button("Back") {
                            step -= 1
                            errorMessage = nil
                        }
                        .buttonStyle(.bordered)
                    }
                    Spacer()
                    Button(step == 2 ? "Finish Setup" : "Next") {
                        advanceStep()
                    }
                    .buttonStyle(.borderedProminent)
                }
                .padding()
            }
            .navigationTitle("Private Library Setup")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }

    private func advanceStep() {
        errorMessage = nil
        if step == 0 {
            guard pin.count >= 4, pin.count <= 6, pin.allSatisfy(\.isNumber) else {
                errorMessage = "PIN must be 4 to 6 numeric digits."
                return
            }
            guard pin == confirmPin else {
                errorMessage = "PINs do not match."
                return
            }
            step = 1
        } else if step == 1 {
            guard !secretCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                errorMessage = "Enter a secret search code."
                return
            }
            step = 2
        } else {
            guard savedPhraseConfirmed else {
                errorMessage = "Confirm that you saved the recovery phrase."
                return
            }
            do {
                try vault.setupVault(
                    pin: pin,
                    secretCode: secretCode.trimmingCharacters(in: .whitespacesAndNewlines),
                    recoveryPhrase: recoveryPhrase
                )
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}
