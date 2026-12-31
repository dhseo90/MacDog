import XCTest
@testable import MacDog

final class ExternalSmartStorageTests: XCTestCase {
    func testParseNVMeSmartDataHealthyWithTemperatureAndRemainingLife() {
        var raw = [UInt8](repeating: 0, count: 512)
        raw[0] = 0x00 // CRITICAL_WARNING = 0
        let kelvin: UInt16 = 312 // 39 C
        raw[1] = UInt8(kelvin & 0xFF)
        raw[2] = UInt8((kelvin >> 8) & 0xFF)
        raw[5] = 2 // PERCENTAGE_USED = 2%

        let parsed = ExternalSmartStorageSnapshot.parseNVMeSmartData(Data(raw))

        XCTAssertEqual(
            parsed,
            ExternalSmartMetrics(
                driveProtocol: .nvme,
                healthStatus: .healthy,
                temperatureCelsius: 39,
                remainingLifePercent: 98,
                badSectorCount: nil
            )
        )
        XCTAssertEqual(parsed?.summaryLine, "S.M.A.R.T. 정상 · 39°C · 수명 98%")
    }

    func testParseNVMeSmartDataWarningOmitsInvalidTemperatureAndClampsWear() {
        var raw = [UInt8](repeating: 0, count: 512)
        raw[0] = 0x02 // CRITICAL_WARNING temperature threshold
        raw[1] = 0x00
        raw[2] = 0x00 // invalid 0K
        raw[5] = 105  // >100% used

        let parsed = ExternalSmartStorageSnapshot.parseNVMeSmartData(Data(raw))

        XCTAssertEqual(parsed?.healthStatus, .warning)
        XCTAssertNil(parsed?.temperatureCelsius)
        XCTAssertEqual(parsed?.remainingLifePercent, 0)
        XCTAssertEqual(parsed?.summaryLine, "S.M.A.R.T. 주의 · 수명 0%")
    }

    func testParseATASmartDataHealthyAndWarningAttributes() {
        var healthyRaw = [UInt8](repeating: 0, count: 512)
        writeATAAttribute(into: &healthyRaw, slot: 0, id: 194, rawValue: 37)
        writeATAAttribute(into: &healthyRaw, slot: 1, id: 5, rawValue: 0)
        writeATAAttribute(into: &healthyRaw, slot: 2, id: 197, rawValue: 0)
        writeATAAttribute(into: &healthyRaw, slot: 3, id: 198, rawValue: 0)

        let healthy = ExternalSmartStorageSnapshot.parseATASmartData(Data(healthyRaw), thresholdExceeded: false)
        XCTAssertEqual(healthy?.healthStatus, .healthy)
        XCTAssertEqual(healthy?.temperatureCelsius, 37)
        XCTAssertEqual(healthy?.badSectorCount, 0)
        XCTAssertEqual(healthy?.summaryLine, "S.M.A.R.T. 정상 · 37°C · 불량섹터 0")

        var warningRaw = [UInt8](repeating: 0, count: 512)
        writeATAAttribute(into: &warningRaw, slot: 0, id: 190, rawValue: 42)
        writeATAAttribute(into: &warningRaw, slot: 1, id: 5, rawValue: 1)
        writeATAAttribute(into: &warningRaw, slot: 2, id: 197, rawValue: 2)

        let warning = ExternalSmartStorageSnapshot.parseATASmartData(Data(warningRaw), thresholdExceeded: false)
        XCTAssertEqual(warning?.healthStatus, .warning)
        XCTAssertEqual(warning?.temperatureCelsius, 42)
        XCTAssertEqual(warning?.badSectorCount, 3)
        XCTAssertEqual(warning?.summaryLine, "S.M.A.R.T. 주의 · 42°C · 불량섹터 3")
    }

    func testParseATASmartDataOmitsMissingBadSectorAttributes() {
        var raw = [UInt8](repeating: 0, count: 512)
        writeATAAttribute(into: &raw, slot: 0, id: 194, rawValue: 35)

        let parsed = ExternalSmartStorageSnapshot.parseATASmartData(Data(raw), thresholdExceeded: false)
        XCTAssertNil(parsed?.badSectorCount)
        XCTAssertEqual(parsed?.summaryLine, "S.M.A.R.T. 정상 · 35°C")
    }

