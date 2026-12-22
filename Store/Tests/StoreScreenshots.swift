import SwiftUI
import XCTest

@testable import ClenvraSpace

final class StoreScreenshots: XCTestCase {
    @MainActor
    func testStoreViews() async throws {
        let base = FileManager.default.homeDirectoryForCurrentUser.appending(path: UUID().uuidString)
        let root = base.appending(path: "Studio")
        defer { try? FileManager.default.removeItem(at: base) }
        let samples = [
            ("Photography", "Coast.tiff", 14), ("Photography", "Forest.tiff", 11),
            ("Film", "Short film.mov", 31), ("Film", "Trailer.mov", 7),
            ("Sound", "Piano.wav", 12), ("Sound", "Strings.wav", 9),
            ("Design", "Catalogue.pdf", 10), ("Design", "Cover.psd", 6),
            ("Archives", "Catalogue copy.pdf", 10), ("Archives", "Strings copy.wav", 9),
            ("Print", "Poster.tiff", 8), ("Research", "Field notes.pdf", 5),
            ("Exports", "Poster copy.tiff", 8), ("Exports", "Cover copy.psd", 6),
        ]
        for (directory, file, size) in samples {
            let folder = root.appending(path: directory)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try Data(repeating: UInt8(size), count: size * 1_000_000).write(to: folder.appending(path: file))
        }
        let model = SpaceModel()
        model.open(root)
        await model.work?.value
        XCTAssertEqual(model.rows.count, 8)
        model.findDuplicates()
        await model.work?.value
        XCTAssertEqual(model.comparison?.groups.count, 4)
        guard ProcessInfo.processInfo.environment["SPACE_SCREENSHOTS"] == "1" else { return }
        for language in ["en", "ar"] {
            for page in SpaceModel.Page.allCases {
                model.page = page
                let content = SpaceView(model: model)
                    .environment(\.locale, Locale(identifier: language))
                    .environment(\.layoutDirection, language == "ar" ? .rightToLeft : .leftToRight)
                    .frame(width: 1280, height: 800)
                let host = NSHostingView(rootView: content)
                let window = NSWindow(
                    contentRect: CGRect(x: 0, y: 0, width: 1280, height: 800),
                    styleMask: [.borderless], backing: .buffered, defer: false)
                window.contentView = host
                window.appearance = NSAppearance(named: .aqua)
                window.orderBack(nil)
                defer { window.orderOut(nil) }
                try await Task.sleep(for: .milliseconds(400))
                host.layoutSubtreeIfNeeded()
                let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
                host.cacheDisplay(in: host.bounds, to: bitmap)
                let jpeg = try XCTUnwrap(bitmap.representation(using: .jpeg, properties: [.compressionFactor: 0.98]))
                let attachment = XCTAttachment(data: jpeg, uniformTypeIdentifier: "public.jpeg")
                attachment.name = "space-\(language)-\(page.rawValue).jpg"
                attachment.lifetime = .keepAlways
                add(attachment)
            }
        }
    }
}
