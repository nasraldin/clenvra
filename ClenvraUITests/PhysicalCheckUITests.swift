import XCTest

/// Opt-in only. Supply the UUID of an idle external test volume on a dedicated drive.
/// Eject affects the whole drive. Never fall back to the first tile or to Eject All.
final class PhysicalCheckUITests: XCTestCase {
    @MainActor
    func testDrive() throws {
        let uuid = ProcessInfo.processInfo.environment["CLENVRA_EJECT_VOLUME_UUID"] ?? ""
        try XCTSkipUnless(UUID(uuidString: uuid) != nil)
        continueAfterFailure = false
        let keys: Set<URLResourceKey> = [.volumeUUIDStringKey, .volumeIsInternalKey, .volumeIsLocalKey, .volumeNameKey]
        func target() throws -> URL {
            let urls =
                FileManager.default.mountedVolumeURLs(
                    includingResourceValuesForKeys: Array(keys), options: [.skipHiddenVolumes]) ?? []
            let matches = urls.filter { (try? $0.resourceValues(forKeys: keys).volumeUUIDString) == uuid }
            XCTAssertEqual(matches.count, 1)
            let url = try XCTUnwrap(matches.first)
            let values = try url.resourceValues(forKeys: keys)
            XCTAssertEqual(values.volumeIsInternal, false)
            XCTAssertEqual(values.volumeIsLocal, true)
            XCTAssertTrue(url.path.hasPrefix("/Volumes/"))
            return url
        }
        let volume = try target()
        let name = try XCTUnwrap(volume.resourceValues(forKeys: keys).volumeName)
        let app = launchApp(language: "en", appearance: .dark)
        defer { app.terminate() }
        open(section: "disks", in: app)
        let scan = app.buttons["review.scan"].firstMatch
        if scan.exists { scan.click() }
        let tiles = app.buttons.matching(NSPredicate(format: "identifier == 'disks.tile' AND label == %@", name))
        let tile = tiles.firstMatch
        XCTAssertTrue(tile.waitForExistence(timeout: 10))
        XCTAssertEqual(tiles.count, 1)
        tile.rightClick()
        app.menuItems["Show Details"].firstMatch.click()
        let eject = app.buttons["Eject"].firstMatch
        XCTAssertTrue(eject.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["External Drive"].firstMatch.exists)
        XCTAssertTrue(app.staticTexts[volume.path(percentEncoded: false)].firstMatch.exists)
        XCTAssertEqual(try target(), volume)
        eject.click()
        XCTAssertTrue(app.staticTexts["Eject complete"].firstMatch.waitForExistence(timeout: 20))
        XCTAssertTrue(tile.waitForNonExistence(timeout: 5))
        XCTAssertFalse(eject.exists)
        XCTAssertFalse(FileManager.default.fileExists(atPath: volume.path))
    }
}
