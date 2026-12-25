import Observation
import SwiftUI
import UIKit

/// Single source of truth for the page currently visible in the viewer.
/// The pager writes it; the transition overlay and the grid read it.
@MainActor
@Observable
final class PreviewSession {
    var currentItemID: MediaItem.ID

    init(initialItemID: MediaItem.ID) {
        self.currentItemID = initialItemID
    }
}

/// Everything the shared-element gallery preview needs in order to open.
///
/// `sourceFrame` is the tapped thumbnail's rect in window coordinates, so the
/// hero view can start exactly on top of the tile even though it is rendered
/// in a full-screen overlay.
struct GalleryPreviewPresentation: Equatable {
    let items: [MediaItem]
    let initialItemID: MediaItem.ID
    let sourceFrame: CGRect
    let imageAspectRatio: CGFloat
    /// The exact image already rendered in the tapped tile. Capturing it
    /// avoids a cold-cache placeholder flash before the hero starts.
    let initialImage: UIImage?

    static func == (
        lhs: GalleryPreviewPresentation,
        rhs: GalleryPreviewPresentation
    ) -> Bool {
        lhs.initialItemID == rhs.initialItemID
            && lhs.sourceFrame == rhs.sourceFrame
            && lhs.imageAspectRatio == rhs.imageAspectRatio
            && lhs.items.map(\.id) == rhs.items.map(\.id)
    }
}

/// Pure geometry for the photo's flight between the grid and the viewer.
enum PreviewHeroGeometry {
    /// Linear interpolation between the thumbnail rect and the viewer rect.
    static func frame(
        source: CGRect,
        target: CGRect,
        progress: CGFloat
    ) -> CGRect {
        let t = min(max(progress, 0), 1)
        return CGRect(
            x: source.minX + (target.minX - source.minX) * t,
            y: source.minY + (target.minY - source.minY) * t,
            width: source.width + (target.width - source.width) * t,
            height: source.height + (target.height - source.height) * t
        )
    }

    /// The rect the viewer will show the photo in: aspect-fit, centred.
    static func fittedFrame(
        aspectRatio: CGFloat,
        in viewport: CGSize
    ) -> CGRect {
        guard
            aspectRatio > 0,
            viewport.width > 0,
            viewport.height > 0
        else {
            return CGRect(origin: .zero, size: viewport)
        }

        let viewportRatio = viewport.width / viewport.height
        let size: CGSize
        if aspectRatio > viewportRatio {
            size = CGSize(
                width: viewport.width,
                height: viewport.width / aspectRatio
            )
        } else {
            size = CGSize(
                width: viewport.height * aspectRatio,
                height: viewport.height
            )
        }

        return CGRect(
            x: (viewport.width - size.width) / 2,
            y: (viewport.height - size.height) / 2,
            width: size.width,
            height: size.height
        )
    }

    /// Curve for the chrome while pulling down: the controls stay put and
    /// only fade back in over the second half of the pull. Opening does not
    /// use this — it drives the chrome straight from the flight progress.
    static func chromeReveal(progress: CGFloat) -> Double {
        let t = min(max(progress, 0), 1)
        return Double(min(max((t - 0.45) / 0.55, 0), 1))
    }

    /// How much the photo shrinks while the finger is still down. The rest of
    /// the shrink happens only after release, so the drag reads as "following
    /// the hand" instead of "already flying home".
    static let dragShrink: CGFloat = 0.20

    /// Rect while dragging: the pressed point stays under the finger and the
    /// photo shrinks a little. It never blends towards the tile here — that is
    /// the settle animation's job.
    static func dragFrame(
        viewer: CGRect,
        anchor: CGPoint?,
        translation: CGSize,
        pull: CGFloat
    ) -> CGRect {
        let amount = min(max(pull, 0), 1)
        let scale = 1 - dragShrink * amount
        let size = CGSize(
            width: viewer.width * scale,
            height: viewer.height * scale
        )
        guard let anchor, viewer.width > 0, viewer.height > 0 else {
            return CGRect(
                x: viewer.midX - size.width / 2 + translation.width,
                y: viewer.midY - size.height / 2 + translation.height,
                width: size.width,
                height: size.height
            )
        }
        let u = min(max((anchor.x - viewer.minX) / viewer.width, 0), 1)
        let v = min(max((anchor.y - viewer.minY) / viewer.height, 0), 1)
        let finger = CGPoint(
            x: anchor.x + translation.width,
            y: anchor.y + translation.height
        )
        return CGRect(
            x: finger.x - u * size.width,
            y: finger.y - v * size.height,
            width: size.width,
            height: size.height
        )
    }

