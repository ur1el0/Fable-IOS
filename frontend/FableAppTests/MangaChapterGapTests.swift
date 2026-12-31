import XCTest
@testable import FableApp

final class MangaChapterGapTests: XCTestCase {
    private func makeChapter(number: Int, storyId: UUID = UUID()) -> Chapter {
        Chapter(storyId: storyId, chapterNumber: number, title: "Chapter \(number)")
    }

    func testDetectsNoGapsForContiguousOrSingleChapters() {
        let storyId = UUID()
        XCTAssertTrue(MangaChapterGapDetector.detectGaps(in: []).isEmpty)
        XCTAssertTrue(MangaChapterGapDetector.detectGaps(in: [makeChapter(number: 1, storyId: storyId)]).isEmpty)
        let contiguous = [1, 2, 3, 4].map { makeChapter(number: $0, storyId: storyId) }
        XCTAssertTrue(MangaChapterGapDetector.detectGaps(in: contiguous).isEmpty)
    }

    func testDetectsSingleAndMultiChapterGapsAndMessages() {
        let storyId = UUID()
        let chapters = [1, 2, 4, 78, 109].map { makeChapter(number: $0, storyId: storyId) }
        let gaps = MangaChapterGapDetector.detectGaps(in: chapters)

        XCTAssertEqual(gaps.count, 3)
        XCTAssertEqual(gaps[0], MangaChapterGap(previousChapterNumber: 2, nextChapterNumber: 4))
        XCTAssertEqual(gaps[0].missingCount, 1)
        XCTAssertTrue(gaps[0].message.contains("Chapter 3 is unavailable"))

        XCTAssertEqual(gaps[2], MangaChapterGap(previousChapterNumber: 78, nextChapterNumber: 109))
        XCTAssertEqual(gaps[2].missingCount, 30)
        XCTAssertTrue(gaps[2].message.contains("Chapters 79–108"))
    }

    func testGapPrecedingAndFollowingMatchReaderIndex() {
        let storyId = UUID()
        let chapters = [77, 78, 109, 110].map { makeChapter(number: $0, storyId: storyId) }

        XCTAssertNil(MangaChapterGapDetector.gapPreceding(chapterIndex: 0, in: chapters))
        XCTAssertEqual(
            MangaChapterGapDetector.gapFollowing(chapterIndex: 1, in: chapters),
            MangaChapterGap(previousChapterNumber: 78, nextChapterNumber: 109)
        )
        XCTAssertEqual(
            MangaChapterGapDetector.gapPreceding(chapterIndex: 2, in: chapters),
            MangaChapterGap(previousChapterNumber: 78, nextChapterNumber: 109)
        )
        XCTAssertNil(MangaChapterGapDetector.gapFollowing(chapterIndex: 2, in: chapters))
    }

    func testDeterministicUUIDv5MatchesBackendContract() {
        // Verified against Python uuid.uuid5(UUID("e819b12e-84cb-4d9b-a359-52e8964e528b"), ...)
        let storyUUID = MangaUUIDv5.storyID(mangaId: "manga-ja-1")
        XCTAssertEqual(storyUUID.uuidString.lowercased(), "2096fb1a-401d-5824-a45c-f30415701264")
        let chapterUUID = MangaUUIDv5.chapterID(chapterId: "ch-1")
        XCTAssertEqual(chapterUUID.uuidString.lowercased(), "0afcf0a6-af61-5428-8c24-43732f019406")
        XCTAssertNotEqual(storyUUID, MangaUUIDv5.storyID(mangaId: "manga-ja-2"))
    }
}
