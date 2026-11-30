import CoreGraphics

/// Pure geometry for the bottom thumbnail rail.
///
/// The rail uses fixed-size cells and symmetric content insets so the first
/// and last thumbnail can both sit exactly in the viewport centre. Keeping the
/// progress <-> offset mapping here makes the bidirectional scroll sync
/// deterministic and unit-testable.
struct PreviewRailGeometry: Equatable {
    let itemCount: Int
    let itemWidth: CGFloat
    let spacing: CGFloat
    let viewportWidth: CGFloat

    var stride: CGFloat {
        itemWidth + spacing
    }

    var inset: CGFloat {
        max(0, (viewportWidth - itemWidth) / 2)
    }

    var contentWidth: CGFloat {
        guard itemCount > 0 else { return viewportWidth }
        return inset * 2
            + CGFloat(itemCount) * itemWidth
            + CGFloat(itemCount - 1) * spacing
    }

    var maxOffset: CGFloat {
        max(0, contentWidth - viewportWidth)
    }

    func clampedProgress(_ progress: CGFloat) -> CGFloat {
        guard itemCount > 0 else { return 0 }
        return min(max(progress, 0), CGFloat(itemCount - 1))
    }

    func centerX(for progress: CGFloat) -> CGFloat {
        guard itemCount > 0 else { return viewportWidth / 2 }
        return inset + clampedProgress(progress) * stride + itemWidth / 2
    }

    func offset(for progress: CGFloat) -> CGFloat {
        min(max(centerX(for: progress) - viewportWidth / 2, 0), maxOffset)
    }

    func progress(forOffset offset: CGFloat) -> CGFloat {
        guard itemCount > 1 else { return 0 }
        let center = offset + viewportWidth / 2
        let raw = (center - inset - itemWidth / 2) / stride
        return clampedProgress(raw)
    }

    func nearestIndex(forOffset offset: CGFloat) -> Int {
        guard itemCount > 0 else { return 0 }
        let index = Int(progress(forOffset: offset).rounded())
        return min(max(index, 0), itemCount - 1)
    }

    func centeredOffset(for index: Int) -> CGFloat {
        offset(for: CGFloat(index))
    }
}

/// Layout constants for the full-page pager.
enum PreviewPagerMetrics {
    /// Gap shown between two photos while swiping horizontally.
    static let pageSpacing: CGFloat = 40

    /// Distance between the leading edges of two neighbouring pages.
    static func pageStride(pageWidth: CGFloat) -> CGFloat {
        pageWidth + pageSpacing
    }
}

/// Snap rules for the full-page pager.
enum PreviewPagerMath {
    static func clampedProgress(_ progress: CGFloat, itemCount: Int) -> CGFloat {
        guard itemCount > 1 else { return 0 }
        return min(max(progress, 0), CGFloat(itemCount - 1))
    }

    /// A deliberate flick moves exactly one page; a slow drag settles to the
    /// nearest page. This keeps the pager aligned with the "previous/next"
    /// requirement instead of flinging across several photos.
    static func targetIndex(
        currentIndex: Int,
        proposedProgress: CGFloat,
        velocityX: CGFloat,
        itemCount: Int
    ) -> Int {
        guard itemCount > 0 else { return 0 }
        let current = min(max(currentIndex, 0), itemCount - 1)
        let candidate: Int
        if abs(velocityX) >= 0.25 {
            candidate = current + (velocityX > 0 ? 1 : -1)
        } else {
            candidate = Int(proposedProgress.rounded())
        }
        return min(max(candidate, 0), itemCount - 1)
    }
}
