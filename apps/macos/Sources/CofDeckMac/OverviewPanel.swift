import CofDeckCore
import SwiftUI

struct OverviewPanel: View {
    @Environment(\.colorScheme) private var colorScheme

    let coordinator: CofDeckCoordinator
    @ObservedObject var telemetry: TelemetryStore

    init(coordinator: CofDeckCoordinator) {
        self.coordinator = coordinator
        self._telemetry = ObservedObject(wrappedValue: coordinator.telemetry)
    }

    var body: some View {
        let palette = CofDeckPalette.resolve(colorScheme)

        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                headerRow(palette: palette)
                systemHealthSection(palette: palette)
                quotasSection(palette: palette)
                agentSessionsSection(palette: palette)
            }
            .padding(24)
        }
        .background(palette.canvas)
    }

    // MARK: - Header

    private func headerRow(palette: CofDeckPalette) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Overview")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(palette.ink)
                if let snap = telemetry.systemSnapshot {
                    Text("\(snap.hostName) · Updated \(CofDeckFormatters.relativeTime(snap.observedAt))")
                        .font(.system(size: 12.5))
                        .foregroundStyle(palette.muted)
                } else {
                    Text("Live Mac telemetry, AI quotas, and coding sessions")
                        .font(.system(size: 12.5))
                        .foregroundStyle(palette.muted)
                }
            }

            Spacer()

            Button {
                coordinator.refreshNow()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 12, weight: .semibold))
                    Text(telemetry.isRefreshingQuotas ? "Refreshing…" : "Refresh")
                }
            }
            .buttonStyle(CofDeckSecondaryButtonStyle(compact: true))
            .disabled(telemetry.isRefreshingQuotas)
        }
    }

    // MARK: - Mac System Health (5 Metric Cards)

    private func systemHealthSection(palette: CofDeckPalette) -> some View {
        let snap = telemetry.systemSnapshot
        let columns = [
            GridItem(.adaptive(minimum: 150, maximum: 260), spacing: 12)
        ]

        return VStack(alignment: .leading, spacing: 10) {
            sectionTitle("MAC SYSTEM HEALTH", palette: palette)

            LazyVGrid(columns: columns, spacing: 12) {
                // 1. CPU
                let cpuPct = snap?.cpuLoadPercent ?? 0
                metricCard(
                    icon: "cpu",
                    title: "CPU Load",
                    value: snap.map { String(format: "%.0f%%", $0.cpuLoadPercent) } ?? "—",
                    subtitle: cpuPct > 80 ? "High utilization" : "Normal load",
                    progress: snap != nil ? cpuPct / 100.0 : nil,
                    tint: cpuPct > 80 ? palette.terracotta : (cpuPct > 55 ? palette.amber : palette.sage),
                    palette: palette
                )

                // 2. Memory
                let memRatio: Double? = snap.flatMap { s in
                    guard s.memoryTotalBytes > 0 else { return nil }
                    return Double(s.memoryUsedBytes) / Double(s.memoryTotalBytes)
                }
                metricCard(
                    icon: "memorychip",
                    title: "Memory",
                    value: snap.map { "\(CofDeckFormatters.bytesToGB($0.memoryUsedBytes)) GB" } ?? "—",
                    subtitle: snap.map { "of \(CofDeckFormatters.bytesToGB($0.memoryTotalBytes)) GB total" } ?? "Sampling…",
                    progress: memRatio,
                    tint: (memRatio ?? 0) > 0.85 ? palette.terracotta : palette.caramel,
                    palette: palette
                )

                // 3. Network ↓ / ↑
                let netDown = CofDeckFormatters.rateWithUnit(snap?.networkDownBytesPerSec)
                let netUp = CofDeckFormatters.rateWithUnit(snap?.networkUpBytesPerSec)
                CofDeckCard(padding: 14) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 6) {
                            Image(systemName: "network")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(palette.caramel)
                            Text("Network")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(palette.muted)
                        }
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 5) {
                                Text("↓")
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundStyle(palette.sage)
                                Text(netDown)
                                    .font(.system(size: 14, weight: .bold, design: .rounded))
                                    .foregroundStyle(palette.ink)
                                    .lineLimit(1)
                            }
                            HStack(spacing: 5) {
                                Text("↑")
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundStyle(palette.caramel)
                                Text(netUp)
                                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                                    .foregroundStyle(palette.muted)
                                    .lineLimit(1)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                // 4. Battery
                let batPct = snap?.batteryPercent
                let charging = snap?.isCharging == true
                metricCard(
                    icon: charging ? "battery.100.bolt" : "battery.75",
                    title: "Battery",
                    value: batPct.map { String(format: "%.0f%%", $0) } ?? "AC Power",
                    subtitle: batPct != nil ? (charging ? "Charging" : "On battery") : "Desktop / plugged in",
                    progress: batPct.map { $0 / 100.0 },
                    tint: (batPct ?? 100) < 20 ? palette.terracotta : palette.sage,
                    palette: palette
                )

                // 5. Thermal State
                let thermal = snap?.thermalState ?? .nominal
                let thermalTint: Color = {
                    switch thermal {
                    case .nominal: return palette.sage
                    case .fair: return palette.amber
                    case .serious, .critical: return palette.terracotta
                    }
                }()
                metricCard(
                    icon: "thermometer.medium",
                    title: "Thermal",
                    value: snap != nil ? CofDeckFormatters.thermalLabel(thermal) : "—",
                    subtitle: thermal == .nominal ? "Cool & quiet" : "Elevated temperature",
                    progress: nil,
                    tint: thermalTint,
                    palette: palette
                )
            }
        }
    }

    private func metricCard(
        icon: String,
        title: String,
        value: String,
        subtitle: String,
        progress: Double?,
        tint: Color,
        palette: CofDeckPalette
    ) -> some View {
        CofDeckCard(padding: 14) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: icon)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(tint)
                    Text(title)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(palette.muted)
                }

                Text(value)
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                    .foregroundStyle(palette.ink)
                    .lineLimit(1)

                if let progress {
                    CofDeckProgressBar(progress: progress, tint: tint, height: 5)
                }

                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(palette.muted)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - AI Quotas

    private func quotasSection(palette: CofDeckPalette) -> some View {
        let providers = telemetry.providerObservations
        let columns = [
            GridItem(.flexible(), spacing: 12),
            GridItem(.flexible(), spacing: 12),
        ]

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                sectionTitle("AI QUOTAS", palette: palette)
                Spacer()
                if let last = telemetry.lastQuotaRefreshAt {
                    Text("Checked \(CofDeckFormatters.relativeTime(last))")
                        .font(.system(size: 11.5))
                        .foregroundStyle(palette.muted)
                }
            }

            if providers.isEmpty {
                CofDeckCard {
                    HStack(spacing: 10) {
                        ProgressView()
                            .controlSize(.small)
                        Text("Loading provider quota observations…")
                            .font(.system(size: 13))
                            .foregroundStyle(palette.muted)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(providers, id: \.providerID) { obs in
                        providerCard(obs, palette: palette)
                    }
                }
            }
        }
    }

    private func providerCard(_ obs: ProviderObservation, palette: CofDeckPalette) -> some View {
        let name = CofDeckFormatters.providerDisplayName(obs.providerID)
        let primary = obs.windows.first
        let secondary = obs.windows.dropFirst().first
        let primaryRemaining = primary.flatMap { CofDeckFormatters.remainingPercent(for: $0) }
        let isStale = obs.isStale(at: Date())

        let pillText: String = {
            if obs.status == .available {
                return isStale ? "Stale" : "Live"
            }
            return CofDeckFormatters.statusLabel(for: obs)
        }()
        let pillTint: Color = {
            if obs.status == .available {
                return isStale ? palette.amber : palette.sage
            }
            if obs.status == .authenticationRequired || obs.status == .rateLimited {
                return palette.amber
            }
            return palette.muted
        }()

        return CofDeckCard(padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .center) {
                    Text(name)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(palette.ink)
                    Spacer()
                    CofDeckPill(text: pillText, tint: pillTint, dot: obs.status == .available)
                }

                if obs.status == .available, let primary, let remaining = primaryRemaining {
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(alignment: .firstTextBaseline) {
                            Text("\(Int(remaining.rounded()))% remaining")
                                .font(.system(size: 18, weight: .bold, design: .rounded))
                                .foregroundStyle(palette.ink)
                            Spacer()
                            if let reset = CofDeckFormatters.countdownString(until: primary.resetsAt) {
                                Text("Resets in \(reset)")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(palette.muted)
                            }
                        }

                        CofDeckProgressBar(
                            progress: remaining / 100.0,
                            tint: palette.quotaColor(remainingPercent: remaining),
                            height: 6
                        )

                        Text(primary.label)
                            .font(.system(size: 11))
                            .foregroundStyle(palette.muted)
                    }

                    if let secondary, let secRemaining = CofDeckFormatters.remainingPercent(for: secondary) {
                        Divider().overlay(palette.line)
                        HStack(spacing: 8) {
                            Text(secondary.label)
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(palette.muted)
                                .lineLimit(1)
                            Spacer()
                            Text("\(Int(secRemaining.rounded()))% left")
                                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                                .foregroundStyle(palette.quotaColor(remainingPercent: secRemaining))
                            if let reset = CofDeckFormatters.countdownString(until: secondary.resetsAt) {
                                Text("· \(reset)")
                                    .font(.system(size: 11))
                                    .foregroundStyle(palette.muted)
                            }
                        }
                    }
                } else {
                    Text(unavailableHint(for: obs))
                        .font(.system(size: 12))
                        .foregroundStyle(palette.muted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                HStack {
                    Text(sourceLabel(obs.sourceKind))
                        .font(.system(size: 10.5))
                        .foregroundStyle(palette.muted)
                    Spacer()
                    Text(CofDeckFormatters.relativeTime(obs.observedAt))
                        .font(.system(size: 10.5))
                        .foregroundStyle(palette.muted)
                }
            }
        }
    }

    private func unavailableHint(for obs: ProviderObservation) -> String {
        switch obs.status {
        case .unsupported:
            return "Disabled in Settings (CodexBar CLI integration)."
        case .authenticationRequired:
            return "Sign in via local CLI to read quota windows."
        case .unavailable:
            if obs.safeErrorCode == "NOT_YET_OBSERVED" {
                return "Waiting for first observation…"
            }
            return "Local CLI source not detected or not signed in."
        case .rateLimited:
            return "Temporarily rate limited by provider."
        case .error:
            return obs.safeErrorCode.map { "Source error (\($0))" } ?? "Could not read quota."
        default:
            return "No quota windows returned."
        }
    }

    private func sourceLabel(_ kind: ObservationSourceKind) -> String {
        switch kind {
        case .officialAPI: return "Official API"
        case .supportedCLI: return "Supported CLI"
        case .localSupportedInterface: return "Local Interface"
        case .manual: return "Manual"
        }
    }

    // MARK: - Agent Sessions

    private func agentSessionsSection(palette: CofDeckPalette) -> some View {
        let sessions = telemetry.agentSessions

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                sectionTitle("AGENT SESSIONS", palette: palette)
                Spacer()
                Text("Drives Kofi mascot state on Android")
                    .font(.system(size: 11.5))
                    .foregroundStyle(palette.muted)
            }

            if sessions.isEmpty {
                CofDeckCard(padding: 16) {
                    HStack(spacing: 12) {
                        KofiAvatarView(size: 36)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Kofi is resting")
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(palette.ink)
                            Text("No active Codex or Claude Code sessions detected right now.")
                                .font(.system(size: 12))
                                .foregroundStyle(palette.muted)
                        }
                        Spacer()
                        CofDeckPill(text: "Idle", tint: palette.muted)
                    }
                }
            } else {
                VStack(spacing: 8) {
                    ForEach(sessions, id: \.sessionID) { session in
                        sessionCard(session, palette: palette)
                    }
                }
            }
        }
    }

    private func sessionCard(_ session: AgentSessionObservation, palette: CofDeckPalette) -> some View {
        let (label, tint): (String, Color) = {
            switch session.state {
            case .working: return ("Working", palette.sage)
            case .waiting: return ("Waiting", palette.amber)
            case .completed: return ("Done", palette.caramel)
            case .failed: return ("Failed", palette.terracotta)
            case .unknown: return ("Active", palette.muted)
            }
        }()

        return CofDeckCard(padding: 12) {
            HStack(spacing: 12) {
                Circle()
                    .fill(tint)
                    .frame(width: 8, height: 8)

                VStack(alignment: .leading, spacing: 2) {
                    Text(session.projectLabel ?? CofDeckFormatters.providerDisplayName(session.providerID))
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(palette.ink)
                        .lineLimit(1)
                    Text("\(CofDeckFormatters.providerDisplayName(session.providerID)) · Updated \(CofDeckFormatters.relativeTime(session.updatedAt))")
                        .font(.system(size: 11.5))
                        .foregroundStyle(palette.muted)
                }

                Spacer()

                CofDeckPill(text: label, tint: tint)
            }
        }
    }

    private func sectionTitle(_ text: String, palette: CofDeckPalette) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .bold))
            .tracking(0.8)
            .foregroundStyle(palette.muted)
    }
}
