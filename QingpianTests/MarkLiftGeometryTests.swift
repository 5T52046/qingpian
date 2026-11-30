import XCTest
@testable import Qingpian

/// Locks the cleanup mark animation to the Figma frames 清理1 → 清理2
/// (file AAuwAJZ4KVqeM7jBZl61bR).
final class MarkLiftGeometryTests: XCTestCase {
    private let geometry = MarkLiftGeometry(
        restSize: CGSize(width: 362, height: 590)
    )

    func testAtRestMatchesCleaning1() {
        let size = geometry.size(at: 0)
        XCTAssertEqual(size.width, 362, accuracy: 0.01)
        XCTAssertEqual(size.height, 590, accuracy: 0.01)
        XCTAssertEqual(geometry.cornerRadius(at: 0), 24, accuracy: 0.01)

        XCTAssertEqual(geometry.nextOpacity(at: 0), 0, accuracy: 0.001)
        XCTAssertEqual(
            geometry.nextScale(at: 0),
            260.0 / 362.0,
            accuracy: 0.0001
        )
    }

    func testLandedMatchesCleaning2() {
        let size = geometry.size(at: 1)
        XCTAssertEqual(size.width, 24, accuracy: 0.01)
        XCTAssertEqual(size.height, 24, accuracy: 0.01)
        XCTAssertEqual(geometry.cornerRadius(at: 1), 8, accuracy: 0.01)

        XCTAssertEqual(geometry.nextOpacity(at: 1), 1, accuracy: 0.001)
        XCTAssertEqual(geometry.nextScale(at: 1), 1, accuracy: 0.0001)
    }

    /// Width and height must close at different rates: the outline becomes
    /// square, which is what makes the shrink non-uniform (content stays
    /// unstretched because the photo is `.fill`).
    func testShrinkIsNonUniform() {
        let half = geometry.size(at: 0.5)
        XCTAssertEqual(half.width, 193, accuracy: 0.01)   // (362+24)/2
        XCTAssertEqual(half.height, 307, accuracy: 0.01)  // (590+24)/2

        let widthScale = half.width / 362
        let heightScale = half.height / 590
        XCTAssertNotEqual(widthScale, heightScale, accuracy: 0.01)
    }

    /// Undo plays the very same curve backwards: slot size at phase 0,
    /// full size at phase 1.
    func testUndoRunsTheCurveBackwards() {
        XCTAssertEqual(geometry.size(at: 1 - 0).width, 24, accuracy: 0.01)
        XCTAssertEqual(geometry.size(at: 1 - 0).height, 24, accuracy: 0.01)
        XCTAssertEqual(geometry.cornerRadius(at: 1 - 0), 8, accuracy: 0.01)

        XCTAssertEqual(geometry.size(at: 1 - 0.5).width, 193, accuracy: 0.01)
        XCTAssertEqual(geometry.size(at: 1 - 0.5).height, 307, accuracy: 0.01)

        XCTAssertEqual(geometry.size(at: 1 - 1).width, 362, accuracy: 0.01)
        XCTAssertEqual(geometry.size(at: 1 - 1).height, 590, accuracy: 0.01)
        XCTAssertEqual(geometry.cornerRadius(at: 1 - 1), 24, accuracy: 0.01)
    }

    func testProgressIsClamped() {
        XCTAssertEqual(geometry.size(at: -1).width, 362, accuracy: 0.01)
        XCTAssertEqual(geometry.size(at: 2).width, 24, accuracy: 0.01)
        XCTAssertEqual(geometry.nextOpacity(at: 5), 1, accuracy: 0.001)
    }
}
