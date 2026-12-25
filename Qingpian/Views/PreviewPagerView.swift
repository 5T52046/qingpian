import AVFoundation
import SwiftUI
import UIKit

/// Shared playback state observed by every pager page.
///
/// Keeping the active item in an ObservableObject means a cell does not need to
/// be reconfigured when the settled page changes, so an image page does not
/// reload or flash during paging.
final class PreviewPlaybackState: ObservableObject {
    @Published var activeID: MediaItem.ID?
    @Published var player: AVPlayer?
    /// Finger translation while the preview is being dragged. Each page adds
    /// it to the content offset, because the page is pinned to the screen by
    /// a global-frame correction that would otherwise cancel any movement of
    /// the pager itself.
    @Published var pullOffset: CGSize = .zero
    @Published var zoomedItemID: MediaItem.ID?
    @Published var zoomScale: CGFloat = 1
    @Published var zoomAnchor: UnitPoint = .center
    @Published var isFastForwarding = false

    init(activeID: MediaItem.ID? = nil, player: AVPlayer? = nil) {
        self.activeID = activeID
        self.player = player
    }
}

/// A full-page, horizontally paged UICollectionView.
///
/// Unlike TabView, this exposes a continuous contentOffset and accepts
/// programmatic fractional offsets, which is what the thumbnail rail needs for
/// bidirectional sync.
struct PreviewPagerView: UIViewRepresentable {
    let items: [MediaItem]
    let initialItemID: MediaItem.ID
    let playback: PreviewPlaybackState
    let coordinator: PreviewScrollCoordinator
    var onProgress: (CGFloat) -> Void
    var onSettle: (Int) -> Void
    var onWillBeginDragging: () -> Void
    var onDidEndDragging: () -> Void
    var onToggleChrome: () -> Void
    var onScrubBegan: () -> Void
    var onScrubChanged: (CGFloat) -> Void
    var onScrubEnded: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> PreviewPagerCollectionView {
        let layout = UICollectionViewFlowLayout()
        layout.scrollDirection = .horizontal
        layout.minimumLineSpacing = PreviewPagerMetrics.pageSpacing
        layout.minimumInteritemSpacing = 0
        layout.sectionInset = .zero

        let collectionView = PreviewPagerCollectionView(
            frame: .zero,
            collectionViewLayout: layout
        )
        collectionView.backgroundColor = .clear
        collectionView.isPagingEnabled = false
        collectionView.decelerationRate = .fast
        collectionView.showsHorizontalScrollIndicator = false
        collectionView.contentInsetAdjustmentBehavior = .never
        collectionView.alwaysBounceHorizontal = true
        collectionView.accessibilityIdentifier = "mediaPreview.pager"

        let controller = PreviewPagerController(
            items: items,
            initialItemID: initialItemID,
            playback: playback,
            collectionView: collectionView
        )
        collectionView.delegate = controller
        collectionView.dataSource = controller
        collectionView.register(
            PreviewPagerCell.self,
            forCellWithReuseIdentifier: PreviewPagerCell.reuseIdentifier
        )
        collectionView.onLayout = { [weak controller] in
            controller?.handleLayout()
        }

        context.coordinator.controller = controller
        coordinator.attach(pager: controller)
        controller.onProgress = onProgress
        controller.onSettle = onSettle
        controller.onWillBeginDragging = onWillBeginDragging
        controller.onDidEndDragging = onDidEndDragging
        controller.onToggleChrome = onToggleChrome
        controller.onScrubBegan = onScrubBegan
        controller.onScrubChanged = onScrubChanged
        controller.onScrubEnded = onScrubEnded

        let doubleTap = UITapGestureRecognizer(
            target: controller,
            action: #selector(PreviewPagerController.handleDoubleTap(_:))
        )
        doubleTap.numberOfTapsRequired = 2
        let singleTap = UITapGestureRecognizer(
            target: controller,
            action: #selector(PreviewPagerController.handleSingleTap(_:))
        )
        singleTap.numberOfTapsRequired = 1
        singleTap.require(toFail: doubleTap)
        collectionView.addGestureRecognizer(doubleTap)
        collectionView.addGestureRecognizer(singleTap)

        let pinch = UIPinchGestureRecognizer(
            target: controller,
            action: #selector(PreviewPagerController.handlePinch(_:))
        )
        pinch.cancelsTouchesInView = false
        collectionView.addGestureRecognizer(pinch)

        let longPress = UILongPressGestureRecognizer(
            target: controller,
            action: #selector(PreviewPagerController.handleLongPress(_:))
        )
        longPress.minimumPressDuration = 0.5
        longPress.cancelsTouchesInView = false
        collectionView.addGestureRecognizer(longPress)

        controller.reload()
        return collectionView
    }

