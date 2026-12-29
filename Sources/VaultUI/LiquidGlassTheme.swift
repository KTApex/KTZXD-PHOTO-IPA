import SwiftUI

enum LiquidAccent: String, CaseIterable, Identifiable {
    case ocean = "Ocean"
    case aurora = "Aurora"
    case emerald = "Emerald"
    case amber = "Amber"
    case rose = "Rose"

    var id: String { rawValue }

    var primary: Color {
        switch self {
        case .ocean: return Color(red: 0.12, green: 0.56, blue: 1.0)
        case .aurora: return Color(red: 0.58, green: 0.36, blue: 1.0)
        case .emerald: return Color(red: 0.10, green: 0.78, blue: 0.56)
        case .amber: return Color(red: 1.0, green: 0.58, blue: 0.12)
        case .rose: return Color(red: 1.0, green: 0.28, blue: 0.52)
        }
    }

    var secondary: Color {
        switch self {
        case .ocean: return Color(red: 0.25, green: 0.82, blue: 0.96)
        case .aurora: return Color(red: 0.92, green: 0.38, blue: 0.82)
        case .emerald: return Color(red: 0.20, green: 0.65, blue: 0.92)
        case .amber: return Color(red: 1.0, green: 0.32, blue: 0.38)
        case .rose: return Color(red: 0.68, green: 0.32, blue: 1.0)
        }
    }
}

@MainActor
final class LiquidThemeManager: ObservableObject {
    static let shared = LiquidThemeManager()

    @Published var accent: LiquidAccent {
        didSet {
            UserDefaults.standard.set(accent.rawValue, forKey: "pb_liquid_accent")
        }
    }

    private init() {
        let saved = UserDefaults.standard.string(forKey: "pb_liquid_accent") ?? LiquidAccent.ocean.rawValue
        self.accent = LiquidAccent(rawValue: saved) ?? .ocean
    }
}

/// Subtle ambient liquid glass canvas that adapts cleanly to Light & Dark Mode.
struct LiquidBackground: View {
    @ObservedObject private var theme = LiquidThemeManager.shared
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            (colorScheme == .dark ? Color(red: 0.05, green: 0.06, blue: 0.09) : Color(red: 0.94, green: 0.96, blue: 0.99))
                .ignoresSafeArea()

            Circle()
                .fill(theme.accent.primary.opacity(colorScheme == .dark ? 0.24 : 0.16))
                .frame(width: 340, height: 340)
                .blur(radius: 90)
                .offset(x: -120, y: -260)

            Circle()
                .fill(theme.accent.secondary.opacity(colorScheme == .dark ? 0.20 : 0.14))
                .frame(width: 300, height: 300)
                .blur(radius: 90)
                .offset(x: 140, y: 240)
        }
        .ignoresSafeArea()
    }
}

/// Specular Liquid Glass surface modifier (frosted material + top-edge glass rim + soft depth shadow).
struct LiquidGlassModifier: ViewModifier {
    var cornerRadius: CGFloat = 22
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(.ultraThinMaterial)
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(colorScheme == .dark ? 0.36 : 0.78),
                                Color.white.opacity(colorScheme == .dark ? 0.06 : 0.18),
                                Color.white.opacity(colorScheme == .dark ? 0.18 : 0.40)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1
                    )
            )
            .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.32 : 0.08), radius: 14, x: 0, y: 8)
    }
}

extension View {
    func liquidGlassCard(cornerRadius: CGFloat = 22) -> some View {
        modifier(LiquidGlassModifier(cornerRadius: cornerRadius))
    }
}

/// Floating Liquid Glass Capsule Taskbar (iOS 26 style) with fluid spring-animated active pill.
struct LiquidFloatingTabBar: View {
    struct TabItem: Identifiable {
        let id: Int
        let title: String
        let icon: String
    }

    @Binding var selectedTab: Int
    @ObservedObject private var theme = LiquidThemeManager.shared
    @Environment(\.colorScheme) private var colorScheme
    @Namespace private var pillNamespace

    let items: [TabItem] = [
        TabItem(id: 0, title: "Library", icon: "photo.fill.on.rectangle.fill"),
        TabItem(id: 1, title: "Albums", icon: "rectangle.stack.fill"),
        TabItem(id: 2, title: "AI", icon: "cpu.fill"),
        TabItem(id: 3, title: "Vault+", icon: "sparkles.rectangle.stack.fill"),
        TabItem(id: 4, title: "Backup", icon: "archivebox.fill"),
        TabItem(id: 5, title: "Settings", icon: "gearshape.fill")
    ]

    var body: some View {
        HStack(spacing: 2) {
            ForEach(items) { item in
                let isSelected = (selectedTab == item.id)
                Button {
                    guard selectedTab != item.id else { return }
                    UIImpactFeedbackGenerator(style: .soft).impactOccurred()
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.78)) {
                        selectedTab = item.id
                    }
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: item.icon)
                            .font(.system(size: 16, weight: isSelected ? .semibold : .regular))
                            .scaleEffect(isSelected ? 1.08 : 1.0)
                        Text(item.title)
                            .font(.system(size: 9.5, weight: isSelected ? .semibold : .medium))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .foregroundColor(isSelected ? .white : (colorScheme == .dark ? .white.opacity(0.68) : .primary.opacity(0.65)))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 9)
                    .background {
                        if isSelected {
                            Capsule()
                                .fill(
                                    LinearGradient(
                                        colors: [theme.accent.primary, theme.accent.secondary],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                )
                                .shadow(color: theme.accent.primary.opacity(0.45), radius: 8, y: 3)
                                .matchedGeometryEffect(id: "liquidTabPill", in: pillNamespace)
                        }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(6)
        .background(
            Capsule()
                .fill(.ultraThinMaterial)
                .overlay(
                    Capsule()
                        .strokeBorder(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(colorScheme == .dark ? 0.42 : 0.85),
                                    Color.white.opacity(colorScheme == .dark ? 0.08 : 0.22),
                                    Color.white.opacity(colorScheme == .dark ? 0.22 : 0.45)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 1.1
                        )
                )
                .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.45 : 0.14), radius: 20, x: 0, y: 10)
        )
        .padding(.horizontal, 16)
        .padding(.bottom, 6)
    }
}
