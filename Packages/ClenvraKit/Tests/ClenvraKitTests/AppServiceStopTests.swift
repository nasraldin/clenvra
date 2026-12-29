import Darwin
import Foundation
import Testing

@testable import ClenvraKit

@Suite("Uninstall background services")
struct AppServiceStopTests {
    let agent = AppServiceStop.Job(
        label: "org.example.Monitor.agent", program: "Contents/Library/LoginItems/Monitor.app/Contents/MacOS/Monitor",
        system: false, pid: 104, started: 27)
    let daemon = AppServiceStop.Job(
        label: "org.example.Daemon", program: "Contents/Resources/Daemon", system: true, pid: 205, started: 45)
    let launchctl = "/bin/launchctl"

    func listing(_ job: AppServiceStop.Job) -> String {
        """
        \tstate = running
        \tprogram identifier = \(job.program) (mode: 2)
        \tparent bundle identifier = org.example.Test
        \tpid = \(job.pid)
        """
    }

    @Test("A different PID, program, parent app or invalid label cannot be stopped")
    func mismatches() {
        let output = listing(daemon)
        #expect(daemon.matches(output, bundleID: "org.example.Test"))
        for text in [
            output.replacingOccurrences(of: "205", with: "2050"),
            output.replacingOccurrences(of: "Test", with: "Another"),
            output.replacingOccurrences(of: "Daemon", with: "Other"), "",
        ] {
            #expect(!daemon.matches(text, bundleID: "org.example.Test"))
        }
        for name in ["com.apple.example", "com.jamf.test", "../any", "-option", "", HelperIdentity.helperIdentifier] {
            #expect(!AppServiceStop.allowed(name))
        }
    }

    @Test("Stop the exact login agent before the system daemon, without a persistent disable")
    func order() async {
        let runner = FakeCommandRunner()
        for job in [agent, daemon] {
            let target = job.target(uid: 501)
            runner.stub(launchctl, ["print", target], stdout: listing(job))
            runner.stub(launchctl, ["bootout", target])
        }
        let result = await AppServiceStop.stop(
            [agent, daemon], bundleID: "org.example.Test", uid: 501, runner: runner, current: { _ in true })
        #expect(result == .done)
        #expect(
            runner.commands.map(\.arguments) == [
                ["print", "gui/501/org.example.Monitor.agent"], ["bootout", "gui/501/org.example.Monitor.agent"],
                ["print", "system/org.example.Daemon"], ["bootout", "system/org.example.Daemon"],
            ])
    }

    @Test("If unloading the agent fails, leave the daemon alone and report failure")
    func failedAgent() async {
        let runner = FakeCommandRunner()
        let target = agent.target(uid: 501)
        runner.stub(launchctl, ["print", target], stdout: listing(agent))
        runner.stub(launchctl, ["bootout", target], status: 5)
        let result = await AppServiceStop.stop(
            [agent, daemon], bundleID: "org.example.Test", uid: 501, runner: runner, current: { _ in true })
        #expect(result == .failed)
        #expect(runner.commands.map(\.arguments) == [["print", target], ["bootout", target]])
    }

    @Test("A restarted process or a different launchd registration blocks the operation")
    func restarted() async {
        for unchanged in [true, false] {
            let runner = FakeCommandRunner()
            runner.stub(launchctl, ["print", daemon.target(uid: 501)], stdout: listing(unchanged ? agent : daemon))
            let result = await AppServiceStop.stop(
                [daemon], bundleID: "org.example.Test", uid: 501, runner: runner, current: { _ in unchanged })
            #expect(result == .changedSinceReview)
            #expect(!runner.commands.contains { $0.arguments.first == "bootout" })
        }
    }
}
