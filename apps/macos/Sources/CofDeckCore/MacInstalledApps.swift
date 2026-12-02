import AppKit
import CryptoKit
import Foundation

// MARK: - Installed Mac Apps Catalog & Icon Wire Models

public struct MacAppCatalogEntry: Sendable, Equatable, Identifiable {
    public var id: String { bundleID }
    public let bundleID: String
    public let displayName: String
    public let appPath: String
    public let iconHash: String

    public var appURL: URL {
        URL(fileURLWithPath: appPath)
    }

    public init(bundleID: String, displayName: String, appPath: String, iconHash: String) {
        self.bundleID = bundleID
        self.displayName = displayName
        self.appPath = appPath
        self.iconHash = iconHash
    }

    public var wireItem: MacAppCatalogWireItem {
        MacAppCatalogWireItem(bundleID: bundleID, displayName: displayName, iconHash: iconHash)
    }
}

public struct MacAppCatalogWireItem: Codable, Sendable, Equatable {
    public let bundleID: String
    public let displayName: String
    public let iconHash: String

    private enum CodingKeys: String, CodingKey {
        case bundleID = "bundleId"
        case displayName
        case iconHash
    }

    public init(bundleID: String, displayName: String, iconHash: String) {
        self.bundleID = bundleID
        self.displayName = displayName
        self.iconHash = iconHash
    }
}

public struct AppsCatalogPayload: Codable, Sendable, Equatable {
    public let observedAt: Date
    public let chunkIndex: Int
    public let totalChunks: Int
    public let apps: [MacAppCatalogWireItem]

    public init(observedAt: Date, chunkIndex: Int, totalChunks: Int, apps: [MacAppCatalogWireItem]) {
        self.observedAt = observedAt
        self.chunkIndex = chunkIndex
        self.totalChunks = totalChunks
        self.apps = apps
    }
}

public struct AppIconRequestPayload: Codable, Sendable, Equatable {
    public let bundleID: String

    private enum CodingKeys: String, CodingKey {
        case bundleID = "bundleId"
    }

    public init(bundleID: String) {
        self.bundleID = bundleID
    }
}

public struct MacAppIconPayload: Codable, Sendable, Equatable {
    public let bundleID: String
    public let iconHash: String
    public let format: String
    public let width: Int
    public let height: Int
    public let base64Data: String

    private enum CodingKeys: String, CodingKey {
        case bundleID = "bundleId"
        case iconHash
        case format
        case width
        case height
        case base64Data
    }

    public init(
        bundleID: String,
        iconHash: String,
        format: String,
        width: Int,
        height: Int,
        base64Data: String
    ) {
        self.bundleID = bundleID
        self.iconHash = iconHash
        self.format = format
        self.width = width
        self.height = height
        self.base64Data = base64Data
    }
}

// MARK: - Installed Mac Apps Scanner & Lazy Icon Pipeline

private actor MacAppIconMemoryCache {
    private let maxEntries: Int
    private var entries: [String: MacAppIconPayload] = [:]
    private var lruKeys: [String] = []

    init(maxEntries: Int = 64) {
        self.maxEntries = max(1, maxEntries)
    }

    func get(_ key: String) -> MacAppIconPayload? {
        guard let value = entries[key] else { return nil }
        if let idx = lruKeys.firstIndex(of: key) {
            lruKeys.remove(at: idx)
            lruKeys.append(key)
        }
        return value
    }

    func set(_ value: MacAppIconPayload, for key: String) {
        if entries[key] != nil, let idx = lruKeys.firstIndex(of: key) {
            lruKeys.remove(at: idx)
        }
        entries[key] = value
        lruKeys.append(key)
        while lruKeys.count > maxEntries {
            let evicted = lruKeys.removeFirst()
            entries.removeValue(forKey: evicted)
        }
    }
}

private final class IconProcessOnceGate: @unchecked Sendable {
    private let lock = NSLock()
    private var completed = false

