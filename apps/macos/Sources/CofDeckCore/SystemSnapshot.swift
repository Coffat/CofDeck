import Darwin
import Foundation
import IOKit.ps

public enum SystemThermalState: String, Codable, Sendable, Equatable {
    case nominal
    case fair
    case serious
    case critical

    init(_ processThermalState: ProcessInfo.ThermalState) {
        switch processThermalState {
        case .nominal: self = .nominal
        case .fair: self = .fair
        case .serious: self = .serious
        case .critical: self = .critical
        @unknown default: self = .nominal
        }
    }
}

public struct SystemSnapshot: Codable, Sendable, Equatable {
    public let hostName: String
    public let cpuLoadPercent: Double
    public let memoryUsedBytes: UInt64
    public let memoryTotalBytes: UInt64
    public let batteryPercent: Double?
    public let isCharging: Bool?
    public let thermalState: SystemThermalState
    public let networkDownBytesPerSec: Double?
    public let networkUpBytesPerSec: Double?
    public let observedAt: Date

    private enum CodingKeys: String, CodingKey {
        case hostName
        case cpuLoadPercent = "cpuUsagePercent"
        case memoryUsedBytes
        case memoryTotalBytes
        case batteryPercent
        case isCharging
        case thermalState
        case networkDownBytesPerSec
        case networkUpBytesPerSec
        case observedAt
    }

    public init(
        hostName: String,
        cpuLoadPercent: Double,
        memoryUsedBytes: UInt64,
        memoryTotalBytes: UInt64,
        batteryPercent: Double?,
        isCharging: Bool?,
        thermalState: SystemThermalState,
        observedAt: Date,
        networkDownBytesPerSec: Double? = nil,
        networkUpBytesPerSec: Double? = nil
    ) {
        self.hostName = hostName
        self.cpuLoadPercent = cpuLoadPercent
        self.memoryUsedBytes = memoryUsedBytes
        self.memoryTotalBytes = memoryTotalBytes
        self.batteryPercent = batteryPercent
        self.isCharging = isCharging
        self.thermalState = thermalState
        self.observedAt = observedAt
        self.networkDownBytesPerSec = networkDownBytesPerSec
        self.networkUpBytesPerSec = networkUpBytesPerSec
    }
}

/// Captures native macOS host metrics using Darwin/Mach/IOKit APIs with zero shell calls.
public enum SystemMonitor {
    private final class NetworkSampleState: @unchecked Sendable {
        struct Sample {
            let date: Date
            let rxBytes: UInt64
            let txBytes: UInt64
        }

        private let lock = NSLock()
        private var lastSample: Sample?

        func computeRates(at now: Date, rxBytes: UInt64, txBytes: UInt64) -> (down: Double?, up: Double?) {
            lock.lock()
            defer { lock.unlock() }
            defer { lastSample = Sample(date: now, rxBytes: rxBytes, txBytes: txBytes) }

            guard let prev = lastSample else {
                return (nil, nil)
            }
            let elapsed = now.timeIntervalSince(prev.date)
            guard elapsed > 0, elapsed.isFinite else {
                return (nil, nil)
            }
            let deltaRx = rxBytes >= prev.rxBytes ? Double(rxBytes - prev.rxBytes) : 0.0
            let deltaTx = txBytes >= prev.txBytes ? Double(txBytes - prev.txBytes) : 0.0
            let down = deltaRx / elapsed
            let up = deltaTx / elapsed
            let safeDown = (down.isFinite && down >= 0.0) ? (down * 10.0).rounded() / 10.0 : 0.0
            let safeUp = (up.isFinite && up >= 0.0) ? (up * 10.0).rounded() / 10.0 : 0.0
            return (safeDown, safeUp)
        }
    }

    private static let networkState = NetworkSampleState()

    public static func capture(at now: Date = Date()) -> SystemSnapshot {
        let info = ProcessInfo.processInfo
        let hostName = sanitizedHostName(info.hostName)
        let cpuLoad = readCPULoadPercent(activeProcessors: info.activeProcessorCount)
        let totalMem = info.physicalMemory
        let usedMem = readMemoryUsedBytes(totalBytes: totalMem)
        let (battery, charging) = readBatteryStatus()
        let thermal = SystemThermalState(info.thermalState)
        let (netDown, netUp) = readNetworkThroughput(at: now)

        return SystemSnapshot(
            hostName: hostName,
            cpuLoadPercent: cpuLoad,
            memoryUsedBytes: usedMem,
            memoryTotalBytes: totalMem,
            batteryPercent: battery,
            isCharging: charging,
            thermalState: thermal,
            observedAt: now,
            networkDownBytesPerSec: netDown,
            networkUpBytesPerSec: netUp
        )
    }