    /// How much the backdrop covers the grid: 1 hides it completely, 0 shows
    /// it fully. The grid starts appearing on the first pixel of the pull and
    /// is fully visible once the pull reaches the dismiss threshold, so a
    /// release always finishes on a fully revealed grid.
    static func backdropCover(progress: CGFloat) -> Double {
        let t = min(max(progress, 0), 1)
        let travelled = (1 - t) * PreviewDismissMath.fullTravel
        let revealed = travelled / PreviewDismissMath.dismissDistance
        return Double(1 - min(max(revealed, 0), 1))
    }

    /// The pager and the flying hero must never share the screen: two copies
    /// of the same photo read as a ghost, and the hero is drawn from a
    /// different source than the pager's full-size image. Hand over at the
    /// very start of the transition instead, where both frames coincide.
    static func pagerReveal(progress: CGFloat) -> Double {
        progress >= 0.999 ? 1 : 0
    }

    /// Corner radius of the flying photo.
    ///
    /// Gallery tiles are square-cornered, so the home page passes 0 and this
    /// has no effect there. The cleanup page's card is rounded, and its photo
    /// must not pop into a square outline on the first frame of the flight —
    /// the radius starts at the card's own value and reaches 0 as the photo
    /// lands in the viewer.
    ///
    /// Clamped to half the short side: a radius above that degenerates into a
    /// diamond, which is reachable while the photo shrinks back into the card.
    static func cornerRadius(
        from source: CGFloat,
        frame: CGRect,
        progress: CGFloat
    ) -> CGFloat {
        let t = min(max(progress, 0), 1)
        let radius = source * (1 - t)
        let limit = min(frame.width, frame.height) / 2
        return max(min(radius, limit), 0)
    }
}

/// Draws the tapped photo while it travels between the grid and the viewer.
struct PreviewHeroView: View {
    let image: UIImage?
    let frame: CGRect
    var offset: CGSize = .zero
    /// Corner radius at the start of the flight. `0` for the gallery, whose
    /// tiles are square; the cleanup page passes its card's radius so the
    /// rounded outline does not snap open on the first frame.
    var cornerRadius: CGFloat = 0

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                AppColor.surfaceSecondary
            }
        }
        .frame(width: max(frame.width, 1), height: max(frame.height, 1))
        .clipShape(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        )
        .position(x: frame.midX, y: frame.midY)
        .offset(x: offset.width, y: offset.height)
        .allowsHitTesting(false)
    }
}

/// Full-screen host for the shared-element preview.
struct GalleryPreviewOverlay: View {
    let presentation: GalleryPreviewPresentation
    let progress: CGFloat
    /// Live finger translation while the user drags the preview down.
    let dragOffset: CGSize
    /// Finger-down point, used as the shrink anchor.
    let pullAnchor: CGPoint?
    /// 0 while the finger is down, 0 -> 1 while the photo settles into the
    /// tile after release.
    let settle: CGFloat
    /// Shared tile-frame cache, used to resolve the live page's return frame.
    let tileFrameStore: GalleryTileFrameStore
    let reduceMotion: Bool
    let session: PreviewSession
    /// Corner radius of the photo's origin. The gallery's tiles are square, so
    /// it stays 0 there; the cleanup page passes its card radius so the rounded
    /// outline is preserved on the first frame and only opens up while flying.
    var sourceCornerRadius: CGFloat = 0
    /// The cleanup preview is a focused single-card view with no rail; the
    /// gallery keeps the rail for quick browsing.
    var showsThumbnailStrip = true
    /// Horizontal insets of the viewer's header. Defaults match the gallery
    /// grid; the cleanup page passes its own top-bar insets so the back button
    /// does not shift sideways when the page chrome is swapped for the
    /// viewer's.
    var headerLeadingInset: CGFloat = AppSpacing.x4
    var headerTrailingInset: CGFloat = AppSpacing.x4
    let onClose: () -> Void
    let onPullChanged: (CGFloat) -> Void
    let onPullOffset: (CGSize) -> Void
    let onPullAnchor: (CGPoint) -> Void
    let onPullEnded: (Bool) -> Void

