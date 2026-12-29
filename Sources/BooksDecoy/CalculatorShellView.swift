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
        GeometryReader { geo in
            let spacing: CGFloat = 12
            let horizontalPad: CGFloat = 16
            let buttonSize = min(84, (geo.size.width - horizontalPad * 2 - spacing * 3) / 4)

            ZStack {
                Color.black.ignoresSafeArea()

                VStack(spacing: spacing) {
                    Spacer()

                    HStack {
                        Spacer()
                        Text(display)
                            .font(.system(size: 76, weight: .light))
                            .foregroundColor(.white)
                            .lineLimit(1)
                            .minimumScaleFactor(0.35)
                            .padding(.horizontal, horizontalPad + 8)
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
                        HStack(spacing: spacing) {
                            ForEach(row, id: \.self) { label in
                                calcButton(label, buttonSize: buttonSize, spacing: spacing)
                            }
                        }
                    }
                }
                .padding(.horizontal, horizontalPad)
                .padding(.bottom, 24)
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

    private func calcButton(_ label: String, buttonSize: CGFloat, spacing: CGFloat) -> some View {
        let isWideZero = (label == "0")
        let width = isWideZero ? (buttonSize * 2 + spacing) : buttonSize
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
                .frame(width: width, height: buttonSize, alignment: isWideZero ? .leading : .center)
                .padding(.leading, isWideZero ? buttonSize * 0.36 : 0)
                .frame(width: width, height: buttonSize)
                .background(bg)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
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
