import CoreGraphics

/// Geometry used by the gallery's interactive pinch.
enum GalleryPinchMath {
    /// The gallery has three column tiers. A pinch can move freely between
    /// them: 1 → 2 → 3 when pinching in, and 3 → 2 → 1 when pinching out.
    static let maximumColumnCount = 3

    /// The pinch may enlarge tiles as far as one full-width column, and may
    /// shrink them only as far as the three-column resting width.
    static func scaledTileWidth(
        baseWidth: CGFloat,
        magnification: CGFloat,
        containerWidth: CGFloat,
        spacing: CGFloat,
        maximumColumnCount: Int = GalleryPinchMath.maximumColumnCount
    ) -> CGFloat {
        guard baseWidth > 0, containerWidth > 0 else { return baseWidth }
        let minimumWidth = GalleryMasonryMath.restingTileWidth(
            containerWidth: containerWidth,
            columnCount: max(maximumColumnCount, 1),
            spacing: spacing
        )
        return min(
            max(baseWidth * magnification, minimumWidth),
            containerWidth
        )
    }

    static func releasedTileWidth(
        forColumnCount columnCount: Int,
        containerWidth: CGFloat,
        spacing: CGFloat
    ) -> CGFloat {
        GalleryMasonryMath.restingTileWidth(
            containerWidth: containerWidth,
            columnCount: columnCount,
            spacing: spacing
        )
    }
}

/// A stable map from an item's position in the date-grouped gallery to its
/// frame for any temporary pinch width. The view calibrates these model
/// coordinates against the live tile frame once, then uses the model every
/// frame to keep the two-finger focal point stationary.
struct GalleryPinchLayoutModel {
    let sectionRatios: [[CGFloat]]
    let showsSections: Bool
    let spacing: CGFloat
    let containerWidth: CGFloat

    private let headerHeight: CGFloat = 49
    private let gridTopPadding: CGFloat = 8

    /// Total height occupied by every section at the given tile geometry.
    /// The result excludes the gallery's outer top/bottom padding, which is
    /// identical for every candidate layout.
    func contentHeight(tileWidth: CGFloat, columnCount: Int) -> CGFloat {
        var originY: CGFloat = 0
        for ratios in sectionRatios {
            if showsSections {
                originY += headerHeight
            }
            originY += gridTopPadding
            originY += GalleryMasonryMath.contentHeight(
                aspectRatios: ratios,
                tileWidth: tileWidth,
                columnCount: columnCount,
                spacing: spacing
            )
        }
        return originY
    }

    func frame(
        sectionIndex: Int,
        itemIndex: Int,
        tileWidth: CGFloat,
        columnCount: Int
    ) -> CGRect? {
        guard sectionRatios.indices.contains(sectionIndex) else { return nil }
        guard sectionRatios[sectionIndex].indices.contains(itemIndex) else {
            return nil
        }

        var originY: CGFloat = 0
        for index in sectionRatios.indices {
            if showsSections {
                originY += headerHeight
            }
            originY += gridTopPadding

            let ratios = sectionRatios[index]
            let frames = GalleryMasonryMath.frames(
                aspectRatios: ratios,
                containerWidth: containerWidth,
                tileWidth: tileWidth,
                columnCount: columnCount,
                spacing: spacing
            )

            if index == sectionIndex {
                return frames[itemIndex].offsetBy(dx: 0, dy: originY)
            }

            originY += frames.map(\.maxY).max() ?? 0
        }

        return nil
    }
}
