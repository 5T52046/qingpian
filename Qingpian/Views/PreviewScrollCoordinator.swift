import SwiftUI

/// Single source of truth for the full-page pager and the thumbnail rail.
///
/// Both sides are UIScrollView-backed, so progress can be written every frame.
/// Each controller suppresses delegate callbacks while it is applying an
/// external offset, which keeps the two-way sync from feeding back into itself.
final class PreviewScrollCoordinator: ObservableObject {
    enum Source {
        case pager
        case rail
    }

    private(set) var itemCount: Int
    @Published private(set) var settledIndex: Int
    var onSettled: ((Int) -> Void)?

    private weak var pager: PreviewPagerController?
    private weak var rail: ThumbnailRailController?
    private var focusedIndex: Int
    private var isSyncing = false

    init(itemCount: Int, initialIndex: Int) {
        self.itemCount = max(itemCount, 0)
        let clamped = min(max(initialIndex, 0), max(itemCount - 1, 0))
        self.settledIndex = clamped
        self.focusedIndex = clamped
    }

    /// Live page index straight from the pager's content offset.
    var liveIndex: Int {
        pager?.liveIndex ?? settledIndex
    }

    /// Freezes horizontal paging while a dismiss pull owns the gesture, so a
    /// sideways drag shrinks the photo instead of flipping pages. Scoped to a
    /// single gesture; always re-enabled on release.
    func setPagingEnabled(_ enabled: Bool) {
        pager?.setScrollingEnabled(enabled)
    }

    func attach(pager: PreviewPagerController) {
        self.pager = pager
    }

    func attach(rail: ThumbnailRailController) {
        self.rail = rail
    }

    func pagerDidScroll(progress: CGFloat) {
        sync(progress: progress, from: .pager)
    }

    func railDidScroll(progress: CGFloat) {
        sync(progress: progress, from: .rail)
    }

    func pagerDidSettle(index: Int) {
        settle(index: index, from: .pager)
    }

    func railDidSettle(index: Int) {
        settle(index: index, from: .rail)
    }

    // Neither side is ever disabled now: a touch always wins, and the
    // controllers park any in-flight programmatic animation at its visible
    // position (see `stopProgrammaticAnimation`). Locking interaction was the
    // source of a stuck-pager class of bugs (see 2026-11-12 regression).
    func pagerWillBeginDragging() {}

    func pagerDidEndDragging() {}

    func railWillBeginDragging() {}

    func railDidEndDragging() {}

    func select(index: Int, animated: Bool) {
        guard itemCount > 0 else { return }
        let target = min(max(index, 0), itemCount - 1)
        settledIndex = target
        focusedIndex = target
        rail?.setFocusedIndex(target)
        rail?.setProgress(CGFloat(target), animated: animated)
        pager?.setProgress(CGFloat(target), animated: animated)
        onSettled?(target)
    }

    private func sync(progress: CGFloat, from source: Source) {
        guard itemCount > 0, !isSyncing else { return }
        isSyncing = true
        defer { isSyncing = false }

        let clamped = min(max(progress, 0), CGFloat(itemCount - 1))
        switch source {
        case .pager:
            rail?.setProgress(clamped, animated: false)
        case .rail:
            pager?.setProgress(clamped, animated: false)
        }

        let focused = min(max(Int(clamped.rounded()), 0), itemCount - 1)
        if focused != focusedIndex {
            focusedIndex = focused
            rail?.setFocusedIndex(focused)
        }
    }

    private func settle(index: Int, from source: Source) {
        guard itemCount > 0 else { return }
        let target = min(max(index, 0), itemCount - 1)
        settledIndex = target
        focusedIndex = target
        rail?.setFocusedIndex(target)

        switch source {
        case .pager:
            // The rail already followed the pager continuously. A final
            // non-animated correction avoids a second visible snap.
            rail?.setProgress(CGFloat(target), animated: false)
        case .rail:
            // No interaction lock: the pager is driven programmatically and a
            // touch on it stops that animation at its visible position.
            pager?.setProgress(CGFloat(target), animated: true)
            rail?.setProgress(CGFloat(target), animated: true)
        }

        onSettled?(target)
    }
}
