import XCTest
@testable import Qingpian

final class PreviewScrollMathTests: XCTestCase {
    private let geometry = PreviewRailGeometry(
        itemCount: 8,
        itemWidth: 46,
        spacing: 6,
        viewportWidth: 390
    )

    func testFirstAndLastThumbnailsCanBeCentred() {
        XCTAssertEqual(geometry.offset(for: 0), 0, accuracy: 0.001)
        XCTAssertEqual(geometry.offset(for: 7), geometry.maxOffset, accuracy: 0.001)
        XCTAssertEqual(
            geometry.centerX(for: 0) - geometry.offset(for: 0),
            geometry.viewportWidth / 2,
            accuracy: 0.001
        )
        XCTAssertEqual(
            geometry.centerX(for: 7) - geometry.offset(for: 7),
            geometry.viewportWidth / 2,
            accuracy: 0.001
        )
    }

    func testProgressAndOffsetRoundTrip() {
        for index in 0..<geometry.itemCount {
            let progress = CGFloat(index)
            let offset = geometry.offset(for: progress)
            XCTAssertEqual(
                geometry.progress(forOffset: offset),
                progress,
                accuracy: 0.001
            )
        }
    }

    func testIntermediateProgressMapsLinearly() {
        let offset = geometry.offset(for: 2.5)
        let expectedCenter = geometry.centerX(for: 2.5)
        XCTAssertEqual(
            offset + geometry.viewportWidth / 2,
            expectedCenter,
            accuracy: 0.001
        )
        XCTAssertEqual(
            geometry.progress(forOffset: offset),
            2.5,
            accuracy: 0.001
        )
    }

    func testProgressIsClampedToBounds() {
        XCTAssertEqual(geometry.progress(forOffset: -500), 0, accuracy: 0.001)
        XCTAssertEqual(geometry.progress(forOffset: 5000), 7, accuracy: 0.001)
        XCTAssertEqual(geometry.nearestIndex(forOffset: -500), 0)
        XCTAssertEqual(geometry.nearestIndex(forOffset: 5000), 7)
    }

    func testNearestIndexUsesRoundedCenter() {
        let nearThird = geometry.offset(for: 2.49)
        let nearFourth = geometry.offset(for: 2.51)
        XCTAssertEqual(geometry.nearestIndex(forOffset: nearThird), 2)
        XCTAssertEqual(geometry.nearestIndex(forOffset: nearFourth), 3)
    }

    func testPagerFlickMovesExactlyOnePage() {
        XCTAssertEqual(
            PreviewPagerMath.targetIndex(
                currentIndex: 2,
                proposedProgress: 2.1,
                velocityX: 2,
                itemCount: 8
            ),
            3
        )
        XCTAssertEqual(
            PreviewPagerMath.targetIndex(
                currentIndex: 2,
                proposedProgress: 1.9,
                velocityX: -2,
                itemCount: 8
            ),
            1
        )
    }

    func testPagerSlowDragRoundsToNearestPage() {
        XCTAssertEqual(
            PreviewPagerMath.targetIndex(
                currentIndex: 2,
                proposedProgress: 2.6,
                velocityX: 0,
                itemCount: 8
            ),
            3
        )
        XCTAssertEqual(
            PreviewPagerMath.targetIndex(
                currentIndex: 2,
                proposedProgress: 2.4,
                velocityX: 0,
                itemCount: 8
            ),
            2
        )
    }

    func testPagerTargetIsClampedAtEnds() {
        XCTAssertEqual(
            PreviewPagerMath.targetIndex(
                currentIndex: 0,
                proposedProgress: 0,
                velocityX: -2,
                itemCount: 8
            ),
            0
        )
        XCTAssertEqual(
            PreviewPagerMath.targetIndex(
                currentIndex: 7,
                proposedProgress: 7,
                velocityX: 2,
                itemCount: 8
            ),
            7
        )
    }
}

final class PreviewDismissMathTests: XCTestCase {
    func testHorizontalPagingWithDriftDoesNotStartDismiss() {
        // 横向翻页时的轻微下漂（真机几乎必然发生）。
        XCTAssertFalse(
            PreviewDismissMath.isVerticalPull(
                CGSize(width: -192, height: 24)
            )
        )
        XCTAssertFalse(
            PreviewDismissMath.isVerticalPull(
                CGSize(width: -300, height: 60)
            )
        )
        XCTAssertFalse(
            PreviewDismissMath.shouldDismiss(
                translation: CGSize(width: -192, height: 24),
                predictedEnd: CGSize(width: -420, height: 400)
            )
        )
    }

    func testDownwardPullStillDismisses() {
        XCTAssertTrue(
            PreviewDismissMath.isVerticalPull(
                CGSize(width: 12, height: 90)
            )
        )
        XCTAssertTrue(
            PreviewDismissMath.shouldDismiss(
                translation: CGSize(width: 8, height: 180),
                predictedEnd: CGSize(width: 8, height: 220)
            )
        )
        XCTAssertTrue(
            PreviewDismissMath.shouldDismiss(
                translation: CGSize(width: 4, height: 40),
                predictedEnd: CGSize(width: 4, height: 420)
            )
        )
    }

    func testUpwardDragMovesPhotoButNeverDismisses() {
        // 向上拖要跟手（isVerticalDrag），但不能触发关闭（isVerticalPull/shouldDismiss）。
        XCTAssertTrue(
            PreviewDismissMath.isVerticalDrag(
                CGSize(width: 0, height: -180)
            )
        )
        XCTAssertTrue(
            PreviewDismissMath.isVerticalDrag(
                CGSize(width: 10, height: -90)
            )
        )
        XCTAssertFalse(
            PreviewDismissMath.isVerticalDrag(
                CGSize(width: 200, height: 24)
            )
        )
        XCTAssertFalse(
            PreviewDismissMath.isVerticalPull(
                CGSize(width: 0, height: -180)
            )
        )
        XCTAssertFalse(
            PreviewDismissMath.shouldDismiss(
                translation: CGSize(width: 0, height: -180),
                predictedEnd: CGSize(width: 0, height: -420)
            )
        )
    }
}

final class PreviewPagerMetricsTests: XCTestCase {
    func testPhotosKeepFortyPointGapWhileSwiping() {
        let pageWidth: CGFloat = 402
        let stride = PreviewPagerMetrics.pageStride(pageWidth: pageWidth)
        XCTAssertEqual(PreviewPagerMetrics.pageSpacing, 40, accuracy: 0.001)

        // 滑到两页正中间时，左页右边缘和右页左边缘之间就是可见间距。
        let offset = pageWidth / 2
        let leftPageRightEdge = pageWidth - offset
        let rightPageLeftEdge = stride - offset
        XCTAssertEqual(
            rightPageLeftEdge - leftPageRightEdge,
            40,
            accuracy: 0.001
        )
    }

    func testPagesStillLandExactlyOnRest() {
        let pageWidth: CGFloat = 402
        let stride = PreviewPagerMetrics.pageStride(pageWidth: pageWidth)
        for index in 0..<5 {
            let offset = CGFloat(index) * stride
            XCTAssertEqual(offset / stride, CGFloat(index), accuracy: 0.001)
        }
    }
}
