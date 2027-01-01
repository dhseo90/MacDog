import Darwin
import Foundation

struct SystemMetricsSnapshot: Equatable {
    static let unavailable = SystemMetricsSnapshot(
        capturedAt: Date(),
        cpuLoadPercent: nil,
        memoryUsedPercent: nil,
        memoryDetails: nil,
        diskUsedPercent: nil,
        diskDetails: nil,
        networkReceivedBytes: nil,
        networkSentBytes: nil,
        networkReceivedRateBytesPerSecond: nil,
        networkSentRateBytesPerSecond: nil,
        activeInterfaceCount: 0,
        primaryNetworkInterfaceName: nil,
        localIPAddress: nil,
        cpuBreakdown: nil,
        battery: .unavailable,
        chargeLimitSupport: .unavailable,
        internalSmart: nil,
        externalSmartStorage: nil
    )

    let capturedAt: Date
    let cpuLoadPercent: Double?
    let memoryUsedPercent: Double?
    let memoryDetails: MemoryDetailsSnapshot?
    let diskUsedPercent: Double?
    let diskDetails: DiskDetailsSnapshot?
    let networkReceivedBytes: UInt64?
    let networkSentBytes: UInt64?
    let networkReceivedRateBytesPerSecond: Double?
    let networkSentRateBytesPerSecond: Double?
    let activeInterfaceCount: Int
    let primaryNetworkInterfaceName: String?
    let localIPAddress: String?
    let cpuBreakdown: CPUUsageBreakdown?
    let battery: BatteryStatusSnapshot
    let chargeLimitSupport: ChargeLimitSupportSnapshot
    let internalSmart: ExternalSmartMetrics?
    let externalSmartStorage: ExternalSmartStorageSnapshot?

    init(
        capturedAt: Date,
        cpuLoadPercent: Double?,
        memoryUsedPercent: Double?,
        memoryDetails: MemoryDetailsSnapshot?,
        diskUsedPercent: Double?,
        diskDetails: DiskDetailsSnapshot?,
        networkReceivedBytes: UInt64?,
        networkSentBytes: UInt64?,
        networkReceivedRateBytesPerSecond: Double?,
        networkSentRateBytesPerSecond: Double?,
        activeInterfaceCount: Int,
        primaryNetworkInterfaceName: String?,
        localIPAddress: String?,
        cpuBreakdown: CPUUsageBreakdown?,
        battery: BatteryStatusSnapshot,
        chargeLimitSupport: ChargeLimitSupportSnapshot,
        internalSmart: ExternalSmartMetrics? = nil,
        externalSmartStorage: ExternalSmartStorageSnapshot? = nil
    ) {
        self.capturedAt = capturedAt
        self.cpuLoadPercent = cpuLoadPercent
        self.memoryUsedPercent = memoryUsedPercent
        self.memoryDetails = memoryDetails
        self.diskUsedPercent = diskUsedPercent
        self.diskDetails = diskDetails
        self.networkReceivedBytes = networkReceivedBytes
        self.networkSentBytes = networkSentBytes
        self.networkReceivedRateBytesPerSecond = networkReceivedRateBytesPerSecond
        self.networkSentRateBytesPerSecond = networkSentRateBytesPerSecond
        self.activeInterfaceCount = activeInterfaceCount
        self.primaryNetworkInterfaceName = primaryNetworkInterfaceName
        self.localIPAddress = localIPAddress
        self.cpuBreakdown = cpuBreakdown
        self.battery = battery
        self.chargeLimitSupport = chargeLimitSupport
        self.internalSmart = internalSmart
        self.externalSmartStorage = externalSmartStorage
    }

    static func capture(cpu: CPUUsageBreakdown?) -> SystemMetricsSnapshot {
        let network = networkUsage()
        let memory = memoryDetails()
        let disk = diskDetails()
        return SystemMetricsSnapshot(
            capturedAt: Date(),
            cpuLoadPercent: cpu?.usedPercent,
            memoryUsedPercent: memory?.usedPercent,
            memoryDetails: memory,
            diskUsedPercent: disk?.usedPercent,
            diskDetails: disk,
            networkReceivedBytes: network?.receivedBytes,
            networkSentBytes: network?.sentBytes,
            networkReceivedRateBytesPerSecond: network?.receivedRateBytesPerSecond,
            networkSentRateBytesPerSecond: network?.sentRateBytesPerSecond,
            activeInterfaceCount: network?.activeInterfaceCount ?? 0,
            primaryNetworkInterfaceName: network?.primaryInterfaceName,
            localIPAddress: network?.localIPAddress,
            cpuBreakdown: cpu,
            battery: BatteryStatusSnapshot.capture(),
            chargeLimitSupport: ChargeLimitSupportSnapshot.capture(),
            internalSmart: ExternalSmartStorageSnapshot.captureInternal(),
            externalSmartStorage: ExternalSmartStorageSnapshot.capture()
        )
    }

