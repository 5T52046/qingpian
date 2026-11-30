import XCTest
@testable import Qingpian

final class GalleryMasonryMathTests: XCTestCase {
    func testRestingWidthsFillTheContainer() {
        let width: CGFloat = 390

        for columns in 1...3 {
            let expected: CGFloat
            switch columns {
            case 1: expected = 390
            case 2: expected = 195
            default: expected = 130
            }
            XCTAssertEqual(
                GalleryMasonryMath.restingTileWidth(
                    containerWidth: width,
                    columnCount: columns,
                    spacing: 0
                ),
                expected,
                accuracy: 0.001
            )
        }
    }

    func testColumnTierChangesOnlyAtTheNextRestingWidth() {
        let width: CGFloat = 390

        XCTAssertEqual(
            GalleryMasonryMath.columnCount(
                forTileWidth: 130,
                containerWidth: width,
                spacing: 0,
                maximumColumnCount: 3
            ),
            3
        )
        XCTAssertEqual(
            GalleryMasonryMath.columnCount(
                forTileWidth: 194.99,
                containerWidth: width,
                spacing: 0,
                maximumColumnCount: 3
            ),
            3
        )
        XCTAssertEqual(
            GalleryMasonryMath.columnCount(
                forTileWidth: 195,
                containerWidth: width,
                spacing: 0,
                maximumColumnCount: 3
            ),
            2
        )
        XCTAssertEqual(
            GalleryMasonryMath.columnCount(
                forTileWidth: 389.99,
                containerWidth: width,
                spacing: 0,
                maximumColumnCount: 3
            ),
            2
        )
        XCTAssertEqual(
            GalleryMasonryMath.columnCount(
                forTileWidth: 390,
                containerWidth: width,
                spacing: 0,
                maximumColumnCount: 3
            ),
            1
        )
    }

    func testNearestColumnTierUsesRestingWidthDistance() {
        let width: CGFloat = 390

        XCTAssertEqual(
            GalleryMasonryMath.nearestColumnCount(
                forTileWidth: 180,
                containerWidth: width,
                spacing: 0,
                maximumColumnCount: 3
            ),
            2
        )
        XCTAssertEqual(
            GalleryMasonryMath.nearestColumnCount(
                forTileWidth: 300,
                containerWidth: width,
                spacing: 0,
                maximumColumnCount: 3
            ),
            1
        )
        XCTAssertEqual(
            GalleryMasonryMath.nearestColumnCount(
                forTileWidth: 120,
                containerWidth: width,
                spacing: 0,
                maximumColumnCount: 3
            ),
            3
        )
    }

    func testFramesKeepEveryItemInsideItsColumnAtRest() {
        let ratios: [CGFloat] = [0.75, 1.2, 0.6, 1.8, 0.9, 1.0, 0.55, 1.4]
        let width: CGFloat = 390
        let tileWidth = GalleryMasonryMath.restingTileWidth(
            containerWidth: width,
            columnCount: 2,
            spacing: 1
        )
        let frames = GalleryMasonryMath.frames(
            aspectRatios: ratios,
            containerWidth: width,
            tileWidth: tileWidth,
            columnCount: 2,
            spacing: 1
        )

        XCTAssertEqual(frames.count, ratios.count)
        XCTAssertEqual(frames[0].minX, 0, accuracy: 0.001)
        XCTAssertEqual(frames[1].maxX, width, accuracy: 0.001)
        for frame in frames {
            XCTAssertGreaterThan(frame.width, 0)
            XCTAssertGreaterThan(frame.height, 0)
            XCTAssertGreaterThanOrEqual(frame.minX, 0)
            XCTAssertLessThanOrEqual(frame.maxX, width + 0.001)
        }

        for firstIndex in frames.indices {
            for secondIndex in frames.indices where secondIndex > firstIndex {
                XCTAssertFalse(
                    frames[firstIndex].intersects(frames[secondIndex]),
                    "Frames \(firstIndex) and \(secondIndex) overlap"
                )
            }
        }
    }

    func testAnchorPointStaysAtTheSameContentLocationWhenWidthIsUnchanged() {
        let ratios: [CGFloat] = [0.7, 1.3, 0.9, 1.1]
        let first = GalleryMasonryMath.frames(
            aspectRatios: ratios,
            containerWidth: 390,
            tileWidth: 195,
            columnCount: 2,
            spacing: 0
        )
        let second = GalleryMasonryMath.frames(
            aspectRatios: ratios,
            containerWidth: 390,
            tileWidth: 195,
            columnCount: 2,
            spacing: 0
        )

        XCTAssertEqual(first, second)
    }
}