    func updateUIView(_ uiView: PreviewPagerCollectionView, context: Context) {
        guard let controller = context.coordinator.controller else { return }
        controller.onProgress = onProgress
        controller.onSettle = onSettle
        controller.onWillBeginDragging = onWillBeginDragging
        controller.onDidEndDragging = onDidEndDragging
        controller.onToggleChrome = onToggleChrome
        controller.onScrubBegan = onScrubBegan
        controller.onScrubChanged = onScrubChanged
        controller.onScrubEnded = onScrubEnded
        controller.update(items: items)
    }

    final class Coordinator {
        var controller: PreviewPagerController?
    }
}

final class PreviewPagerCollectionView: UICollectionView {
    var onLayout: (() -> Void)?
    private var lastSize: CGSize = .zero

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.size != lastSize else { return }
        lastSize = bounds.size
        onLayout?()
    }
}

final class PreviewPagerController: NSObject, UICollectionViewDataSource, UICollectionViewDelegate {
    private var items: [MediaItem]
    private let playback: PreviewPlaybackState
    private weak var collectionView: UICollectionView?
    private let initialIndex: Int
    private var didInitialLayout = false
    private var isApplyingExternalOffset = false
    private var externalAnimationTimeout: DispatchWorkItem?
    private var dragStartIndex: Int
    private var pendingTargetIndex: Int?
    private var progress: CGFloat
    private var pinchStartScale: CGFloat = 1
    private var longPressWasPlaying = false
    private var longPressIsScrubbing = false
    private var longPressStartX: CGFloat = 0
    private var longPressStartFraction: CGFloat = 0

    /// Page the user is actually looking at, read from the live offset.
    /// `settle` callbacks can be missed while deceleration is interrupted by
    /// another gesture, so callers must never infer the page from them alone.
    var liveIndex: Int {
        guard let collectionView, collectionView.bounds.width > 0, !items.isEmpty else {
            return 0
        }
        let raw = collectionView.contentOffset.x / pageStride(of: collectionView)
        return min(max(Int(raw.rounded()), 0), items.count - 1)
    }

    var onProgress: ((CGFloat) -> Void)?
    var onSettle: ((Int) -> Void)?
    var onWillBeginDragging: (() -> Void)?
    var onDidEndDragging: (() -> Void)?
    var onToggleChrome: (() -> Void)?
    var onScrubBegan: (() -> Void)?
    var onScrubChanged: ((CGFloat) -> Void)?
    var onScrubEnded: (() -> Void)?

    @objc func handleSingleTap(_ recognizer: UITapGestureRecognizer) {
        guard recognizer.state == .ended else { return }
        onToggleChrome?()
    }

    @objc func handleDoubleTap(_ recognizer: UITapGestureRecognizer) {
        guard recognizer.state == .ended,
              let collectionView,
              collectionView.bounds.width > 0,
              !items.isEmpty else { return }
        let stride = pageStride(of: collectionView)
        let index = min(
            max(Int((collectionView.contentOffset.x / stride).rounded()), 0),
            items.count - 1
        )
        let itemID = items[index].id
        if playback.zoomedItemID == itemID {
            playback.zoomedItemID = nil
            playback.zoomScale = 1
            playback.zoomAnchor = .center
            return
        }
        playback.zoomAnchor = zoomAnchor(
            for: recognizer,
            at: index,
            in: collectionView
        )
        playback.zoomScale = 2.5
        playback.zoomedItemID = itemID
    }