    @Environment(\.colorScheme) private var systemColorScheme
    @AppStorage(AppAppearance.storageKey)
    private var appearanceRawValue = AppAppearance.defaultValue.rawValue
    @State private var openingProgress: CGFloat = 0
    @State private var isOpening = true
    /// Landing rect captured when the pull starts, so a late grid update
    /// cannot move the target while the hero is in the air.
    @State private var frozenDismissalFrame: CGRect?
    @State private var openingTask: Task<Void, Never>?

    private var colorScheme: ColorScheme {
        let appearance = AppAppearance(rawValue: appearanceRawValue)
            ?? AppAppearance.defaultValue
        return appearance.colorScheme ?? systemColorScheme
    }

    private var currentItemID: MediaItem.ID {
        session.currentItemID
    }

    private var item: MediaItem? {
        presentation.items.first { $0.id == currentItemID }
    }

    private var dismissalFrame: CGRect {
        frozenDismissalFrame
            ?? tileFrameStore.frame(for: currentItemID)
            ?? presentation.sourceFrame
    }

    var body: some View {
        // `progress` also animates (back button / pull release). A plain
        // parameter jumps to its final value, so the hero would be inserted
        // already at the tile and the preview would cut instead of flying
        // back. Animatable data makes SwiftUI rebuild this subtree with the
        // interpolated value every frame.
        AnimatedProgress(progress: progress) { p in
            content(progress: p)
        }
        .onAppear(perform: startOpeningAnimation)
        .onChange(of: progress < 0.999) { _, returning in
            if returning {
                frozenDismissalFrame = tileFrameStore.frame(for: currentItemID)
                    ?? presentation.sourceFrame
            } else {
                frozenDismissalFrame = nil
            }
        }
        .onDisappear {
            openingTask?.cancel()
        }
        // 预览的底色是纯白/纯黑（见 `backgroundColor`），照片是 aspect-fit
        // 居中的，状态栏那块永远是底色。所以直接跟随 colorScheme。
        .statusBarStyleClaim(colorScheme == .dark ? .lightContent : .darkContent)
    }

    private func content(progress p: CGFloat) -> some View {
        ZStack {
            // The viewer chrome keeps the normal safe area, only the canvas
            // and the flying photo go edge to edge.
            // 背景晚一点盖上来，让网格在照片展开时仍然可见。
            backgroundColor
                .opacity(backdropOpacity(progress: p))
                .ignoresSafeArea()

            if isOpening || p < 0.999 || settle > 0 {
                HeroLayer(
                    image: heroImage,
                    sourceFrame: dismissalFrame,
                    // Match the pager exactly: it fits the decoded image, so
                    // the hero must not fall back to (possibly stale) metadata.
                    aspectRatio: heroAspectRatio,
                    progress: isOpening ? openingProgress : p,
                    offset: isOpening ? .zero : dragOffset,
                    anchor: isOpening ? nil : pullAnchor,
                    settle: isOpening ? 0 : settle,
                    isOpening: isOpening,
                    sourceCornerRadius: sourceCornerRadius
                )
                .zIndex(0)
            }
            // Keep the real viewer invisible while the hero is flying. The
            // pager is a UIKit collection view; leaving it partially visible
            // produces a full-screen cross-fade instead of a photo zoom.
            MediaPreviewView(
                items: presentation.items,
                initialItemID: presentation.initialItemID,
                showsThumbnailStrip: showsThumbnailStrip,
                headerLeadingInset: headerLeadingInset,
                headerTrailingInset: headerTrailingInset,
                // The viewer rides the hero's own progress while the photo is
                // flying, so its canvas stays out of the way until landing.
                presentationProgress: isOpening ? openingProgress : p * (1 - settle),
                // Chrome fades in from the very tap: 0 at 0%, 1 at landing.
                chromeRevealProgress: isOpening ? openingProgress : nil,
                showsCanvas: !isOpening,
                drawsBackground: false,
                session: session,
                onClose: onClose,
                onPullChanged: onPullChanged,
                onPullOffset: onPullOffset,
                pullOffset: dragOffset,
                onPullAnchor: onPullAnchor,
                onPullEnded: onPullEnded
            )
            .zIndex(1)
        }
    }

    private var backgroundColor: Color {
        colorScheme == .dark ? .black : .white
    }

