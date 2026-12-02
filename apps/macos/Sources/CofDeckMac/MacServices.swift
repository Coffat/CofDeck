import AppKit
import CofDeckCore
import Foundation
import Network
import ServiceManagement

// MARK: - Internal Thread-Safe Caches

/// Thread-safe snapshot cache queried by `GatewayMessageRouter.awarenessProvider`.
actor AwarenessSnapshotCache {
    private var codexObservation: ProviderObservation?
    private var codexBarEnabled: Bool = true
    private var codexBarObservations: [String: ProviderObservation] = [:]
    private var agentSessions: [AgentSessionObservation] = []

    func updateCodexObservation(_ observation: ProviderObservation?) {
        self.codexObservation = observation
    }

    func setCodexBarEnabled(_ enabled: Bool) {
        self.codexBarEnabled = enabled
    }

    func updateCodexBarObservation(_ observation: ProviderObservation?, for providerID: String) {
        if let observation {
            codexBarObservations[providerID] = observation
        } else {
            codexBarObservations.removeValue(forKey: providerID)
        }
    }

    func updateAgentSessions(_ sessions: [AgentSessionObservation]) {
        self.agentSessions = sessions
    }

    func snapshot(at now: Date) -> ([ProviderObservation], [AgentSessionObservation]) {
        (orderedProviders(at: now), agentSessions)
    }

    func orderedProviders(at now: Date) -> [ProviderObservation] {
        var providers: [ProviderObservation] = []
        if let codexObservation {
            providers.append(codexObservation)
        } else if let unavailable = try? ProviderObservation(
            providerID: "openai",
            productID: "codex-app-server-rate-limits",
            sourceKind: .supportedCLI,
            status: .unavailable,
            observedAt: now,
            safeErrorCode: "NOT_YET_OBSERVED"
        ) {
            providers.append(unavailable)
        }

        for providerID in ["claude", "gemini", "antigravity"] {
            if codexBarEnabled {
                if let obs = codexBarObservations[providerID] {
                    providers.append(obs)
                } else if let pending = try? ProviderObservation(
                    providerID: providerID,
                    productID: CodexBarAdapter.defaultProductID,
                    sourceKind: .supportedCLI,
                    status: .unavailable,
                    observedAt: now,
                    safeErrorCode: "NOT_YET_OBSERVED"
                ) {
                    providers.append(pending)
                }
            } else if let disabled = try? ProviderObservation(
                providerID: providerID,
                productID: CodexBarAdapter.defaultProductID,
                sourceKind: .supportedCLI,
                status: .unsupported,
                observedAt: now
            ) {
                providers.append(disabled)
            }
        }

        return providers
    }
}

/// Thread-safe cache for installed Mac app metadata (icons are encoded lazily on demand).
actor InstalledAppsMetadataCache {
    private var entries: [MacAppCatalogEntry] = []
    private var byBundleID: [String: MacAppCatalogEntry] = [:]
    private var hasScanned: Bool = false

    func update(_ entries: [MacAppCatalogEntry]) {
        self.entries = entries
        self.byBundleID = Dictionary(uniqueKeysWithValues: entries.map { ($0.bundleID, $0) })
        self.hasScanned = true
    }

    func catalog() -> [MacAppCatalogEntry] {
        entries
    }

    func entry(for bundleID: String) -> MacAppCatalogEntry? {
        byBundleID[bundleID]
    }

    func needsInitialScan() -> Bool {
        !hasScanned
    }
}

/// Thread-safe snapshot cache preventing double-capture of delta network throughput metrics.
actor SystemSnapshotCache {
    private var latest: SystemSnapshot?

    func update(_ snapshot: SystemSnapshot) {
        self.latest = snapshot
    }

    func getOrCapture(at now: Date) -> SystemSnapshot {
        if let latest, abs(now.timeIntervalSince(latest.observedAt)) < 1.0 {
            return latest
        }
        let captured = SystemMonitor.capture(at: now)
        self.latest = captured
        return captured
    }
}

/// Lock-guarded box for cancelling `Task` handles safely from `nonisolated deinit` in Swift 6.
private final class CancellableTaskBox: @unchecked Sendable {
    private let lock = NSLock()
    private var task: Task<Void, Never>?

    var isRunning: Bool {
        lock.lock()
        defer { lock.unlock() }
        return task != nil
    }

    func replace(with newTask: Task<Void, Never>?) {
        lock.lock()
        let previous = task
        task = newTask
        lock.unlock()
        previous?.cancel()
    }

    func cancel() {
        replace(with: nil)
    }
}

/// Lock-guarded box for removing `NSWorkspace` notification observers safely from `nonisolated deinit`.
private final class WorkspaceObserverBox: @unchecked Sendable {
    private let lock = NSLock()
    private var token: NSObjectProtocol?

    func set(_ newToken: NSObjectProtocol?) {
        lock.lock()
        let previous = token
        token = newToken
        lock.unlock()
        if let previous {
            NSWorkspace.shared.notificationCenter.removeObserver(previous)
        }
    }

    func invalidate() {
        set(nil)
    }
}

/// Lock-guarded box for cancelling `NWPathMonitor` safely from `nonisolated deinit`.
private final class NetworkPathMonitorBox: @unchecked Sendable {
    private let lock = NSLock()
    private var monitor: NWPathMonitor?