    @objc func handleLongPress(_ recognizer: UILongPressGestureRecognizer) {
        guard let collectionView,
              collectionView.bounds.width > 0,
              !items.isEmpty else { return }
        let stride = pageStride(of: collectionView)
        let index = min(
            max(Int((collectionView.contentOffset.x / stride).rounded()), 0),
            items.count - 1
        )
        guard items[index].kind == .video,
              playback.player != nil else {
            endFastForward()
            return
        }

        switch recognizer.state {
        case .began:
            beginFastForward()
            guard playback.isFastForwarding,
                  let player = playback.player,
                  let duration = player.currentItem?.duration.seconds,
                  duration.isFinite,
                  duration > 0 else { return }
            longPressStartX = recognizer.location(in: collectionView).x
            longPressStartFraction = CGFloat(
                max(0, min(1, player.currentTime().seconds / duration))
            )
        case .changed:
            guard longPressWasPlaying else { return }
            let x = recognizer.location(in: collectionView).x
            if !longPressIsScrubbing,
               abs(x - longPressStartX) > 8 {
                longPressIsScrubbing = true
                endFastForward()
                onScrubBegan?()
            }
            guard longPressIsScrubbing else { return }
            let width = max(collectionView.bounds.width, 1)
            let fraction = longPressStartFraction + (x - longPressStartX) / width
            onScrubChanged?(min(max(fraction, 0), 1))
        case .ended, .cancelled, .failed:
            let wasScrubbing = longPressIsScrubbing
            longPressIsScrubbing = false
            if wasScrubbing {
                onScrubEnded?()
            }
            endFastForward()
        default:
            break
        }
    }

    func beginFastForward() {
        guard !playback.isFastForwarding,
              let player = playback.player,
              player.rate > 0 else { return }
        longPressWasPlaying = true
        playback.isFastForwarding = true
        player.rate = 2.0
    }

    func endFastForward() {
        guard playback.isFastForwarding else {
            longPressWasPlaying = false
            return
        }
        playback.isFastForwarding = false
        if longPressWasPlaying, let player = playback.player, player.rate > 0 {
            player.rate = 1.0
        }
        longPressWasPlaying = false
    }

    @objc func handlePinch(_ recognizer: UIPinchGestureRecognizer) {
        guard let collectionView,
              collectionView.bounds.width > 0,
              !items.isEmpty else { return }

        switch recognizer.state {
        case .began:
            let stride = pageStride(of: collectionView)
            let index = min(
                max(Int((collectionView.contentOffset.x / stride).rounded()), 0),
                items.count - 1
            )
            let itemID = items[index].id
            if playback.zoomedItemID != itemID {
                playback.zoomScale = 1
            }
            playback.zoomAnchor = zoomAnchor(
                for: recognizer,
                at: index,
                in: collectionView
            )
            playback.zoomedItemID = itemID
            pinchStartScale = playback.zoomScale
            collectionView.isScrollEnabled = false
            collectionView.panGestureRecognizer.isEnabled = false
        case .changed:
            let proposed = pinchStartScale * recognizer.scale
            if proposed < 1 {
                // Rubber-band below 1x; release animates back to fit.
                let overshoot = 1 - proposed
                playback.zoomScale = max(0.85, 1 - overshoot * 0.35)
            } else {
                playback.zoomScale = min(4, proposed)
            }
        case .ended, .cancelled, .failed:
            collectionView.isScrollEnabled = true
            collectionView.panGestureRecognizer.isEnabled = true
            if playback.zoomScale <= 1.001 {
                playback.zoomedItemID = nil
                playback.zoomScale = 1
                playback.zoomAnchor = .center
            } else {
                playback.zoomScale = min(playback.zoomScale, 4)
            }
        default:
            break
        }
    }

