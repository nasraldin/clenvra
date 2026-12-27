import Foundation
import IOKit
import Metal
import SystemConfiguration

struct MacSnapshot {
    static let current = MacSnapshot()
    let model: String
    let identifier: String
    let chip: String
    let graphics: String?
    let system: String
    let cores = Self.count("hw.physicalcpu") ?? ProcessInfo.processInfo.processorCount
    let coreGroups: [String: Int]
    let gpuCores: Int?
    let metalFamily: String?
    let unifiedMemory: Bool

    private init() {
        identifier = Self.info("hw.model") ?? "Mac"
        chip = Self.info("machdep.cpu.brand_string") ?? "Apple silicon"
        let device = MTLCreateSystemDefaultDevice()
        graphics = device?.name
        unifiedMemory = device?.hasUnifiedMemory == true
        metalFamily =
            device?.supportsFamily(.metal4) == true
            ? "Metal 4"
            : device?.supportsFamily(.metal3) == true ? "Metal 3" : nil
        gpuCores = Self.graphicsCoreCount()
        var groups: [String: Int] = [:]
        for index in 0..<(Self.count("hw.nperflevels") ?? 0) {
            let level = "hw.perflevel\(index)"
            if let name = Self.info("\(level).name"), let count = Self.count("\(level).physicalcpu") {
                groups[name, default: 0] += count
            }
        }
        coreGroups = groups
        let os = ProcessInfo.processInfo.operatingSystemVersion
        let version = [os.majorVersion, os.minorVersion] + (os.patchVersion > 0 ? [os.patchVersion] : [])
        let build = Self.info("kern.osversion").map { " (\($0))" } ?? ""
        system = version.map(String.init).joined(separator: ".") + build
        let entry = IORegistryEntryFromPath(kIOMainPortDefault, "IODeviceTree:/product")
        defer { if entry != 0 { IOObjectRelease(entry) } }
        if entry != 0,
            let data = IORegistryEntryCreateCFProperty(entry, "product-name" as CFString, nil, 0)?
                .takeRetainedValue() as? Data,
            let name = String(bytes: data.prefix(while: { $0 != 0 }), encoding: .utf8), !name.isEmpty
        {
            model = name
        } else {
            model = identifier
        }
    }

    private static func count(_ key: String) -> Int? {
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.size
        guard sysctlbyname(key, &value, &size, nil, 0) == 0, value > 0 else { return nil }
        return Int(value)
    }

    private static func graphicsCoreCount() -> Int? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOAccelerator"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        guard
            let count = IORegistryEntryCreateCFProperty(service, "gpu-core-count" as CFString, nil, 0)?
                .takeRetainedValue() as? Int, count > 0
        else { return nil }
        return count
    }

    /// System load in milliwatts, independent of whether the battery is charging.
    nonisolated static func systemLoadMilliwatts() -> Int64? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        guard
            let telemetry = IORegistryEntryCreateCFProperty(service, "PowerTelemetryData" as CFString, nil, 0)?
                .takeRetainedValue() as? [String: Any],
            let load = telemetry["SystemLoad"] as? Int64, load > 0, load < 1_000_000
        else { return nil }
        return load
    }

    /// Apple GPU drivers may omit their utilization counter. Missing data is distinct from idle.
    nonisolated static func gpuUsage() -> Double? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOAccelerator"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        guard
            let stats = IORegistryEntryCreateCFProperty(service, "PerformanceStatistics" as CFString, nil, 0)?
                .takeRetainedValue() as? [String: Any],
            let usage = stats["Device Utilization %"] as? NSNumber,
            (0...100).contains(usage.doubleValue)
        else { return nil }
        return usage.doubleValue
    }

    private static func info(_ key: String) -> String? {
        var size = 0
        guard sysctlbyname(key, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctlbyname(key, &buffer, &size, nil, 0) == 0 else { return nil }
        return String(decoding: buffer.prefix(while: { $0 != 0 }), as: UTF8.self)
    }

    // Never expose the serial number in the default view or in screenshots of it.
    static func serialNumber() -> String? {
        let entry = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPlatformExpertDevice"))
        guard entry != 0 else { return nil }
        defer { IOObjectRelease(entry) }
        return IORegistryEntryCreateCFProperty(entry, kIOPlatformSerialNumberKey as CFString, nil, 0)?
            .takeRetainedValue() as? String
    }
}

struct NetworkSample: Sendable {
    let interface: String
    let sent: UInt64
    let received: UInt64
    let time = ContinuousClock.now

    // Discard the interval if the interface changed or its counters were reset.
    func rates(since previous: Self?) -> (up: Int64, down: Int64)? {
        guard let previous, previous.interface == interface, sent >= previous.sent, received >= previous.received else {
            return nil
        }
        let seconds = (time - previous.time) / Duration.seconds(1)
        guard seconds > 0.1 else { return nil }
        return (Int64(Double(sent - previous.sent) / seconds), Int64(Double(received - previous.received) / seconds))
    }

    nonisolated static func read() -> Self? {
        let name = ["IPv4", "IPv6"].lazy.compactMap { family -> String? in
            let key = "State:/Network/Global/\(family)" as CFString
            let values = SCDynamicStoreCopyValue(nil, key) as? [String: Any]
            return values?["PrimaryInterface"] as? String
        }.first
        guard let name else { return nil }
        let index = if_nametoindex(name)
        guard index != 0 else { return nil }
        var mib: [Int32] = [CTL_NET, PF_LINK, NETLINK_GENERIC, IFMIB_IFDATA, Int32(index), IFDATA_GENERAL]
        var data = ifmibdata()
        var size = MemoryLayout<ifmibdata>.size
        let count = UInt32(mib.count)
        guard sysctl(&mib, count, &data, &size, nil, 0) == 0 else { return nil }
        return Self(interface: name, sent: data.ifmd_data.ifi_obytes, received: data.ifmd_data.ifi_ibytes)
    }

    static func label(for name: String) -> String {
        let interfaces = SCNetworkInterfaceCopyAll() as? [SCNetworkInterface]
        let match = interfaces?.first { SCNetworkInterfaceGetBSDName($0) as String? == name }
        return match.flatMap { SCNetworkInterfaceGetLocalizedDisplayName($0) as String? } ?? name
    }
}
