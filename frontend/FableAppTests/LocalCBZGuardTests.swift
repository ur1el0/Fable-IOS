import XCTest
@testable import FableApp

final class LocalCBZGuardTests: XCTestCase {
    func testRejectsZipSlipAbsoluteDriveAndNullPaths() {
        XCTAssertThrowsError(try LocalCBZGuard.validateEntryPath("../evil.jpg"))
        XCTAssertThrowsError(try LocalCBZGuard.validateEntryPath("chapter/../../etc/passwd.png"))
        XCTAssertThrowsError(try LocalCBZGuard.validateEntryPath("/abs/path/01.jpg"))
        XCTAssertThrowsError(try LocalCBZGuard.validateEntryPath("\\windows\\01.jpg"))
        XCTAssertThrowsError(try LocalCBZGuard.validateEntryPath("C:/Users/comic/01.png"))
        XCTAssertThrowsError(try LocalCBZGuard.validateEntryPath("01.jpg\0.txt"))
    }

    func testAllowsSafeImagesAndSkipsMetadataOrDisallowedExtensions() throws {
        XCTAssertEqual(try LocalCBZGuard.validateEntryPath("vol1/01.jpg"), "vol1/01.jpg")
        XCTAssertEqual(try LocalCBZGuard.validateEntryPath("./page_2.PNG"), "page_2.PNG")
        XCTAssertEqual(try LocalCBZGuard.validateEntryPath("ch01/03.webp"), "ch01/03.webp")
        XCTAssertEqual(try LocalCBZGuard.validateEntryPath("04.jpeg"), "04.jpeg")

        XCTAssertNil(try LocalCBZGuard.validateEntryPath("vol1/"))
        XCTAssertNil(try LocalCBZGuard.validateEntryPath("__MACOSX/._01.jpg"))
        XCTAssertNil(try LocalCBZGuard.validateEntryPath(".hidden.png"))
        XCTAssertNil(try LocalCBZGuard.validateEntryPath("ComicInfo.xml"))
        XCTAssertNil(try LocalCBZGuard.validateEntryPath("payload.sh"))
        XCTAssertNil(try LocalCBZGuard.validateEntryPath("notes.txt"))
    }

    func testSymlinkDetectionRejectsUnixSymlinkEntries() {
        let symlinkAttr: UInt32 = (0o120777 << 16)
        let regularFileAttr: UInt32 = (0o100644 << 16)
        XCTAssertTrue(LocalCBZGuard.isSymlink(externalFileAttributes: symlinkAttr))
        XCTAssertFalse(LocalCBZGuard.isSymlink(externalFileAttributes: regularFileAttr))
    }

    func testArchiveLimitsEnforceEntryCountAndSizeCaps() {
        XCTAssertNoThrow(try LocalCBZGuard.validateArchiveLimits(
            entryCount: LocalCBZGuard.maxEntryCount,
            totalUncompressedBytes: LocalCBZGuard.maxTotalUncompressedBytes
        ))
        XCTAssertThrowsError(try LocalCBZGuard.validateArchiveLimits(
            entryCount: LocalCBZGuard.maxEntryCount + 1,
            totalUncompressedBytes: 1_024
        ))
        XCTAssertThrowsError(try LocalCBZGuard.validateArchiveLimits(
            entryCount: 1,
            totalUncompressedBytes: LocalCBZGuard.maxTotalUncompressedBytes + 1
        ))
        XCTAssertThrowsError(try LocalCBZGuard.validateArchiveLimits(
            entryCount: 1,
            totalUncompressedBytes: -1
        ))
    }

    func testNaturalSortOrdersPagesNumerically() {
        let raw = ["page10.jpg", "page2.jpg", "page1.jpg", "page20.jpg", "page3.jpg"]
        XCTAssertEqual(
            LocalCBZGuard.naturalSort(raw),
            ["page1.jpg", "page2.jpg", "page3.jpg", "page10.jpg", "page20.jpg"]
        )
    }

    func testLocalComicFileURLRestrictsToRootDirectory() {
        let root = URL(fileURLWithPath: "/tmp/fable-test-comics", isDirectory: true)
        let inside = root.appendingPathComponent("series-1/page_0001.jpg")
        let escape = root.appendingPathComponent("../other/secret.jpg")
        XCTAssertTrue(LocalCBZGuard.isLocalComicFileURL(inside, rootDirectory: root))
        XCTAssertFalse(LocalCBZGuard.isLocalComicFileURL(escape, rootDirectory: root))
        XCTAssertFalse(LocalCBZGuard.isLocalComicFileURL(URL(string: "https://example.com/a.jpg")!, rootDirectory: root))
    }
}
