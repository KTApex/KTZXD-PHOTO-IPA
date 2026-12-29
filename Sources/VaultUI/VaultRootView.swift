import SwiftUI

struct VaultRootView: View {
    @EnvironmentObject var vault: VaultStore
    @State private var selectedTab: Int = 0

    var body: some View {
        TabView(selection: $selectedTab) {
            VaultLibraryView()
                .tabItem {
                    Label("Library", systemImage: "photo.fill.on.rectangle.fill")
                }
                .tag(0)

            VaultAlbumsView()
                .tabItem {
                    Label("Albums", systemImage: "rectangle.stack.fill")
                }
                .tag(1)

            VaultDocsView()
                .tabItem {
                    Label("Docs", systemImage: "doc.text.fill")
                }
                .tag(2)

            VaultBackupView()
                .tabItem {
                    Label("Backup", systemImage: "archivebox.fill")
                }
                .tag(3)

            VaultSettingsView()
                .tabItem {
                    Label("Settings", systemImage: "gearshape.fill")
                }
                .tag(4)
        }
        .tint(.blue)
        .onChange(of: selectedTab) { _ in
            vault.recordInteraction()
        }
    }
}