    func replace(with newMonitor: NWPathMonitor?) {
        lock.lock()
        let previous = monitor
        monitor = newMonitor
        lock.unlock()
        previous?.cancel()
    }

    func cancel() {
        replace(with: nil)
    }
}

// MARK: - Payload Diff Fingerprints

private struct SystemBroadcastFingerprint: Equatable {
    let hostName: String
    let cpuTenths: Int
    let memoryUsedMB: UInt64
    let memoryTotalBytes: UInt64
    let batteryTenths: Int?
    let isCharging: Bool?
    let thermalState: SystemThermalState
    let netDownKBps: Int?
    let netUpKBps: Int?

    init(_ snapshot: SystemSnapshot) {
        self.hostName = snapshot.hostName
        self.cpuTenths = Int((snapshot.cpuLoadPercent * 10.0).rounded())
        self.memoryUsedMB = snapshot.memoryUsedBytes / (1024 * 1024)
        self.memoryTotalBytes = snapshot.memoryTotalBytes
        self.batteryTenths = snapshot.batteryPercent.map { Int(($0 * 10.0).rounded()) }
        self.isCharging = snapshot.isCharging
        self.thermalState = snapshot.thermalState
        self.netDownKBps = snapshot.networkDownBytesPerSec.map { Int(($0 / 1024.0).rounded()) }
        self.netUpKBps = snapshot.networkUpBytesPerSec.map { Int(($0 / 1024.0).rounded()) }
    }
}

private struct ProviderBroadcastFingerprint: Equatable {
    let providerID: String
    let productID: String
    let status: ProviderObservationStatus
    let safeErrorCode: String?
    let windows: [QuotaWindow]

    init(_ obs: ProviderObservation) {
        self.providerID = obs.providerID
        self.productID = obs.productID
        self.status = obs.status
        self.safeErrorCode = obs.safeErrorCode
        self.windows = obs.windows
    }
}

private struct AgentSessionBroadcastFingerprint: Equatable {
    let sessionID: String
    let providerID: String
    let state: AgentObservedState
    let projectLabel: String?
    let updatedAt: Date
    let confidence: AgentObservationConfidence
    let supportedControls: Set<AgentControl>

    init(_ session: AgentSessionObservation) {
        self.sessionID = session.sessionID
        self.providerID = session.providerID
        self.state = session.state
        self.projectLabel = session.projectLabel
        self.updatedAt = session.updatedAt
        self.confidence = session.confidence
        self.supportedControls = session.supportedControls
    }
}

// MARK: - Focused @MainActor Observable Stores

@MainActor
final class ConnectionStore: ObservableObject {
    @Published var isServerRunning: Bool = false
    @Published var serverPort: UInt16 = LANTransportServer.defaultPort
    @Published var localHostAddress: String = ""
    @Published var serverName: String = Host.current().localizedName ?? "CofDeck Mac"
    @Published var tlsFingerprint: String = ""
    @Published var connectedClientCount: Int = 0
    @Published var activePairingPIN: String?
    @Published var activePairingExpiresAt: Date?
    @Published var pairedDevices: [PairedDeviceRecord] = []
    @Published var statusMessage: String?
    @Published var lastError: String?
}

@MainActor
final class TelemetryStore: ObservableObject {
    @Published var systemSnapshot: SystemSnapshot?
    @Published var providerObservations: [ProviderObservation] = []
    @Published var agentSessions: [AgentSessionObservation] = []
    @Published var isRefreshingQuotas: Bool = false
    @Published var lastQuotaRefreshAt: Date?
}

@MainActor
final class DeckStore: ObservableObject {
    @Published var deckTiles: [DeckTileWire] = []
    @Published var installedApps: [MacAppCatalogEntry] = []
    @Published var isScanningApps: Bool = false
    @Published var fileBookmarks: [FileBookmarkEntry] = []
    @Published var lastSyncedAt: Date?
    @Published var syncMessage: String?
}

@MainActor
final class SettingsStore: ObservableObject {
    @Published var launchAtLoginEnabled: Bool = false
    @Published var launchAtLoginMessage: String?
    @Published var codexBarEnabled: Bool = true
    @Published var storageDirectoryPath: String = ""
    @Published var tlsIdentityStatus: String = "Initializing…"
}

// MARK: - CofDeckCoordinator

@MainActor
final class CofDeckCoordinator {
    private enum DefaultsKey {
        static let codexBarEnabled = "cofdeck.quota.codexBarEnabled"
    }

    private enum PollingConfig {
        static let systemIntervalSeconds: UInt64 = 3
        static let quotaIntervalSeconds: UInt64 = 60
        static let quotaWakeCooldownSeconds: TimeInterval = 15
    }

    // MARK: - Focused UI Stores
    let connection = ConnectionStore()
    let telemetry = TelemetryStore()
    let deck = DeckStore()
    let settings = SettingsStore()

    /// Hook invoked on `@MainActor` whenever authenticated client count changes (e.g. for menu bar badge).
    var onClientCountChange: ((Int) -> Void)?

    // MARK: - Visibility & Zero-Waste Active State
    private(set) var isWindowVisible: Bool = false
    private(set) var isPopoverVisible: Bool = false

    var isActive: Bool {
        isWindowVisible || isPopoverVisible || connection.connectedClientCount > 0
    }

    // MARK: - Storage Locations
    let appSupportDirectory: URL?
    let tlsIdentityURL: URL?

