import Darwin
import Foundation
import MacDogPowerUIBridge

enum ExternalSmartDriveProtocol: String, Equatable, Sendable {
    case nvme
    case ata
}

enum ExternalSmartHealthStatus: Equatable, Sendable {
    case healthy
    case warning
}

struct ExternalSmartMetrics: Equatable, Sendable {
    let driveProtocol: ExternalSmartDriveProtocol
    let healthStatus: ExternalSmartHealthStatus
    let temperatureCelsius: Int?
    let remainingLifePercent: Int?
    let badSectorCount: UInt64?

    var summaryLine: String {
        var parts: [String] = [
            healthStatus == .healthy ? "S.M.A.R.T. 정상" : "S.M.A.R.T. 주의"
        ]
        if let temperatureCelsius {
            parts.append("\(temperatureCelsius)°C")
        }
        switch driveProtocol {
        case .nvme:
            if let remainingLifePercent {
                parts.append("수명 \(remainingLifePercent)%")
            }
        case .ata:
            if let badSectorCount {
                parts.append("불량섹터 \(badSectorCount)")
            }
        }
        return parts.joined(separator: " · ")
    }
}

struct ExternalSmartVolumeSnapshot: Equatable, Sendable {
    let volumeName: String
    let volumeURL: URL
    let usedPercent: Double
    let usedBytes: UInt64
    let totalBytes: UInt64
    let smart: ExternalSmartMetrics
}

struct ExternalSmartStorageSnapshot: Equatable, Sendable {
    let primary: ExternalSmartVolumeSnapshot
    let additionalVolumeCount: Int

    var volumeTitle: String {
        if additionalVolumeCount > 0 {
            return "\(primary.volumeName) +\(additionalVolumeCount)"
        }
        return primary.volumeName
    }

    var capacitySummary: String {
        "사용 \(Self.formatBytes(primary.usedBytes)) / 전체 \(Self.formatBytes(primary.totalBytes))"
    }

    var usageSummary: String {
        "\(volumeTitle) · \(Self.formatPercent(primary.usedPercent))%"
    }

    static func selectPrimary(from volumes: [ExternalSmartVolumeSnapshot]) -> ExternalSmartStorageSnapshot? {
        guard !volumes.isEmpty else { return nil }
        let sorted = volumes.sorted { lhs, rhs in
            let lhsWarn = lhs.smart.healthStatus == .warning
            let rhsWarn = rhs.smart.healthStatus == .warning
            if lhsWarn != rhsWarn {
                return lhsWarn
            }
            return lhs.volumeName.localizedStandardCompare(rhs.volumeName) == .orderedAscending
        }
        guard let first = sorted.first else { return nil }
        return ExternalSmartStorageSnapshot(
            primary: first,
            additionalVolumeCount: max(sorted.count - 1, 0)
        )
    }

    static func parseNVMeSmartData(_ data: Data) -> ExternalSmartMetrics? {
        guard data.count >= 6 else { return nil }
        let bytes = [UInt8](data)
        let criticalWarning = bytes[0]
        let temperatureKelvin = UInt16(bytes[1]) | (UInt16(bytes[2]) << 8)
        let percentageUsed = Int(bytes[5])

        let temperatureCelsius: Int? = (200...450).contains(temperatureKelvin)
            ? Int(temperatureKelvin) - 273
            : nil
        let remainingLifePercent: Int? = (0...255).contains(percentageUsed)
            ? max(0, 100 - percentageUsed)
            : nil

        return ExternalSmartMetrics(
            driveProtocol: .nvme,
            healthStatus: criticalWarning == 0 ? .healthy : .warning,
            temperatureCelsius: temperatureCelsius,
            remainingLifePercent: remainingLifePercent,
            badSectorCount: nil
        )
    }

    static func parseATASmartData(_ data: Data, thresholdExceeded: Bool) -> ExternalSmartMetrics? {
        guard data.count >= 362 else { return nil }
        let bytes = [UInt8](data)

        var temperature194: Int?
        var temperature190: Int?
        var reallocatedSectors: UInt64?
        var pendingSectors: UInt64?
        var uncorrectableSectors: UInt64?

        for index in 0..<30 {
            let base = 2 + (index * 12)
            let attributeID = bytes[base]
            guard attributeID != 0 else { continue }

            var rawValue: UInt64 = 0
            for byteOffset in 0..<6 {
                rawValue |= UInt64(bytes[base + 5 + byteOffset]) << UInt64(byteOffset * 8)
            }

            switch attributeID {
            case 194:
                let celsius = Int(bytes[base + 5])
                if (1...110).contains(celsius) {
                    temperature194 = celsius
                }
            case 190:
                let celsius = Int(bytes[base + 5])
                if (1...110).contains(celsius) {
                    temperature190 = celsius
                }
            case 5:
                reallocatedSectors = rawValue
            case 197:
                pendingSectors = rawValue
            case 198:
                uncorrectableSectors = rawValue
            default:
                break
            }
        }

        let badSectorValues = [reallocatedSectors, pendingSectors, uncorrectableSectors].compactMap { $0 }
        let badSectorCount: UInt64? = badSectorValues.isEmpty
            ? nil
            : badSectorValues.reduce(0) { partial, next in
                let (sum, overflow) = partial.addingReportingOverflow(next)
                return overflow ? UInt64.max : sum
            }

        let hasPendingOrUncorrectable = (pendingSectors ?? 0) > 0 || (uncorrectableSectors ?? 0) > 0
        let healthStatus: ExternalSmartHealthStatus = (thresholdExceeded || hasPendingOrUncorrectable)
            ? .warning
            : .healthy

        return ExternalSmartMetrics(
            driveProtocol: .ata,
            healthStatus: healthStatus,
            temperatureCelsius: temperature194 ?? temperature190,
            remainingLifePercent: nil,
            badSectorCount: badSectorCount
        )
    }

