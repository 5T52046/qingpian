import XCTest
@testable import Qingpian

/// 共享元素转场的几何交接点。
///
/// 钉住三件事：起点必须精确落在网格 tile 上、终点必须与预览页的
/// aspect-fit 尺寸一致、两端之间的插值不能越界。
final class PreviewHeroGeometryTests: XCTestCase {
    private let source = CGRect(x: 40, y: 120, width: 92, height: 92)
    private let target = CGRect(x: 0, y: 190, width: 390, height: 260)

    // MARK: - 两端交接

    func testProgressZeroLandsExactlyOnSourceTile() {
        let frame = PreviewHeroGeometry.frame(
            source: source,
            target: target,
            progress: 0
        )
        XCTAssertEqual(frame, source)
    }

    func testProgressOneLandsExactlyOnTarget() {
        let frame = PreviewHeroGeometry.frame(
            source: source,
            target: target,
            progress: 1
        )
        XCTAssertEqual(frame, target)
    }

    func testProgressOutsideRangeIsClamped() {
        XCTAssertEqual(
            PreviewHeroGeometry.frame(source: source, target: target, progress: -0.5),
            source
        )
        XCTAssertEqual(
            PreviewHeroGeometry.frame(source: source, target: target, progress: 1.5),
            target
        )
    }

    func testFrameMovesMonotonicallyTowardsTarget() {
        var previous = PreviewHeroGeometry.frame(
            source: source,
            target: target,
            progress: 0
        )
        for step in 1...10 {
            let current = PreviewHeroGeometry.frame(
                source: source,
                target: target,
                progress: CGFloat(step) / 10
            )
            // 每一步都必须更接近目标，而不是朝某个固定方向移动：
            // 目标可能在源的上方或下方，取决于点击的是哪一行。
            XCTAssertLessThanOrEqual(
                abs(current.minY - target.minY),
                abs(previous.minY - target.minY)
            )
            XCTAssertLessThanOrEqual(
                abs(current.width - target.width),
                abs(previous.width - target.width)
            )
            XCTAssertLessThanOrEqual(
                abs(current.height - target.height),
                abs(previous.height - target.height)
            )
            previous = current
        }
    }

    // MARK: - 终点与预览页一致

    func testFittedFrameKeepsImageAspectRatio() {
        let ratio: CGFloat = 4.0 / 3.0
        let frame = PreviewHeroGeometry.fittedFrame(
            aspectRatio: ratio,
            in: CGSize(width: 390, height: 844)
        )
        XCTAssertEqual(frame.width / frame.height, ratio, accuracy: 0.0001)
        XCTAssertEqual(frame.midX, 195, accuracy: 0.0001)
        XCTAssertEqual(frame.midY, 422, accuracy: 0.0001)
    }

    func testFittedFrameIsCentredForWideImage() {
        let frame = PreviewHeroGeometry.fittedFrame(
            aspectRatio: 2,
            in: CGSize(width: 390, height: 844)
        )
        XCTAssertEqual(frame.width, 390, accuracy: 0.0001)
        XCTAssertEqual(frame.height, 195, accuracy: 0.0001)
    }

    /// 0.5 在 390x844（比例 0.462）的视口里比视口更宽，所以按宽度适配。
    func testFittedFrameFitsTallImageByWidth() {
        let frame = PreviewHeroGeometry.fittedFrame(
            aspectRatio: 0.5,
            in: CGSize(width: 390, height: 844)
        )
        XCTAssertEqual(frame.width, 390, accuracy: 0.0001)
        XCTAssertEqual(frame.height, 780, accuracy: 0.0001)
        XCTAssertEqual(frame.midY, 422, accuracy: 0.0001)
    }

    func testFittedFrameFallsBackToViewportWhenRatioIsInvalid() {
        let viewport = CGSize(width: 390, height: 844)
        XCTAssertEqual(
            PreviewHeroGeometry.fittedFrame(aspectRatio: 0, in: viewport),
            CGRect(origin: .zero, size: viewport)
        )
    }

    // MARK: - 辅助动画曲线

    func testChromeRevealOnlyInSecondHalf() {
        XCTAssertEqual(PreviewHeroGeometry.chromeReveal(progress: 0), 0)
        XCTAssertEqual(PreviewHeroGeometry.chromeReveal(progress: 0.45), 0)
        XCTAssertEqual(PreviewHeroGeometry.chromeReveal(progress: 1), 1, accuracy: 0.0001)
    }