    private static func sanitizedHostName(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return "mac-host" }
        return String(trimmed.prefix(64))
    }

    private static func readCPULoadPercent(activeProcessors: Int) -> Double {
        var averages = [Double](repeating: 0, count: 3)
        let count = getloadavg(&averages, 3)
        guard count > 0, averages[0].isFinite else { return 0 }
        let cores = Double(max(1, activeProcessors))
        let pct = (averages[0] / cores) * 100.0
        return min(100.0, max(0.0, (pct * 10.0).rounded() / 10.0))
    }

    private static func readMemoryUsedBytes(totalBytes: UInt64) -> UInt64 {
        var vmStats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &vmStats) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPointer in
                host_statistics64(mach_host_self(), HOST_VM_INFO64, intPointer, &count)
            }
        }
        guard result == KERN_SUCCESS else { return 0 }
        var pageSize: vm_size_t = 0
        host_page_size(mach_host_self(), &pageSize)
        let active = UInt64(vmStats.active_count)
        let wired = UInt64(vmStats.wire_count)
        let compressed = UInt64(vmStats.compressor_page_count)
        let used = (active &+ wired &+ compressed) &* UInt64(pageSize)
        return min(totalBytes, used)
    }

    private static func readBatteryStatus() -> (percent: Double?, isCharging: Bool?) {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else {
            return (nil, nil)
        }
        for source in list {
            guard let description = IOPSGetPowerSourceDescription(blob, source)?.takeUnretainedValue() as? [String: Any] else {
                continue
            }
            if let type = description[kIOPSTypeKey] as? String, type != kIOPSInternalBatteryType {
                continue
            }
            let current = description[kIOPSCurrentCapacityKey] as? Double
            let maxCap = description[kIOPSMaxCapacityKey] as? Double
            let charging = description[kIOPSIsChargingKey] as? Bool
            if let current, let maxCap, maxCap > 0 {
                let pct = min(100.0, max(0.0, (current / maxCap) * 100.0))
                return ((pct * 10.0).rounded() / 10.0, charging)
            }
            return (nil, charging)
        }
        return (nil, nil)
    }

    private static func readNetworkThroughput(at now: Date) -> (down: Double?, up: Double?) {
        guard let counters = readNetworkInterfaceBytes() else {
            return (nil, nil)
        }
        return networkState.computeRates(at: now, rxBytes: counters.rxBytes, txBytes: counters.txBytes)
    }

    private static func readNetworkInterfaceBytes() -> (rxBytes: UInt64, txBytes: UInt64)? {
        var ifaddrPtr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddrPtr) == 0, let firstAddr = ifaddrPtr else {
            return nil
        }
        defer { freeifaddrs(firstAddr) }

        var totalRx: UInt64 = 0
        var totalTx: UInt64 = 0
        var foundActiveInterface = false

        var cursor: UnsafeMutablePointer<ifaddrs>? = firstAddr
        while let current = cursor {
            let ifa = current.pointee
            cursor = ifa.ifa_next

            let flags = Int32(ifa.ifa_flags)
            let isUp = (flags & IFF_UP) != 0
            let isRunning = (flags & IFF_RUNNING) != 0
            let isLoopback = (flags & IFF_LOOPBACK) != 0
            guard isUp, isRunning, !isLoopback else { continue }

            let name = String(cString: ifa.ifa_name)
            guard name.hasPrefix("en") else { continue }

            guard let addr = ifa.ifa_addr,
                  Int32(addr.pointee.sa_family) == AF_LINK,
                  let dataPtr = ifa.ifa_data else {
                continue
            }

            let ifData = dataPtr.assumingMemoryBound(to: if_data.self).pointee
            totalRx &+= UInt64(ifData.ifi_ibytes)
            totalTx &+= UInt64(ifData.ifi_obytes)
            foundActiveInterface = true
        }

        return foundActiveInterface ? (totalRx, totalTx) : nil
    }
}
