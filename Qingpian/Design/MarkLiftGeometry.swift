import CoreGraphics

/// Pure geometry for the cleanup page's "swipe up to mark" animation.
///
/// Values come from the Figma frames `清理1` → `清理2` (file AAuwAJZ4KVqeM7jBZl61bR):
///
/// | element        | 清理1              | 清理2              |
/// |----------------|--------------------|--------------------|
/// | current card   | 362 × 590, r 24    | 24 × 24, r 8       |
/// | next card      | 260 × 423.76, r 17.24, α 0 | 362 × 590, r 24, α 1 |
/// | pill           | 136 × 50, α 0      | 150 × 50, α 1      |
///
/// The current card shrinks **per axis**, so its outline ends exactly on the
/// pill's square slot while the photo inside (`.fill`) keeps its own aspect
/// ratio and is never stretched.
struct MarkLiftGeometry: Equatable {
    /// Size of the card at rest, e.g. 362 × 590.
    let restSize: CGSize

    /// The pill's thumbnail slot is a square.
    static let slotSize: CGFloat = 24
    static let restCornerRadius: CGFloat = 24
    static let slotCornerRadius: CGFloat = 8

    /// Next card's scale at rest: 260 / 362 ≈ 0.7182 (also matches
    /// 423.757 / 590 and 17.238 / 24).
    static let nextRestScale: CGFloat = 260.0 / 362.0

    private static func clamp(_ value: CGFloat) -> CGFloat {
        min(max(value, 0), 1)
    }

    /// 0 = at rest, 1 = inside the pill slot. Width and height run their own
    /// curves, which is what makes the shrink non-uniform.
    func size(at progress: CGFloat) -> CGSize {
        let p = Self.clamp(progress)
        return CGSize(
            width: restSize.width + (Self.slotSize - restSize.width) * p,
            height: restSize.height + (Self.slotSize - restSize.height) * p
        )
    }

    /// Corner radius eases from 24 at rest to 8 in the pill slot.
    func cornerRadius(at progress: CGFloat) -> CGFloat {
        let p = Self.clamp(progress)
        return Self.restCornerRadius
            + (Self.slotCornerRadius - Self.restCornerRadius) * p
    }

    /// Scale of the card underneath. It is invisible at rest and grows to full
    /// size exactly as the marked card lands in the pill.
    func nextScale(at progress: CGFloat) -> CGFloat {
        let p = Self.clamp(progress)
        return Self.nextRestScale + (1 - Self.nextRestScale) * p
    }

    /// Opacity of the card underneath: 0 % at rest, 100 % when the marked
    /// card reaches the pill.
    func nextOpacity(at progress: CGFloat) -> CGFloat {
        Self.clamp(progress)
    }
}