final class GalleryPinchMathTests: XCTestCase {
    func testPinchShrinksFromOneColumnToThreeAndStops() {
        XCTAssertEqual(
            GalleryPinchMath.scaledTileWidth(
                baseWidth: 390,
                magnification: 0.1,
                containerWidth: 390,
                spacing: 0
            ),
            130,
            accuracy: 0.001
        )
        XCTAssertEqual(
            GalleryPinchMath.scaledTileWidth(
                baseWidth: 130,
                magnification: 0.1,
                containerWidth: 390,
                spacing: 0
            ),
            130,
            accuracy: 0.001
        )
    }

    func testPinchMovesBetweenOneTwoAndThreeColumns() {
        let oneColumnWidth = GalleryPinchMath.scaledTileWidth(
            baseWidth: 390,
            magnification: 1,
            containerWidth: 390,
            spacing: 0
        )
        XCTAssertEqual(
            GalleryMasonryMath.columnCount(
                forTileWidth: oneColumnWidth,
                containerWidth: 390,
                spacing: 0,
                maximumColumnCount: 3
            ),
            1
        )

        let twoColumnWidth = GalleryPinchMath.scaledTileWidth(
            baseWidth: 390,
            magnification: 0.6,
            containerWidth: 390,
            spacing: 0
        )
        XCTAssertEqual(twoColumnWidth, 234, accuracy: 0.001)
        XCTAssertEqual(
            GalleryMasonryMath.columnCount(
                forTileWidth: twoColumnWidth,
                containerWidth: 390,
                spacing: 0,
                maximumColumnCount: 3
            ),
            2
        )

        let threeColumnWidth = GalleryPinchMath.scaledTileWidth(
            baseWidth: 195,
            magnification: 0.45,
            containerWidth: 390,
            spacing: 0
        )
        XCTAssertEqual(threeColumnWidth, 130, accuracy: 0.001)
        XCTAssertEqual(
            GalleryMasonryMath.columnCount(
                forTileWidth: threeColumnWidth,
                containerWidth: 390,
                spacing: 0,
                maximumColumnCount: 3
            ),
            3
        )
    }

    func testPinchStopsAtOneFullWidthColumn() {
        XCTAssertEqual(
            GalleryPinchMath.scaledTileWidth(
                baseWidth: 130,
                magnification: 9,
                containerWidth: 390,
                spacing: 0
            ),
            390,
            accuracy: 0.001
        )
    }

    func testContentHeightGrowsWhenPinchingToFewerColumns() {
        let model = GalleryPinchLayoutModel(
            sectionRatios: [[0.8, 1.2], [1.0, 0.6]],
            showsSections: true,
            spacing: 0,
            containerWidth: 390
        )
        let twoColumnHeight = model.contentHeight(
            tileWidth: 195,
            columnCount: 2
        )
        let oneColumnHeight = model.contentHeight(
            tileWidth: 390,
            columnCount: 1
        )

        XCTAssertGreaterThan(oneColumnHeight, twoColumnHeight)
    }

    func testLayoutModelKeepsItemPositionStableForTheSameWidth() {
        let model = GalleryPinchLayoutModel(
            sectionRatios: [[0.8, 1.2], [1.0, 0.6]],
            showsSections: true,
            spacing: 1,
            containerWidth: 390
        )
        let first = model.frame(
            sectionIndex: 1,
            itemIndex: 0,
            tileWidth: 195,
            columnCount: 2
        )
        let second = model.frame(
            sectionIndex: 1,
            itemIndex: 0,
            tileWidth: 195,
            columnCount: 2
        )

        XCTAssertEqual(first, second)
    }
}

final class LockPolicyTests: XCTestCase {
    func testDisabledNeverLocks() {
        XCTAssertFalse(
            LockPolicy.shouldLock(
                isEnabled: false,
                lastUnlock: nil,
                graceMinutes: 30
            )
        )
    }

    func testNoPreviousUnlockLocks() {
        XCTAssertTrue(
            LockPolicy.shouldLock(
                isEnabled: true,
                lastUnlock: nil,
                graceMinutes: 30
            )
        )
    }

    func testWithinGraceStaysUnlocked() {
        let now = Date()
        XCTAssertFalse(
            LockPolicy.shouldLock(
                isEnabled: true,
                lastUnlock: now.addingTimeInterval(-29 * 60),
                graceMinutes: 30,
                now: now
            )
        )
    }

    func testAfterGraceLocks() {
        let now = Date()
        XCTAssertTrue(
            LockPolicy.shouldLock(
                isEnabled: true,
                lastUnlock: now.addingTimeInterval(-31 * 60),
                graceMinutes: 30,
                now: now
            )
        )
    }
}
