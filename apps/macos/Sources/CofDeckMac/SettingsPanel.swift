import SwiftUI

struct SettingsPanel: View {
    @Environment(\.colorScheme) private var colorScheme

    let coordinator: CofDeckCoordinator
    @ObservedObject var settings: SettingsStore

    init(coordinator: CofDeckCoordinator) {
        self.coordinator = coordinator
        self._settings = ObservedObject(wrappedValue: coordinator.settings)
    }

    var body: some View {
        let palette = CofDeckPalette.resolve(colorScheme)

        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                headerRow(palette: palette)
                generalCard(palette: palette)
                quotaSourcesCard(palette: palette)
                storageAndSecurityCard(palette: palette)
            }
            .padding(24)
        }
        .background(palette.canvas)
        .onAppear {
            coordinator.refreshLaunchAtLoginStatus()
        }
    }

    // MARK: - Header

    private func headerRow(palette: CofDeckPalette) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("Settings")
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(palette.ink)
            Text("Startup behavior, AI quota integrations, and local security")
                .font(.system(size: 12.5))
                .foregroundStyle(palette.muted)
        }
    }

    // MARK: - General

    private func generalCard(palette: CofDeckPalette) -> some View {
        let binding = Binding<Bool>(
            get: { settings.launchAtLoginEnabled },
            set: { coordinator.setLaunchAtLogin($0) }
        )

        return CofDeckCard {
            VStack(alignment: .leading, spacing: 12) {
                Text("General")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(palette.ink)

                Toggle(isOn: binding) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Launch CofDeck at Login")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(palette.ink)
                        Text(settings.launchAtLoginMessage ?? "Starts quietly in the menu bar when you sign in to macOS.")
                            .font(.system(size: 12))
                            .foregroundStyle(palette.muted)
                    }
                }
                .toggleStyle(.switch)
                .tint(palette.caramel)
            }
        }
    }

    // MARK: - AI Quota Sources

    private func quotaSourcesCard(palette: CofDeckPalette) -> some View {
        let binding = Binding<Bool>(
            get: { settings.codexBarEnabled },
            set: { coordinator.setCodexBarEnabled($0) }
        )

        return CofDeckCard {
            VStack(alignment: .leading, spacing: 12) {
                Text("AI Quota Sources")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(palette.ink)

                Toggle(isOn: binding) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Enable CodexBar CLI Integration")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(palette.ink)
                        Text("Reads local quota windows for Claude, Gemini, and Antigravity via CodexBar CLI alongside Codex.")
                            .font(.system(size: 12))
                            .foregroundStyle(palette.muted)
                    }
                }
                .toggleStyle(.switch)
                .tint(palette.caramel)
            }
        }
    }

    // MARK: - Storage & Security

    private func storageAndSecurityCard(palette: CofDeckPalette) -> some View {
        CofDeckCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Storage & Security")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(palette.ink)
                    Spacer()
                    CofDeckPill(text: "Zero-Waste Idle", tint: palette.sage, dot: true)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("Local Storage Directory")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(palette.muted)
                    Text(settings.storageDirectoryPath)
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(palette.ink)
                        .textSelection(.enabled)
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(palette.well)
                        )
                }

                Divider().overlay(palette.line)

                HStack {
                    Text("TLS Identity")
                        .font(.system(size: 12.5))
                        .foregroundStyle(palette.muted)
                    Spacer()
                    Text(settings.tlsIdentityStatus)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(palette.ink)
                }

                Divider().overlay(palette.line)

                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "leaf.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(palette.sage)
                        .padding(.top, 2)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Zero-Waste Idle Mode")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(palette.ink)
                        Text("When the Companion Window and popover are closed and no Android phone is connected, CofDeck pauses all telemetry and quota polling to stay near 0% CPU.")
                            .font(.system(size: 12))
                            .foregroundStyle(palette.muted)
                    }
                }
            }
        }
    }
}
