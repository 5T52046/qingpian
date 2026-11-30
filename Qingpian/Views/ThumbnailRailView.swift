import SwiftUI
import UIKit

/// A UICollectionView-backed thumbnail rail.
///
/// Unlike a SwiftUI ScrollView, a UIScrollView subclass lets the preview drive
/// `contentOffset` every frame, which is required for bidirectional sync with
/// the full-page pager.
struct ThumbnailRailView: UIViewRepresentable {
    let items: [MediaItem]
    let selectedID: MediaItem.ID
    let coordinator: PreviewScrollCoordinator
    var onSelect: (Int) -> Void
    var onProgress: ((CGFloat) -> Void)? = nil
    var onSettle: ((Int) -> Void)? = nil
    var onWillBeginDragging: (() -> Void)? = nil
    var onDidEndDragging: (() -> Void)? = nil

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> ThumbnailRailCollectionView {
        let layout = UICollectionViewFlowLayout()
        layout.scrollDirection = .horizontal
        layout.itemSize = CGSize(width: 46, height: 46)
        layout.minimumLineSpacing = 6
        layout.minimumInteritemSpacing = 0
        layout.sectionInset = .zero

        let collectionView = ThumbnailRailCollectionView(
            frame: .zero,
            collectionViewLayout: layout
        )
        collectionView.backgroundColor = .clear
        collectionView.showsHorizontalScrollIndicator = false
        collectionView.alwaysBounceHorizontal = true
        collectionView.decelerationRate = .fast
        collectionView.contentInsetAdjustmentBehavior = .never
        collectionView.accessibilityIdentifier = "preview.thumbnailStrip"

        let controller = ThumbnailRailController(
            items: items,
            selectedID: selectedID,
            collectionView: collectionView
        )
        collectionView.delegate = controller
        collectionView.dataSource = controller
        collectionView.register(
            ThumbnailRailCell.self,
            forCellWithReuseIdentifier: ThumbnailRailCell.reuseIdentifier
        )
        collectionView.onLayout = { [weak controller] in
            controller?.handleLayout()
        }

        context.coordinator.controller = controller
        coordinator.attach(rail: controller)
        apply(callbacksTo: controller)
        controller.reload()
        return collectionView
    }

    func updateUIView(_ uiView: ThumbnailRailCollectionView, context: Context) {
        guard let controller = context.coordinator.controller else { return }
        apply(callbacksTo: controller)
        controller.update(items: items, selectedID: selectedID)
    }

    private func apply(callbacksTo controller: ThumbnailRailController) {
        controller.onSelect = onSelect
        controller.onProgress = onProgress
        controller.onSettle = onSettle
        controller.onWillBeginDragging = onWillBeginDragging
        controller.onDidEndDragging = onDidEndDragging
    }

    final class Coordinator {
        var controller: ThumbnailRailController?
    }
}

final class ThumbnailRailCollectionView: UICollectionView {
    var onLayout: (() -> Void)?
    private var lastSize: CGSize = .zero

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.size != lastSize else { return }
        lastSize = bounds.size
        onLayout?()
    }
}

final class ThumbnailRailController: NSObject, UICollectionViewDataSource, UICollectionViewDelegate {
    private(set) var items: [MediaItem]
    private weak var collectionView: UICollectionView?
    private var selectedIndex: Int
    private var focusedIndex: Int
    private var geometry: PreviewRailGeometry
    private var isApplyingExternalOffset = false
    private var externalAnimationTimeout: DispatchWorkItem?
    private var isFirstLayout = true
    private var pendingTargetIndex: Int?

    var onSelect: ((Int) -> Void)?
    var onProgress: ((CGFloat) -> Void)? = nil
    var onSettle: ((Int) -> Void)? = nil
    var onWillBeginDragging: (() -> Void)? = nil
    var onDidEndDragging: (() -> Void)? = nil

    init(items: [MediaItem], selectedID: MediaItem.ID, collectionView: UICollectionView) {
        self.items = items
        let initialIndex = items.firstIndex { $0.id == selectedID } ?? 0
        self.selectedIndex = initialIndex
        self.focusedIndex = initialIndex
        self.collectionView = collectionView
        self.geometry = PreviewRailGeometry(
            itemCount: items.count,
            itemWidth: 46,
            spacing: 6,
            viewportWidth: 0
        )
        super.init()
    }

    func reload() {
        collectionView?.reloadData()
    }