    var cpuSummary: String {
        cpuLoadPercent.map { "\(Self.percent($0))% 사용 중" } ?? "확인 불가"
    }

    var cpuDetailSummary: String {
        guard let cpuBreakdown else { return "확인 불가" }
        return "시스템 \(Self.percent(cpuBreakdown.systemPercent))% · 사용자 \(Self.percent(cpuBreakdown.userPercent))% · 대기 \(Self.percent(cpuBreakdown.idlePercent))%"
    }

    var memorySummary: String {
        memoryUsedPercent.map { "\(Self.percent($0))% 사용" } ?? "확인 불가"
    }

    var memoryDetailSummary: String {
        guard let memoryDetails else { return "확인 불가" }
        return "활성 \(Self.bytes(memoryDetails.activeMemoryBytes)) · 와이어드 \(Self.bytes(memoryDetails.wiredMemoryBytes)) · 압축 \(Self.bytes(memoryDetails.compressedMemoryBytes))"
    }

    var diskSummary: String {
        diskUsedPercent.map { "\(Self.percent($0))% 사용" } ?? "확인 불가"
    }

    var diskDetailSummary: String {
        guard let diskDetails else { return "용량 정보 확인 불가" }
        return "사용 \(Self.bytes(diskDetails.usedBytes)) / 전체 \(Self.bytes(diskDetails.totalBytes))"
    }

    var networkSummary: String {
        guard let networkReceivedBytes, let networkSentBytes else { return "확인 불가" }
        return "누적 ↓ \(Self.bytes(networkReceivedBytes)) / ↑ \(Self.bytes(networkSentBytes))"
    }

    var networkRateSummary: String {
        guard let networkReceivedRateBytesPerSecond, let networkSentRateBytesPerSecond else {
            return "속도 산정 중"
        }
        return "↓ \(Self.bytesPerSecond(networkReceivedRateBytesPerSecond)) · ↑ \(Self.bytesPerSecond(networkSentRateBytesPerSecond))"
    }

    var localNetworkSummary: String {
        guard let localIPAddress else { return "확인 불가" }
        if let primaryNetworkInterfaceName {
            return "\(primaryNetworkInterfaceName) · \(localIPAddress)"
        }
        return localIPAddress
    }

    private static func memoryDetails() -> MemoryDetailsSnapshot? {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &stats) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { rebound in
                host_statistics64(mach_host_self(), HOST_VM_INFO64, rebound, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }

        var pageSize = vm_size_t(0)
        guard host_page_size(mach_host_self(), &pageSize) == KERN_SUCCESS else { return nil }

        let availablePages = UInt64(stats.free_count) + UInt64(stats.inactive_count)
        let availableBytes = Double(availablePages * UInt64(pageSize))
        let totalBytes = Double(ProcessInfo.processInfo.physicalMemory)
        guard totalBytes > 0 else { return nil }

        let pageBytes = UInt64(pageSize)
        return MemoryDetailsSnapshot(
            usedPercent: clamp(((totalBytes - availableBytes) / totalBytes) * 100),
            activeMemoryBytes: UInt64(stats.active_count) * pageBytes,
            wiredMemoryBytes: UInt64(stats.wire_count) * pageBytes,
            compressedMemoryBytes: UInt64(stats.compressor_page_count) * pageBytes
        )
    }

    private static func diskDetails() -> DiskDetailsSnapshot? {
        guard
            let attributes = try? FileManager.default.attributesOfFileSystem(forPath: NSHomeDirectory()),
            let total = attributes[.systemSize] as? NSNumber,
            let free = attributes[.systemFreeSize] as? NSNumber
        else { return nil }

        let totalBytes = total.doubleValue
        let freeBytes = free.doubleValue
        guard totalBytes > 0 else { return nil }
        let usedBytes = max(totalBytes - freeBytes, 0)
        return DiskDetailsSnapshot(
            usedPercent: clamp((usedBytes / totalBytes) * 100),
            usedBytes: UInt64(usedBytes),
            totalBytes: UInt64(totalBytes)
        )
    }

