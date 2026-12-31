import CoreGraphics
import XCTest
@testable import FableApp

final class ComicZoomMathTests: XCTestCase {
    func testClampScaleEnforcesBoundsAndHandlesNonFinite() {
        XCTAssertEqual(ComicZoomMath.clampScale(0.2), 1.0)
        XCTAssertEqual(ComicZoomMath.clampScale(1.0), 1.0)
        XCTAssertEqual(ComicZoomMath.clampScale(2.345), 2.35)
        XCTAssertEqual(ComicZoomMath.clampScale(6.0), 4.0)
        XCTAssertEqual(ComicZoomMath.clampScale(.nan), 1.0)
        XCTAssertEqual(ComicZoomMath.clampScale(.infinity), 1.0)
    }

    func testDoubleTapToggleSwitchesBetweenDefaultAndZoomed() {
        XCTAssertEqual(ComicZoomMath.toggleDoubleTapZoom(currentScale: 1.0), 2.5)
        XCTAssertEqual(ComicZoomMath.toggleDoubleTapZoom(currentScale: 1.04), 2.5)
        XCTAssertEqual(ComicZoomMath.toggleDoubleTapZoom(currentScale: 2.5), 1.0)
        XCTAssertEqual(ComicZoomMath.toggleDoubleTapZoom(currentScale: 3.2), 1.0)
    }

    func testClampPanOffsetResetsAtUnitScaleAndBoundsWhenZoomed() {
        let viewport = CGSize(width: 400, height: 800)

        XCTAssertEqual(
            ComicZoomMath.clampPanOffset(CGSize(width: 120, height: -90), scale: 1.0, viewportSize: viewport),
            .zero
        )

        // At 2.0x on 400x800, maxX = 200 and maxY = 400
        let clamped = ComicZoomMath.clampPanOffset(
            CGSize(width: 500, height: -650),
            scale: 2.0,
            viewportSize: viewport
        )
        XCTAssertEqual(clamped, CGSize(width: 200, height: -400))

        XCTAssertEqual(
            ComicZoomMath.clampPanOffset(CGSize(width: CGFloat.nan, height: 50), scale: 2.0, viewportSize: viewport),
            CGSize(width: 0, height: 50)
        )
    }

    func testWindowedPrefetchRangeStaysBoundedAroundCurrentPanel() {
        XCTAssertEqual(ComicZoomMath.windowedPrefetchRange(currentIndex: 0, totalCount: 0), 0..<0)
        XCTAssertEqual(ComicZoomMath.windowedPrefetchRange(currentIndex: 0, totalCount: 20), 0..<5)
        XCTAssertEqual(ComicZoomMath.windowedPrefetchRange(currentIndex: 5, totalCount: 20), 3..<10)
        XCTAssertEqual(ComicZoomMath.windowedPrefetchRange(currentIndex: 19, totalCount: 20), 17..<20)
        XCTAssertEqual(ComicZoomMath.windowedPrefetchRange(currentIndex: 1, totalCount: 3), 0..<3)
    }
}
