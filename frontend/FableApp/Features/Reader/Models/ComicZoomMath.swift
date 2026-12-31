import CoreGraphics
import Foundation

public nonisolated enum ComicZoomMath {
    public static let minScale: CGFloat = 1.0
    public static let maxScale: CGFloat = 4.0
    public static let doubleTapScale: CGFloat = 2.5

    public static func clampScale(_ scale: CGFloat) -> CGFloat {
        guard scale.isFinite else { return minScale }
        let clamped = max(minScale, min(maxScale, scale))
        return (clamped * 100).rounded() / 100
    }

    public static func toggleDoubleTapZoom(currentScale: CGFloat) -> CGFloat {
        let safeScale = currentScale.isFinite ? currentScale : minScale
        return safeScale > 1.05 ? minScale : doubleTapScale
    }

    public static func clampPanOffset(
        _ offset: CGSize,
        scale: CGFloat,
        viewportSize: CGSize
    ) -> CGSize {
        let clampedScale = clampScale(scale)
        guard clampedScale > 1.01,
              viewportSize.width.isFinite,
              viewportSize.height.isFinite,
              viewportSize.width > 0,
              viewportSize.height > 0 else {
            return .zero
        }
        let maxX = max(0, ((clampedScale - 1) * viewportSize.width) / 2)
        let maxY = max(0, ((clampedScale - 1) * viewportSize.height) / 2)
        let rawX = offset.width.isFinite ? offset.width : 0
        let rawY = offset.height.isFinite ? offset.height : 0
        return CGSize(
            width: max(-maxX, min(maxX, rawX)),
            height: max(-maxY, min(maxY, rawY))
        )
    }

    public static func windowedPrefetchRange(
        currentIndex: Int,
        totalCount: Int,
        behind: Int = 2,
        ahead: Int = 4
    ) -> Range<Int> {
        guard totalCount > 0 else { return 0..<0 }
        let clampedCurrent = max(0, min(totalCount - 1, currentIndex))
        let lower = max(0, clampedCurrent - max(0, behind))
        let upper = min(totalCount - 1, clampedCurrent + max(0, ahead))
        return lower..<(upper + 1)
    }
}