    // MARK: - Core Services
    private let awarenessCache = AwarenessSnapshotCache()
    private let systemSnapshotCache = SystemSnapshotCache()
    private let installedAppsCache = InstalledAppsMetadataCache()
    private let appsScanner = MacInstalledAppsScanner()

    private let codexSessionAdapter = CodexSessionAdapter(supportsOpenTerminal: true)
    private let claudeHookAdapter = ClaudeHookSessionAdapter()

    private var providerRegistry: ProviderAdapterRegistry?
    private var trustStore: DeviceTrustStore?
    private var bookmarkRegistry: PersistentFileBookmarkRegistry?
    private var deckConfigStore: DeckConfigStore?
    private var router: GatewayMessageRouter?
    private var server: LANTransportServer?

    // MARK: - Polling, Recovery & Diff State
    private let systemPollingTask = CancellableTaskBox()
    private let quotaPollingTask = CancellableTaskBox()
    private let pairingExpiryTask = CancellableTaskBox()
    private let serverRestartTask = CancellableTaskBox()
    private let wakeObserverBox = WorkspaceObserverBox()
    private let pathMonitorBox = NetworkPathMonitorBox()
    private var isShuttingDown: Bool = false
    private var consecutiveListenerRestarts: Int = 0

    private var lastBroadcastSystemFingerprint: SystemBroadcastFingerprint?
    private var lastBroadcastProviderFingerprints: [ProviderBroadcastFingerprint]?
    private var lastBroadcastSessionFingerprints: [AgentSessionBroadcastFingerprint]?

    // MARK: - Init / Deinit

    init() {
        let defaults = UserDefaults.standard
        let initialCodexBarEnabled = defaults.object(forKey: DefaultsKey.codexBarEnabled) as? Bool ?? true
        self.settings.codexBarEnabled = initialCodexBarEnabled

        let supportDir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("CofDeck", isDirectory: true)
        self.appSupportDirectory = supportDir
        self.tlsIdentityURL = supportDir?.appendingPathComponent("tls-identity.p12", isDirectory: false)
        self.settings.storageDirectoryPath = supportDir?.path ?? "Unavailable"

        configureServices(initialCodexBarEnabled: initialCodexBarEnabled)
        registerSystemLifecycleObservers()
        refreshLaunchAtLoginStatus()
    }

    deinit {
        serverRestartTask.cancel()
        systemPollingTask.cancel()
        quotaPollingTask.cancel()
        pairingExpiryTask.cancel()
        wakeObserverBox.invalidate()
        pathMonitorBox.cancel()
    }

    // MARK: - Service Bootstrap

    private func configureServices(initialCodexBarEnabled: Bool) {
        var adapters: [any ProviderUsageAdapter] = []
        if let codexAdapter = try? CodexAppServerAdapter() {
            adapters.append(codexAdapter)
        }
        for providerID in ["claude", "gemini", "antigravity"] {
            if let barAdapter = try? CodexBarAdapter(providerID: providerID) {
                adapters.append(barAdapter)
            }
        }
        let approvals: Set<ProviderSourceApproval> = Set([CodexAppServerAdapter.sourceApproval])
            .union(CodexBarAdapter.codexBarSourceApproval)
        providerRegistry = try? ProviderAdapterRegistry(
            adapters: adapters,
            approvals: approvals
        )

        let bookmarksURL = appSupportDirectory?.appendingPathComponent("file-bookmarks.json")
        let bookmarks = try? PersistentFileBookmarkRegistry(storageURL: bookmarksURL)
        self.bookmarkRegistry = bookmarks

        let deckURL = appSupportDirectory?.appendingPathComponent("deck-config.json")
        let deckStore = try? DeckConfigStore(storageURL: deckURL)
        self.deckConfigStore = deckStore

        let serverName = Host.current().localizedName ?? "CofDeck Mac"
        self.connection.serverName = serverName
        self.connection.localHostAddress = LANAddressResolver.primaryIPv4Address() ?? "127.0.0.1"

        let tlsManager = LocalTLSIdentityManager(storageURL: tlsIdentityURL, commonName: serverName)
        let loadedTLS: LocalTLSIdentity?
        do {
            loadedTLS = try tlsManager.loadOrCreateIdentity()
            self.settings.tlsIdentityStatus = "Active (TLS 1.2+ self-signed)"
        } catch {
            loadedTLS = nil
            self.settings.tlsIdentityStatus = "Unavailable (plaintext fallback)"
        }
        let fingerprint = loadedTLS?.fingerprintSha256 ?? DeviceTrustStore.defaultHostFingerprint()
        self.connection.tlsFingerprint = fingerprint

        let trustURL = appSupportDirectory?.appendingPathComponent("trusted-devices.json")
        if let store = try? DeviceTrustStore(storageURL: trustURL) {
            self.trustStore = store
            let executor = ActionExecutor(
                bookmarkResolver: bookmarks ?? InMemoryFileBookmarkRegistry()
            )
            let cache = self.awarenessCache
            let sysCache = self.systemSnapshotCache
            let appsCache = self.installedAppsCache
            let scanner = self.appsScanner

            let gatewayRouter = GatewayMessageRouter(
                trustStore: store,
                actionExecutor: executor,
                serverName: serverName,
                tlsFingerprintProvider: { fingerprint },
                systemSnapshotProvider: { now in await sysCache.getOrCapture(at: now) },
                awarenessProvider: { now in await cache.snapshot(at: now) },
                appsCatalogProvider: { [weak self] in
                    if await appsCache.needsInitialScan() {
                        let entries = await scanner.scanMetadata()
                        await appsCache.update(entries)
                        if let deckStore {
                            try? await deckStore.ensureSeeded(installedApps: entries)
                        }
                        let updatedTiles = await deckStore?.currentConfig().tiles
                        await MainActor.run { [weak self] in
                            self?.deck.installedApps = entries
                            if let updatedTiles {
                                self?.deck.deckTiles = updatedTiles
                            }
                        }
                        return entries
                    }
                    return await appsCache.catalog()
                },
                appIconProvider: { bundleID in
                    let entry = await appsCache.entry(for: bundleID)
                    return await scanner.encodeIconPayload(
                        for: bundleID,
                        appURL: entry?.appURL,
                        iconHash: entry?.iconHash
                    )
                },
                deckConfigProvider: { now in
                    if let deckStore {
                        return await deckStore.currentConfig()
                    }
                    return DeckConfigPayload(updatedAt: now, tiles: [])
                },
                deckUpdateHandler: { [weak self] tiles, now in
                    guard let deckStore else {
                        throw DeckConfigError.invalidTile
                    }
                    let updated = try await deckStore.update(tiles: tiles, now: now)
                    await MainActor.run { [weak self] in
                        self?.deck.deckTiles = updated.tiles
                        self?.deck.lastSyncedAt = now
                        self?.deck.syncMessage = "Updated from Android"
                    }
                    return updated
                }
            )
            self.router = gatewayRouter
            self.server = LANTransportServer(
                router: gatewayRouter,
                serviceName: serverName,
                tlsIdentity: loadedTLS?.identity,
                preferredPort: LANTransportServer.defaultPort
            )
        } else {
            self.connection.lastError = "Trust store unavailable"
        }

        Task { [weak self] in
            guard let self else { return }
            await self.awarenessCache.setCodexBarEnabled(initialCodexBarEnabled)
            if let server = self.server {
                await server.setOnClientCountChanged { [weak self] count in
                    Task { @MainActor [weak self] in
                        self?.handleClientCountChanged(count)
                    }
                }
                await server.setOnListenerStopped { [weak self] reason in
                    Task { @MainActor [weak self] in
                        self?.handleListenerStopped(reason: reason)
                    }
                }
            }
            await self.loadPersistedLocalState()
            await self.startServerIfNeeded()
            // Do not start polling loops unless window/popover is visible or a client connects.
            self.recomputePollingState()
        }
    }

