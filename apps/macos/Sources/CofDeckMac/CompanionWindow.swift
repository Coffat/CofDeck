import SwiftUI

enum CompanionTab: String, CaseIterable, Identifiable {
    case overview
    case deck
    case connection
    case settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .overview: return "Overview"
        case .deck: return "Deck"
        case .connection: return "Connection"
        case .settings: return "Settings"
        }
    }

    var systemImage: String {
        switch self {
        case .overview: return "gauge.with.dots.needle.33percent"
        case .deck: return "square.grid.2x2"
        case .connection: return "iphone.radiowaves.left.and.right"
        case .settings: return "gearshape"
        }
    }
}

@MainActor
final class CompanionNavigationState: ObservableObject {
    @Published var selectedTab: CompanionTab = .overview
}

struct CompanionWindowView: View {
    @Environment(\.colorScheme) private var colorScheme

    let coordinator: CofDeckCoordinator
    @ObservedObject var navigation: CompanionNavigationState

    var body: some View {
        let palette = CofDeckPalette.resolve(colorScheme)

        HStack(spacing: 0) {
            sidebar(palette: palette)

            Rectangle()
                .fill(palette.line)
                .frame(width: 1)

            contentArea(palette: palette)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(palette.canvas)
        .ignoresSafeArea(.container, edges: .top)
    }

    // MARK: - Sidebar

    private func sidebar(palette: CofDeckPalette) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            // Safe top inset for macOS traffic light buttons
            HStack(spacing: 10) {
                KofiAvatarView(size: 36)
                VStack(alignment: .leading, spacing: 1) {
                    Text("CofDeck")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(palette.ink)
                    Text("macOS Companion")
                        .font(.system(size: 11))
                        .foregroundStyle(palette.muted)
                }
            }
            .padding(.top, 40)
            .padding(.horizontal, 16)
            .padding(.bottom, 20)

            VStack(spacing: 4) {
                ForEach(CompanionTab.allCases) { tab in
                    sidebarTabButton(tab, palette: palette)
                }
            }
            .padding(.horizontal, 10)

            Spacer()

            SidebarConnectionFooter(connection: coordinator.connection)
                .padding(14)
        }
        .frame(width: 200)
        .frame(maxHeight: .infinity)
        .background(palette.well)
    }

    private func sidebarTabButton(_ tab: CompanionTab, palette: CofDeckPalette) -> some View {
        let isSelected = (navigation.selectedTab == tab)

        return Button {
            navigation.selectedTab = tab
        } label: {
            HStack(spacing: 9) {
                Image(systemName: tab.systemImage)
                    .font(.system(size: 13, weight: .semibold))
                    .frame(width: 18)
                Text(tab.title)
                    .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                Spacer()
            }
            .foregroundStyle(isSelected ? Color(hex: 0xFBF9F5) : palette.ink)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isSelected ? palette.caramel : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Main Content

    @ViewBuilder
    private func contentArea(palette: CofDeckPalette) -> some View {
        Group {
            switch navigation.selectedTab {
            case .overview:
                OverviewPanel(coordinator: coordinator)
            case .deck:
                DeckEditorPanel(coordinator: coordinator)
            case .connection:
                ConnectionPanel(coordinator: coordinator)
            case .settings:
                SettingsPanel(coordinator: coordinator)
            }
        }
        .padding(.top, 20)
        .background(palette.canvas)
    }
}

// MARK: - Isolated Sidebar Connection Footer

private struct SidebarConnectionFooter: View {
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject var connection: ConnectionStore

    var body: some View {
        let palette = CofDeckPalette.resolve(colorScheme)
        let isConnected = connection.connectedClientCount > 0
        let label: String = {
            if isConnected {
                return connection.connectedClientCount == 1
                    ? "Connected"
                    : "\(connection.connectedClientCount) Connected"
            }
            if connection.isServerRunning {
                return "Idle · Port \(connection.serverPort)"
            }
            return "Gateway Offline"
        }()

        let tint: Color = {
            if isConnected { return palette.sage }
            if connection.isServerRunning { return palette.muted }
            return palette.terracotta
        }()

        HStack {
            CofDeckPill(text: label, tint: tint, dot: true)
            Spacer(minLength: 0)
        }
    }
}
