public import Darwin
import Foundation

/// WidgetKit extensions can outlive their host app and have no NSRunningApplication to quit.
/// Only the exact current-user widget reviewed for an uninstall may receive a termination request.
public struct WidgetProcess: Sendable, Equatable {
    public let pid: pid_t
    private let executable: String
    private let startSeconds: UInt64
    private let startMicros: UInt64

    public static func running(in app: String) -> [WidgetProcess] {
        guard app.hasSuffix(".app"), (try? PathPolicy.components(of: app)) != nil else { return [] }
        let prefix = app + "/Contents/PlugIns/"
        return (OwnerActivity.currentProcesses() ?? []).compactMap { pid, path in
            guard path.hasPrefix(prefix) else { return nil }
            let parts = path.dropFirst(prefix.count).split(separator: "/")
            guard parts.count == 4, parts[0].hasSuffix(".appex"), parts[1] == "Contents", parts[2] == "MacOS"
            else { return nil }
            let plist = URL(filePath: prefix + parts[0] + "/Contents/Info.plist")
            guard let data = try? Data(contentsOf: plist),
                let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
                info["CFBundleExecutable"] as? String == String(parts[3]),
                let ext = info["NSExtension"] as? [String: Any],
                ext["NSExtensionPointIdentifier"] as? String == "com.apple.widgetkit-extension"
            else { return nil }
            return WidgetProcess(pid: pid, executable: path)
        }
    }

    private init?(pid: pid_t, executable: String) {
        guard pid > 1, pid != getpid() else { return nil }
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.stride)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size,
            info.pbi_uid == getuid(), info.pbi_start_tvsec > 0
        else { return nil }
        var buffer = [UInt8](repeating: 0, count: 4 * Int(MAXPATHLEN))
        let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        guard length > 0, String(decoding: buffer.prefix(Int(length)), as: UTF8.self) == executable else { return nil }
        self.pid = pid
        self.executable = executable
        startSeconds = info.pbi_start_tvsec
        startMicros = info.pbi_start_tvusec
    }

    public var isRunning: Bool { WidgetProcess(pid: pid, executable: executable) == self }

    /// Never force quit, escalate privileges or target a replacement instance.
    public func requestStop() {
        guard isRunning else { return }
        _ = kill(pid, SIGTERM)
    }
}
