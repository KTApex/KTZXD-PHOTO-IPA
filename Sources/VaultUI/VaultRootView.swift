import SwiftUI

struct VaultRootView: View {
    @EnvironmentObject var vault: VaultStore
    @ObservedObject private var theme = LiquidThemeManager.shared
    @State private var selectedTab: Int = 0

    var body: some View {
        ZStack(alignment: .bottom) {
            LiquidBackground()

            Group {
                switch selectedTab {
                case 0:
                    VaultLibraryView()
                case 1:
                    VaultAlbumsView()
                case 2:
                    VaultDocsView()
                case 3:
                    VaultBackupView()
                default:
                    VaultSettingsView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            LiquidFloatingTabBar(selectedTab: $selectedTab)
        }
        .tint(theme.accent.primary)
        .onChange(of: selectedTab) { _ in
            vault.recordInteraction()
        }
    }
}
