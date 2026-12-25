import AVFoundation
import UIKit
import XCTest
@testable import Qingpian

@MainActor
final class PreviewPagerPlaybackTests: XCTestCase {
    private func makeController(
        playback: PreviewPlaybackState
    ) -> PreviewPagerController {
        let item = MediaItem(
            url: URL(fileURLWithPath: "/tmp/playback-test.mov"),
            kind: .video,
            relativePath: "playback-test.mov",
            fileSize: 0,
            modifiedAt: nil
        )
        let layout = UICollectionViewFlowLayout()
        let collectionView = UICollectionView(
            frame: CGRect(x: 0, y: 0, width: 320, height: 480),
            collectionViewLayout: layout
        )
        return PreviewPagerController(
            items: [item],
            initialItemID: item.id,
            playback: playback,
            collectionView: collectionView
        )
    }

    func testLongPressFastForwardDoublesPlayingRateAndRestores() {
        let playback = PreviewPlaybackState()
        let player = AVPlayer()
        player.rate = 1
        playback.player = player
        let controller = makeController(playback: playback)

        controller.beginFastForward()
        XCTAssertTrue(playback.isFastForwarding)
        XCTAssertEqual(player.rate, 2)

        controller.endFastForward()
        XCTAssertFalse(playback.isFastForwarding)
        XCTAssertEqual(player.rate, 1)
    }

    func testLongPressFastForwardDoesNotStartPausedVideo() {
        let playback = PreviewPlaybackState()
        let player = AVPlayer()
        playback.player = player
        let controller = makeController(playback: playback)

        controller.beginFastForward()
        XCTAssertFalse(playback.isFastForwarding)
        XCTAssertEqual(player.rate, 0)
    }
}