    func tryEnter() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard !completed else { return false }
        completed = true
        return true
    }
}

public struct MacInstalledAppsScanner: Sendable {
    public static let maxIconBase64Length = 11_200
    private static let cwebpExecutablePath = "/opt/homebrew/bin/cwebp"

    @MainActor
    private static let uiIconCache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 120
        cache.totalCostLimit = 8 * 1024 * 1024
        return cache
    }()

    private static let priorityBundleIDs: [String: Int] = [
        "com.google.antigravity": 0,
        "com.anthropic.claudefordesktop": 1,
        "com.openai.chat": 2,
        "com.todesktop.230313mzl4w4u92": 3,
        "com.microsoft.VSCode": 4,
        "com.apple.dt.Xcode": 5,
        "com.google.android.studio": 6,
        "com.googlecode.iterm2": 7,
        "com.apple.Terminal": 8,
        "dev.warp.Warp-Stable": 9,
        "com.mitchellh.ghostty": 10,
        "com.google.Chrome": 11,
        "company.thebrowser.Browser": 12,
        "com.docker.docker": 13,
        "com.apple.finder": 14,
    ]

    private let searchDirectories: [URL]
    private let explicitAppURLs: [URL]
    private let cacheDirectory: URL?
    private let memoryCache = MacAppIconMemoryCache(maxEntries: 64)

    public init(
        searchDirectories: [URL]? = nil,
        explicitAppURLs: [URL]? = nil,
        cacheDirectory: URL? = nil
    ) {
        if let searchDirectories {
            self.searchDirectories = searchDirectories
        } else {
            let userApps = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Applications", isDirectory: true)
            self.searchDirectories = [
                URL(fileURLWithPath: "/Applications", isDirectory: true),
                URL(fileURLWithPath: "/Applications/Utilities", isDirectory: true),
                userApps,
                URL(fileURLWithPath: "/System/Applications", isDirectory: true),
                URL(fileURLWithPath: "/System/Applications/Utilities", isDirectory: true),
            ]
        }
        if let explicitAppURLs {
            self.explicitAppURLs = explicitAppURLs
        } else {
            self.explicitAppURLs = [
                URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app", isDirectory: true),
            ]
        }
        if let cacheDirectory {
            self.cacheDirectory = cacheDirectory
        } else {
            self.cacheDirectory = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
                .appendingPathComponent("CofDeck/icons", isDirectory: true)
        }
    }

    /// Scans installed macOS application metadata off `@MainActor` without eagerly encoding icons.
    public func scanMetadata() async -> [MacAppCatalogEntry] {
        let dirs = self.searchDirectories
        let explicit = self.explicitAppURLs
        return await Task.detached(priority: .utility) {
            Self.scanMetadataSync(searchDirectories: dirs, explicitAppURLs: explicit)
        }.value
    }

    /// Alias for `scanMetadata()` for call-site convenience.
    public func scan() async -> [MacAppCatalogEntry] {
        await scanMetadata()
    }

    /// Encodes an app icon on demand for wire delivery, backed by bounded in-memory LRU and disk cache.
    public func encodeIconPayload(
        for bundleID: String,
        appURL: URL? = nil,
        iconHash: String? = nil
    ) async -> MacAppIconPayload? {
        let resolvedURL: URL
        if let appURL {
            resolvedURL = appURL
        } else if let found = await MainActor.run(body: { NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) }) {
            resolvedURL = found
        } else {
            return nil
        }

        let resolvedHash = iconHash ?? Self.computeMetadataIconHash(bundleID: bundleID, appURL: resolvedURL)
        let cacheKey = "\(bundleID):\(resolvedHash)"

        if let cached = await memoryCache.get(cacheKey) {
            return cached
        }

        if let diskCached = await loadFromDiskCache(iconHash: resolvedHash, expectedBundleID: bundleID) {
            await memoryCache.set(diskCached, for: cacheKey)
            return diskCached
        }

        guard let probe = await Self.captureProbeBitmap(forFileAt: resolvedURL.path) else {
            return nil
        }

        guard let payload = await Self.encodeProbeToPayload(
            probe: probe,
            bundleID: bundleID,
            iconHash: resolvedHash
        ) else {
            return nil
        }

        await memoryCache.set(payload, for: cacheKey)
        await saveToDiskCache(payload: payload, iconHash: resolvedHash)
        return payload
    }

    /// Fast `@MainActor` UI icon loader backed by a bounded `NSCache` of 64×64 thumbnails.
    @MainActor
    public func uiIcon(for bundleID: String, appURL: URL? = nil) -> NSImage? {
        Self.uiIcon(for: bundleID, appURL: appURL)
    }

    /// Fast `@MainActor` UI icon loader backed by a bounded `NSCache` of 64×64 thumbnails.
    @MainActor
    public static func uiIcon(for bundleID: String, appURL: URL? = nil) -> NSImage? {
        let cacheKey = bundleID as NSString
        if let cached = uiIconCache.object(forKey: cacheKey) {
            return cached
        }
        guard let resolvedURL = appURL ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            return nil
        }
        return autoreleasepool {
            let source = NSWorkspace.shared.icon(forFile: resolvedURL.path)
            let targetSize = 64
            guard let rep = renderBitmap(image: source, size: targetSize, opaqueBackground: false) else {
                return nil
            }
            let thumb = NSImage(size: NSSize(width: targetSize, height: targetSize))
            thumb.addRepresentation(rep)
            let cost = targetSize * targetSize * 4
            uiIconCache.setObject(thumb, forKey: cacheKey, cost: cost)
            return thumb
        }
    }

    /// Computes a lightweight deterministic hash from bundle metadata (path + modification timestamps + version).
    public static func computeMetadataIconHash(bundleID: String, appURL: URL) -> String {
        let fm = FileManager.default
        let bundleMtime = (try? fm.attributesOfItem(atPath: appURL.path)[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        let infoPlistURL = appURL.appendingPathComponent("Contents/Info.plist")
        let plistMtime = (try? fm.attributesOfItem(atPath: infoPlistURL.path)[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        let resourcesURL = appURL.appendingPathComponent("Contents/Resources", isDirectory: true)
        let resourcesMtime = (try? fm.attributesOfItem(atPath: resourcesURL.path)[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        let fingerprint = "\(bundleID)|\(appURL.path)|\(Int64(bundleMtime))|\(Int64(plistMtime))|\(Int64(resourcesMtime))"
        return sha256Hex(Data(fingerprint.utf8))
    }

    private static func scanMetadataSync(
        searchDirectories: [URL],
        explicitAppURLs: [URL]
    ) -> [MacAppCatalogEntry] {
        let fm = FileManager.default
        var candidateURLs: [(url: URL, isUserArea: Bool)] = []

        for (index, dir) in searchDirectories.enumerated() {
            let isUserArea = !dir.path.hasPrefix("/System")
            guard let items = try? fm.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            ) else {
                continue
            }
            let apps = items
                .filter { $0.pathExtension.caseInsensitiveCompare("app") == .orderedSame }
                .sorted { $0.lastPathComponent.localizedCaseInsensitiveCompare($1.lastPathComponent) == .orderedAscending }
            for appURL in apps {
                candidateURLs.append((appURL, isUserArea || index <= 2))
            }
        }

        for appURL in explicitAppURLs where fm.fileExists(atPath: appURL.path) {
            candidateURLs.append((appURL, false))
        }

        var seenBundleIDs: Set<String> = []
        var collected: [(entry: MacAppCatalogEntry, isUserArea: Bool)] = []

        for (appURL, isUserArea) in candidateURLs {
            autoreleasepool {
                guard let bundle = Bundle(url: appURL),
                      let rawBundleID = bundle.bundleIdentifier?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !rawBundleID.isEmpty,
                      rawBundleID.utf8.count <= 255,
                      ActionExecutor.isValidBundleIdentifier(rawBundleID),
                      !seenBundleIDs.contains(rawBundleID) else {
                    return
                }

                let rawName = (bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
                    ?? (bundle.object(forInfoDictionaryKey: "CFBundleName") as? String)
                    ?? appURL.deletingPathExtension().lastPathComponent
                let cleanName = String(rawName.trimmingCharacters(in: .whitespacesAndNewlines).prefix(128))
                let displayName = cleanName.isEmpty ? rawBundleID : cleanName
                let iconHash = Self.computeMetadataIconHash(bundleID: rawBundleID, appURL: appURL)

                seenBundleIDs.insert(rawBundleID)
                let entry = MacAppCatalogEntry(
                    bundleID: rawBundleID,
                    displayName: displayName,
                    appPath: appURL.path,
                    iconHash: iconHash
                )
                collected.append((entry, isUserArea))
            }
        }

        let sorted = collected.sorted { lhs, rhs in
            let lhsRank = sortRank(entry: lhs.entry, isUserArea: lhs.isUserArea)
            let rhsRank = sortRank(entry: rhs.entry, isUserArea: rhs.isUserArea)
            if lhsRank != rhsRank {
                return lhsRank < rhsRank
            }
            return lhs.entry.displayName.localizedCaseInsensitiveCompare(rhs.entry.displayName) == .orderedAscending
        }

        return sorted.map(\.entry)
    }

    private static func sortRank(entry: MacAppCatalogEntry, isUserArea: Bool) -> Int {
        if let explicit = priorityBundleIDs[entry.bundleID] {
            return explicit
        }
        let lowerName = entry.displayName.lowercased()
        let lowerBundle = entry.bundleID.lowercased()
        let devKeywords = ["claude", "codex", "antigravity", "cursor", "code", "xcode", "studio", "terminal", "iterm", "warp", "ghostty", "docker", "chrome", "arc", "finder", "slack", "linear", "figma"]
        if devKeywords.contains(where: { lowerName.contains($0) || lowerBundle.contains($0) }) {
            return 100
        }
        return isUserArea ? 200 : 300
    }

    private struct ProbeSnapshot: @unchecked Sendable {
        let croppedCGImage: CGImage
    }

    @MainActor
    private static func captureProbeBitmap(forFileAt path: String) -> ProbeSnapshot? {
        autoreleasepool {
            let image = NSWorkspace.shared.icon(forFile: path)
            let probeSize = 256
            guard let probe = renderBitmap(image: image, size: probeSize, opaqueBackground: false),
                  let cgProbe = probe.cgImage else {
                return nil
            }
            let cropRect = alphaBoundingBoxTopLeft(in: probe, threshold: 14)
                ?? CGRect(x: 0, y: 0, width: probeSize, height: probeSize)
            let cropped = cgProbe.cropping(to: cropRect) ?? cgProbe
            return ProbeSnapshot(croppedCGImage: cropped)
        }
    }

    private static func encodeProbeToPayload(
        probe: ProbeSnapshot,
        bundleID: String,
        iconHash: String
    ) async -> MacAppIconPayload? {
        let hasCwebp = FileManager.default.isExecutableFile(atPath: cwebpExecutablePath)

        for size in [192, 160, 128] {
            let pngData: Data? = autoreleasepool {
                guard let rep = renderCGImage(probe.croppedCGImage, size: size, opaqueBackground: false) else {
                    return nil
                }
                return rep.representation(using: .png, properties: [:])
            }
            guard let pngData else { continue }
            if let payload = makeIconPayload(bundleID: bundleID, iconHash: iconHash, format: "png", size: size, data: pngData) {
                return payload
            }
            if hasCwebp {
                for quality in [88, 75] {
                    if let webpData = await encodeWebPWithCwebpAsync(pngData: pngData, quality: quality, alphaQuality: 95),
                       let payload = makeIconPayload(bundleID: bundleID, iconHash: iconHash, format: "webp", size: size, data: webpData) {
                        return payload
                    }
                }
            }
        }

        for (size, factor) in [(128, 0.82), (128, 0.72), (96, 0.80), (64, 0.80)] {
            let jpgData: Data? = autoreleasepool {
                guard let rep = renderCGImage(probe.croppedCGImage, size: size, opaqueBackground: true) else {
                    return nil
                }
                return rep.representation(using: .jpeg, properties: [.compressionFactor: factor])
            }
            if let jpgData,
               let payload = makeIconPayload(bundleID: bundleID, iconHash: iconHash, format: "jpeg", size: size, data: jpgData) {
                return payload
            }
        }
        return nil
    }

    private func diskCacheFileURL(for iconHash: String) -> URL? {
        guard let cacheDirectory,
              iconHash.range(of: "^[0-9a-fA-F]{16,128}$", options: .regularExpression) != nil else {
            return nil
        }
        return cacheDirectory.appendingPathComponent("\(iconHash).json", isDirectory: false)
    }

    private func loadFromDiskCache(iconHash: String, expectedBundleID: String) async -> MacAppIconPayload? {
        guard let fileURL = diskCacheFileURL(for: iconHash) else { return nil }
        return await Task.detached(priority: .utility) {
            guard FileManager.default.fileExists(atPath: fileURL.path),
                  let data = try? Data(contentsOf: fileURL),
                  let decoded = try? JSONDecoder().decode(MacAppIconPayload.self, from: data),
                  decoded.bundleID == expectedBundleID,
                  decoded.iconHash == iconHash,
                  decoded.base64Data.count <= Self.maxIconBase64Length else {
                return nil
            }
            return decoded
        }.value
    }

    private func saveToDiskCache(payload: MacAppIconPayload, iconHash: String) async {
        guard let cacheDirectory, let fileURL = diskCacheFileURL(for: iconHash) else { return }
        await Task.detached(priority: .utility) {
            do {
                try FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
                let data = try JSONEncoder().encode(payload)
                try data.write(to: fileURL, options: [.atomic])
            } catch {
                // Best-effort cache write; ignore disk cache errors.
            }
        }.value
    }

    private static func makeIconPayload(
        bundleID: String,
        iconHash: String,
        format: String,
        size: Int,
        data: Data
    ) -> MacAppIconPayload? {
        let b64 = data.base64EncodedString()
        guard b64.count <= maxIconBase64Length else { return nil }
        return MacAppIconPayload(
            bundleID: bundleID,
            iconHash: iconHash,
            format: format,
            width: size,
            height: size,
            base64Data: b64
        )
    }

    private static func encodeWebPWithCwebpAsync(
        pngData: Data,
        quality: Int,
        alphaQuality: Int
    ) async -> Data? {
        guard FileManager.default.isExecutableFile(atPath: cwebpExecutablePath) else { return nil }
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("cofdeck-webp-\(UUID().uuidString)", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        } catch {
            return nil
        }
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let inputURL = tempDir.appendingPathComponent("in.png")
        let outputURL = tempDir.appendingPathComponent("out.webp")
        do {
            try pngData.write(to: inputURL, options: [.atomic])
        } catch {
            return nil
        }

        let status: Int32 = await withCheckedContinuation { continuation in
            let gate = IconProcessOnceGate()
            let process = Process()
            process.executableURL = URL(fileURLWithPath: cwebpExecutablePath)
            process.arguments = [
                "-quiet",
                "-q", String(quality),
                "-alpha_q", String(alphaQuality),
                inputURL.path,
                "-o", outputURL.path,
            ]
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            process.terminationHandler = { proc in
                if gate.tryEnter() {
                    continuation.resume(returning: proc.terminationStatus)
                }
            }
            do {
                try process.run()
            } catch {
                if gate.tryEnter() {
                    continuation.resume(returning: -1)
                }
            }
        }

        guard status == 0 else { return nil }
        return try? Data(contentsOf: outputURL)
    }

    private static func renderCGImage(
        _ cgImage: CGImage,
        size: Int,
        opaqueBackground: Bool
    ) -> NSBitmapImageRep? {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue
        guard let ctx = CGContext(
            data: nil,
            width: size,
            height: size,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            return nil
        }
        ctx.interpolationQuality = .high
        let dest = CGRect(x: 0, y: 0, width: size, height: size)
        if opaqueBackground {
            ctx.setFillColor(red: 0.14, green: 0.14, blue: 0.14, alpha: 1.0)
            ctx.fill(dest)
        } else {
            ctx.clear(dest)
        }
        ctx.draw(cgImage, in: dest)
        guard let scaledCG = ctx.makeImage() else { return nil }
        return NSBitmapImageRep(cgImage: scaledCG)
    }

    private static func alphaBoundingBoxTopLeft(in rep: NSBitmapImageRep, threshold: UInt8) -> CGRect? {
        let w = rep.pixelsWide
        let h = rep.pixelsHigh
        guard w > 0, h > 0, let data = rep.bitmapData else { return nil }
        let bpr = rep.bytesPerRow
        let spp = rep.samplesPerPixel
        guard spp >= 4 else { return nil }

        var minX = w
        var minY = h
        var maxX = -1
        var maxY = -1

        for y in 0..<h {
            let row = data.advanced(by: y * bpr)
            for x in 0..<w {
                let alpha = row[x * spp + 3]
                if alpha > threshold {
                    if x < minX { minX = x }
                    if x > maxX { maxX = x }
                    if y < minY { minY = y }
                    if y > maxY { maxY = y }
                }
            }
        }
        guard maxX >= minX, maxY >= minY else { return nil }
        let boxW = maxX - minX + 1
        let boxH = maxY - minY + 1
        let side = max(boxW, boxH)
        let cx = Double(minX + maxX + 1) / 2.0
        let cy = Double(minY + maxY + 1) / 2.0
        let half = Double(side) / 2.0
        let originX = max(0.0, min(Double(w - side), cx - half))
        let originY = max(0.0, min(Double(h - side), cy - half))
        return CGRect(x: originX, y: originY, width: Double(side), height: Double(side)).integral
    }

    @MainActor
    private static func renderBitmap(
        image: NSImage,
        size: Int,
        opaqueBackground: Bool
    ) -> NSBitmapImageRep? {
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: size,
            pixelsHigh: size,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            return nil
        }
        rep.size = NSSize(width: size, height: size)
        guard let context = NSGraphicsContext(bitmapImageRep: rep) else {
            return nil
        }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        context.imageInterpolation = .high
        let rect = NSRect(x: 0, y: 0, width: size, height: size)
        if opaqueBackground {
            NSColor(calibratedWhite: 0.14, alpha: 1.0).setFill()
            rect.fill()
        } else {
            NSColor.clear.setFill()
            rect.fill()
        }
        if let drawCopy = image.copy() as? NSImage {
            drawCopy.size = NSSize(width: size, height: size)
            drawCopy.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1.0)
        } else {
            image.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1.0)
        }
        context.flushGraphics()
        NSGraphicsContext.restoreGraphicsState()
        return rep
    }

    private static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

// MARK: - Stream Deck Tiles & Persistent Store

public struct DeckTileWire: Codable, Sendable, Equatable, Identifiable {
    public var id: String { tileID }
    public let tileID: String
    public var label: String
    public let actionID: String
    public let arguments: [String: String]
    public let iconBundleID: String?

    private enum CodingKeys: String, CodingKey {
        case tileID = "tileId"
        case label
        case actionID = "actionId"
        case arguments
        case iconBundleID = "iconBundleId"
    }

    public init(
        tileID: String,
        label: String,
        actionID: String,
        arguments: [String: String],
        iconBundleID: String? = nil
    ) {
        self.tileID = tileID
        self.label = label
        self.actionID = actionID
        self.arguments = arguments
        self.iconBundleID = iconBundleID
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.tileID = try container.decode(String.self, forKey: .tileID)
        self.label = try container.decode(String.self, forKey: .label)
        self.actionID = try container.decode(String.self, forKey: .actionID)
        self.arguments = try container.decode([String: String].self, forKey: .arguments)
        self.iconBundleID = try container.decodeIfPresent(String.self, forKey: .iconBundleID)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(tileID, forKey: .tileID)
        try container.encode(label, forKey: .label)
        try container.encode(actionID, forKey: .actionID)
        try container.encode(arguments, forKey: .arguments)
        try container.encode(iconBundleID, forKey: .iconBundleID)
    }
}

public struct DeckConfigPayload: Codable, Sendable, Equatable {
    public let updatedAt: Date
    public let tiles: [DeckTileWire]

    public init(updatedAt: Date, tiles: [DeckTileWire]) {
        self.updatedAt = updatedAt
        self.tiles = tiles
    }
}

public enum DeckConfigError: Error, Equatable, Sendable {
    case tooManyTiles
    case invalidTile
}

/// Persistent Stream Deck tile configuration store with `0600` POSIX permissions.
public actor DeckConfigStore {
    public static let maxTiles = 24

    private struct PersistedStore: Codable {
        let version: Int
        let config: DeckConfigPayload
    }

    private let storageURL: URL?
    private var hasPersistedFile: Bool = false
    private var config: DeckConfigPayload

    public init(
        storageURL: URL? = nil,
        installedApps: [MacAppCatalogEntry] = [],
        now: Date = Date()
    ) throws {
        self.storageURL = storageURL
        if let storageURL, FileManager.default.fileExists(atPath: storageURL.path) {
            let data = try Data(contentsOf: storageURL)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let persisted = try decoder.decode(PersistedStore.self, from: data)
            self.config = DeckConfigPayload(
                updatedAt: persisted.config.updatedAt,
                tiles: Array(persisted.config.tiles.prefix(Self.maxTiles))
            )
            self.hasPersistedFile = true
        } else if !installedApps.isEmpty {
            let seeded = Self.seedDefaults(from: installedApps)
            let initialConfig = DeckConfigPayload(updatedAt: now, tiles: seeded)
            self.config = initialConfig
            try Self.persist(config: initialConfig, to: storageURL)
            self.hasPersistedFile = storageURL != nil
        } else {
            self.config = DeckConfigPayload(updatedAt: now, tiles: [])
        }
    }

    public func currentConfig() -> DeckConfigPayload {
        config
    }

    public func ensureSeeded(installedApps: [MacAppCatalogEntry], now: Date = Date()) throws {
        guard !hasPersistedFile, config.tiles.isEmpty else { return }
        let seeded = Self.seedDefaults(from: installedApps)
        guard !seeded.isEmpty else { return }
        self.config = DeckConfigPayload(updatedAt: now, tiles: seeded)
        try persist()
        self.hasPersistedFile = true
    }

    @discardableResult
    public func update(tiles: [DeckTileWire], now: Date = Date()) throws -> DeckConfigPayload {
        guard tiles.count <= Self.maxTiles else {
            throw DeckConfigError.tooManyTiles
        }
        var seenIDs: Set<String> = []
        var sanitized: [DeckTileWire] = []
        sanitized.reserveCapacity(tiles.count)

        for tile in tiles {
            let cleanID = tile.tileID.trimmingCharacters(in: .whitespacesAndNewlines)
            let cleanLabel = tile.label.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleanID.isEmpty, cleanID.utf8.count <= 128,
                  !cleanLabel.isEmpty, cleanLabel.utf8.count <= 80,
                  !seenIDs.contains(cleanID) else {
                throw DeckConfigError.invalidTile
            }
            if let iconBundleID = tile.iconBundleID {
                guard !iconBundleID.isEmpty, iconBundleID.utf8.count <= 255 else {
                    throw DeckConfigError.invalidTile
                }
            }
            let req = ActionRequest(actionID: tile.actionID, arguments: tile.arguments)
            guard ActionRegistry.core.validate(req, authorized: true) == nil else {
                throw DeckConfigError.invalidTile
            }
            if tile.actionID == "url.open" {
                guard let rawURL = tile.arguments["url"],
                      ActionExecutor.validateSafeWebURL(rawURL) != nil else {
                    throw DeckConfigError.invalidTile
                }
            } else if tile.actionID == "app.open" {
                guard let bundleID = tile.arguments["bundleID"],
                      ActionExecutor.isValidBundleIdentifier(bundleID) else {
                    throw DeckConfigError.invalidTile
                }
            }
            seenIDs.insert(cleanID)
            sanitized.append(DeckTileWire(
                tileID: cleanID,
                label: cleanLabel,
                actionID: tile.actionID,
                arguments: tile.arguments,
                iconBundleID: tile.iconBundleID
            ))
        }

        let updated = DeckConfigPayload(updatedAt: now, tiles: sanitized)
        self.config = updated
        try persist()
        self.hasPersistedFile = true
        return updated
    }

    public static func seedDefaults(from installedApps: [MacAppCatalogEntry]) -> [DeckTileWire] {
        let preferredGroups: [[(bundleID: String?, nameMatch: String, label: String)]] = [
            [(bundleID: "com.google.antigravity", nameMatch: "antigravity", label: "Antigravity")],
            [(bundleID: "com.anthropic.claudefordesktop", nameMatch: "claude", label: "Claude")],
            [
                (bundleID: "com.googlecode.iterm2", nameMatch: "iterm", label: "iTerm"),
                (bundleID: "com.apple.Terminal", nameMatch: "terminal", label: "Terminal"),
            ],
            [(bundleID: "com.microsoft.VSCode", nameMatch: "visual studio code", label: "VS Code")],
            [(bundleID: "com.google.android.studio", nameMatch: "android studio", label: "Android Studio")],
            [(bundleID: "com.google.Chrome", nameMatch: "google chrome", label: "Chrome")],
            [(bundleID: "com.apple.finder", nameMatch: "finder", label: "Finder")],
            [(bundleID: "com.docker.docker", nameMatch: "docker", label: "Docker")],
        ]

        var tiles: [DeckTileWire] = []
        var usedBundleIDs: Set<String> = []

        for group in preferredGroups {
            var matched: (entry: MacAppCatalogEntry, label: String)?
            for candidate in group {
                if let bundleID = candidate.bundleID,
                   let found = installedApps.first(where: { $0.bundleID.caseInsensitiveCompare(bundleID) == .orderedSame }) {
                    matched = (found, candidate.label)
                    break
                }
                if let found = installedApps.first(where: { $0.displayName.localizedCaseInsensitiveContains(candidate.nameMatch) }) {
                    matched = (found, candidate.label)
                    break
                }
            }
            if let matched, !usedBundleIDs.contains(matched.entry.bundleID) {
                usedBundleIDs.insert(matched.entry.bundleID)
                tiles.append(DeckTileWire(
                    tileID: "app-\(matched.entry.bundleID)",
                    label: matched.label,
                    actionID: "app.open",
                    arguments: ["bundleID": matched.entry.bundleID],
                    iconBundleID: matched.entry.bundleID
                ))
            }
        }

        if tiles.count < maxTiles {
            tiles.append(DeckTileWire(
                tileID: "url-docs",
                label: "Docs",
                actionID: "url.open",
                arguments: ["url": "https://developer.apple.com"],
                iconBundleID: nil
            ))
        }

        return Array(tiles.prefix(maxTiles))
    }

    private func persist() throws {
        try Self.persist(config: config, to: storageURL)
    }

    private static func persist(config: DeckConfigPayload, to storageURL: URL?) throws {
        guard let storageURL else { return }
        let directory = storageURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        let payload = PersistedStore(version: 1, config: config)
        let data = try encoder.encode(payload)
        try data.write(to: storageURL, options: [.atomic])
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: storageURL.path)
    }
}
