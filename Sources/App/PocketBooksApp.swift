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

    init() {
        UIDevice.current.beginGeneratingDeviceOrientationNotifications()
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if vault.isUnlocked {
                    VaultRootView()
                        .environmentObject(vault)
                        .transition(.opacity)
                } else {
                    BooksShellView()
                        .environmentObject(vault)
                        .transition(.opacity)
                }
            }
            .animation(.easeInOut(duration: 0.2), value: vault.isUnlocked)
            .onChange(of: scenePhase) { newPhase in
                if newPhase == .inactive || newPhase == .background {
                    if vault.isUnlocked && vault.manifest.settings.autoLockOnBackground {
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
}
