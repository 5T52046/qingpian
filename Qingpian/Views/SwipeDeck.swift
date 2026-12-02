import SwiftUI
import UIKit

/// One-shot command from the cleanup page's bottom command bar. Each request
/// gets a fresh id so tapping the same button twice fires twice.
struct CleanupDeckCommand: Equatable {
    enum Action: Equatable {
        case mark
        case next
        case undoMark
        case undoBrowse(BrowseDirection?)
    }

    let id = UUID()
    let action: Action

    init(_ action: Action) {
        self.action = action
    }
}

/// What the deck hands to the preview when the current card is tapped.
///
/// `frame` is in window coordinates, so the flying photo can start exactly on
/// top of the card even though the preview overlay is a separate full-screen
/// layer. `image` is the bitmap already rendered in the card — using it avoids
/// a placeholder flash on the first frame of the flight.
struct CleanupPreviewSource {
    let item: MediaItem
    let frame: CGRect
    let cornerRadius: CGFloat
    let image: UIImage?
    /// The box the deck lays cards out in, so the preview can work out where a
    /// *later* card would sit after the user pages inside the viewer.
    let availableSize: CGSize
}

/// The stack of cards on the cleanup page: the current item on top, the next
/// one peeking out underneath, and the previous one available by swiping right.
///
/// Phase 1 rewrite: simple, stable layout with the original interactions
/// (tap to preview, swipe left/right, swipe up to mark). The lift-off flight
/// is added on top of this baseline.
struct SwipeDeck: View {
    let previousItem: MediaItem?
    let item: MediaItem
    let nextItem: MediaItem?
    let canBrowsePrevious: Bool
    let canBrowseNext: Bool
    let canUndoMark: Bool
    /// Card that must stay invisible while the preview's hero is flying.
    /// The hero is that card's stand-in: leaving it drawn puts a second,
    /// identical photo right under the flying one.
    var hiddenItemID: MediaItem.ID? = nil
    let command: CleanupDeckCommand?
    let onBrowse: (BrowseDirection) -> Void
    let onMarkForDeletion: (CGRect) -> Void
    let onMarkProgress: (CGFloat) -> Void
    let onUndoMark: () -> Void
    let onUndoAction: () -> Void
    let hasCurrentItem: Bool
    /// Reports the current card's window rect, corner radius and the photo
    /// already on screen, so the preview can fly the photo out of the card
    /// instead of scaling the whole page.
    let onPreview: (CleanupPreviewSource) -> Void

