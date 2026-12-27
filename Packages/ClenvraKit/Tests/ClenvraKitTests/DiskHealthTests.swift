import Foundation
import Testing

@testable import ClenvraKit

struct DiskHealthTests {
    private func sample(_ readings: [String: Int], status: String = "Verified") -> DiskHealth {
        DiskHealth(
            id: "disk1", disk: ["Partitions": [["DeviceIdentifier": "disk1s2"]]],
            info: ["SMARTStatus": status, "SMARTDeviceSpecificKeysMayVaryNotGuaranteed": readings],
            containers: ["disk1s2", "disk10s2"].map {
                ["PhysicalStores": [["DeviceIdentifier": $0]], "Volumes": [["Name": $0]]]
            },
            hardware: ["NVMe": true])
    }

    @Test func nvmeUnits() {
        let drive = sample(["TEMPERATURE": 307, "PERCENTAGE_USED": 5, "DATA_UNITS_READ_0": 1000, "POWER_CYCLES_0": 12])
        #expect(drive.volumes == ["disk1s2"])
        #expect(drive.temperature == 34)
        #expect(drive.remainingLife == 95)
        #expect(drive.transferBytes(written: false) == 512_000_000)
        #expect(drive.counters["POWER_CYCLES"] == 12)
        #expect(drive.status == .verified)
    }
    @Test func partialReports() {
        let drive = sample(
            ["TEMPERATURE": 0, "DATA_UNITS_READ_0": 100, "DATA_UNITS_READ_1": 1], status: "Not Supported")
        #expect(drive.status == .unavailable)
        #expect(drive.temperature == nil)
        #expect(drive.remainingLife == nil)
        #expect(drive.transferBytes(written: false) == nil)
    }
    @Test func alerts() {
        #expect(sample(["PERCENTAGE_USED": 113]).remainingLife == 0)
        #expect(sample(["AVAILABLE_SPARE": 4, "AVAILABLE_SPARE_THRESHOLD": 10]).status == .warning)
        #expect(sample(["MEDIA_ERRORS_0": 1]).status == .warning)
        #expect(sample([:], status: "Failing").status == .warning)
    }
}
