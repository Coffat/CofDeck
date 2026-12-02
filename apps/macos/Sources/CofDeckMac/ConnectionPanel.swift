import CofDeckCore
import SwiftUI

struct ConnectionPanel: View {
    @Environment(\.colorScheme) private var colorScheme

    let coordinator: CofDeckCoordinator
    @ObservedObject var connection: ConnectionStore

    @State private var copiedFingerprint: Bool = false

    init(coordinator: CofDeckCoordinator) {
        self.coordinator = coordinator
        self._connection = ObservedObject(wrappedValue: coordinator.connection)
    }

    var body: some View {
        let palette = CofDeckPalette.resolve(colorScheme)

        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                headerRow(palette: palette)
                gatewayCard(palette: palette)
                pairingPinCard(palette: palette)
                trustedDevicesCard(palette: palette)
            }
            .padding(24)
        }
        .background(palette.canvas)
    }

    // MARK: - Header

    private func headerRow(palette: CofDeckPalette) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text("Connection & Pairing")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(palette.ink)
                Text("Local-only encrypted LAN gateway for your Android deck")
                    .font(.system(size: 12.5))
                    .foregroundStyle(palette.muted)
            }
            Spacer()
            CofDeckPill(
                text: connection.connectedClientCount > 0
                    ? "\(connection.connectedClientCount) Connected"
                    : (connection.isServerRunning ? "Listening" : "Offline"),
                tint: connection.connectedClientCount > 0
                    ? palette.sage
                    : (connection.isServerRunning ? palette.caramel : palette.terracotta),
                dot: true
            )
        }
    }

    // MARK: - LAN Gateway Card

    private func gatewayCard(palette: CofDeckPalette) -> some View {
        CofDeckCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label("LAN Gateway", systemImage: "wifi.router")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(palette.ink)
                    Spacer()
                    if let status = connection.statusMessage {
                        Text(status)
                            .font(.system(size: 11.5))
                            .foregroundStyle(palette.muted)
                    }
                }

                if let error = connection.lastError {
                    Text(error)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(palette.terracotta)
                }

                Divider().overlay(palette.line)

                infoRow(label: "Server Name", value: connection.serverName, monospaced: false, palette: palette)
                infoRow(
                    label: "LAN Address",
                    value: "\(connection.localHostAddress.isEmpty ? "127.0.0.1" : connection.localHostAddress):\(connection.serverPort)",
                    monospaced: true,
                    palette: palette
                )

                HStack(alignment: .center, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("TLS SHA-256 Fingerprint")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(palette.muted)
                        Text(connection.tlsFingerprint.isEmpty ? "—" : connection.tlsFingerprint)
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(palette.ink)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .textSelection(.enabled)
                    }
                    Spacer()
                    Button {
                        coordinator.copyToPasteboard(connection.tlsFingerprint)
                        copiedFingerprint = true
                        Task {
                            try? await Task.sleep(nanoseconds: 1_500_000_000)
                            copiedFingerprint = false
                        }
                    } label: {
                        Label(copiedFingerprint ? "Copied" : "Copy", systemImage: copiedFingerprint ? "checkmark" : "doc.on.doc")
                    }
                    .buttonStyle(CofDeckSecondaryButtonStyle(compact: true))
                    .disabled(connection.tlsFingerprint.isEmpty)
                }
            }
        }
    }

    private func infoRow(label: String, value: String, monospaced: Bool, palette: CofDeckPalette) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 12.5))
                .foregroundStyle(palette.muted)
            Spacer()
            Text(value)
                .font(monospaced ? .system(size: 12.5, weight: .semibold, design: .monospaced) : .system(size: 12.5, weight: .semibold))
                .foregroundStyle(palette.ink)
                .textSelection(.enabled)
        }
    }

    // MARK: - 6-Digit Pairing PIN Card (Zero QR Code)

    private func pairingPinCard(palette: CofDeckPalette) -> some View {
        CofDeckCard {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Pair Android Device")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(palette.ink)
                        Text("Open CofDeck on Android, select this Mac via Bonjour, and enter the 6-digit PIN.")
                            .font(.system(size: 12))
                            .foregroundStyle(palette.muted)
                    }
                    Spacer(minLength: 12)

                    if connection.activePairingPIN != nil {
                        Button("Stop Pairing") {
                            coordinator.stopPairing()
                        }
                        .buttonStyle(CofDeckSecondaryButtonStyle(destructive: true))
                    } else {
                        Button {
                            coordinator.startPairing()
                        } label: {
                            Label("Start Pairing", systemImage: "key.fill")
                        }
                        .buttonStyle(CofDeckPrimaryButtonStyle())
                    }
                }

                if let pin = connection.activePairingPIN, let expiresAt = connection.activePairingExpiresAt {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        let remaining = max(0, expiresAt.timeIntervalSince(context.date))
                        let progress = min(1.0, max(0.0, remaining / 120.0))

                        VStack(spacing: 10) {
                            Text(CofDeckFormatters.formattedPIN(pin))
                                .font(.system(size: 38, weight: .bold, design: .monospaced))
                                .tracking(4)
                                .foregroundStyle(palette.caramel)
                                .textSelection(.enabled)

                            CofDeckProgressBar(
                                progress: progress,
                                tint: remaining < 20 ? palette.terracotta : palette.caramel,
                                height: 6
                            )

                            HStack {
                                Text("Expires in \(Int(remaining.rounded(.up)))s")
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundStyle(palette.muted)
                                Spacer()
                                Text("One-time 120s PIN")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(palette.muted)
                            }
                        }
                        .padding(16)
                        .frame(maxWidth: .infinity)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(palette.well)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(palette.caramel.opacity(0.35), lineWidth: 1)
                        )
                    }
                }
            }
        }
    }

    // MARK: - Trusted Devices Card

    private func trustedDevicesCard(palette: CofDeckPalette) -> some View {
        let activeDevices = connection.pairedDevices.filter { !$0.revoked }

        return CofDeckCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Trusted Devices")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(palette.ink)
                    Spacer()
                    if !activeDevices.isEmpty {
                        Button("Revoke All") {
                            coordinator.revokeAllDevices()
                        }
                        .buttonStyle(CofDeckSecondaryButtonStyle(compact: true, destructive: true))
                    }
                }

                if activeDevices.isEmpty {
                    HStack(spacing: 10) {
                        Image(systemName: "iphone.slash")
                            .font(.system(size: 18))
                            .foregroundStyle(palette.muted)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("No paired devices")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(palette.ink)
                            Text("Start pairing above to authorize an Android phone on your local Wi-Fi.")
                                .font(.system(size: 12))
                                .foregroundStyle(palette.muted)
                        }
                    }
                    .padding(.vertical, 6)
                } else {
                    VStack(spacing: 8) {
                        ForEach(activeDevices, id: \.deviceID) { device in
                            HStack(spacing: 12) {
                                Image(systemName: "iphone")
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundStyle(palette.caramel)
                                    .frame(width: 28, height: 28)
                                    .background(
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .fill(palette.well)
                                    )

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(device.deviceName)
                                        .font(.system(size: 13.5, weight: .semibold))
                                        .foregroundStyle(palette.ink)
                                    Text("Last seen \(CofDeckFormatters.relativeTime(device.lastSeenAt)) · \(device.deviceID.prefix(8))…")
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(palette.muted)
                                }

                                Spacer()

                                Button("Revoke") {
                                    coordinator.revokeDevice(id: device.deviceID)
                                }
                                .buttonStyle(CofDeckSecondaryButtonStyle(compact: true, destructive: true))
                            }
                            .padding(10)
                            .background(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(palette.well.opacity(0.6))
                            )
                        }
                    }
                }
            }
        }
    }
}