    static func capture() -> ExternalSmartStorageSnapshot? {
        let resourceKeys: [URLResourceKey] = [
            .volumeNameKey,
            .volumeIsInternalKey,
            .volumeIsLocalKey,
            .volumeIsBrowsableKey,
            .volumeTotalCapacityKey,
            .volumeAvailableCapacityForImportantUsageKey,
            .volumeAvailableCapacityKey
        ]
        guard let urls = FileManager.default.mountedVolumeURLs(
            includingResourceValuesForKeys: resourceKeys,
            options: [.skipHiddenVolumes]
        ) else {
            return nil
        }

        var detected: [ExternalSmartVolumeSnapshot] = []
        var seenBSDDevices = Set<String>()

        for url in urls {
            guard let values = try? url.resourceValues(forKeys: Set(resourceKeys)) else {
                continue
            }
            guard values.volumeIsInternal != true else { continue }
            guard values.volumeIsLocal != false else { continue }

            guard let bsdName = bsdName(forVolumeURL: url) else { continue }
            guard seenBSDDevices.insert(bsdName).inserted else { continue }

            var rawReading = MDExternalSmartRawReading()
            guard MDReadExternalSmartForBSDName(bsdName, &rawReading) else { continue }

            let parsedSmart = parseRawReading(rawReading)
            guard let parsedSmart else { continue }

            guard let totalCapacity = values.volumeTotalCapacity, totalCapacity > 0 else { continue }
            let availableBytes: UInt64
            if let important = values.volumeAvailableCapacityForImportantUsage, important >= 0 {
                availableBytes = UInt64(important)
            } else if let standard = values.volumeAvailableCapacity, standard >= 0 {
                availableBytes = UInt64(standard)
            } else {
                continue
            }
            let totalBytes = UInt64(totalCapacity)
            let usedBytes = totalBytes > availableBytes ? totalBytes - availableBytes : 0
            let usedPercent = min(max((Double(usedBytes) / Double(totalBytes)) * 100, 0), 100)
            let volumeName = values.volumeName?.trimmingCharacters(in: .whitespacesAndNewlines)
            let displayName = (volumeName?.isEmpty == false ? volumeName! : url.lastPathComponent)

            detected.append(
                ExternalSmartVolumeSnapshot(
                    volumeName: displayName,
                    volumeURL: url,
                    usedPercent: usedPercent,
                    usedBytes: usedBytes,
                    totalBytes: totalBytes,
                    smart: parsedSmart
                )
            )
        }

        return selectPrimary(from: detected)
    }

    static func captureInternal(forPath path: String = NSHomeDirectory()) -> ExternalSmartMetrics? {
        guard let bsdName = bsdName(forVolumeURL: URL(fileURLWithPath: path)) else {
            return nil
        }
        var rawReading = MDExternalSmartRawReading()
        guard MDReadInternalSmartForBSDName(bsdName, &rawReading) else {
            return nil
        }
        return parseRawReading(rawReading)
    }

    private static func parseRawReading(_ rawReading: MDExternalSmartRawReading) -> ExternalSmartMetrics? {
        let rawLength = min(Int(rawReading.rawDataLength), 512)
        let rawData = withUnsafeBytes(of: rawReading.rawData) { buffer in
            Data(buffer.prefix(rawLength))
        }

        switch rawReading.protocol {
        case .nvMe:
            return parseNVMeSmartData(rawData)
        case .ATA:
            return parseATASmartData(rawData, thresholdExceeded: rawReading.ataThresholdExceeded.boolValue)
        case .none:
            return nil
        @unknown default:
            return nil
        }
    }

    private static func bsdName(forVolumeURL url: URL) -> String? {
        var fs = statfs()
        guard statfs(url.path, &fs) == 0 else { return nil }
        let mountFrom = withUnsafeBytes(of: fs.f_mntfromname) { rawBuffer -> String in
            let bytes = rawBuffer.bindMemory(to: UInt8.self).prefix { $0 != 0 }
            return String(decoding: bytes, as: UTF8.self)
        }
        guard mountFrom.hasPrefix("/dev/") else { return nil }
        let bsd = String(mountFrom.dropFirst("/dev/".count))
        return bsd.isEmpty ? nil : bsd
    }

    private static func formatPercent(_ value: Double) -> String {
        if value.rounded() == value {
            return String(Int(value))
        }
        return String(format: "%.1f", value)
    }

    private static func formatBytes(_ value: UInt64) -> String {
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
}
