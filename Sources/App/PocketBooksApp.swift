import SwiftUI
import UIKit

extension Notification.Name {
    static let deviceDidShake = Notification.Name("PocketBooksDeviceDidShake")
}

extension UIWindow {
    open override func motionEnded(_ motion: UIEvent.EventSubtype, with event: UIEvent?) {
        super.motionEnded(motion, with: event)
        if motion == .motionShake {
            NotificationCenter.default.post(name: .deviceDidShake, object: nil)
        }
    }
}

@main
struct PocketBooksApp: App {
    @StateObject private var vault = VaultStore()
    @Environment(\.scenePhase) private var scenePhase
    @State private var showPrivacyCover: Bool = false

    private let inactivityTimer = Timer.publish(every: 15, on: .main, in: .common).autoconnect()

    init() {
        UIDevice.current.beginGeneratingDeviceOrientationNotifications()
    }

    var body: some Scene {
        WindowGroup {
            ZStack {
                Group {
                    if vault.isUnlocked {
                        VaultRootView()
                            .environmentObject(vault)
                            .transition(.opacity)
                    } else {
                        disguiseShellView
                            .transition(.opacity)
                    }
                }

                // Cover app-switcher snapshot on .inactive without kicking the user out on system popups
                if vault.isUnlocked && showPrivacyCover {
                    disguiseShellView
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }
            }
            .animation(.easeInOut(duration: 0.2), value: vault.isUnlocked)
            .onChange(of: vault.isUnlocked) { unlocked in
                if unlocked {
                    vault.recordInteraction()
                    showPrivacyCover = false
                }
            }
            .onChange(of: scenePhase) { newPhase in
                switch newPhase {
                case .active:
                    showPrivacyCover = false
                case .inactive:
                    if vault.isUnlocked && vault.manifest.settings.autoLockOnBackground {
                        showPrivacyCover = true
                    }
                case .background:
                    showPrivacyCover = false
                    if vault.isUnlocked && vault.manifest.settings.autoLockOnBackground {
                        vault.lock()
                    }
                @unknown default:
                    break
                }
            }
            .onReceive(inactivityTimer) { _ in
                let minutes = vault.manifest.settings.inactivityLockMinutes
                if vault.isUnlocked && minutes > 0 {
                    if Date().timeIntervalSince(vault.lastActivityDate) >= Double(minutes * 60) {
                        vault.lock()
                    }
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .deviceDidShake)) { _ in
                if vault.isUnlocked && vault.manifest.settings.shakeToLock {
                    UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
                    vault.lock()
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIDevice.orientationDidChangeNotification)) { _ in
                if vault.isUnlocked
                    && vault.manifest.settings.flipFaceDownToLock
                    && UIDevice.current.orientation == .faceDown {
                    UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
                    vault.lock()
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIScreen.capturedDidChangeNotification)) { _ in
                if vault.isUnlocked
                    && vault.manifest.settings.blockScreenRecording
                    && UIScreen.main.isCaptured {
                    vault.logSecurityEvent("Screen Recording Blocked")
                    vault.lock()
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.userDidTakeScreenshotNotification)) { _ in
                if vault.isUnlocked {
                    vault.logSecurityEvent("Screenshot Detected")
                }
            }
        }
    }

    @ViewBuilder
    private var disguiseShellView: some View {
        switch vault.activeDisguise {
        case .books:
            BooksShellView()
                .environmentObject(vault)
        case .calculator:
            CalculatorShellView()
                .environmentObject(vault)
        case .notes:
            NotesShellView()
                .environmentObject(vault)
        }
    }
}
