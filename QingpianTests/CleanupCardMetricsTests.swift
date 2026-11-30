import XCTest
@testable import Qingpian

/// The cleanup card follows each image's own aspect ratio, bounded by the
/// design's 362 × 590 box.
final class CleanupCardMetricsTests: XCTestCase {
    private let deck = CGSize(width: 362, height: 700)

    func testPortraitPhotoUsesFullWidthAndItsOwnHeight() {
        // 1400 × 1866 photo → aspect 0.75
        let size = CleanupCardMetrics.size(aspectRatio: 0.75, available: deck)
        XCTAssertEqual(size.width, 362, accuracy: 0.01)
        XCTAssertEqual(size.height, 362 / 0.75, accuracy: 0.01)
        XCTAssertNotEqual(size.height, 590, accuracy: 0.01)
    }

    func testDesignAspectMatchesCardFrame() {
        // The Figma card is 362 × 590.
        let size = CleanupCardMetrics.size(
            aspectRatio: 362.0 / 590.0,
            available: deck
        )
        XCTAssertEqual(size.width, 362, accuracy: 0.01)
        XCTAssertEqual(size.height, 590, accuracy: 0.01)
    }

    func testTallImageIsLimitedByHeight() {
        let size = CleanupCardMetrics.size(aspectRatio: 0.5, available: deck)
        XCTAssertEqual(size.height, 590, accuracy: 0.01)
        XCTAssertEqual(size.width, 295, accuracy: 0.01)
    }

    /// 产品决定：极长的图宁可把卡片压得很窄，也不裁掉任何像素。
    /// 所以这里没有宽度下限——1:10 的滚动长截图依然按真实比例出 590 高。
    func testExtremelyTallImageKeepsFullHeightAndIsNotClamped() {
        let size = CleanupCardMetrics.size(aspectRatio: 0.1, available: deck)
        XCTAssertEqual(size.height, 590, accuracy: 0.01)
        XCTAssertEqual(size.width, 59, accuracy: 0.01)
    }

    func testWideImageIsLimitedByWidth() {
        let size = CleanupCardMetrics.size(aspectRatio: 2.0, available: deck)
        XCTAssertEqual(size.width, 362, accuracy: 0.01)
        XCTAssertEqual(size.height, 181, accuracy: 0.01)
    }

    func testZeroAvailableSizeIsSafe() {
        XCTAssertEqual(
            CleanupCardMetrics.size(aspectRatio: 1, available: .zero),
            .zero
        )
    }
}
