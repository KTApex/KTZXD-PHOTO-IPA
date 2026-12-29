import SwiftUI

/// Real working iOS-style Calculator disguise shell.
/// Typing your Real PIN or Decoy PIN followed by `=` unlocks the corresponding vault.
struct CalculatorShellView: View {
    @EnvironmentObject var vault: VaultStore

    @State private var display: String = "0"
    @State private var accumulator: Double = 0
    @State private var pendingOp: String? = nil
    @State private var isTypingNumber: Bool = false
    @State private var typedSequence: String = ""
    @State private var showSetupWizard: Bool = false
    @State private var showPasscodeSheet: Bool = false

    private let rows: [[String]] = [
        ["AC", "±", "%", "÷"],
        ["7", "8", "9", "×"],
        ["4", "5", "6", "−"],
        ["1", "2", "3", "+"],
        ["0", ".", "="]
    ]

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VStack(spacing: 12) {
                Spacer()

                HStack {
                    Spacer()
                    Text(display)
                        .font(.system(size: 72, weight: .light))
                        .foregroundColor(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.4)
                        .padding(.horizontal, 24)
                        .onLongPressGesture(minimumDuration: 2.0) {
                            if vault.isConfigured {
                                showPasscodeSheet = true
                            } else {
                                showSetupWizard = true
                            }
                        }
                }
                .padding(.bottom, 8)

                ForEach(rows, id: \.self) { row in
                    HStack(spacing: 12) {
                        ForEach(row, id: \.self) { label in
                            calcButton(label)
                        }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 20)
            }
        }
        .sheet(isPresented: $showSetupWizard) {
            VaultSetupWizardView()
                .environmentObject(vault)
        }
        .sheet(isPresented: $showPasscodeSheet) {
            PasscodeSheetView()
                .environmentObject(vault)
        }
    }

    private func calcButton(_ label: String) -> some View {
        let isWideZero = (label == "0")
        let bg: Color = {
            if ["÷", "×", "−", "+", "="].contains(label) { return .orange }
            if ["AC", "±", "%"].contains(label) { return Color(.lightGray) }
            return Color(white: 0.2)
        }()
        let fg: Color = ["AC", "±", "%"].contains(label) ? .black : .white

        return Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            handleTap(label)
        } label: {
            Text(label)
                .font(.system(size: 32, weight: .medium))
                .foregroundColor(fg)
                .frame(maxWidth: .infinity)
                .frame(height: 78)
                .background(bg)
                .clipShape(Capsule())
        }
        .frame(maxWidth: isWideZero ? .infinity : nil)
        .layoutPriority(isWideZero ? 2 : 1)
    }

    private func handleTap(_ key: String) {
        switch key {
        case "0"..."9":
            if isTypingNumber && display != "0" {
                display.append(key)
            } else {
                display = key
                isTypingNumber = true
            }
            typedSequence.append(key)

        case ".":
            if !display.contains(".") {
                display = isTypingNumber ? display + "." : "0."
                isTypingNumber = true
            }

        case "AC":
            display = "0"
            accumulator = 0
            pendingOp = nil
            isTypingNumber = false
            typedSequence = ""

        case "±":
            if let v = Double(display) {
                display = formatNumber(-v)
            }
            typedSequence = ""

        case "%":
            if let v = Double(display) {
                display = formatNumber(v / 100.0)
            }
            typedSequence = ""

        case "+", "−", "×", "÷":
            if let v = Double(display) {
                if let op = pendingOp, isTypingNumber {
                    accumulator = compute(accumulator, v, op: op)
                    display = formatNumber(accumulator)
                } else {
                    accumulator = v
                }
            }
            pendingOp = key
            isTypingNumber = false
            typedSequence = ""

        case "=":
            // Check secret PIN trigger when no arithmetic op is pending
            if pendingOp == nil && !typedSequence.isEmpty {
                if !vault.isConfigured && (typedSequence == "1234" || typedSequence == "0000") {
                    typedSequence = ""
                    display = "0"
                    isTypingNumber = false
                    showSetupWizard = true
                    return
                }
                if vault.isConfigured && vault.verifyPinAndUnlock(typedSequence) {
                    typedSequence = ""
                    display = "0"
                    isTypingNumber = false
                    return
                }
            }

            if let op = pendingOp, let v = Double(display) {
                accumulator = compute(accumulator, v, op: op)
                display = formatNumber(accumulator)
            }
            pendingOp = nil
            isTypingNumber = false
            typedSequence = ""

        default:
            break
        }
    }

    private func compute(_ a: Double, _ b: Double, op: String) -> Double {
        switch op {
        case "+": return a + b
        case "−": return a - b
        case "×": return a * b
        case "÷": return b == 0 ? 0 : a / b
        default: return b
        }
    }

    private func formatNumber(_ value: Double) -> String {
        if value.isNaN || value.isInfinite { return "Error" }
        if value.truncatingRemainder(dividingBy: 1) == 0 && abs(value) < 1e12 {
            return String(Int64(value))
        }
        return String(format: "%.6g", value)
    }
}