    func testSelectPrimaryPrioritizesWarningVolumeAndCountsAdditionalVolumes() {
        let healthy = ExternalSmartVolumeSnapshot(
            volumeName: "AlphaSSD",
            volumeURL: URL(fileURLWithPath: "/Volumes/AlphaSSD"),
            usedPercent: 40,
            usedBytes: 400_000_000_000,
            totalBytes: 1_000_000_000_000,
            smart: ExternalSmartMetrics(
                driveProtocol: .nvme,
                healthStatus: .healthy,
                temperatureCelsius: 36,
                remainingLifePercent: 99,
                badSectorCount: nil
            )
        )
        let warning = ExternalSmartVolumeSnapshot(
            volumeName: "ZetaHDD",
            volumeURL: URL(fileURLWithPath: "/Volumes/ZetaHDD"),
            usedPercent: 65.5,
            usedBytes: 655_000_000_000,
            totalBytes: 1_000_000_000_000,
            smart: ExternalSmartMetrics(
                driveProtocol: .ata,
                healthStatus: .warning,
                temperatureCelsius: 44,
                remainingLifePercent: nil,
                badSectorCount: 4
            )
        )

        let selected = ExternalSmartStorageSnapshot.selectPrimary(from: [healthy, warning])
        XCTAssertEqual(selected?.primary.volumeName, "ZetaHDD")
        XCTAssertEqual(selected?.additionalVolumeCount, 1)
        XCTAssertEqual(selected?.volumeTitle, "ZetaHDD +1")
        XCTAssertEqual(selected?.usageSummary, "ZetaHDD +1 · 65.5%")
    }

    func testMacResourcesTabScrollsOnlyWhenExternalSmartStorageIsPresent() {
        let internalOnly = SystemMetricsSnapshot(
            capturedAt: Date(),
            cpuLoadPercent: 20,
            memoryUsedPercent: 50,
            memoryDetails: nil,
            diskUsedPercent: 60,
            diskDetails: nil,
            networkReceivedBytes: nil,
            networkSentBytes: nil,
            networkReceivedRateBytesPerSecond: nil,
            networkSentRateBytesPerSecond: nil,
            activeInterfaceCount: 1,
            primaryNetworkInterfaceName: "en0",
            localIPAddress: "127.0.0.1",
            cpuBreakdown: nil,
            battery: .unavailable,
            chargeLimitSupport: .unavailable,
            internalSmart: ExternalSmartMetrics(
                driveProtocol: .nvme,
                healthStatus: .healthy,
                temperatureCelsius: 35,
                remainingLifePercent: 99,
                badSectorCount: nil
            ),
            externalSmartStorage: nil
        )
        XCTAssertEqual(internalOnly.internalSmart?.summaryLine, "S.M.A.R.T. 정상 · 35°C · 수명 99%")
        XCTAssertFalse(
            MacDogPopoverModule.usesScrollableContent(for: .mac, systemMetrics: internalOnly)
        )

        let withExternal = SystemMetricsSnapshot(
            capturedAt: Date(),
            cpuLoadPercent: 20,
            memoryUsedPercent: 50,
            memoryDetails: nil,
            diskUsedPercent: 60,
            diskDetails: nil,
            networkReceivedBytes: nil,
            networkSentBytes: nil,
            networkReceivedRateBytesPerSecond: nil,
            networkSentRateBytesPerSecond: nil,
            activeInterfaceCount: 1,
            primaryNetworkInterfaceName: "en0",
            localIPAddress: "127.0.0.1",
            cpuBreakdown: nil,
            battery: .unavailable,
            chargeLimitSupport: .unavailable,
            externalSmartStorage: ExternalSmartStorageSnapshot(
                primary: ExternalSmartVolumeSnapshot(
                    volumeName: "ThunderSSD",
                    volumeURL: URL(fileURLWithPath: "/Volumes/ThunderSSD"),
                    usedPercent: 50,
                    usedBytes: 512 * 1024 * 1024 * 1024,
                    totalBytes: 1024 * 1024 * 1024 * 1024,
                    smart: ExternalSmartMetrics(
                        driveProtocol: .nvme,
                        healthStatus: .healthy,
                        temperatureCelsius: 38,
                        remainingLifePercent: 99,
                        badSectorCount: nil
                    )
                ),
                additionalVolumeCount: 0
            )
        )

        XCTAssertTrue(
            MacDogPopoverModule.usesScrollableContent(for: .mac, systemMetrics: withExternal)
        )
        XCTAssertFalse(
            MacDogPopoverModule.usesScrollableContent(for: .sleep, systemMetrics: withExternal)
        )
        XCTAssertFalse(
            MacDogPopoverModule.usesScrollableContent(for: .battery, systemMetrics: withExternal)
        )
        XCTAssertTrue(
            MacDogPopoverModule.usesScrollableContent(for: .settings, systemMetrics: internalOnly)
        )
    }

    private func writeATAAttribute(into bytes: inout [UInt8], slot: Int, id: UInt8, rawValue: UInt64) {
        let base = 2 + (slot * 12)
        bytes[base] = id
        for offset in 0..<6 {
            bytes[base + 5 + offset] = UInt8((rawValue >> UInt64(offset * 8)) & 0xFF)
        }
    }
}