    private var heroImage: UIImage? {
        guard let item else { return nil }
        return heroImage(for: item)
    }

    /// Aspect ratio of the exact image the hero will draw, so the handoff from
    /// the full-screen pager is pixel-aligned instead of using metadata that
    /// may disagree with the decoded pixels.
    private var heroAspectRatio: CGFloat {
        if let heroImage, heroImage.size.height > 0 {
            return heroImage.size.width / heroImage.size.height
        }
        return item?.aspectRatio ?? presentation.imageAspectRatio
    }

    private func heroImage(for item: MediaItem) -> UIImage? {
        if item.id == presentation.initialItemID {
            return presentation.initialImage
                ?? ThumbnailProvider.shared.cachedImage(for: item)
        }
        // Prefer the full-size image the pager already decoded, so the hero
        // never drops resolution mid-flight. Thumbnail is the cold fallback.
        return PreviewImageProvider.shared.cachedImage(for: item)
            ?? ThumbnailProvider.shared.cachedImage(for: item)
    }

    private var heroProgress: CGFloat {
        isOpening ? openingProgress : progress
    }

    private func backdropOpacity(progress p: CGFloat) -> Double {
        if isOpening {
            return Double(min(max(openingProgress, 0), 1))
        }
        return PreviewHeroGeometry.backdropCover(progress: p * (1 - settle))
    }

    private func startOpeningAnimation() {
        guard isOpening else { return }

        if reduceMotion {
            openingProgress = 1
            isOpening = false
            return
        }

        withAnimation(AppMotion.heroIn) {
            openingProgress = 1
        }

        openingTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(320))
            guard !Task.isCancelled else { return }
            // The hero has landed. Swap to the identical pager image in one
            // transaction; never cross-fade two copies of the same photo.
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                isOpening = false
            }
        }
    }

}

/// Rebuilds its content with every interpolated frame of an animated value.
private struct AnimatedProgress<Content: View>: View, Animatable {
    var progress: CGFloat
    let content: (CGFloat) -> Content

    init(progress: CGFloat, @ViewBuilder content: @escaping (CGFloat) -> Content) {
        self.progress = progress
        self.content = content
    }

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        content(progress)
    }
}

/// Full-screen layer so the hero can travel in window coordinates even
/// though the viewer chrome stays inside the safe area.
private struct HeroLayer: View {
    let image: UIImage?
    let sourceFrame: CGRect
    let aspectRatio: CGFloat
    let progress: CGFloat
    var offset: CGSize = .zero
    var anchor: CGPoint?
    var settle: CGFloat = 0
    var isOpening = false
    var sourceCornerRadius: CGFloat = 0

    var body: some View {
        GeometryReader { proxy in
            let target = PreviewHeroGeometry.fittedFrame(
                aspectRatio: aspectRatio,
                in: proxy.size
            )
            let rect = heroRect(target: target)
            PreviewHeroView(
                image: image,
                frame: rect,
                cornerRadius: heroCornerRadius(frame: rect)
            )
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    /// The radius only matters at the two ends of the flight: the photo leaves
    /// the card rounded and the viewer is square. Dragging in the middle keeps
    /// it square, matching the viewer it is standing in for.
    private func heroCornerRadius(frame: CGRect) -> CGFloat {
        if isOpening {
            return PreviewHeroGeometry.cornerRadius(
                from: sourceCornerRadius,
                frame: frame,
                progress: progress
            )
        }
        guard settle > 0 else { return 0 }
        return PreviewHeroGeometry.cornerRadius(
            from: sourceCornerRadius,
            frame: frame,
            progress: 1 - min(max(settle, 0), 1)
        )
    }

    private func heroRect(target: CGRect) -> CGRect {
        if isOpening {
            // Opening: fly out of the tapped tile as before.
            return PreviewHeroGeometry.frame(
                source: sourceFrame,
                target: target,
                progress: progress
            )
        }

        let drag = PreviewHeroGeometry.dragFrame(
            viewer: target,
            anchor: anchor,
            translation: offset,
            pull: 1 - progress
        )
        guard settle > 0 else { return drag }
        // After release the frozen drag rect travels into the tile; the finger
        // no longer has any say.
        return PreviewHeroGeometry.frame(
            source: drag,
            target: sourceFrame,
            progress: min(max(settle, 0), 1)
        )
    }
}
