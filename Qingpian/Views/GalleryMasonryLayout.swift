import SwiftUI

/// Pure masonry geometry shared by the gallery and the pinch interaction.
///
/// Items keep their source order and are placed into the currently shortest
/// column. Keeping this math outside the view makes column changes and anchor
/// calculations deterministic and unit-testable.
enum GalleryMasonryMath {
    static func restingTileWidth(
        containerWidth: CGFloat,
        columnCount: Int,
        spacing: CGFloat
    ) -> CGFloat {
        let columns = max(columnCount, 1)
        guard containerWidth > 0 else { return 0 }

        return max(
            (containerWidth - spacing * CGFloat(columns - 1)) / CGFloat(columns),
            0
        )
    }

    /// Returns the number of columns represented by a continuous tile width.
    ///
    /// A column tier is left only after its tiles reach the next tier's resting
    /// width. That lets tiles grow continuously first, then reflow into fewer
    /// columns without changing size at the threshold.
    static func columnCount(
        forTileWidth tileWidth: CGFloat,
        containerWidth: CGFloat,
        spacing: CGFloat,
        maximumColumnCount: Int
    ) -> Int {
        let maximum = max(maximumColumnCount, 1)
        guard tileWidth > 0 else { return maximum }

        var count = maximum
        while count > 1 {
            let nextWidth = restingTileWidth(
                containerWidth: containerWidth,
                columnCount: count - 1,
                spacing: spacing
            )
            guard tileWidth >= nextWidth else { break }
            count -= 1
        }
        return count
    }

    /// The closest resting column tier for a released pinch.
    static func nearestColumnCount(
        forTileWidth tileWidth: CGFloat,
        containerWidth: CGFloat,
        spacing: CGFloat,
        maximumColumnCount: Int
    ) -> Int {
        let maximum = max(maximumColumnCount, 1)
        guard tileWidth > 0 else { return maximum }

        return (1...maximum).min { first, second in
            let firstDistance = abs(
                restingTileWidth(
                    containerWidth: containerWidth,
                    columnCount: first,
                    spacing: spacing
                ) - tileWidth
            )
            let secondDistance = abs(
                restingTileWidth(
                    containerWidth: containerWidth,
                    columnCount: second,
                    spacing: spacing
                ) - tileWidth
            )
            if firstDistance == secondDistance {
                return first > second
            }
            return firstDistance < secondDistance
        } ?? maximum
    }

    static func frames(
        aspectRatios: [CGFloat],
        containerWidth: CGFloat,
        tileWidth: CGFloat,
        columnCount: Int,
        spacing: CGFloat,
        horizontalOffset: CGFloat = 0
    ) -> [CGRect] {
        let columns = max(columnCount, 1)
        guard tileWidth > 0, !aspectRatios.isEmpty else { return [] }

        let gridWidth =
            tileWidth * CGFloat(columns) + spacing * CGFloat(columns - 1)
        var heights = Array(repeating: CGFloat.zero, count: columns)
        var frames: [CGRect] = []
        frames.reserveCapacity(aspectRatios.count)

        for ratio in aspectRatios {
            let column = heights.indices.min {
                if heights[$0] == heights[$1] {
                    return $0 < $1
                }
                return heights[$0] < heights[$1]
            } ?? 0
            let height = tileWidth / max(ratio, 0.01)
            let x =
                (containerWidth - gridWidth) / 2
                + CGFloat(column) * (tileWidth + spacing)
                + horizontalOffset
            frames.append(
                CGRect(
                    x: x,
                    y: heights[column],
                    width: tileWidth,
                    height: height
                )
            )
            heights[column] += height + spacing
        }

        return frames
    }

    static func contentHeight(
        aspectRatios: [CGFloat],
        tileWidth: CGFloat,
        columnCount: Int,
        spacing: CGFloat
    ) -> CGFloat {
        let frames = frames(
            aspectRatios: aspectRatios,
            containerWidth: 0,
            tileWidth: tileWidth,
            columnCount: columnCount,
            spacing: spacing
        )
        return frames.map(\.maxY).max() ?? 0
    }
}

/// A layout rather than a column-based `HStack`, so every tile keeps its
/// identity while column changes move it to a new position. The stable
/// identity is what lets SwiftUI animate reflow without flashing.
struct GalleryMasonryLayout: Layout {
    let aspectRatios: [CGFloat]
    let columnCount: Int
    let tileWidth: CGFloat?
    let spacing: CGFloat
    let horizontalOffset: CGFloat

    private func resolvedTileWidth(for width: CGFloat) -> CGFloat {
        tileWidth ?? GalleryMasonryMath.restingTileWidth(
            containerWidth: width,
            columnCount: columnCount,
            spacing: spacing
        )
    }

    private func frames(for width: CGFloat) -> [CGRect] {
        GalleryMasonryMath.frames(
            aspectRatios: aspectRatios,
            containerWidth: width,
            tileWidth: resolvedTileWidth(for: width),
            columnCount: columnCount,
            spacing: spacing,
            horizontalOffset: horizontalOffset
        )
    }

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGSize {
        let width = proposal.width ?? 0
        let frames = frames(for: width)
        return CGSize(
            width: width,
            height: frames.map(\.maxY).max() ?? 0
        )
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) {
        let frames = frames(for: bounds.width)

        for (index, subview) in subviews.enumerated() where index < frames.count {
            let frame = frames[index].offsetBy(dx: bounds.minX, dy: bounds.minY)
            subview.place(
                at: frame.origin,
                anchor: .topLeading,
                proposal: ProposedViewSize(
                    width: frame.width,
                    height: frame.height
                )
            )
        }
    }
}
