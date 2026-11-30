import CoreGraphics

/// Fit-to-aspect sizing for the cleanup page card.
///
/// Every photo and video keeps its own aspect ratio; the card is only bounded
/// by the design's box (362 pt wide, 590 pt tall). It is never stretched to a
/// fixed 362 × 590.
enum CleanupCardMetrics {
    static let maxWidth: CGFloat = 362
    static let maxHeight: CGFloat = 590

    static func size(
        aspectRatio: CGFloat,
        available: CGSize
    ) -> CGSize {
        guard available.width > 0, available.height > 0 else { return .zero }

        let maxWidth = min(Self.maxWidth, available.width)
        let maxHeight = min(Self.maxHeight, available.height)
        let aspect = max(aspectRatio, 0.05)

        var width = maxWidth
        var height = width / aspect
        if height > maxHeight {
            height = maxHeight
            width = height * aspect
        }
        return CGSize(width: width, height: height)
    }
}