    private static func networkUsage() -> (
        receivedBytes: UInt64,
        sentBytes: UInt64,
        receivedRateBytesPerSecond: Double?,
        sentRateBytesPerSecond: Double?,
        activeInterfaceCount: Int,
        primaryInterfaceName: String?,
        localIPAddress: String?
    )? {
        var interfaces: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&interfaces) == 0, let interfaces else { return nil }
        defer { freeifaddrs(interfaces) }

        var activeNames = Set<String>()
        var localAddresses: [String: String] = [:]
        var pointer: UnsafeMutablePointer<ifaddrs>? = interfaces

        while let current = pointer {
            defer { pointer = current.pointee.ifa_next }
            let flags = current.pointee.ifa_flags
            guard
                flags & UInt32(IFF_UP) != 0,
                flags & UInt32(IFF_LOOPBACK) == 0,
                let address = current.pointee.ifa_addr
            else { continue }

            let name = String(cString: current.pointee.ifa_name)
            let family = Int32(address.pointee.sa_family)

            if family == AF_LINK {
                activeNames.insert(name)
            } else if family == AF_INET || family == AF_INET6 {
                if localAddresses[name] == nil, let ipAddress = ipAddress(from: address) {
                    localAddresses[name] = ipAddress
                }
            }
        }

        guard let counters = NetworkCounters.read(interfaces: activeNames) else { return nil }
        let rate = networkRateSampler.update(
            counters,
            capturedAt: ProcessInfo.processInfo.systemUptime
        )
        let primaryName = preferredInterfaceName(from: localAddresses, activeNames: activeNames)
        return (
            counters.receivedBytes,
            counters.sentBytes,
            rate?.receivedBytesPerSecond,
            rate?.sentBytesPerSecond,
            activeNames.count,
            primaryName,
            primaryName.flatMap { localAddresses[$0] }
        )
    }

    private static func preferredInterfaceName(from localAddresses: [String: String], activeNames: Set<String>) -> String? {
        let candidates = localAddresses.keys.filter { activeNames.contains($0) }.sorted()
        return candidates.first { $0.hasPrefix("en") } ?? candidates.first
    }

    private static func ipAddress(from address: UnsafePointer<sockaddr>) -> String? {
        var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
        let length = socklen_t(address.pointee.sa_len)
        let result = getnameinfo(
            address,
            length,
            &host,
            socklen_t(host.count),
            nil,
            0,
            NI_NUMERICHOST
        )
        guard result == 0 else { return nil }
        let bytes = host.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }
        let value = String(decoding: bytes, as: UTF8.self)
        return value.contains("%") ? nil : value
    }

    private static func clamp(_ value: Double) -> Double {
        min(max(value, 0), 100)
    }

    private static func percent(_ value: Double) -> String {
        if value.rounded() == value {
            return String(Int(value))
        }
        return String(format: "%.1f", value)
    }

    private static func bytes(_ value: UInt64) -> String {
        let units = ["B", "KB", "MB", "GB", "TB"]
        var amount = Double(value)
        var unitIndex = 0
        while amount >= 1024, unitIndex < units.count - 1 {
            amount /= 1024
            unitIndex += 1
        }
        if amount.rounded() == amount {
            return "\(Int(amount))\(units[unitIndex])"
        }
        return String(format: "%.1f%@", amount, units[unitIndex])
    }

    private static func bytesPerSecond(_ value: Double) -> String {
        "\(bytes(UInt64(max(value, 0))))/s"
    }

    private static let networkRateSampler = NetworkRateSampler()
}

struct CPUTicks {
    let user: UInt32
    let system: UInt32
    let idle: UInt32
    let nice: UInt32

    static func read() -> CPUTicks? {
        var loadInfo = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &loadInfo) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { rebound in
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, rebound, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }

        let ticks = loadInfo.cpu_ticks
        return CPUTicks(user: ticks.0, system: ticks.1, idle: ticks.2, nice: ticks.3)
    }
}

struct CPUUsageSampler {
    private var previous: CPUTicks?

    mutating func update(_ ticks: CPUTicks?) -> CPUUsageBreakdown? {
        defer { previous = ticks }
        guard let ticks, let previous else { return nil }

        // HOST_CPU_LOAD_INFO counters are cumulative UInt32 values across all cores.
        // Subtract each counter before combining them so independent wraps are safe.
        let user = Double(ticks.user &- previous.user) + Double(ticks.nice &- previous.nice)
        let system = Double(ticks.system &- previous.system)
        let idle = Double(ticks.idle &- previous.idle)
        let total = user + system + idle
        guard total > 0 else { return nil }

        return CPUUsageBreakdown(
            userPercent: user / total * 100,
            systemPercent: system / total * 100,
            idlePercent: idle / total * 100
        )
    }
}