    private func loadPersistedLocalState() async {
        await refreshDeviceList()
        if let bookmarkRegistry {
            self.deck.fileBookmarks = await bookmarkRegistry.listBookmarks()
        }
        if let deckConfigStore {
            self.deck.deckTiles = await deckConfigStore.currentConfig().tiles
        }
    }

    // MARK: - Zero-Waste Adaptive Lifecycle

    func setWindowVisible(_ visible: Bool) {
        guard isWindowVisible != visible else { return }
        isWindowVisible = visible
        recomputePollingState()
    }

    func setPopoverVisible(_ visible: Bool) {
        guard isPopoverVisible != visible else { return }
        isPopoverVisible = visible
        recomputePollingState()
    }

    func shutdown() {
        isShuttingDown = true
        serverRestartTask.cancel()
        systemPollingTask.cancel()
        quotaPollingTask.cancel()
        pairingExpiryTask.cancel()
        wakeObserverBox.invalidate()
        pathMonitorBox.cancel()
        let activeServer = self.server
        Task {
            await activeServer?.stop()
        }
    }

    // MARK: - Wake, Network Change & Listener Recovery

    private func registerSystemLifecycleObservers() {
        let observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleSystemWake()
            }
        }
        wakeObserverBox.set(observer)

        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            let isSatisfied = (path.status == .satisfied)
            Task { @MainActor [weak self] in
                self?.handleNetworkPathChanged(isSatisfied: isSatisfied)
            }
        }
        pathMonitorBox.replace(with: monitor)
        monitor.start(queue: DispatchQueue(label: "com.cofdeck.network-path-monitor", qos: .utility))
    }

    private func handleSystemWake() {
        guard !isShuttingDown else { return }
        consecutiveListenerRestarts = 0
        refreshLocalHostAddress()
        Task { [weak self] in
            guard let self, !self.isShuttingDown else { return }
            await self.recoverServerIfNeeded(forceRestartOnAddressChange: false)
        }
    }

    private func handleNetworkPathChanged(isSatisfied: Bool) {
        guard !isShuttingDown else { return }
        let addressChanged = refreshLocalHostAddress()
        guard isSatisfied else { return }
        consecutiveListenerRestarts = 0
        Task { [weak self] in
            guard let self, !self.isShuttingDown else { return }
            await self.recoverServerIfNeeded(forceRestartOnAddressChange: addressChanged)
        }
    }

    @discardableResult
    private func refreshLocalHostAddress() -> Bool {
        let newAddress = LANAddressResolver.primaryIPv4Address() ?? "127.0.0.1"
        let changed = (newAddress != connection.localHostAddress)
        connection.localHostAddress = newAddress
        if connection.isServerRunning && connection.activePairingPIN == nil {
            connection.statusMessage = "Listening on \(newAddress):\(connection.serverPort)"
        }
        return changed
    }

    private func recoverServerIfNeeded(forceRestartOnAddressChange: Bool) async {
        guard !isShuttingDown, let server else { return }
        let running = await server.isRunning
        if !running {
            await startServerIfNeeded()
        } else if forceRestartOnAddressChange && connection.connectedClientCount == 0 {
            // Re-bind and re-advertise Bonjour `_cofdeck._tcp` on the new interface when idle.
            await server.stop()
            await startServerIfNeeded()
        }
    }

    private func handleListenerStopped(reason: String?) {
        guard !isShuttingDown else { return }
        connection.isServerRunning = false
        if let reason, !reason.isEmpty {
            connection.statusMessage = "LAN server stopped (\(reason)) — restarting…"
        } else {
            connection.statusMessage = "LAN server stopped — restarting…"
        }
        scheduleServerAutoRestart()
    }

    private func scheduleServerAutoRestart() {
        guard !isShuttingDown else { return }
        let maxAttempts = 5
        guard consecutiveListenerRestarts < maxAttempts else {
            connection.lastError = "LAN server stopped after \(maxAttempts) restart attempts"
            connection.statusMessage = nil
            return
        }
        consecutiveListenerRestarts += 1
        let delaySeconds = min(UInt64(1 << (consecutiveListenerRestarts - 1)), 8)
        let task = Task { [weak self] in
            try? await Task.sleep(nanoseconds: delaySeconds * 1_000_000_000)
            guard !Task.isCancelled else { return }
            guard let self, !self.isShuttingDown else { return }
            await self.startServerIfNeeded()
            if !self.connection.isServerRunning, !self.isShuttingDown {
                self.scheduleServerAutoRestart()
            }
        }
        serverRestartTask.replace(with: task)
    }

    private func handleClientCountChanged(_ count: Int) {
        let previous = connection.connectedClientCount
        connection.connectedClientCount = count
        if previous == 0 && count > 0 {
            // Reset broadcast diff baselines so newly connected clients receive subsequent changes cleanly.
            lastBroadcastSystemFingerprint = nil
            lastBroadcastProviderFingerprints = nil
            lastBroadcastSessionFingerprints = nil
        }
        onClientCountChange?(count)
        Task { [weak self] in
            await self?.refreshDeviceList()
        }
        recomputePollingState()
    }

    private func recomputePollingState() {
        if !isActive {
            systemPollingTask.cancel()
            quotaPollingTask.cancel()
            return
        }

        if !systemPollingTask.isRunning {
            startSystemPollingLoop()
        }
        if !quotaPollingTask.isRunning {
            startQuotaPollingLoop()
        }
    }

    private func startSystemPollingLoop() {
        let task = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { break }
                await self.pollSystemSnapshotOnce()
                try? await Task.sleep(nanoseconds: PollingConfig.systemIntervalSeconds * 1_000_000_000)
            }
        }
        systemPollingTask.replace(with: task)
    }

    private func startQuotaPollingLoop() {
        let task = Task { [weak self] in
            guard let self else { return }
            let shouldRefreshOnWake: Bool
            if let last = self.telemetry.lastQuotaRefreshAt {
                shouldRefreshOnWake = Date().timeIntervalSince(last) >= PollingConfig.quotaWakeCooldownSeconds
            } else {
                shouldRefreshOnWake = true
            }

            if shouldRefreshOnWake && !Task.isCancelled {
                await self.refreshQuotasAndSessions(force: false)
            }

            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: PollingConfig.quotaIntervalSeconds * 1_000_000_000)
                if Task.isCancelled { break }
                await self.refreshQuotasAndSessions(force: false)
            }
        }
        quotaPollingTask.replace(with: task)
    }

    // MARK: - Telemetry & Manual Refresh

    func refreshNow() {
        Task { [weak self] in
            guard let self else { return }
            await self.pollSystemSnapshotOnce(forceBroadcast: true)
            await self.refreshQuotasAndSessions(force: true)
            await self.refreshDeviceList()
        }
    }

    private func pollSystemSnapshotOnce(forceBroadcast: Bool = false) async {
        let snap = await Task.detached(priority: .utility) {
            SystemMonitor.capture(at: Date())
        }.value

        self.telemetry.systemSnapshot = snap
        await systemSnapshotCache.update(snap)

        guard connection.connectedClientCount > 0, let server else { return }
        let fingerprint = SystemBroadcastFingerprint(snap)
        if forceBroadcast || fingerprint != lastBroadcastSystemFingerprint {
            lastBroadcastSystemFingerprint = fingerprint
            await server.broadcastSystemSnapshot()
        }
    }

    func refreshQuotasAndSessions(force: Bool) async {
        if !force {
            if telemetry.isRefreshingQuotas { return }
            if let last = telemetry.lastQuotaRefreshAt,
               Date().timeIntervalSince(last) < PollingConfig.quotaWakeCooldownSeconds {
                return
            }
        }

        telemetry.isRefreshingQuotas = true
        defer { telemetry.isRefreshingQuotas = false }

        let now = Date()
        let codexBarActive = settings.codexBarEnabled
        let registry = self.providerRegistry
        let codexSessionsAdapter = self.codexSessionAdapter
        let claudeSessionsAdapter = self.claudeHookAdapter

        async let providerResultsTask: [String: ProviderObservation] = {
            guard let registry else { return [:] }
            return await withTaskGroup(of: (String, ProviderObservation?).self) { group in
                group.addTask {
                    let obs = try? await registry.observe(
                        providerID: "openai",
                        productID: "codex-app-server-rate-limits",
                        at: now
                    )
                    return ("openai", obs)
                }
                if codexBarActive {
                    for providerID in ["claude", "gemini", "antigravity"] {
                        group.addTask {
                            let obs = try? await registry.observe(
                                providerID: providerID,
                                productID: CodexBarAdapter.defaultProductID,
                                at: now
                            )
                            return (providerID, obs)
                        }
                    }
                }
                var collected: [String: ProviderObservation] = [:]
                for await (providerID, obs) in group {
                    if let obs {
                        collected[providerID] = obs
                    }
                }
                return collected
            }
        }()

        async let codexSessionsTask: [AgentSessionObservation] = {
            (try? await codexSessionsAdapter.observeSessions(at: now)) ?? []
        }()

        async let claudeSessionsTask: [AgentSessionObservation] = {
            (try? await claudeSessionsAdapter.observeSessions(at: now)) ?? []
        }()

        let providerResults = await providerResultsTask
        let codexSessions = await codexSessionsTask
        let claudeSessions = await claudeSessionsTask
        let combinedSessions = (codexSessions + claudeSessions)
            .sorted { $0.updatedAt > $1.updatedAt }

        if registry == nil {
            let unavailable = try? ProviderObservation(
                providerID: "openai",
                productID: "codex-app-server-rate-limits",
                sourceKind: .supportedCLI,
                status: .unavailable,
                observedAt: now,
                safeErrorCode: "CLI_NOT_FOUND"
            )
            await awarenessCache.updateCodexObservation(unavailable)
        } else {
            await awarenessCache.updateCodexObservation(providerResults["openai"])
        }

        if codexBarActive {
            for providerID in ["claude", "gemini", "antigravity"] {
                await awarenessCache.updateCodexBarObservation(providerResults[providerID], for: providerID)
            }
        } else {
            for providerID in ["claude", "gemini", "antigravity"] {
                let unsupported = try? ProviderObservation(
                    providerID: providerID,
                    productID: CodexBarAdapter.defaultProductID,
                    sourceKind: .supportedCLI,
                    status: .unsupported,
                    observedAt: now
                )
                await awarenessCache.updateCodexBarObservation(unsupported, for: providerID)
            }
        }

        await awarenessCache.updateAgentSessions(combinedSessions)

        let orderedProviders = await awarenessCache.orderedProviders(at: now)
        self.telemetry.providerObservations = orderedProviders
        self.telemetry.agentSessions = combinedSessions
        self.telemetry.lastQuotaRefreshAt = now

        guard connection.connectedClientCount > 0, let server else { return }

        let providerFingerprints = orderedProviders.map(ProviderBroadcastFingerprint.init)
        let sessionFingerprints = combinedSessions.map(AgentSessionBroadcastFingerprint.init)
        let providersChanged = providerFingerprints != lastBroadcastProviderFingerprints
        let sessionsChanged = sessionFingerprints != lastBroadcastSessionFingerprints

        if force || providersChanged || sessionsChanged {
            lastBroadcastProviderFingerprints = providerFingerprints
            await server.broadcastCapabilitiesSnapshot()
        }
        if sessionsChanged {
            lastBroadcastSessionFingerprints = sessionFingerprints
            await server.broadcastAgentSessions(combinedSessions)
        }
    }

    // MARK: - Server & Pairing Actions

    func startServerIfNeeded() async {
        guard let server else {
            connection.isServerRunning = false
            connection.lastError = "Trust store or TLS identity unavailable"
            return
        }
        do {
            let port: UInt16
            if await server.isRunning, let current = await server.listeningPort {
                port = current
            } else {
                port = try await server.start(
                    port: LANTransportServer.defaultPort,
                    fallbackToAnyIfBusy: true,
                    enableBonjour: true
                )
            }
            connection.serverPort = port
            connection.isServerRunning = true
            consecutiveListenerRestarts = 0
            connection.localHostAddress = LANAddressResolver.primaryIPv4Address() ?? "127.0.0.1"
            connection.lastError = nil
            connection.statusMessage = "Listening on \(connection.localHostAddress):\(port)"
            connection.connectedClientCount = await server.authenticatedConnectionCount
        } catch {
            connection.isServerRunning = false
            connection.lastError = "Failed to start LAN server"
            connection.statusMessage = nil
        }
    }

    func startPairing() {
        guard let trustStore else {
            connection.lastError = "Trust store unavailable"
            return
        }
        Task { [weak self] in
            guard let self else { return }
            await self.startServerIfNeeded()
            guard self.connection.isServerRunning else { return }

            let hostPart = self.connection.localHostAddress.isEmpty ? "127.0.0.1" : self.connection.localHostAddress
            let port = self.connection.serverPort
            do {
                let challenge = try await trustStore.beginChallenge(
                    hostFingerprint: self.connection.tlsFingerprint,
                    endpointLocator: "\(hostPart):\(port)",
                    ttlSeconds: 120
                )
                self.connection.activePairingPIN = challenge.pin
                self.connection.activePairingExpiresAt = challenge.expiresAt
                self.connection.lastError = nil
                self.connection.statusMessage = "Pairing active — enter PIN on Android"
                self.schedulePairingExpiry(at: challenge.expiresAt)
            } catch {
                self.connection.lastError = "Could not create pairing challenge"
            }
        }
    }

    func stopPairing() {
        pairingExpiryTask.cancel()
        connection.activePairingPIN = nil
        connection.activePairingExpiresAt = nil
        if connection.isServerRunning {
            connection.statusMessage = "Listening on \(connection.localHostAddress):\(connection.serverPort)"
        }
    }

    func revokeDevice(id: String) {
        guard let trustStore, let server else { return }
        Task { [weak self] in
            guard let self else { return }
            try? await trustStore.revoke(deviceID: id)
            await server.disconnectRevokedDevice(id)
            await self.refreshDeviceList()
        }
    }

    func revokeAllDevices() {
        guard let trustStore, let server else { return }
        Task { [weak self] in
            guard let self else { return }
            let devices = await trustStore.listDevices()
            try? await trustStore.revokeAll()
            for device in devices {
                await server.disconnectRevokedDevice(device.deviceID)
            }
            self.stopPairing()
            await self.refreshDeviceList()
        }
    }

    func copyToPasteboard(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    private func schedulePairingExpiry(at expiresAt: Date) {
        let delay = max(1, expiresAt.timeIntervalSinceNow)
        let task = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard !Task.isCancelled else { return }
            await MainActor.run { [weak self] in
                guard let self else { return }
                if let currentExpiry = self.connection.activePairingExpiresAt, Date() >= currentExpiry {
                    self.connection.activePairingPIN = nil
                    self.connection.activePairingExpiresAt = nil
                }
            }
        }
        pairingExpiryTask.replace(with: task)
    }

    private func refreshDeviceList() async {
        guard let trustStore else { return }
        connection.pairedDevices = await trustStore.listDevices()
    }

    // MARK: - Lazy Installed Apps & On-Demand UI Icons

    /// Scans installed app metadata lazily on first Deck open if not yet loaded.
    func ensureInstalledAppsLoaded() {
        guard deck.installedApps.isEmpty, !deck.isScanningApps else { return }
        refreshInstalledApps()
    }

    /// Scans installed app metadata off `@MainActor` (zero icon encoding).
    func refreshInstalledApps() {
        guard !deck.isScanningApps else { return }
        deck.isScanningApps = true
        Task { [weak self] in
            guard let self else { return }
            defer { self.deck.isScanningApps = false }

            let entries = await self.appsScanner.scanMetadata()
            await self.installedAppsCache.update(entries)
            self.deck.installedApps = entries

            if let deckConfigStore = self.deckConfigStore {
                try? await deckConfigStore.ensureSeeded(installedApps: entries)
                self.deck.deckTiles = await deckConfigStore.currentConfig().tiles
            }

            if self.connection.connectedClientCount > 0, let server = self.server {
                await server.broadcastAppsCatalog()
                await server.broadcastDeckConfig()
                self.deck.lastSyncedAt = Date()
            }
        }
    }

    /// Fast `@MainActor` UI icon lookup backed by a bounded `NSCache` of 64×64 thumbnails (zero Base64 decoding).
    func uiIcon(for bundleID: String) -> NSImage? {
        guard !bundleID.isEmpty else { return nil }
        let appURL = deck.installedApps.first(where: { $0.bundleID == bundleID })?.appURL
        return appsScanner.uiIcon(for: bundleID, appURL: appURL)
    }

    // MARK: - Deck Management Actions (Up to 24 Tiles — 3 Pages of 4×2)

    func setTile(_ tile: DeckTileWire, at index: Int) {
        var next = deck.deckTiles
        if next.indices.contains(index) {
            next[index] = tile
        } else if index == next.count, next.count < DeckConfigStore.maxTiles {
            next.append(tile)
        } else {
            return
        }
        persistAndBroadcastDeckTiles(next)
    }

    func appendTile(_ tile: DeckTileWire) {
        guard deck.deckTiles.count < DeckConfigStore.maxTiles else { return }
        var next = deck.deckTiles
        next.append(tile)
        persistAndBroadcastDeckTiles(next)
    }

    func addAppTile(_ app: MacAppCatalogEntry) {
        let tile = DeckTileWire(
            tileID: "app-\(app.bundleID)-\(UUID().uuidString.prefix(6))",
            label: String(app.displayName.prefix(80)),
            actionID: "app.open",
            arguments: ["bundleID": app.bundleID],
            iconBundleID: app.bundleID
        )
        appendTile(tile)
    }

    func addURLTile(label: String, urlString: String) {
        let cleanLabel = String(label.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80))
        let cleanURL = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanLabel.isEmpty,
              ActionExecutor.validateSafeWebURL(cleanURL) != nil else { return }
        let tile = DeckTileWire(
            tileID: "url-\(UUID().uuidString.prefix(8))",
            label: cleanLabel,
            actionID: "url.open",
            arguments: ["url": cleanURL],
            iconBundleID: nil
        )
        appendTile(tile)
    }

    func addBookmarkTile(label: String, bookmarkID: String) {
        let cleanLabel = String(label.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80))
        let cleanID = bookmarkID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanLabel.isEmpty, !cleanID.isEmpty else { return }
        let tile = DeckTileWire(
            tileID: "file-\(UUID().uuidString.prefix(8))",
            label: cleanLabel,
            actionID: "file.open",
            arguments: ["bookmarkID": cleanID],
            iconBundleID: nil
        )
        appendTile(tile)
    }

    func removeTile(id: String) {
        var next = deck.deckTiles
        let before = next.count
        next.removeAll { $0.tileID == id }
        guard next.count != before else { return }
        persistAndBroadcastDeckTiles(next)
    }

    func moveTile(from sourceIndex: Int, to destinationIndex: Int) {
        var next = deck.deckTiles
        guard next.indices.contains(sourceIndex),
              next.indices.contains(destinationIndex),
              sourceIndex != destinationIndex else { return }
        let item = next.remove(at: sourceIndex)
        next.insert(item, at: destinationIndex)
        persistAndBroadcastDeckTiles(next)
    }

    func swapTiles(at firstIndex: Int, and secondIndex: Int) {
        var next = deck.deckTiles
        guard next.indices.contains(firstIndex),
              next.indices.contains(secondIndex),
              firstIndex != secondIndex else { return }
        next.swapAt(firstIndex, secondIndex)
        persistAndBroadcastDeckTiles(next)
    }

    func renameTile(id: String, label: String) {
        let clean = String(label.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80))
        guard !clean.isEmpty,
              let index = deck.deckTiles.firstIndex(where: { $0.tileID == id }) else { return }
        var next = deck.deckTiles
        next[index].label = clean
        persistAndBroadcastDeckTiles(next)
    }

    func resetDeckToDefaults() {
        let seeded = DeckConfigStore.seedDefaults(from: deck.installedApps)
        persistAndBroadcastDeckTiles(seeded)
    }

    func pushDeckToAndroid() {
        guard let server else { return }
        Task { [weak self] in
            guard let self else { return }
            if self.connection.connectedClientCount > 0 {
                await server.broadcastDeckConfig()
                self.deck.lastSyncedAt = Date()
                self.deck.syncMessage = "Pushed \(self.deck.deckTiles.count) tiles to Android"
            } else {
                self.deck.syncMessage = "Saved locally — will sync when Android connects"
            }
        }
    }

    private func persistAndBroadcastDeckTiles(_ tiles: [DeckTileWire]) {
        guard let deckConfigStore else { return }
        Task { [weak self] in
            guard let self else { return }
            do {
                let updated = try await deckConfigStore.update(tiles: tiles)
                self.deck.deckTiles = updated.tiles
                if self.connection.connectedClientCount > 0, let server = self.server {
                    await server.broadcastDeckConfig()
                    self.deck.lastSyncedAt = Date()
                    self.deck.syncMessage = "Synced to Android"
                } else {
                    self.deck.syncMessage = "Saved locally"
                }
            } catch {
                self.deck.syncMessage = "Failed to save deck tiles"
            }
        }
    }

    // MARK: - File Bookmarks (`file.open`)

    func addFileBookmark(url: URL, customID: String? = nil) {
        guard let bookmarkRegistry else { return }
        let bookmarkID = Self.makeBookmarkID(from: customID ?? url.lastPathComponent)
        Task { [weak self] in
            guard let self else { return }
            try? await bookmarkRegistry.register(bookmarkID: bookmarkID, fileURL: url)
            self.deck.fileBookmarks = await bookmarkRegistry.listBookmarks()
        }
    }

    func removeFileBookmark(id: String) {
        guard let bookmarkRegistry else { return }
        Task { [weak self] in
            guard let self else { return }
            try? await bookmarkRegistry.remove(bookmarkID: id)
            self.deck.fileBookmarks = await bookmarkRegistry.listBookmarks()
        }
    }

    private static func makeBookmarkID(from raw: String) -> String {
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789._-")
        let sanitizedScalars = raw.unicodeScalars.map { allowed.contains($0) ? Character($0) : "-" }
        let collapsed = String(sanitizedScalars).trimmingCharacters(in: CharacterSet(charactersIn: "-."))
        let trimmed = String(collapsed.prefix(128))
        return trimmed.isEmpty ? "file-\(UUID().uuidString.prefix(8))" : trimmed
    }

    // MARK: - Settings Actions

    func refreshLaunchAtLoginStatus() {
        guard Bundle.main.bundleIdentifier != nil else {
            settings.launchAtLoginEnabled = false
            settings.launchAtLoginMessage = "Available when packaged as CofDeck.app"
            return
        }
        let status = SMAppService.mainApp.status
        settings.launchAtLoginEnabled = (status == .enabled)
        switch status {
        case .enabled:
            settings.launchAtLoginMessage = "Enabled"
        case .requiresApproval:
            settings.launchAtLoginMessage = "Requires approval in System Settings → Login Items"
        case .notRegistered:
            settings.launchAtLoginMessage = "Disabled"
        case .notFound:
            settings.launchAtLoginMessage = "App bundle not registered"
        @unknown default:
            settings.launchAtLoginMessage = nil
        }
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        guard Bundle.main.bundleIdentifier != nil else {
            settings.launchAtLoginEnabled = false
            settings.launchAtLoginMessage = "Launch at Login requires a .app bundle"
            return
        }
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            settings.launchAtLoginMessage = error.localizedDescription
        }
        refreshLaunchAtLoginStatus()
    }

    func setCodexBarEnabled(_ enabled: Bool) {
        guard settings.codexBarEnabled != enabled else { return }
        settings.codexBarEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: DefaultsKey.codexBarEnabled)
        Task { [weak self] in
            guard let self else { return }
            await self.awarenessCache.setCodexBarEnabled(enabled)
            if self.isActive {
                await self.refreshQuotasAndSessions(force: true)
            }
        }
    }
}