    func testPagerRevealOnlyAtTheVeryEnd() {
        // Grid reveal: covered at rest, starts opening immediately, fully
        // revealed at the dismiss threshold and stays there.
        XCTAssertEqual(
            PreviewHeroGeometry.backdropCover(progress: 1), 1, accuracy: 0.0001
        )
        XCTAssertEqual(
            PreviewHeroGeometry.backdropCover(progress: 0.9),
            1 - 0.1 * 320 / 140,
            accuracy: 0.0001
        )
        XCTAssertEqual(
            PreviewHeroGeometry.backdropCover(progress: 1 - 140 / 320),
            0, accuracy: 0.0001
        )
        XCTAssertEqual(
            PreviewHeroGeometry.backdropCover(progress: 0.2), 0, accuracy: 0.0001
        )
        XCTAssertEqual(PreviewHeroGeometry.pagerReveal(progress: 0.5), 0)
        XCTAssertEqual(PreviewHeroGeometry.pagerReveal(progress: 0.82), 0)
        XCTAssertEqual(PreviewHeroGeometry.pagerReveal(progress: 0.95), 0)
        XCTAssertEqual(PreviewHeroGeometry.pagerReveal(progress: 0.998), 0)
        XCTAssertEqual(PreviewHeroGeometry.pagerReveal(progress: 1), 1, accuracy: 0.0001)
    }

    // MARK: - 起始圆角

    /// 清理页的卡片是圆角的，首页的格子是直角。同一个函数必须两种情况都对：
    /// 传 0 时全程直角（首页行为不变），传卡片圆角时首帧保留圆角、落位时归零。
    func testCornerRadiusStaysZeroForSquareTiles() {
        let frame = CGRect(x: 0, y: 0, width: 92, height: 92)
        for step in 0...10 {
            XCTAssertEqual(
                PreviewHeroGeometry.cornerRadius(
                    from: 0,
                    frame: frame,
                    progress: CGFloat(step) / 10
                ),
                0
            )
        }
    }

    func testCornerRadiusStartsAtSourceAndReachesZeroOnLanding() {
        let frame = CGRect(x: 20, y: 100, width: 362, height: 590)
        XCTAssertEqual(
            PreviewHeroGeometry.cornerRadius(from: 24, frame: frame, progress: 0),
            24,
            accuracy: 0.0001
        )
        XCTAssertEqual(
            PreviewHeroGeometry.cornerRadius(from: 24, frame: frame, progress: 1),
            0,
            accuracy: 0.0001
        )
        XCTAssertEqual(
            PreviewHeroGeometry.cornerRadius(from: 24, frame: frame, progress: 0.5),
            12,
            accuracy: 0.0001
        )
    }

    func testCornerRadiusIsClampedToHalfTheShortSide() {
        // 回落途中照片会缩到比卡片还小；半径若超过短边的一半，
        // 圆角矩形会退化成菱形。
        let small = CGRect(x: 0, y: 0, width: 40, height: 40)
        XCTAssertEqual(
            PreviewHeroGeometry.cornerRadius(from: 24, frame: small, progress: 0),
            20,
            accuracy: 0.0001
        )
        XCTAssertEqual(
            PreviewHeroGeometry.cornerRadius(from: 24, frame: small, progress: -1),
            20,
            accuracy: 0.0001
        )
    }

    func testDragFrameFollowsTheFingerWithoutFlyingHome() {
        let viewer = CGRect(x: 10, y: 100, width: 300, height: 400)

        // 没拉动、按住中心：就是原图矩形。
        XCTAssertEqual(
            PreviewHeroGeometry.dragFrame(
                viewer: viewer,
                anchor: CGPoint(x: viewer.midX, y: viewer.midY),
                translation: .zero,
                pull: 0
            ),
            viewer
        )

        // 拉动后只按 dragShrink 缩小，不朝格子漂。
        let pulled = PreviewHeroGeometry.dragFrame(
            viewer: viewer,
            anchor: CGPoint(x: viewer.midX, y: viewer.midY),
            translation: .zero,
            pull: 1
        )
        XCTAssertEqual(
            pulled.width,
            viewer.width * (1 - PreviewHeroGeometry.dragShrink),
            accuracy: 0.001
        )
        XCTAssertEqual(pulled.midX, viewer.midX, accuracy: 0.001)
        XCTAssertEqual(pulled.midY, viewer.midY, accuracy: 0.001)

        // 按住左上角并平移：锚点跟着手指走，图的 origin 就是平移量。
        let moved = PreviewHeroGeometry.dragFrame(
            viewer: viewer,
            anchor: CGPoint(x: viewer.minX, y: viewer.minY),
            translation: CGSize(width: 30, height: 40),
            pull: 0
        )
        XCTAssertEqual(moved.minX, viewer.minX + 30, accuracy: 0.001)
        XCTAssertEqual(moved.minY, viewer.minY + 40, accuracy: 0.001)
    }
}
