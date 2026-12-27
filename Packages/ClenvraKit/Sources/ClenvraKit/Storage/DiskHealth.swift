import Foundation
import IOKit

/// A physical drive, independent of the volumes mounted from it.
public struct DiskHealth: Identifiable, Sendable {
    public enum Status: Sendable { case verified, warning, unavailable }
    public let id: String
    public let model: String
    public let serial: String?
    public let firmware: String?
    public let vendor: String?
    public let connection: String?
    public let scheme: String?
    public let isInternal: Bool?
    public let solidState: Bool?
    public let rotationRate: Int?
    public let capacity: Int64?
    public let blockSize: Int?
    public let volumes: [String]
    public let smartStatus: String?
    public let nvme: Bool
    public let counters: [String: UInt64]
    public let readFailed: Bool

    public var status: Status {
        if smartStatus == "Failing" || smartStatus == "Failed" || (counters["CRITICAL_WARNING"] ?? 0) != 0 {
            return .warning
        }
        if let spare = counters["AVAILABLE_SPARE"], let minimum = counters["AVAILABLE_SPARE_THRESHOLD"], spare < minimum
        {
            return .warning
        }
        if (counters["MEDIA_ERRORS"] ?? 0) > 0 || (counters["PERCENTAGE_USED"] ?? 0) >= 100 { return .warning }
        return smartStatus == "Verified" ? .verified : .unavailable
    }

    public var temperature: Int? {
        guard let kelvin = counters["TEMPERATURE"], (200...500).contains(kelvin) else { return nil }
        return Int(kelvin) - 273
    }

    public var remainingLife: Int? {
        counters["PERCENTAGE_USED"].map { 100 - Int(min(100, $0)) }
    }

    // NVMe data units are thousands of 512-byte units, irrespective of sector size.
    public func transferBytes(written: Bool) -> Int64? {
        guard let count = counters[written ? "DATA_UNITS_WRITTEN" : "DATA_UNITS_READ"] else { return nil }
        let bytes = count.multipliedReportingOverflow(by: 512_000)
        return bytes.overflow ? nil : Int64(exactly: bytes.partialValue)
    }

    init(id: String, disk: [String: Any], info: [String: Any], containers: [[String: Any]], hardware: [String: Any]) {
        self.id = id
        readFailed = info.isEmpty
        model = info["MediaName"] as? String ?? hardware["Product Name"] as? String ?? id
        serial = hardware["Serial Number"] as? String
        firmware = hardware["Product Revision Level"] as? String
        vendor = hardware["Vendor Name"] as? String
        connection = info["BusProtocol"] as? String
        scheme = disk["Content"] as? String
        isInternal = info["Internal"] as? Bool
        solidState = info["SolidState"] as? Bool
        rotationRate = hardware["Rotation Rate"] as? Int
        capacity = info["TotalSize"] as? Int64 ?? disk["Size"] as? Int64
        blockSize = info["DeviceBlockSize"] as? Int
        smartStatus = info["SMARTStatus"] as? String
        let partitions = disk["Partitions"] as? [[String: Any]] ?? []
        let stores = Set(partitions.compactMap { $0["DeviceIdentifier"] as? String } + [id])
        var names = ([disk] + partitions).compactMap { $0["VolumeName"] as? String }
        for container in containers {
            let physical = container["PhysicalStores"] as? [[String: Any]] ?? []
            guard physical.contains(where: { stores.contains($0["DeviceIdentifier"] as? String ?? "") }) else {
                continue
            }
            for volume in container["Volumes"] as? [[String: Any]] ?? [] {
                if let name = volume["Name"] as? String { names.append(name) }
            }
        }
        volumes = Set(names.filter { !$0.isEmpty }).sorted()
        let raw = info["SMARTDeviceSpecificKeysMayVaryNotGuaranteed"] as? [String: Any] ?? [:]
        nvme = hardware["NVMe"] as? Bool == true || raw["AVAILABLE_SPARE"] != nil || raw["DATA_UNITS_READ_0"] != nil
        var values: [String: UInt64] = [:]
        if nvme {
            // Never report the low half alone if a 128-bit counter has exceeded UInt64.
            for (key, value) in raw where !key.hasSuffix("_1") {
                let name = key.hasSuffix("_0") ? String(key.dropLast(2)) : key
                if let high = raw[name + "_1"] as? NSNumber, high.uint64Value != 0 { continue }
                if let number = value as? NSNumber { values[name] = UInt64(number.stringValue) }
            }
        }
        counters = values
    }
}

public enum DiskHealthInventory {
    private enum ProbeError: Error { case unavailable }

    @concurrent public static func read(using runner: any CommandRunning = ProcessCommandRunner()) async throws
        -> [DiskHealth]
    {
        func probe(_ arguments: [String]) async throws -> [String: Any] {
            let result = try await runner.run(
                Command(executable: "/usr/sbin/diskutil", arguments: arguments, timeout: .seconds(12)))
            guard result.exitStatus == 0, !result.outputTruncated,
                let values = try PropertyListSerialization.propertyList(
                    from: Data(result.standardOutput.utf8), format: nil) as? [String: Any]
            else { throw ProbeError.unavailable }
            return values
        }

        let list = try await probe(["list", "-plist", "physical"])
        guard let disks = list["AllDisksAndPartitions"] as? [[String: Any]] else { throw ProbeError.unavailable }
        let apfs = try? await probe(["apfs", "list", "-plist"])
        let containers = apfs?["Containers"] as? [[String: Any]] ?? []
        var drives: [DiskHealth] = []
        for disk in disks {
            try Task.checkCancellation()
            guard let id = disk["DeviceIdentifier"] as? String, id.wholeMatch(of: /disk[0-9]+/) != nil else { continue }
            let info = (try? await probe(["info", "-plist", id])) ?? [:]
            drives.append(
                DiskHealth(id: id, disk: disk, info: info, containers: containers, hardware: characteristics(id)))
        }
        return drives
    }

    // Walk up from this exact BSD device, so two identical enclosures cannot exchange serial numbers.
    private static func characteristics(_ id: String) -> [String: Any] {
        var entry = IOServiceGetMatchingService(kIOMainPortDefault, IOBSDNameMatching(kIOMainPortDefault, 0, id))
        while entry != IO_OBJECT_NULL {
            let current = entry
            defer { IOObjectRelease(current) }
            if var info = IORegistryEntryCreateCFProperty(entry, "Device Characteristics" as CFString, nil, 0)?
                .takeRetainedValue() as? [String: Any]
            {
                info["NVMe"] =
                    IOObjectConformsTo(entry, "IONVMeBlockStorageDevice") != 0
                    || IOObjectConformsTo(entry, "IOEmbeddedNVMeBlockDevice") != 0
                return info
            }
            var parent: io_registry_entry_t = 0
            guard IORegistryEntryGetParentEntry(entry, kIOServicePlane, &parent) == KERN_SUCCESS else { break }
            entry = parent
        }
        return [:]
    }
}
