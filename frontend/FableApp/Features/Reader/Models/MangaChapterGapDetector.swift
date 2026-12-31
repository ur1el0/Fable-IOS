import Foundation

public nonisolated struct MangaChapterGap: Equatable, Sendable {
    public let previousChapterNumber: Int
    public let nextChapterNumber: Int

    public var missingCount: Int {
        max(0, nextChapterNumber - previousChapterNumber - 1)
    }

    public var message: String {
        if missingCount == 1 {
            return "Chapter \(previousChapterNumber + 1) is unavailable from this source (jump from Ch. \(previousChapterNumber) to Ch. \(nextChapterNumber))."
        }
        return "Chapters \(previousChapterNumber + 1)–\(nextChapterNumber - 1) are unavailable from this source (jump from Ch. \(previousChapterNumber) to Ch. \(nextChapterNumber))."
    }

    public init(previousChapterNumber: Int, nextChapterNumber: Int) {
        self.previousChapterNumber = previousChapterNumber
        self.nextChapterNumber = nextChapterNumber
    }
}

public nonisolated enum MangaChapterGapDetector {
    public static func detectGaps(in chapters: [Chapter]) -> [MangaChapterGap] {
        let sortedNumbers = Array(Set(chapters.map(\.chapterNumber))).sorted()
        guard sortedNumbers.count >= 2 else { return [] }

        var gaps: [MangaChapterGap] = []
        for idx in 1..<sortedNumbers.count {
            let prev = sortedNumbers[idx - 1]
            let next = sortedNumbers[idx]
            if next - prev > 1 {
                gaps.append(MangaChapterGap(previousChapterNumber: prev, nextChapterNumber: next))
            }
        }
        return gaps
    }

    public static func gapPreceding(chapterIndex: Int, in chapters: [Chapter]) -> MangaChapterGap? {
        guard chapters.indices.contains(chapterIndex), chapterIndex > 0 else { return nil }
        let prev = chapters[chapterIndex - 1].chapterNumber
        let curr = chapters[chapterIndex].chapterNumber
        guard curr - prev > 1 else { return nil }
        return MangaChapterGap(previousChapterNumber: prev, nextChapterNumber: curr)
    }

    public static func gapFollowing(chapterIndex: Int, in chapters: [Chapter]) -> MangaChapterGap? {
        guard chapters.indices.contains(chapterIndex), chapters.indices.contains(chapterIndex + 1) else {
            return nil
        }
        let curr = chapters[chapterIndex].chapterNumber
        let next = chapters[chapterIndex + 1].chapterNumber
        guard next - curr > 1 else { return nil }
        return MangaChapterGap(previousChapterNumber: curr, nextChapterNumber: next)
    }
}
