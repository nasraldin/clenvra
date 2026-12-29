import Darwin
import Foundation

/// A review of running, bundle-relative ServiceManagement jobs. No caller-supplied launchctl arguments.
public struct AppServiceStop: Codable, Sendable, Equatable {
    let path: String
    let bundleID: String
    let snapshot: FileSnapshot
    let jobs: [Job]
    public var names: [String] { jobs.map { ($0.program as NSString).lastPathComponent } }
    public var needsHelper: Bool { jobs.contains(where: \.system) }

    struct Job: Codable, Sendable, Equatable {
        let label: String
        let program: String
        let system: Bool
        let pid: Int32
        let started: Int64

        func target(uid: UInt32) -> String { (system ? "system/" : "gui/\(uid)/") + label }

        /// Fail closed if launchd no longer reports the same live association.
        func matches(_ output: String, bundleID: String) -> Bool {
            let lines = Set(output.split(separator: "\n").map(String.init))
            return lines.contains("\tstate = running") && lines.contains("\tpid = \(pid)")
                && lines.contains("\tparent bundle identifier = \(bundleID)")
                && lines.contains("\tprogram identifier = \(program) (mode: 2)")
        }
    }

    static func allowed(_ name: String) -> Bool {
        let id = name.lowercased()
        return HelperService.isValidBundleID(name) && !id.hasPrefix("com.apple.")
            && !id.hasPrefix(HelperIdentity.appIdentifier) && !ManagedAgents.isManaged(identifier: name)
    }

    private static func started(_ pid: pid_t, executable: String, uid: uid_t) -> Int64? {
        guard pid > 1, pid != getpid() else { return nil }
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&mib, 4, &info, &size, nil, 0) == 0, size == MemoryLayout<kinfo_proc>.stride,
            info.kp_proc.p_pid == pid, info.kp_eproc.e_ucred.cr_uid == uid
        else { return nil }
        let start = info.kp_proc.p_un.__p_starttime
        var buffer = [UInt8](repeating: 0, count: 4 * Int(MAXPATHLEN))
        let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        guard length > 0, String(decoding: buffer.prefix(Int(length)), as: UTF8.self) == executable else { return nil }
        return Int64(start.tv_sec) * 1_000_000 + Int64(start.tv_usec)
    }

    public static func review(_ app: InstalledApp) -> Self? {
        guard let id = app.bundleIdentifier, !app.isProtected else { return nil }
        return discover(path: app.id, id: id, uid: getuid())
    }

    static func discover(path: String, id: String, uid: uid_t) -> Self? {
        guard allowed(id), path.hasSuffix(".app"), let snapshot = try? SafeWalk.resolve(path).snapshot,
            snapshot.kind == .directory, let app = AppInventory.app(at: path), app.id == path,
            app.bundleIdentifier == id, !app.isProtected,
            !ManagedAgents.isManaged(app, teamIdentifier: ManagedAgents.teamIdentifier(of: path)),
            let processes = OwnerActivity.currentProcesses()
        else { return nil }
        var jobs: [Job] = []
        // Stop the agent first, so it cannot reconnect and start the daemon again.
        for system in [false, true] {
            let folder = path + "/Contents/Library/" + (system ? "LaunchDaemons" : "LaunchAgents")
            guard let entries = try? SafeWalk.openDirectory(folder).entries() else { continue }
            for entry in entries.sorted(by: { $0.name < $1.name })
            where entry.kind == .file && entry.name.hasSuffix(".plist") {
                guard let plist = HelperService.launchPlist(at: folder + "/" + entry.name),
                    let label = plist["Label"] as? String, allowed(label),
                    let program = plist["BundleProgram"] as? String, program.hasPrefix("Contents/"),
                    (try? SafeWalk.resolve(path + "/" + program).snapshot.kind) == .file,
                    let pid = processes.first(where: { $0.path == path + "/" + program })?.pid,
                    let start = started(pid, executable: path + "/" + program, uid: system ? 0 : uid)
                else { continue }
                jobs.append(Job(label: label, program: program, system: system, pid: pid, started: start))
            }
        }
        return jobs.isEmpty ? nil : Self(path: path, bundleID: id, snapshot: snapshot, jobs: jobs)
    }

    @concurrent public func stopUserAgents() async -> LaunchItemChange {
        guard !needsHelper else { return .refused }
        return await perform(uid: getuid(), runner: ProcessCommandRunner())
    }

    func perform(uid: uid_t, runner: any CommandRunning) async -> LaunchItemChange {
        guard Self.discover(path: path, id: bundleID, uid: uid) == self else { return .changedSinceReview }
        return await Self.stop(jobs, bundleID: bundleID, uid: uid, runner: runner) { job in
            (try? SafeWalk.resolve(path).snapshot) == snapshot
                && Self.started(job.pid, executable: path + "/" + job.program, uid: job.system ? 0 : uid) == job.started
        }
    }

    static func stop(
        _ jobs: [Job], bundleID: String, uid: uid_t, runner: any CommandRunning,
        current: (Job) -> Bool
    ) async -> LaunchItemChange {
        for job in jobs {
            let target = job.target(uid: uid)
            let query = Command(executable: "/bin/launchctl", arguments: ["print", target], timeout: .seconds(5))
            guard let result = try? await runner.run(query), result.terminationReason == .exited,
                result.exitStatus == 0, !result.outputTruncated, job.matches(result.standardOutput, bundleID: bundleID),
                !Task.isCancelled, current(job)
            else { return .changedSinceReview }
            // Unload just this job. Do not persist a disabled state across reinstall.
            let stop = Command(executable: "/bin/launchctl", arguments: ["bootout", target], timeout: .seconds(15))
            guard let stopped = try? await runner.run(stop), stopped.terminationReason == .exited,
                stopped.exitStatus == 0
            else { return .failed }
        }
        return .done
    }

    @concurrent public func waitForExit() async {
        for _ in 0..<30 {
            guard !Task.isCancelled, let paths = OwnerActivity.currentProcessPaths(),
                paths.contains(where: { $0.hasPrefix(path + "/") })
            else { return }
            try? await Task.sleep(for: .milliseconds(150))
        }
    }
}
