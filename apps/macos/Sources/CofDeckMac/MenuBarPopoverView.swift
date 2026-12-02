import CofDeckCore
import SwiftUI

struct MenuBarPopoverView: View {
    @Environment(\.colorScheme) private var colorScheme

    let coordinator: CofDeckCoordinator
    @ObservedObject var connection: ConnectionStore
    @ObservedObject var telemetry: TelemetryStore

    let onOpenWindow: () -> Void
    let onPairPhone: () -> Void
    let onQuit: () -> Void

    init(
        coordinator: CofDeckCoordinator,
        onOpenWindow: @escaping () -> Void,
        onPairPhone: @escaping () -> Void,
        onQuit: @escaping () -> Void
    ) {
        self.coordinator = coordinator
        self._connection = ObservedObject(wrappedValue: coordinator.connection)
        self._telemetry = ObservedObject(wrappedValue: coordinator.telemetry)
        self.onOpenWindow = onOpenWindow
        self.onPairPhone = onPairPhone
        self.onQuit = onQuit
    }

    var body: some View {
        let palette = CofDeckPalette.resolve(colorScheme)

        VStack(alignment: .leading, spacing: 12) {
            headerSection(palette: palette)
            healthStrip(palette: palette)
            quotasSection(palette: palette)
            footerSection(palette: palette)
        }
        .padding(14)
        .frame(width: 320)
        .background(palette.canvas)
    }

    // MARK: - Header

    private func headerSection(palette: CofDeckPalette) -> some View {
        HStack(spacing: 10) {
            KofiAvatarView(size: 32)

            VStack(alignment: .leading, spacing: 1) {
                Text("CofDeck")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(palette.ink)
                if connection.isServerRunning {
                    Text("\(connection.localHostAddress):\(connection.serverPort)")
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(palette.muted)
                        .lineLimit(1)
                } else {
                    Text(connection.lastError ?? "Starting gateway…")
                        .font(.system(size: 10.5))
                        .foregroundStyle(palette.terracotta)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 4)

            CofDeckPill(
                text: connection.connectedClientCount > 0 ? "Connected" : "Ready",
                tint: connection.connectedClientCount > 0 ? palette.sage : palette.muted,
                dot: true
            )

            Button {
                coordinator.refreshNow()
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(palette.muted)
                    .frame(width: 26, height: 26)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(palette.well)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .stroke(palette.line, lineWidth: 1)
                    )
            }
            .buttonStyle(.plain)
            .help("Refresh metrics and quotas")
            .disabled(telemetry.isRefreshingQuotas)
            .opacity(telemetry.isRefreshingQuotas ? 0.5 : 1)
        }
    }

    // MARK: - Mac Health Strip

    private func healthStrip(palette: CofDeckPalette) -> some View {
        let snap = telemetry.systemSnapshot
        let cpuValue = snap.map { String(format: "%.0f%%", $0.cpuLoadPercent) } ?? "—"
        let ramValue: String = snap.map {
            "\(CofDeckFormatters.bytesToGB($0.memoryUsedBytes))/\(CofDeckFormatters.bytesToGB($0.memoryTotalBytes))G"
        } ?? "—"
        let netValue: String = {
            guard let snap else { return "—" }
            let down = CofDeckFormatters.compactRate(snap.networkDownBytesPerSec)
            let up = CofDeckFormatters.compactRate(snap.networkUpBytesPerSec)
            if down == "—" && up == "—" { return "—" }
            return "\(down)/\(up)"
        }()
        let batteryValue: String = {
            guard let pct = snap?.batteryPercent else { return "AC" }
            let bolt = (snap?.isCharging == true) ? "⚡" : ""
            return String(format: "%.0f%%%@", pct, bolt)
        }()

        return CofDeckCard(padding: 10) {
            HStack(spacing: 0) {
                miniMetric(title: "CPU", value: cpuValue, palette: palette)
                divider(palette: palette)
                miniMetric(title: "RAM", value: ramValue, palette: palette)
                divider(palette: palette)
                miniMetric(title: "NET ↓/↑", value: netValue, palette: palette)
                divider(palette: palette)
                miniMetric(title: "BAT", value: batteryValue, palette: palette)
            }
        }
    }