    init(
        previousItem: MediaItem?,
        item: MediaItem,
        nextItem: MediaItem?,
        canBrowsePrevious: Bool,
        canBrowseNext: Bool,
        canUndoMark: Bool,
        hiddenItemID: MediaItem.ID? = nil,
        command: CleanupDeckCommand?,
        onBrowse: @escaping (BrowseDirection) -> Void,
        onMarkForDeletion: @escaping (CGRect) -> Void,
        onMarkProgress: @escaping (CGFloat) -> Void,
        onUndoMark: @escaping () -> Void,
        onUndoAction: @escaping () -> Void,
        hasCurrentItem: Bool,
        onPreview: @escaping (CleanupPreviewSource) -> Void,
        pendingThumbFrameProvider: @escaping () -> CGRect?,
        onMarkLandingCover: @escaping () -> Void,
        onMarkFlightLanded: @escaping () -> Void,
        onUndoThumbnailHandoff: @escaping () -> Void,
        onUndoFlightChange: @escaping (Bool) -> Void,
        onUndoPullProgress: @escaping (CGFloat) -> Void
    ) {
        self.previousItem = previousItem
        self.item = item
        self.nextItem = nextItem
        self.canBrowsePrevious = canBrowsePrevious
        self.canBrowseNext = canBrowseNext
        self.canUndoMark = canUndoMark
        self.hiddenItemID = hiddenItemID
        self.command = command
        self.onBrowse = onBrowse
        self.onMarkForDeletion = onMarkForDeletion
        self.onMarkProgress = onMarkProgress
        self.onUndoMark = onUndoMark
        self.onUndoAction = onUndoAction
        self.hasCurrentItem = hasCurrentItem
        self.onPreview = onPreview
        self.pendingThumbFrameProvider = pendingThumbFrameProvider
        self.onMarkLandingCover = onMarkLandingCover
        self.onMarkFlightLanded = onMarkFlightLanded
        self.onUndoThumbnailHandoff = onUndoThumbnailHandoff
        self.onUndoFlightChange = onUndoFlightChange
        self.onUndoPullProgress = onUndoPullProgress
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var dragOffset: CGSize = .zero
    @State private var dragAxis: DragAxis?
    @State private var isAnimating = false
    @State private var previousCardProgress: CGFloat = 0
    @State private var nextCardProgress: CGFloat = 0
    @State private var nextCardOpacity: CGFloat = 0
    @State private var markedItemID: String?
    @State private var isDragging = false
    @State private var deckSize: CGSize = .zero
    @State private var deckFrame: CGRect = .zero
    /// Origin of the page box the current card's absolute position lives in.
    @State private var pageOrigin: CGPoint = .zero
    /// 0…1 of the mark lift-off: grows with the up-drag and eases to 1 after
    /// release, driving both the card's shrink and its travel into the pill.
    @State private var liftProgress: CGFloat = 0
    /// Undercards are hidden while the current card shrinks. They fade back
    /// in only after the shrink is nearly complete, during the final trip to
    /// the pill.
    @State private var showsUndercards = true
    /// Global rect of the pill's thumbnail slot once the flight starts.
    @State private var flightTarget: CGRect?
    /// Where the card was when the finger let go; the flight starts here.
    @State private var flightStartOffset: CGSize = .zero
    /// Fraction of the lift after which the card starts travelling to the
    /// pill. Swipe keeps the design value; the button path moves right away.
    @State private var flightTravelStart: CGFloat = 0.72
    /// 0…1 progress of the undo flight: 0 = inside the pill slot, 1 = rest.
    /// `nil` slot means no undo flight is running.
    @State private var undoPhase: CGFloat = 1
    @State private var undoStartSlot: CGRect?
    /// The card that was on screen when the undo started. It fades out while
    /// the restored card grows out of the pill.
    @State private var undoOutgoingItem: MediaItem?
    /// 0…1：撤销时那张「退场的卡」缩回去的进度。
    ///
    /// 它和上滑标记是镜像的：标记时下一张从 71.82%（260 × 424）、在下方
    /// 60 pt 处，长到 100% 并升到位；撤销时这张就从 100% 缩回 71.82% 并沉到
    /// 下方 60 pt。
    ///
    /// 手指阶段只走前一段，而且缩到 `undoPullMinScale`（0.90）就停住——这是
    /// 「越拉越小」的下限，避免一直缩下去。松手后才缩完剩下的到 0.7182。
    ///
    /// 手势阶段由「当前这张」用它，松手后由 `undoOutgoingItem` 接过去。两边
    /// 用同一个值，所以交接那一帧不会跳。
    @State private var undoShrinkProgress: CGFloat = 0
    let pendingThumbFrameProvider: () -> CGRect?
    /// Called when the flying card has reached the pill slot, but before the
    /// mark is committed. The pill can prepare the incoming thumbnail while
    /// the flying card still covers the slot.
    let onMarkLandingCover: () -> Void
    let onMarkFlightLanded: () -> Void
    /// Called as soon as the restored card starts leaving the pill slot, so
    /// the pill can show the next remaining thumbnail underneath it.
    let onUndoThumbnailHandoff: () -> Void
    /// True while the undo flight is running, so the pill can pin the
    /// undone thumbnail and stay visible until the card lands.
    let onUndoFlightChange: (Bool) -> Void
    /// 0…1 while the user drags down to undo, so the pill can feel "pulled".
    let onUndoPullProgress: (CGFloat) -> Void

    /// Mark and undo share one duration so the undo is the exact reverse.
    private let markFlightDuration: Double = 0.3
    /// Zero initial velocity: the first rendered frame after release is
    /// indistinguishable from the last drag frame, so the next card cannot
    /// pop into view for one frame.
    private var markFlightAnimation: Animation? {
        reduceMotion ? nil : .spring(duration: markFlightDuration, bounce: 0)
    }
    private let swipeThreshold: CGFloat = 96
    private let cardExitDistance: CGFloat = 760
    /// 向右翻页时，上一张和当前这张之间的空隙。
    ///
    /// 当前这张是原地缩小淡出的，位置不动；如果上一张紧贴着它的左缘进来，
    /// 两张会连成一片、看起来像一张被拉长的卡。这 48 pt 让它们始终读成两张
    /// 分开的卡。上一张落位时这段距离和其它位移一起收到 0。
    private let previousCardGap: CGFloat = 48
    /// 向右翻页时当前这张缩到多小（1 = 不缩）。
    ///
    /// 它要缩得足够明显，上一张从左边进来时才真的「在它上面」露出来：只缩
    /// 8% 的话它的左缘几乎不动，两张卡挤在同一个位置，看不出层次。
    private static let pageTurnShrink: CGFloat = 0.22
    /// How far into the lift the card travels while following the finger.
    /// At the 96 pt commit distance it is 34% of the way into the pill.
    private let dragShrinkShare: CGFloat = 0.34
    /// Progress towards the pill slot while the finger is still down.
    private let dragShrinkProgress: CGFloat = 0.12
    /// 下一张静止时向下退开的距离。
    ///
    /// 上滑标记时它从这 60 pt 下方升到位；下拉撤销时退场的那张也退到这 60 pt，
    /// 两个方向共用同一个位移，读起来才是同一件事的正反。
    private static let nextCardRestOffset: CGFloat = 60
    /// 下拉撤销时，卡片在**手指阶段**最多缩到多小（1 = 不缩）。
    ///
    /// 这是「随着手指越拉越远、卡片越小」的下限：拉到提交距离（96 pt）时缩到
    /// 这里，再往下拉也不再缩。松手后才从这继续缩到设计稿的 260/362，并沉下去。
    ///
    /// 以前手指阶段只跟着 `dragShrinkProgress`（3.4%），几乎看不出来在缩；
    /// 现在给它一个明确、看得见的落点。这个值必须大于 `nextRestScale`
    /// （0.7182），否则手指阶段就已经缩过头、松手后反而会长一点。
    private static let undoPullMinScale: CGFloat = 0.90
    /// Design-driven geometry for the mark animation.
    private var liftGeometry: MarkLiftGeometry {
        MarkLiftGeometry(restSize: cardBaseSize)
    }
    /// Base size of the current card at rest.
    private var cardBaseSize: CGSize {
        deckSize == .zero
            ? CGSize(width: 362, height: 590)
            : cardSize(for: item, in: deckSize)
    }

    private enum DragAxis: Equatable {
        case horizontal
        case vertical
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                // Undercards stay hidden while the current card shrinks, so a
                // full-size next card or placeholder can never leak through.
                ZStack {
                    if nextItem == nil {
                        let placeholderSize = cardSize(for: item, in: proxy.size)
                        nextCardPlaceholder
                            .frame(
                                width: placeholderSize.width,
                                height: placeholderSize.height
                            )
                            .scaleEffect(0.94 + (0.06 * nextCardRevealProgress))
                            .offset(y: 18 * (1 - nextCardRevealProgress))
                            .opacity(
                                liftProgress > 0
                                    ? Double(nextCardRevealProgress)
                                    : 0.72 + (0.28 * nextCardRevealProgress)
                            )
                    }

                    // Each card gets its own identity so switching items
                    // creates a fresh view (and fresh thumbnail state).
                    if let nextItem {
                        card(for: nextItem, size: cardSize(for: nextItem, in: proxy.size))
                            .id("card-\(nextItem.id)")
                            .zIndex(1)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .opacity(showsUndercards ? 1 : 0)

                if let undoOutgoingItem {
                    undoOutgoingCard(
                        item: undoOutgoingItem,
                        size: cardSize(for: undoOutgoingItem, in: proxy.size)
                    )
                    .zIndex(2.5)
                }

                card(for: item, size: cardSize(for: item, in: proxy.size))
                    .id("card-\(item.id)")
                    .zIndex(3)

                // 上一张单独一层，压在当前这张**上面**。
                //
                // 向右翻页时当前这张是缩小淡出的，如果上一张画在它下面，
                // 就会被它压住、只露出一条边，读起来像同一张卡被拉长。放在
                // 上面之后，它是「滑过来的那张卡盖住正在退场的那张」。
                // 它静止时不可见（透明度 0 + 整张在屏幕左侧外），也不吃
                // 手势，所以抬高 zIndex 不影响现在的点按和滑动。
                if let previousItem {
                    card(for: previousItem, size: cardSize(for: previousItem, in: proxy.size))
                        .id("card-\(previousItem.id)")
                        .zIndex(3.5)
                }

                // Tap surface for preview. The card itself moves and scales
                // with the gesture, so a stable surface keeps taps reliable.
                Color.clear
                    .frame(
                        width: cardSize(for: item, in: proxy.size).width,
                        height: cardSize(for: item, in: proxy.size).height
                    )
                    .contentShape(Rectangle())
                    .onTapGesture {
                        guard !isDragging, !isAnimating else { return }
                        guard hiddenItemID == nil else { return }
                        onPreview(previewSource(size: cardSize(for: item, in: proxy.size)))
                    }
                    .zIndex(4)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .simultaneousGesture(dragGesture(in: proxy))
            .background {
                GeometryReader { g in
                    Color.clear
                        .onAppear {
                            deckFrame = g.frame(in: .global)
                            pageOrigin = g.frame(in: .global).origin
                        }
                        .onChange(of: g.frame(in: .global)) { _, frame in
                            deckFrame = frame
                        }
                }
            }
            .onAppear {
                deckSize = proxy.size
                deckFrame = proxy.frame(in: .global)
            }
            .task(id: item.id) {
                // Make sure the current and next cards already have their
                // bitmaps in memory before a flight starts. The flight must
                // never begin on a placeholder that swaps mid-air.
                _ = await ThumbnailProvider.shared.image(for: item)
                if let nextItem {
                    _ = await ThumbnailProvider.shared.image(for: nextItem)
                }
            }

            .onChange(of: command?.id) {
                guard let command else { return }
                switch command.action {
                case .mark:
                    markForDeletion(frameDriven: true)
                case .next:
                    browse(.next)
                case .undoMark:
                    guard !isDragging else { return }
                    undoLastMark(change: onUndoAction)
                case .undoBrowse(let direction):
                    guard !isAnimating, !isDragging else { return }
                    if let direction {
                        browse(direction, change: onUndoAction)
                    } else {
                        Haptics.light()
                        withAnimation(reduceMotion ? nil : .easeInOut(duration: AppDuration.selection)) {
                            onUndoAction()
                        }
                    }
                }
            }
        }
    }

    /// Every photo or video keeps its own aspect ratio inside a 362 × 590 box:
    /// the card is never stretched to a fixed size.
    ///
    /// 这里必须用 `cleanupAspectRatio`（照片的真实比例），不能用
    /// `galleryAspectRatio`：后者把比例压进 0.1…1.8（首页瀑布流仍限制超宽
    /// 图）。清理页一旦套上它，极端比例会被算成一个比实际更矮的盒子，
    /// 图片再 `.fill` 撑满就被裁掉。
    ///
    /// 高度优先：先按 590 定高，宽度再按比例算，所以再长的图也是整张完整
    /// 显示，代价是卡片变窄——这是有意的取舍。
    private func cardSize(for item: MediaItem, in availableSize: CGSize) -> CGSize {
        CleanupCardMetrics.size(
            aspectRatio: item.cleanupAspectRatio,
            available: availableSize
        )
    }

    private var visibleItems: [MediaItem] {
        [previousItem, item, nextItem].compactMap { $0 }
    }

    /// - Parameter global: position the card from its screen rect instead of
    ///   its offset inside the deck, so it can rise above the top bar.
    private func card(for deckItem: MediaItem, size: CGSize) -> some View {
        let isCurrent = deckItem.id == item.id
        let isNext = deckItem.id == nextItem?.id
        let isPrevious = deckItem.id == previousItem?.id
        let progress = isCurrent
            ? 0
            : (isNext ? nextCardProgress : previousCardProgress)

        // The current card shrinks per axis towards the pill slot, so width
        // and height converge on 24 pt independently; the photo inside is
        // `.fill` and is therefore never stretched. During an undo the same
        // geometry runs backwards: the card grows out of the pill slot.
        let cardSizeNow: CGSize
        if isCurrent, undoStartSlot != nil {
            cardSizeNow = undoSize(rest: size)
        } else {
            cardSizeNow = isCurrent ? liftedSize(for: size) : size
        }
        let scale: CGFloat
        if isCurrent {
            // 向右翻页时当前这张原地缩小淡出。缩小幅度要够大，否则它的左缘
            // 几乎不动，和上一张之间的 48 pt 空隙会被压在它下面、看不出来。
            //
            // 下拉撤销的手指阶段还要缩回设计稿的 71.82%，这是「上滑标记时
            // 下一张长出来」的镜像。撤销飞行一旦开始，这张就是刚复原的那张
            // 卡，尺寸由 `undoSize` 单独驱动，这里强制 1，否则会缩两次。
            let undoShrink = undoStartSlot == nil
                ? 1 - (1 - MarkLiftGeometry.nextRestScale) * undoShrinkProgress
                : 1
            scale = (1 - Self.pageTurnShrink * previousCardProgress) * undoShrink
        } else if isNext, liftProgress > 0 {
            // 上滑标记时，下一张从设计稿的 71.82%（260 × 424）一路单调长到
            // 100%，和透明度、位移共用同一条 `liftPhase`。
            //
            // 这里以前还乘了一个 `blend = liftPhase / dragShrinkProgress`，
            // 把静止的 0.92 混进起点，接错了。结果是 0.92 → 0.752 → 1.0：
            // 手指阶段先缩掉 18.3%，松手那一刻刚好是最小值，然后再长回去，
            // 看起来就是「放大到一半缩一下再放大」。下一张静止时透明度是 0
            // （见 `nextCardOpacity` 初值），跨过 liftProgress = 0 那一帧的
            // 数值跳变看不见，所以起点可以直接用 0.7182。
            scale = liftGeometry.nextScale(at: liftPhase)
        } else if isPrevious {
            // 上一张以原尺寸平移进来，不缩放。以前那 0.92 → 1 的放大一直和
            // 淡入叠在一起；现在不淡入了，放大就会变成「一边滑一边胀」。
            scale = 1
        } else {
            scale = 0.92 + (0.08 * progress)
        }

        let offset: CGSize
        if isCurrent, undoStartSlot != nil {
            offset = undoOffset(rest: size)
        } else if isCurrent {
            // 下拉撤销的手指阶段，这张卡往下沉 60 pt——正是上滑标记时下一张
            // 升上来的起点。撤销飞行期间它不再动，位置交给 `undoOffset`。
            let undoFall = undoStartSlot == nil
                ? Self.nextCardRestOffset * undoShrinkProgress
                : 0
            let base = liftProgress > 0 ? liftOffset(size: size) : dragOffset
            offset = CGSize(width: base.width, height: base.height + undoFall)
        } else if isNext {
            // The revealed card keeps its resting 60 pt peek and rises
            // continuously into place as the current card shrinks. The old
            // `liftProgress > 0 ? .zero` made it jump upward by 60 pt on the
            // first lift frame.
            offset = CGSize(
                width: 0,
                height: Self.nextCardRestOffset * (1 - nextCardRevealProgress)
            )
        } else {
            // 上一张从左边滑进来，起点离当前这张 48 pt。
            //
            // 它是**画在当前这张上面**的（见 body 里的层序），所以这段距离
            // 是「露头时的间隔」，之后它一路盖过去、落到正中；被盖住的那张
            // 同时缩小淡出。两张卡因此始终是两个独立的形状，不会连成一条。
            let travel = (size.width + cardBaseSize.width) / 2 + previousCardGap
            offset = CGSize(width: -travel * (1 - progress), height: 0)
        }

        let opacity: CGFloat
        if isCurrent {
            // 下拉撤销时和缩小共用 `undoShrinkProgress`：拉满那一刻缩到 0.90，
            // 透明度也刚好把它那份走完（1 - 0.355 ≈ 0.645），松手后一起收尾。
            // 缩小、下沉、变淡因此是同一条曲线，读作一个动作而不是三件事。
            //
            // 撤销飞行期间强制 1：那张是刚复原的卡，正在从胶囊里长出来，
            // 它的透明度由自己的飞行负责，这里压下去会让它半路消失。
            let undoFade = undoStartSlot == nil
                ? 1 - undoShrinkProgress
                : 1
            opacity = deckItem.id == markedItemID
                ? 0
                : (1 - previousCardProgress) * undoFade
        } else if isNext {
            // Fades 0 % → 100 % with the lift, reaching full opacity exactly
            // when the marked card lands in the pill.
            opacity = liftProgress > 0
                ? liftGeometry.nextOpacity(at: liftPhase)
                : nextCardOpacity * (1 - previousCardProgress)
        } else {
            // 上一张不渐入：手指一动它就是满的，之后一直是满的。
            opacity = previousCardProgress > 0 ? 1 : 0
        }

        // While the preview's hero is flying, the card it came from must not be
        // drawn: the hero is its stand-in, and leaving both on screen shows a
        // second, smaller copy of the same photo underneath the flying one.
        let isPreviewing = deckItem.id == hiddenItemID

        let animatedCornerRadius = isCurrent
            ? (undoStartSlot != nil ? undoCornerRadius : liftCornerRadius)
            : MarkLiftGeometry.restCornerRadius
        // A rounded rect whose radius exceeds half of its short side
        // degenerates into a diamond-like outline. The card shrinks to a
        // 24 pt square, so the radius must be clamped while it animates.
        let clipRadius = min(
            animatedCornerRadius,
            min(cardSizeNow.width, cardSizeNow.height) / 2
        )

        return MediaCardView(
            item: deckItem,
            onPreview: {},
            contentMode: .fill,
            animateThumbnailLoad: false,
            playsVideoInline: isCurrent && !isDragging,
            cornerRadius: clipRadius
        )
        .onTapGesture {
            guard isCurrent, !isDragging, !isAnimating, !isPreviewing else { return }
            onPreview(previewSource(size: size))
        }
        .contentShape(Rectangle())
        .frame(width: cardSizeNow.width, height: cardSizeNow.height)
        .overlay {
            if isCurrent, liftProgress > 0 {
                RoundedRectangle(cornerRadius: clipRadius, style: .continuous)
                    .strokeBorder(
                        .white.opacity(Double(min(max((liftPhase - 0.8) / 0.2, 0), 1))),
                        lineWidth: 1
                    )
            }
        }
        .overlay {
            if isCurrent {
                dragFeedback
            }
        }
        .scaleEffect(scale)
        .offset(offset)
        // 这里原来有一句 `.rotationEffect(.degrees(dragOffset.width / 24))`，
        // 左滑时卡片会跟着倾斜（到 96 pt 阈值约 4°）。已去掉：卡片宽度现在
        // 随照片真实比例变化，同一个角度在窄卡上的视觉位移比宽卡大得多，
        // 读起来像卡片歪着被拽走。向左翻页和向右翻页都改为整块平移。
        .opacity(isPreviewing ? 0 : opacity)
        // 层序一律由 `body` 里的调用点决定。
        //
        // 这里原来还有一句 `.zIndex`，它会把调用点给的层序盖掉：上一张在
        // body 里是 3.5（要压在退场的那张上面），但卡片自己返回一个 2，
        // 结果它还是被压在下面。一个视图只在一处决定层级。
        .shadow(
            color: .black.opacity(
                // Only the card that is flying into the pill gives up its
                // shadow. The next card stays underneath with its normal
                // shadow for the whole gesture, so the shadow cannot pop
                // back when the flight lands.
                isPreviewing
                    ? 0
                    : (isCurrent && liftProgress > 0
                        ? AppShadow.floatingOpacity * (1 - liftPhase)
                        : AppShadow.floatingOpacity)
            ),
            radius: AppShadow.floatingRadius,
            y: AppShadow.floatingY
        )
        .allowsHitTesting(isCurrent && !isAnimating && !isPreviewing)
        .accessibilityAction(named: "标记删除") {
            markForDeletion(frameDriven: true)
        }
        .accessibilityHidden(!isCurrent)
        .accessibilityIdentifier(isCurrent ? "cleanup.deck" : "")
    }

    /// The card that was on screen before the undo, kept in place and faded
    /// out with the same progress the restored card grows with.
    ///
    /// 它是上滑标记时「下一张出现」的镜像：那张从 71.82%（260 × 424）、往下
    /// 退开 60 pt 的位置长到原大并升到位；这张就从原大缩回 71.82%、同时向下
    /// 退开 60 pt。两端用的是同一组数字，所以两个方向读起来是一件事的正反。
    private func undoOutgoingCard(item: MediaItem, size: CGSize) -> some View {
        let shrink = MarkLiftGeometry.nextRestScale
        return MediaCardView(
            item: item,
            onPreview: {},
            contentMode: .fill,
            animateThumbnailLoad: false,
            playsVideoInline: false,
            cornerRadius: MarkLiftGeometry.restCornerRadius
        )
        .frame(width: size.width, height: size.height)
        .scaleEffect(1 - (1 - shrink) * undoShrinkProgress)
        // 手指阶段这张卡是作为「当前这张」画的，它的位置里还带着 `dragOffset`
        // 的横向分量（竖向拖拽时最多约 8 pt）。交接后如果只画纵向位移，斜着
        // 下拉的那一下会横向跳一格，所以把 `dragOffset` 原样带上。
        .offset(
            x: dragOffset.width,
            y: dragOffset.height + Self.nextCardRestOffset * undoShrinkProgress
        )
        // 透明度接在手指阶段那个值上继续走，而不是从 1 重新开始。
        //
        // 手指拉满时当前这张已经淡到约 0.645，松手后它变成这张退场卡；如果
        // 这里从 1 起算，交接那一帧会亮回来一下。用 `undoShrinkProgress`
        // 就天然连续：0.355 → 1 对应 0.645 → 0，和缩小、下沉同一条曲线。
        .opacity(1 - Double(undoShrinkProgress))
        .shadow(
            color: .black.opacity(AppShadow.floatingOpacity),
            radius: AppShadow.floatingRadius,
            y: AppShadow.floatingY
        )
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// The current card's rect in the coordinate space of the cleanup page.
    private func currentCardFrame(size: CGSize) -> CGRect {
        let center = liftProgress > 0
            ? liftCenter(size: size)
            : CGPoint(
                x: deckFrame.midX + dragOffset.width,
                y: deckFrame.midY + dragOffset.height
            )
        return CGRect(
            x: center.x - size.width / 2,
            y: center.y - size.height / 2,
            width: size.width,
            height: size.height
        )
    }

    /// What the preview needs to fly the photo out of the card it was tapped
    /// in: the card's rect in window coordinates, its corner radius, and the
    /// bitmap already on screen (so the hero cannot start on a placeholder).
    private func previewSource(size: CGSize) -> CleanupPreviewSource {
        CleanupPreviewSource(
            item: item,
            frame: currentCardFrame(size: size),
            cornerRadius: liftProgress > 0 ? liftCornerRadius : MarkLiftGeometry.restCornerRadius,
            image: ThumbnailProvider.shared.cachedImage(for: item),
            availableSize: deckSize
        )
    }

    private var nextCardPlaceholder: some View {
        RoundedRectangle(cornerRadius: AppRadius.lg, style: .continuous)
            .fill(AppColor.surfaceSecondary)
            .overlay {
                RoundedRectangle(cornerRadius: AppRadius.lg, style: .continuous)
                    .stroke(AppColor.divider, lineWidth: 1)
            }
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private var dragFeedback: some View {
        if dragAxis == .horizontal, abs(dragOffset.width) > 8 {
            let movingForward = dragOffset.width < 0
            VStack {
                Spacer()
                Label(
                    movingForward ? "下一张" : "上一张",
                    systemImage: movingForward ? "chevron.right" : "chevron.left"
                )
                .font(AppType.label)
                .foregroundStyle(.white)
                .padding(.horizontal, AppSpacing.x3)
                .padding(.vertical, AppSpacing.x2)
                .background(.black.opacity(0.58), in: Capsule())
                .overlay { Capsule().stroke(.white.opacity(0.18), lineWidth: 1) }
                .opacity(Double(min(abs(dragOffset.width) / swipeThreshold, 1)))
                .padding(.bottom, AppSpacing.x8)
            }
            .allowsHitTesting(false)
        }
    }

    private func dragGesture(in proxy: GeometryProxy) -> some Gesture {
        DragGesture(minimumDistance: 8)
            .onChanged { value in
                guard !isAnimating else { return }

                deckSize = proxy.size
                deckFrame = proxy.frame(in: .global)

                if dragAxis == nil {
                    let horizontalDistance = abs(value.translation.width)
                    let verticalDistance = abs(value.translation.height)
                    guard max(horizontalDistance, verticalDistance) > 4 else { return }
                    dragAxis = horizontalDistance > verticalDistance ? .horizontal : .vertical
                    isDragging = true
                }

                switch dragAxis {
                case .horizontal:
                    let translationWidth = value.translation.width
                    let currentCardWidth = cardSize(for: item, in: proxy.size).width
                    dragOffset = translationWidth < 0
                        ? CGSize(width: translationWidth, height: value.translation.height * 0.08)
                        : .zero
                    previousCardProgress = max(
                        0,
                        min(value.translation.width / max(currentCardWidth, 1), 0.85)
                    )
                    // 下一张长到原大的时机：等当前这张**完全滑出屏幕**，而不是
                    // 等手指走过 96 pt 的提交阈值。
                    //
                    // 阈值只决定「松手算不算翻页」，和几何无关。以前这里用
                    // swipeThreshold，手指才走三成、这张还露着大半个身子，下一张
                    // 就已经长到 100% 了。
                    //
                    // 「完全离开」要按卡片右缘越过窗口左缘算，不是牌堆边缘：牌堆
                    // 左右各留了一段边距，卡片又没有裁在牌堆内，所以按牌堆宽度算
                    // 会剩一条边露在屏幕上。牌堆左缘到窗口左缘的距离就是
                    // `deckFrame.minX`。
                    let screenInset = max(0, deckFrame.minX)
                    let exitDistance = max(
                        1,
                        (proxy.size.width + currentCardWidth) / 2 + screenInset
                    )
                    nextCardProgress = max(0, min(-translationWidth / exitDistance, 1))
                    nextCardOpacity = max(0, min(-translationWidth / exitDistance, 1))
                case .vertical:
                    dragOffset = CGSize(
                        width: value.translation.width * 0.08,
                        height: min(value.translation.height, 0)
                    )
                    previousCardProgress = 0
                    // Dragging down means "undo": the card shrinks away while
                    // the pill is pulled slightly.
                    let undoPull = max(0, min(value.translation.height / swipeThreshold, 1))
                    onUndoPullProgress(undoPull)
                    // 下拉的前一段行程让这张卡先缩一点，缩到 `undoPullMinScale`
                    // 就停（拉到提交距离时正好到位），之后再拉也不缩；
                    // 松手后才继续缩到设计稿的 260/362 并沉下去。
                    //
                    // 进度要换算成 `undoShrinkProgress` 的刻度：那个值 0→1
                    // 对应 scale 1→0.7182，所以「scale 到 0.90」对应的是
                    // (1 - 0.90) / (1 - 0.7182) ≈ 0.355，不是 0.90 本身。
                    //
                    // 只有真的能撤销时才缩。否则没东西可撤的时候这张卡也会
                    // 缩一下再弹回来，变成一个走到一半就断掉的假动作。
                    let pullShrinkSpan = (1 - Self.undoPullMinScale)
                        / (1 - MarkLiftGeometry.nextRestScale)
                    undoShrinkProgress = canUndoMark
                        ? undoPull * pullShrinkSpan
                        : 0
                    let progress = max(0, min(-value.translation.height / swipeThreshold, 1))
                    // Shrink starts on lift-off and follows the finger, so
                    // the card visibly comes away before it is released.
                    liftProgress = progress * dragShrinkShare
                    // Keep the cards underneath visible: the next card's own
                    // opacity follows `liftPhase` below, so it fades in with
                    // the shrink and reaches 100% exactly when the current
                    // card reaches the 24 pt slot.
                    showsUndercards = true
                    flightTarget = nil
                    // The card underneath must stay put while marking, so it
                    // only comes forward after the flying card has landed.
                    nextCardProgress = 0
                    nextCardOpacity = 0
                    onMarkProgress(progress)
                case nil:
                    break
                }
            }
            .onEnded { value in
                guard !isAnimating else { return }
                let projectedWidth = value.predictedEndTranslation.width
                let projectedHeight = value.predictedEndTranslation.height
                let commitsMark = dragAxis == .vertical
                    && projectedHeight < -swipeThreshold
                let commitsUndo = dragAxis == .vertical
                    && projectedHeight > swipeThreshold
                    && canUndoMark

                // A mark/undo flight owns the card until it lands. Clearing
                // isDragging after 50 ms used to mutate playsVideoInline in
                // the middle of the flight and could rebuild the card layer.
                if !commitsMark && !commitsUndo {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                        isDragging = false
                    }
                }

                onUndoPullProgress(0)
                switch dragAxis {
                case .horizontal:
                    if projectedWidth < -swipeThreshold {
                        browse(.next)
                    } else if projectedWidth > swipeThreshold {
                        browse(.previous)
                    } else {
                        resetPosition()
                    }
                case .vertical:
                    if commitsMark {
                        markForDeletion()
                    } else if commitsUndo {
                        undoLastMark()
                    } else {
                        resetPosition()
                    }
                case nil:
                    resetPosition()
                }
            }
    }

    /// One continuous curve: the first 34% of the lift (finger down) eases
    /// the card to `dragMinScale`, the rest (release) eases it to the pill.
    /// Single 0…1 parameter for the shrink: the finger phase covers the first
    /// `dragShrinkProgress`, the release phase eases the rest of the way.
    private var liftPhase: CGFloat {
        let phases = liftProgress / dragShrinkShare
        if phases <= 1 {
            return dragShrinkProgress * min(max(phases, 0), 1)
        }
        let release = (phases - 1)
            / max((1 - dragShrinkShare) / dragShrinkShare, 0.01)
        return dragShrinkProgress
            + (1 - dragShrinkProgress) * min(max(release, 0), 1)
    }

    /// The card's size while lifting. Each axis runs from its own full size
    /// to the 24 pt slot, so the outline becomes square (non-uniform).
    private func liftedSize(for size: CGSize) -> CGSize {
        guard liftProgress > 0 else { return size }
        return MarkLiftGeometry(restSize: size).size(at: liftPhase)
    }

    /// Size of the card while it grows back out of the pill slot.
    private func undoSize(rest: CGSize) -> CGSize {
        let geometry = MarkLiftGeometry(restSize: rest)
        // `undoPhase` runs 0 → 1, the lift curve runs slot → rest.
        return geometry.size(at: 1 - undoPhase)
    }

    /// Offset that carries the card from the pill slot centre to its own
    /// resting centre.
    private func undoOffset(rest: CGSize) -> CGSize {
        guard let slot = undoStartSlot else { return .zero }
        let restCenter = CGPoint(x: deckFrame.midX, y: deckFrame.midY)
        let center = CGPoint(
            x: slot.midX + (restCenter.x - slot.midX) * undoPhase,
            y: slot.midY + (restCenter.y - slot.midY) * undoPhase
        )
        return CGSize(
            width: center.x - restCenter.x,
            height: center.y - restCenter.y
        )
    }

    /// Corner radius 8 in the slot → 24 at rest, mirroring the mark flight.
    private var undoCornerRadius: CGFloat {
        MarkLiftGeometry(restSize: cardBaseSize).cornerRadius(at: 1 - undoPhase)
    }

    /// Corner radius eases from 24 at rest to 8 in the pill slot.
    private var liftCornerRadius: CGFloat {
        MarkLiftGeometry(restSize: cardBaseSize).cornerRadius(at: liftPhase)
    }

    /// How far the card underneath has revealed itself. While marking it
    /// follows the same curve as the shrink, so it is fully opaque exactly
    /// when the marked card reaches the pill; horizontal swipes keep their
    /// own curve.
    private var nextCardRevealProgress: CGFloat {
        liftProgress > 0 ? liftPhase : nextCardProgress
    }

    /// Where the current card's centre sits while lifting: it follows the
    /// finger, then slides into the pill slot once the flight has a target.
    private func liftCenter(size: CGSize) -> CGPoint {
        let rest = CGPoint(x: deckFrame.midX, y: deckFrame.midY)
        // Where the finger left the card: the flight always starts here.
        let startOffset = flightTarget == nil ? dragOffset : flightStartOffset
        let start = CGPoint(
            x: rest.x + startOffset.width,
            y: rest.y + startOffset.height
        )
        guard let target = flightTarget, target.width > 0 else {
            return start
        }
        // Keep the card at its own centre while it shrinks. Travel begins
        // only after the shrink is nearly complete, during the final trip to
        // the pill.
        let travelStart = flightTravelStart
        let t = min(max((liftPhase - travelStart) / (1 - travelStart), 0), 1)
        return CGPoint(
            x: start.x + (target.midX - start.x) * t,
            y: start.y + (target.midY - start.y) * t
        )
    }

    private func liftOffset(size: CGSize) -> CGSize {
        let center = liftCenter(size: size)
        return CGSize(width: center.x - deckFrame.midX, height: center.y - deckFrame.midY)
    }

    private var verticalProgress: CGFloat {
        min(max(-dragOffset.height / swipeThreshold, 0), 1)
    }

    private func browse(_ direction: BrowseDirection, change: (() -> Void)? = nil) {
        let complete = change ?? { onBrowse(direction) }
        switch direction {
        case .previous:
            guard canBrowsePrevious else {
                resetPosition()
                return
            }
            animateCard(offset: .zero, revealPreviousCard: true) {
                complete()
            }
        case .next:
            guard canBrowseNext else {
                resetPosition()
                return
            }
            animateCard(
                offset: CGSize(width: -cardExitDistance, height: 0),
                revealNextCard: true
            ) {
                complete()
            }
        }
        Haptics.light()
    }

    private func markForDeletion(frameDriven: Bool = false) {
        guard !isAnimating else { return }
        Haptics.medium()
        // A button-driven mark has no drag, so `isDragging` would still be
        // false and the card would keep its live AVPlayerLayer.
        isDragging = true
        if frameDriven {
            // An implicit animation only interpolates the outer frame on
            // iOS 26; the photo inside kept its pre-animation layout while
            // the outline shrank. Driving the lift per display frame makes
            // every layer re-layout together, exactly like a real swipe.
            morphIntoPillFrameDriven { onMarkForDeletion(.zero) }
        } else {
            morphIntoPill { onMarkForDeletion(.zero) }
        }
    }

    /// Undo plays the mark animation backwards: the restored card starts
    /// exactly in the pill's thumbnail slot (24 × 24, radius 8) and grows back
    /// down into its resting frame while the pill gives its thumbnail up.
    private func undoLastMark(change: (() -> Void)? = nil) {
        guard !isAnimating, canUndoMark else { return }
        Haptics.light()
        isAnimating = true
        showsUndercards = true

        let slot = pendingThumbFrameProvider()
        let duration = reduceMotion ? 0 : markFlightDuration
        let outgoing = hasCurrentItem ? item : nil
        // Announce first: the pill pins the thumbnail of the item being undone
        // before the session data changes underneath it.
        onUndoFlightChange(true)

        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            undoStartSlot = slot
            undoPhase = 0
            undoOutgoingItem = outgoing
            // Swap the item in the same frame so the restored card is drawn
            // at the slot instead of appearing at full size first.
            (change ?? onUndoMark)()
        }

        // Animate on the next runloop turn, so the slot-sized card is laid
        // out for at least one frame before it starts growing.
        DispatchQueue.main.async {
            // The restored card is still covering the slot at phase 0.
            // Hand the pill over to the next remaining item now; as the card
            // grows out, the next thumbnail is already underneath it.
            onUndoThumbnailHandoff()
            // 退场那张缩回 71.82% 并沉到下方 60 pt，和上滑标记时下一张升上来
            // 的轨迹严格反向；用同一个 spring、同一段时长，所以两头同速。
            withAnimation(markFlightAnimation) {
                undoPhase = 1
                undoShrinkProgress = 1
            }
            DispatchQueue.main.asyncAfter(
                deadline: .now() + duration + 0.02
            ) {
                var reset = Transaction()
                reset.disablesAnimations = true
                withTransaction(reset) {
                    undoStartSlot = nil
                    undoOutgoingItem = nil
                    undoPhase = 1
                    undoShrinkProgress = 0
                    dragOffset = .zero
                    dragAxis = nil
                    isDragging = false
                    isAnimating = false
                }
                onUndoFlightChange(false)
            }
        }
    }

    /// Button-driven mark: same geometry and endpoints as `morphIntoPill`,
    /// but the lift is advanced one display frame at a time so the photo and
    /// the outline re-layout on every frame instead of only at the end.
    private func morphIntoPillFrameDriven(_ change: @escaping () -> Void) {
        guard !isAnimating else { return }
        isAnimating = true
        showsUndercards = true

        Task { @MainActor in
            onMarkProgress(1)
            flightStartOffset = dragOffset

            flightTravelStart = 0
            var slot: CGRect?
            var last: CGRect = .zero
            for _ in 0..<12 {
                try? await Task.sleep(nanoseconds: 16_000_000)
                guard
                    let probe = pendingThumbFrameProvider(),
                    probe.width > 0
                else { continue }
                if probe == last {
                    slot = probe
                    break
                }
                last = probe
            }
            slot = slot ?? pendingThumbFrameProvider()

            let duration = reduceMotion ? 0.0 : markFlightDuration
            let frames = max(1, Int(duration * 60))
            if let slot, slot.width > 0 {
                flightTarget = slot
            }
            for frame in 1...frames {
                let t = CGFloat(frame) / CGFloat(frames)
                // Ease-out cubic: close to the flight spring's feel without
                // an implicit animation.
                let eased = 1 - pow(1 - t, 3)
                liftProgress = eased
                try? await Task.sleep(nanoseconds: 16_666_667)
            }
            liftProgress = 1

            if let slot, slot.width > 0 {
                var snap = Transaction()
                snap.disablesAnimations = true
                withTransaction(snap) {
                    flightTarget = slot
                    liftProgress = 1
                }
                try? await Task.sleep(nanoseconds: UInt64((0.08 + 0.016) * 1_000_000_000))
            }

            onMarkLandingCover()
            landFlight(change)
            onMarkFlightLanded()
        }
    }

    /// Release: keep the card where the finger left it and let it spring into
    /// the pill. The next card is already fading in underneath, driven by the
    /// same `liftPhase`; it reaches full opacity exactly when the flying card
    /// lands in the 24 pt slot.
    private func morphIntoPill(_ change: @escaping () -> Void) {
        guard !isAnimating else { return }
        isAnimating = true

        showsUndercards = true

        Task { @MainActor in
            onMarkProgress(1)
            // Wait for the pill to actually report its slot. A fixed 32 ms
            // was enough while dragging (the pill is already on screen), but
            // on the first button-driven mark the pill is inserted at that
            // moment and the stale slot made the card land offset from the
            // thumbnail — the outline no longer covered the photo.
            var probed: CGRect?
            for _ in 0..<12 {
                if reduceMotion {
                    probed = pendingThumbFrameProvider()
                } else {
                    try? await Task.sleep(nanoseconds: 16_000_000)
                    probed = pendingThumbFrameProvider()
                }
                if let probed, probed.width > 0 { break }
            }
            guard let slot = probed, slot.width > 0 else {
                landFlight(change)
                return
            }

            // Start the flight from exactly where the finger let go, then
            // spring to the pill. The spring has zero initial velocity, so
            // the first rendered frame is continuous with the drag frame.
            flightStartOffset = dragOffset
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                withAnimation(
                    markFlightAnimation,
                    completionCriteria: .logicallyComplete
                ) {
                    flightTarget = slot
                    liftProgress = 1
                } completion: {
                    continuation.resume()
                }
            }

            // The spring's logical completion can leave the card a few
            // points larger than the 24 pt slot. Ease those last points in
            // instead of snapping: a disabled-animation jump made the final
            // frame shrink 8–10 pt after a run of 1–3 pt frames, which read as
            // a sudden acceleration. Keep the exact final geometry, but give
            // the last few points their own short ease-out.
            let finalEase = reduceMotion ? 0.0 : 0.08
            withAnimation(reduceMotion ? nil : .easeOut(duration: finalEase)) {
                flightTarget = slot
                liftProgress = 1
            }
            try? await Task.sleep(
                nanoseconds: UInt64((finalEase + 0.016) * 1_000_000_000)
            )

            // Snap the last fraction of a point onto the slot and hand the
            // thumbnail over in the same frame. Leaving the card alive for a
            // frame after the cover made the outline and the pill thumbnail
            // visible at slightly different positions.
            if let slot = flightTarget ?? pendingThumbFrameProvider(),
               slot.width > 0 {
                var snap = Transaction()
                snap.disablesAnimations = true
                withTransaction(snap) {
                    flightTarget = slot
                    liftProgress = 1
                }
            }
            onMarkLandingCover()
            landFlight(change)
            onMarkFlightLanded()
        }
    }

    /// Commits the marked item and resets every flight property atomically.
    private func landFlight(_ change: () -> Void) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            change()
            markedItemID = nil
            isAnimating = false
            isDragging = false
            dragAxis = nil
            dragOffset = .zero
            flightTarget = nil
            flightStartOffset = .zero
            flightTravelStart = 0.72
            liftProgress = 0
            showsUndercards = true
            previousCardProgress = 0
            nextCardProgress = 0
            nextCardOpacity = 0
            // 标记是从「下拉撤销到一半」翻过来的：手指阶段已经把这张卡缩了
            // 一点，这里要收回去，否则下一张会从一个缩小状态开始长。
            undoShrinkProgress = 0
        }
        onMarkProgress(0)
    }

    private func animateCard(
        offset: CGSize,
        revealNextCard: Bool = false,
        revealPreviousCard: Bool = false,
        onComplete: @escaping () -> Void
    ) {
        guard !isAnimating else { return }
        isAnimating = true

        let exitAnimation: Animation? = reduceMotion
            ? nil
            : .easeIn(duration: AppDuration.cardExit)

        withAnimation(exitAnimation) {
            dragOffset = offset
            if revealNextCard {
                nextCardOpacity = 1
            }
        }
        if revealNextCard {
            withAnimation(reduceMotion ? nil : .easeOut(duration: AppDuration.cardEntry)) {
                nextCardProgress = 1
            }
        }
        if revealPreviousCard {
            nextCardOpacity = 0
            // 上一张进场和下一张进场共用同一条 easeOut，只是方向相反。
            withAnimation(
                reduceMotion ? nil : .easeOut(duration: AppDuration.cardEntry)
            ) {
                previousCardProgress = 1
            }
        }

        let settlementDelay = reduceMotion
            ? 0
            : max(AppDuration.cardExit, AppDuration.cardEntry)
        DispatchQueue.main.asyncAfter(deadline: .now() + settlementDelay) {
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                onComplete()
                dragOffset = .zero
                dragAxis = nil
                previousCardProgress = 0
                nextCardProgress = 0
                nextCardOpacity = 0
                isAnimating = false
            }
        }
    }

    private func resetPosition() {
        onMarkProgress(0)
        showsUndercards = true
        withAnimation(
            reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.8)
        ) {
            dragOffset = .zero
            previousCardProgress = 0
            nextCardProgress = 0
            nextCardOpacity = 0
            // 没越过撤销阈值：缩下去的那点要弹回来。
            undoShrinkProgress = 0
        }
        dragAxis = nil
    }
}

/// Screen-space geometry of the card being lifted for a mark.
struct LiftedCardGeometry: Equatable {
    let item: MediaItem
    let center: CGPoint
    let size: CGSize
    let scale: CGFloat
    let opacity: Double
    /// Global frame of the box the card's position is expressed in.
    let pageFrame: CGRect
}