struct CPUUsageBreakdown: Equatable {
    let userPercent: Double
    let systemPercent: Double
    let idlePercent: Double

    var usedPercent: Double { 100 - idlePercent }
}

struct MemoryDetailsSnapshot: Equatable {
    let usedPercent: Double
    let activeMemoryBytes: UInt64
    let wiredMemoryBytes: UInt64
    let compressedMemoryBytes: UInt64
}

struct DiskDetailsSnapshot: Equatable {
    let usedPercent: Double
    let usedBytes: UInt64
    let totalBytes: UInt64
}

struct SystemMetricsHistory: Equatable {
    static let empty = SystemMetricsHistory(samples: [])
    static let defaultMaxSamples = 180

    let samples: [SystemMetricsHistorySample]

    func appending(_ snapshot: SystemMetricsSnapshot, maxSamples: Int = defaultMaxSamples) -> SystemMetricsHistory {
        var updated = samples
        updated.append(SystemMetricsHistorySample(snapshot: snapshot))
        if updated.count > maxSamples {
            updated.removeFirst(updated.count - maxSamples)
        }
        return SystemMetricsHistory(samples: updated)
    }

    var cpuLoadPercents: [Double] {
        samples.compactMap(\.cpuLoadPercent)
    }

    var memoryUsedPercents: [Double] {
        samples.compactMap(\.memoryUsedPercent)
    }
}

struct SystemMetricsHistorySample: Equatable {
    let capturedAt: Date
    let cpuLoadPercent: Double?
    let memoryUsedPercent: Double?

    init(
        capturedAt: Date,
        cpuLoadPercent: Double?,
        memoryUsedPercent: Double?
    ) {
        self.capturedAt = capturedAt
        self.cpuLoadPercent = cpuLoadPercent
        self.memoryUsedPercent = memoryUsedPercent
    }

    init(snapshot: SystemMetricsSnapshot) {
        self.init(
            capturedAt: snapshot.capturedAt,
            cpuLoadPercent: snapshot.cpuLoadPercent,
            memoryUsedPercent: snapshot.memoryUsedPercent
        )
    }
}

// getifaddrs provides the interface list and addresses, but its byte counters
// wrap at 4 GiB. Read the 64-bit statistics for those same links from the MIB.
struct NetworkCounters {
    struct Link {
        let received: UInt64
        let sent: UInt64
    }

    let links: [UInt32: Link]

    var receivedBytes: UInt64 { links.values.reduce(0) { $0 + $1.received } }
    var sentBytes: UInt64 { links.values.reduce(0) { $0 + $1.sent } }

    static func read(interfaces: Set<String>) -> NetworkCounters? {
        var links: [UInt32: Link] = [:]
        for name in interfaces {
            let index = if_nametoindex(name)
            guard index != 0 else { return nil }
            var mib: [Int32] = [CTL_NET, PF_LINK, NETLINK_GENERIC, IFMIB_IFDATA, Int32(bitPattern: index), IFDATA_GENERAL]
            let count = UInt32(mib.count)
            var info = ifmibdata()
            var size = MemoryLayout<ifmibdata>.size
            guard sysctl(&mib, count, &info, &size, nil, 0) == 0,
                  size == MemoryLayout<ifmibdata>.size else { return nil }
            links[index] = Link(received: info.ifmd_data.ifi_ibytes, sent: info.ifmd_data.ifi_obytes)
        }
        return NetworkCounters(links: links)
    }
}

final class NetworkRateSampler: @unchecked Sendable {
    private let lock = NSLock()
    private var previousSample: (counters: NetworkCounters, capturedAt: TimeInterval)?

    func update(
        _ counters: NetworkCounters, capturedAt: TimeInterval
    ) -> (receivedBytesPerSecond: Double, sentBytesPerSecond: Double)? {
        lock.lock()
        defer { lock.unlock() }
        defer { previousSample = (counters, capturedAt) }

        guard let previousSample else { return nil }
        let elapsed = capturedAt - previousSample.capturedAt
        let previous = previousSample.counters
        guard elapsed > 0.5, counters.links.keys == previous.links.keys else { return nil }
        for (index, link) in counters.links {
            guard let old = previous.links[index], link.received >= old.received, link.sent >= old.sent
            else { return nil }
        }
        return (
            Double(counters.receivedBytes - previous.receivedBytes) / elapsed,
            Double(counters.sentBytes - previous.sentBytes) / elapsed
        )
    }
}
