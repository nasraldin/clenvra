import Darwin
import Foundation
import Testing

@testable import ClenvraKit

@Suite("Widget quit review")
struct WidgetProcessTests {
    @Test("Only the reviewed copy's WidgetKit process is stopped; other processes still block removal")
    func stopWidget() async throws {
        let scratch = try TemporaryDirectory()
        let fixture = FixtureBuilder(root: scratch.url)
        // A copied Apple system executable is rejected by macOS outside its signed location.
        let source = fixture.url("widget.c")
        let program = fixture.url("widget")
        try Data("#include <unistd.h>\nint main(void) { sleep(60); return 0; }".utf8).write(to: source)
        let compiler = Process()
        compiler.executableURL = URL(filePath: "/usr/bin/xcrun")
        compiler.arguments = ["clang", source.path, "-o", program.path]
        try compiler.run()
        compiler.waitUntilExit()
        try #require(compiler.terminationStatus == 0)

        func launch(_ app: String, point: String) throws -> Process {
            let ext = "\(app).app/Contents/PlugIns/Clock.appex/Contents"
            let directory = try fixture.directory(ext + "/MacOS")
            let executable = directory.appending(path: "Clock")
            try FileManager.default.copyItem(at: program, to: executable)
            let info: [String: Any] = [
                "CFBundleExecutable": "Clock", "NSExtension": ["NSExtensionPointIdentifier": point],
            ]
            try PropertyListSerialization.data(fromPropertyList: info, format: .binary, options: 0)
                .write(to: fixture.url(ext + "/Info.plist"))
            let process = Process()
            process.executableURL = executable
            try process.run()
            return process
        }
        let widget = try launch("First", point: "com.apple.widgetkit-extension")
        defer { if widget.isRunning { widget.terminate() } }
        let other = try launch("Second", point: "com.apple.widgetkit-extension")
        defer { if other.isRunning { other.terminate() } }
        let share = try launch("Share", point: "com.apple.share-services")
        defer { if share.isRunning { share.terminate() } }
        func path(_ name: String) -> String { fixture.url(name + ".app").path }
        let activity = OwnerActivity(bundlePaths: ["first": path("First")])
        #expect(activity.state(of: "first") == .running)
        #expect(WidgetProcess.running(in: path("Share")).isEmpty)
        let matches = WidgetProcess.running(in: path("First"))
        #expect(matches.count == 1)
        let reviewed = try #require(matches.first)
        #expect(reviewed.pid == widget.processIdentifier)
        reviewed.requestStop()
        for _ in 0..<40 where widget.isRunning { try await Task.sleep(for: .milliseconds(50)) }
        try #require(!widget.isRunning)
        #expect(widget.terminationReason == .uncaughtSignal)
        #expect(widget.terminationStatus == SIGTERM)
        #expect(other.isRunning && share.isRunning)
        activity.invalidate()
        #expect(activity.state(of: "first") == .notRunning)
    }
}