    private func zoomAnchor(
        for recognizer: UIGestureRecognizer,
        at index: Int,
        in collectionView: UICollectionView
    ) -> UnitPoint {
        let indexPath = IndexPath(item: index, section: 0)
        let cell = collectionView.cellForItem(at: indexPath)
        let point = cell.map { recognizer.location(in: $0) }
            ?? recognizer.location(in: collectionView)
        let x = min(max(point.x / max(collectionView.bounds.width, 1), 0), 1)
        let y = min(max(point.y / max(collectionView.bounds.height, 1), 0), 1)
        return UnitPoint(x: x, y: y)
    }

    init(
        items: [MediaItem],
        initialItemID: MediaItem.ID,
        playback: PreviewPlaybackState,
        collectionView: UICollectionView
    ) {
        self.items = items
        self.playback = playback
        self.collectionView = collectionView
        self.initialIndex = items.firstIndex { $0.id == initialItemID } ?? 0
        self.dragStartIndex = self.initialIndex
        self.progress = CGFloat(self.initialIndex)
        super.init()
    }

    func reload() {
        collectionView?.reloadData()
    }

    /// Freezes paging for the duration of a dismiss pull. Re-enabled on
    /// release; never left disabled.
    func setScrollingEnabled(_ enabled: Bool) {
        guard let collectionView else { return }
        collectionView.isScrollEnabled = enabled
        collectionView.panGestureRecognizer.isEnabled = enabled
    }

    func update(items newItems: [MediaItem]) {
        guard newItems.map(\.id) != items.map(\.id) else { return }
        items = newItems
        collectionView?.reloadData()
    }

    func handleLayout() {
        guard let collectionView, collectionView.bounds.width > 0 else { return }

        if let layout = collectionView.collectionViewLayout as? UICollectionViewFlowLayout {
            layout.itemSize = collectionView.bounds.size
            layout.minimumLineSpacing = PreviewPagerMetrics.pageSpacing
            layout.invalidateLayout()
        }
        collectionView.layoutIfNeeded()

        if !didInitialLayout {
            didInitialLayout = true
            setProgress(CGFloat(initialIndex), animated: false)
        } else {
            setProgress(progress, animated: false)
        }
    }

    private func stopProgrammaticAnimation(in scrollView: UIScrollView) {
        guard isApplyingExternalOffset else { return }
        let layer = scrollView.layer
        guard layer.animation(forKey: "bounds") != nil else { return }
        let visibleX = layer.presentation()?.bounds.origin.x
            ?? scrollView.contentOffset.x
        layer.removeAllAnimations()
        scrollView.setContentOffset(
            CGPoint(x: visibleX, y: scrollView.contentOffset.y),
            animated: false
        )
    }

    /// Distance between the leading edges of two pages.
    private func pageStride(of collectionView: UICollectionView) -> CGFloat {
        PreviewPagerMetrics.pageStride(pageWidth: collectionView.bounds.width)
    }