    private func miniMetric(title: String, value: String, palette: CofDeckPalette) -> some View {
        VStack(spacing: 2) {
            Text(title)
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(palette.muted)
            Text(value)
                .font(.system(size: 11.5, weight: .bold, design: .rounded))
                .foregroundStyle(palette.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity)
    }

    private func divider(palette: CofDeckPalette) -> some View {
        Rectangle()
            .fill(palette.line)
            .frame(width: 1, height: 22)
    }

    // MARK: - AI Quotas

    private func quotasSection(palette: CofDeckPalette) -> some View {
        let providers = orderedProviders()

        return CofDeckCard(padding: 12) {
            VStack(alignment: .leading, spacing: 9) {
                HStack {
                    Text("AI QUOTAS")
                        .font(.system(size: 10, weight: .bold))
                        .tracking(0.6)
                        .foregroundStyle(palette.muted)
                    Spacer()
                    if telemetry.isRefreshingQuotas {
                        Text("Updating…")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(palette.caramel)
                    } else if let updatedAt = telemetry.lastQuotaRefreshAt {
                        Text(CofDeckFormatters.relativeTime(updatedAt))
                            .font(.system(size: 10))
                            .foregroundStyle(palette.muted)
                    }
                }

                ForEach(providers, id: \.providerID) { obs in
                    quotaRow(obs, palette: palette)
                }
            }
        }
    }

    private func orderedProviders() -> [ProviderObservation] {
        if !telemetry.providerObservations.isEmpty {
            return telemetry.providerObservations
        }
        let now = Date()
        return ["openai", "claude", "gemini", "antigravity"].compactMap { id in
            try? ProviderObservation(
                providerID: id,
                productID: "placeholder",
                sourceKind: .supportedCLI,
                status: .unavailable,
                observedAt: now,
                safeErrorCode: "NOT_YET_OBSERVED"
            )
        }
    }

    private func quotaRow(_ obs: ProviderObservation, palette: CofDeckPalette) -> some View {
        let name = CofDeckFormatters.providerDisplayName(obs.providerID)
        let primaryWindow = obs.windows.first
        let remaining = primaryWindow.flatMap { CofDeckFormatters.remainingPercent(for: $0) }

        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(name)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(palette.ink)
                Spacer()
                if obs.status == .available, let remaining {
                    Text("\(Int(remaining.rounded()))% left")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(palette.quotaColor(remainingPercent: remaining))
                } else {
                    Text(CofDeckFormatters.statusLabel(for: obs))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(palette.muted)
                }
            }

            if obs.status == .available, let remaining {
                CofDeckProgressBar(
                    progress: remaining / 100.0,
                    tint: palette.quotaColor(remainingPercent: remaining),
                    height: 5
                )
            } else {
                CofDeckProgressBar(
                    progress: 0,
                    tint: palette.muted,
                    height: 5
                )
            }
        }
    }

    // MARK: - Footer

    private func footerSection(palette: CofDeckPalette) -> some View {
        HStack(spacing: 8) {
            Button(action: onPairPhone) {
                Label("Pair Phone", systemImage: "iphone.radiowaves.left.and.right")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(CofDeckPrimaryButtonStyle(compact: true))

            Button(action: onOpenWindow) {
                Text("Open Window")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(CofDeckSecondaryButtonStyle(compact: true))
            .keyboardShortcut("o", modifiers: .command)

            Button(action: onQuit) {
                Image(systemName: "power")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(palette.muted)
                    .frame(width: 28, height: 28)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(palette.well)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .stroke(palette.line, lineWidth: 1)
                    )
            }
            .buttonStyle(.plain)
            .keyboardShortcut("q", modifiers: .command)
            .help("Quit CofDeck (⌘Q)")
        }
    }
}