    func update(items newItems: [MediaItem], selectedID: MediaItem.ID) {
        let itemsChanged = newItems.map(\.id) != items.map(\.id)
        if itemsChanged {
            items = newItems
            collectionView?.reloadData()
        }

        let index = items.firstIndex { $0.id == selectedID } ?? 0
        guard index != selectedIndex else { return }
        selectedIndex = index
        focusedIndex = index
        updateVisibleSelection()
        setProgress(CGFloat(index), animated: true)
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

    func handleLayout() {
        guard let collectionView, collectionView.bounds.width > 0 else { return }
        geometry = PreviewRailGeometry(
            itemCount: items.count,
            itemWidth: 46,
            spacing: 6,
            viewportWidth: collectionView.bounds.width
        )

        if let layout = collectionView.collectionViewLayout as? UICollectionViewFlowLayout {
            layout.sectionInset = UIEdgeInsets(
                top: 2,
                left: geometry.inset,
                bottom: 2,
                right: geometry.inset
            )
            layout.invalidateLayout()
        }

        collectionView.layoutIfNeeded()
        setProgress(CGFloat(focusedIndex), animated: false)
        isFirstLayout = false
    }

    /// Continuous, non-animated progress used by the pager -> rail sync.
    func setProgress(_ progress: CGFloat, animated: Bool) {
        guard let collectionView, collectionView.bounds.width > 0 else { return }
        let target = geometry.offset(for: progress)
        guard abs(target - collectionView.contentOffset.x) > 0.25 else { return }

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
    }

    func setFocusedIndex(_ index: Int) {
        guard items.indices.contains(index), index != focusedIndex else { return }
        focusedIndex = index
        updateVisibleSelection()
    }

    func setSelectedIndex(_ index: Int, animated: Bool) {
        guard items.indices.contains(index) else { return }
        selectedIndex = index
        focusedIndex = index
        updateVisibleSelection()
        setProgress(CGFloat(index), animated: animated)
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
            withReuseIdentifier: ThumbnailRailCell.reuseIdentifier,
            for: indexPath
        ) as! ThumbnailRailCell
        configure(cell, at: indexPath)
        return cell
    }

    private func configure(_ cell: ThumbnailRailCell, at indexPath: IndexPath) {
        guard items.indices.contains(indexPath.item) else { return }
        let item = items[indexPath.item]
        let isSelected = indexPath.item == focusedIndex
        cell.configure(item: item, isSelected: isSelected) { [weak self] in
            self?.onSelect?(indexPath.item)
        }
    }

    private func updateVisibleSelection() {
        guard let collectionView else { return }
        for indexPath in collectionView.indexPathsForVisibleItems {
            guard let cell = collectionView.cellForItem(at: indexPath) as? ThumbnailRailCell else {
                continue
            }
            configure(cell, at: indexPath)
        }
    }

    // MARK: - UICollectionViewDelegate

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: false)
        onSelect?(indexPath.item)
    }

    // MARK: - UIScrollViewDelegate

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        // Same takeover rule as the pager: a finger stops the running snap and
        // continues from the current visual position.
        stopProgrammaticAnimation(in: scrollView)
        externalAnimationTimeout?.cancel()
        externalAnimationTimeout = nil
        isApplyingExternalOffset = false

        pendingTargetIndex = nil
        onWillBeginDragging?()
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard !isApplyingExternalOffset, !isFirstLayout, items.count > 0 else {
            return
        }

        let progress = geometry.progress(forOffset: scrollView.contentOffset.x)
        onProgress?(progress)

        let nearest = geometry.nearestIndex(forOffset: scrollView.contentOffset.x)
        if nearest != focusedIndex {
            focusedIndex = nearest
            updateVisibleSelection()
        }
    }

    func scrollViewWillEndDragging(
        _ scrollView: UIScrollView,
        withVelocity velocity: CGPoint,
        targetContentOffset: UnsafeMutablePointer<CGPoint>
    ) {
        let index = geometry.nearestIndex(forOffset: targetContentOffset.pointee.x)
        pendingTargetIndex = index
        targetContentOffset.pointee.x = geometry.centeredOffset(for: index)
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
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
        if isApplyingExternalOffset {
            isApplyingExternalOffset = false
            return
        }
        settleFromUser()
    }

    private func settleFromUser() {
        guard let collectionView, items.count > 0 else { return }
        let index = pendingTargetIndex
            ?? geometry.nearestIndex(forOffset: collectionView.contentOffset.x)
        pendingTargetIndex = nil
        focusedIndex = index
        updateVisibleSelection()
        setProgress(CGFloat(index), animated: true)
        onDidEndDragging?()
        onSettle?(index)
    }
}

final class ThumbnailRailCell: UICollectionViewCell {
    static let reuseIdentifier = "ThumbnailRailCell"

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        contentView.backgroundColor = .clear
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(
        item: MediaItem,
        isSelected: Bool,
        onTap: @escaping () -> Void
    ) {
        contentConfiguration = UIHostingConfiguration {
            Button(action: onTap) {
                ThumbnailView(item: item, animateLoadingTransition: false)
                    .frame(width: 42, height: 42)
                    .clipShape(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                    )
                    .frame(width: 46, height: 46)
                    .overlay {
                        // 选中是图片外的一圈描边，不再压在图片边缘上。
                        RoundedRectangle(
                            cornerRadius: 10,
                            style: .continuous
                        )
                        .stroke(
                            isSelected
                                ? AppColor.brandPrimary
                                : Color.white.opacity(0.18),
                            lineWidth: isSelected ? 2 : 1
                        )
                        .frame(width: 44, height: 44)
                    }
                    .opacity(isSelected ? 1 : 0.62)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(item.name)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
        }
        .margins(.all, 0)
    }
}