    /// Continuous, non-animated progress used by the rail -> pager sync.
    /// Returns `true` when an animation was actually started.
    @discardableResult
    func setProgress(_ value: CGFloat, animated: Bool) -> Bool {
        guard let collectionView, collectionView.bounds.width > 0, items.count > 0 else {
            return false
        }
        let clamped = min(max(value, 0), CGFloat(items.count - 1))
        let target = clamped * pageStride(of: collectionView)
        guard abs(target - collectionView.contentOffset.x) > 0.5 else {
            progress = clamped
            return false
        }

        progress = clamped
        externalAnimationTimeout?.cancel()
        isApplyingExternalOffset = true
        collectionView.setContentOffset(
            CGPoint(x: target, y: collectionView.contentOffset.y),
            animated: animated
        )
        if animated {
            let timeout = DispatchWorkItem { [weak self] in
                self?.isApplyingExternalOffset = false
            }
            externalAnimationTimeout = timeout
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: timeout)
        } else {
            isApplyingExternalOffset = false
        }
        return animated
    }

    // MARK: - UICollectionViewDataSource

    func collectionView(
        _ collectionView: UICollectionView,
        numberOfItemsInSection section: Int
    ) -> Int {
        items.count
    }

    func collectionView(
        _ collectionView: UICollectionView,
        cellForItemAt indexPath: IndexPath
    ) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(
            withReuseIdentifier: PreviewPagerCell.reuseIdentifier,
            for: indexPath
        ) as! PreviewPagerCell
        cell.configure(item: items[indexPath.item], playback: playback)
        return cell
    }

    // MARK: - UIScrollViewDelegate

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        endFastForward()
        playback.zoomedItemID = nil
        playback.zoomScale = 1
        playback.zoomAnchor = .center
        // A finger always wins: park any in-flight programmatic animation at
        // its current on-screen position so the drag continues from where the
        // photo actually is, instead of fighting the animation.
        stopProgrammaticAnimation(in: scrollView)
        externalAnimationTimeout?.cancel()
        externalAnimationTimeout = nil
        isApplyingExternalOffset = false

        guard let collectionView, collectionView.bounds.width > 0 else { return }
        dragStartIndex = min(
            max(
                Int(
                    (collectionView.contentOffset.x
                        / pageStride(of: collectionView)).rounded()
                ),
                0
            ),
            max(items.count - 1, 0)
        )
        pendingTargetIndex = nil
        onWillBeginDragging?()
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard didInitialLayout,
              !isApplyingExternalOffset,
              let collectionView,
              collectionView.bounds.width > 0,
              !items.isEmpty else {
            return
        }
        let raw = collectionView.contentOffset.x / pageStride(of: collectionView)
        let clamped = min(max(raw, 0), CGFloat(items.count - 1))
        progress = clamped
        onProgress?(clamped)
    }

    func scrollViewWillEndDragging(
        _ scrollView: UIScrollView,
        withVelocity velocity: CGPoint,
        targetContentOffset: UnsafeMutablePointer<CGPoint>
    ) {
        guard let collectionView, collectionView.bounds.width > 0, !items.isEmpty else {
            return
        }
        let stride = pageStride(of: collectionView)
        let proposed = targetContentOffset.pointee.x / stride
        let index = PreviewPagerMath.targetIndex(
            currentIndex: dragStartIndex,
            proposedProgress: proposed,
            velocityX: velocity.x,
            itemCount: items.count
        )
        pendingTargetIndex = index
        targetContentOffset.pointee.x = CGFloat(index) * stride
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        onDidEndDragging?()
        guard !decelerate else { return }
        settleFromUser()
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        guard !isApplyingExternalOffset else { return }
        settleFromUser()
    }

    func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) {
        externalAnimationTimeout?.cancel()
        externalAnimationTimeout = nil
        let wasApplyingExternalOffset = isApplyingExternalOffset
        isApplyingExternalOffset = false
        if wasApplyingExternalOffset { return }
        settleFromUser()
    }

    private func settleFromUser() {
        guard let collectionView, collectionView.bounds.width > 0, !items.isEmpty else {
            return
        }
        let stride = pageStride(of: collectionView)
        let nearest = min(
            max(Int((collectionView.contentOffset.x / stride).rounded()), 0),
            items.count - 1
        )
        let index = pendingTargetIndex ?? nearest
        pendingTargetIndex = nil
        progress = CGFloat(index)
        setProgress(CGFloat(index), animated: false)
        onSettle?(index)
    }
}

final class PreviewPagerCell: UICollectionViewCell {
    static let reuseIdentifier = "PreviewPagerCell"

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isAccessibilityElement = false
        contentView.backgroundColor = .clear
        contentView.isAccessibilityElement = false
        contentView.insetsLayoutMarginsFromSafeArea = false
        contentView.layoutMargins = .zero
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(item: MediaItem, playback: PreviewPlaybackState) {
        contentConfiguration = UIHostingConfiguration {
            MediaPreviewPage(item: item, playback: playback)
                .id(item.id)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .margins(.all, 0)
    }
}
