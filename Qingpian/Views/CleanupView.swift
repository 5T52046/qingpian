import SwiftUI

/// Cleanup page: one card at a time, swipe up to mark, swipe left/right to
/// browse, tap to preview.
struct CleanupView: View {
    let session: CleanupSession
    let onClose: () -> Void
    let onChooseFolder: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    /// The card that opened the preview: its window rect, corner radius and the
    /// bitmap already on screen. Non-nil for as long as the preview is up.
    @State private var previewSource: CleanupPreviewSource?
    @State private var previewPresentation: GalleryPreviewPresentation?
    /// 预览当前停留的那张；翻页时更新，关闭时用它定位缩回目标。
    @State private var previewSession: PreviewSession?
    @State private var previewProgress: CGFloat = 0
    /// Live finger translation during a pull; the hero follows it.
    @State private var previewDragOffset: CGSize = .zero
    /// Finger-down point in window space; the photo shrinks around it.
    @State private var previewAnchor: CGPoint?
    /// 0 while dragging, 0 -> 1 while the photo settles into its card.
    @State private var previewSettle: CGFloat = 0
    /// Where every remaining card would sit, so the photo can return to the
    /// right place even after the user paged inside the preview.
    @State private var previewCardFrames = GalleryTileFrameStore()
    /// 清理页自己的顶栏/底栏透明度。预览接管时淡出，退出时回来。
    ///
    /// 打开：和 hero 起飞同一个 `AppMotion.heroIn`，同一个起点，
    /// 所以两边是同一段淡入淡出，不是两条独立动画。
    /// 下拉：直接读 `previewProgress`，和预览的 chrome 用同一条
    /// `PreviewHeroGeometry.chromeReveal` 曲线，照片缩小时两边的按钮同时回来。
    @State private var cleanupChromeOpacity: Double = 1
    @State private var previewDismissTask: Task<Void, Never>?
    @State private var showsDeleteConfirmation = false
    @State private var showsMarkedItems = false
    @State private var markDragProgress: CGFloat = 0
    @State private var pillPulse: CGFloat = 1
    /// True while the undone card is growing out of the pill.
    @State private var isUndoFlying = false
    /// The thumbnail shown while an undo is in flight: the item being undone,
    /// pinned so the pill never switches (or vanishes) mid-animation.
    @State private var undoFlightThumbItem: MediaItem?
    /// 0…1 while the user drags down to undo; the pill is pulled with it.
    @State private var undoPullProgress: CGFloat = 0
    @State private var pendingThumbFrame: CGRect = .zero
    /// Global frame of the pill itself, used as the flight target when the
    /// pill has no thumbnail slot yet (the very first mark).
    @State private var pillFrame: CGRect = .zero
    /// The pill keeps the previous thumbnail until the flying card lands.
    @State private var heldThumbItem: MediaItem?
    @State private var deckCommand: CleanupDeckCommand?

    var body: some View {
        ZStack {
            NavigationStack {
                ZStack {
                    AppBackground()

                    // The deck is drawn above the chrome so the card being lifted
                    // for a mark can travel over the top bar and the pill. Its
                    // layout still starts below the bar, so the card rests in the
                    // same place as before.
                    // The card sits 6 pt lower than the geometric centre: the
                    // top inset grows and the bottom inset shrinks by the same
                    // amount so the deck box keeps its size.
                    content
                        .safeAreaInset(edge: .top, spacing: 0) {
                            Color.clear.frame(height: 66)
                        }
                        .safeAreaInset(edge: .bottom, spacing: 0) {
                            Color.clear.frame(height: 78)
                        }
                        .zIndex(2)

                    // The page's own chrome fades out on the same progress the
                    // preview's chrome fades in, so the two never overlap and
                    // read as one layer of glass being replaced in place.
                    topBar
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                        .opacity(chromeOpacity)
                        .zIndex(1)

                    bottomBar
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                        .opacity(chromeOpacity)
                        .zIndex(1)
                }
                .toolbar(.hidden, for: .navigationBar)
                .navigationBarBackButtonHidden()
            }
            .allowsHitTesting(previewPresentation == nil)
            .accessibilityHidden(previewPresentation != nil)

            if let previewPresentation, let previewSession {
                GalleryPreviewOverlay(
                    presentation: previewPresentation,
                    progress: previewProgress,
                    dragOffset: previewDragOffset,
                    pullAnchor: previewAnchor,
                    settle: previewSettle,
                    tileFrameStore: previewCardFrames,
                    reduceMotion: reduceMotion,
                    session: previewSession,
                    sourceCornerRadius: previewSource?.cornerRadius ?? 0,
                    showsThumbnailStrip: false,
                    // 和清理页自己的顶栏用同一组内边距，返回键位置不变。
                    headerLeadingInset: TopBarMetrics.leading,
                    headerTrailingInset: TopBarMetrics.trailing,
                    onClose: closePreview,
                    onPullChanged: { pull in
                        let progress = max(0, 1 - pull)
                        previewProgress = progress
                        // 清理页自己的按钮永远是预览 chrome 的补集，下拉时也
                        // 读同一条曲线，所以两套按钮不会同时半透明。
                        cleanupChromeOpacity = 1 - PreviewHeroGeometry.chromeReveal(
                            progress: progress
                        )
                    },
                    onPullOffset: { offset in
                        previewDragOffset = offset
                    },
                    onPullAnchor: { point in
                        previewAnchor = point
                    },
                    onPullEnded: { shouldDismiss in
                        if shouldDismiss {
                            closePreview()
                        } else {
                            // 松手回弹：预览 chrome 重新淡入，清理页的按钮退回 0。
                            animatePreview(to: 1, duration: 0.22) {
                                cleanupChromeOpacity = 0
                            }
                        }
                    }
                )
                .zIndex(2)
            }
        }
        .sheet(isPresented: $showsMarkedItems) {
            MarkedItemsView(
                session: session,
                onClose: { showsMarkedItems = false },
                onRequestDelete: {
                    showsMarkedItems = false
                    // Let the sheet finish dismissing before the page-level
                    // confirmation appears, otherwise it is swallowed.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        showsDeleteConfirmation = true
                    }
                }
            )
            .presentationDetents([.large])
            .presentationDragIndicator(.hidden)
            .presentationCornerRadius(AppRadius.xl)
        }
        // 苹果的删除确认是 Alert：上下排按钮、系统约 300pt 宽，
        // 不是 action sheet 形态的 confirmationDialog。
        .alert(
            "永久删除 \(session.markedCount) 个文件？",
            isPresented: $showsDeleteConfirmation
        ) {
            Button("取消", role: .cancel) {}
            Button("删除", role: .destructive) {
                Task {
                    await session.deleteMarkedFiles()
                }
            }
        } message: {
            Text("这些文件会直接从所选文件夹中移除，此操作无法撤销")
        }
        // 预览里翻到哪一张，下面那摞卡片就跟到哪一张。这样下拉露出背景时
        // 看到的就是同一张照片，松手回落的落点也天然正确。
        .onChange(of: previewSession?.currentItemID) { _, itemID in
            guard let itemID, previewPresentation != nil else { return }
            session.focus(on: itemID)
        }
        // 清理页整页是纯画布，顶部没有渐变蒙层（`topBar` 是浮在画布上的玻璃按钮），
        // 所以状态栏直接跟随画布颜色。
        .statusBarStyleClaim(colorScheme == .dark ? .lightContent : .darkContent)
    }

    /// 清理页自己的顶栏/底栏只在「打开」和「关闭」两端动；中间的翻页、
    /// 下拉跟手由预览自己的 chrome 负责。这样两套按钮不会同时出现在半透明状态。
    private var chromeOpacity: Double {
        cleanupChromeOpacity
    }

    /// Where the deck currently keeps each remaining card, in window
    /// coordinates. The preview needs this to send the photo home after the
    /// user paged to a different photo inside the viewer.
    ///
    /// The tapped card's own rect comes from the deck, not from this
    /// calculation: it is the one frame the transition cannot afford to get
    /// wrong, and the deck measured it at the moment of the tap.
    private func seedPreviewCardFrames(from source: CleanupPreviewSource) {
        previewCardFrames.globalFrames[source.item.id] = source.frame
        guard source.availableSize.width > 0, source.availableSize.height > 0 else {
            return
        }
        let center = CGPoint(x: source.frame.midX, y: source.frame.midY)
        for item in session.remainingItems where item.id != source.item.id {
            // 必须和 `SwipeDeck.cardSize` 用同一个比例，否则这里推算出来的
            // 卡片矩形和卡片真实落点对不上，预览里翻页后松手会「跳」一下。
            let size = CleanupCardMetrics.size(
                aspectRatio: item.cleanupAspectRatio,
                available: source.availableSize
            )
            previewCardFrames.globalFrames[item.id] = CGRect(
                x: center.x - size.width / 2,
                y: center.y - size.height / 2,
                width: size.width,
                height: size.height
            )
        }
    }

    private func presentPreview(_ source: CleanupPreviewSource) {
        // 卡片自身和上层的透明点击面各自挂了 onTapGesture，同一次点击理论上
        // 只归一处理；这条守卫让万一的双触发变成幂等，否则第二帧会重建
        // presentation、把已经起飞的 hero 打回起点。
        guard previewPresentation == nil else { return }
        previewDismissTask?.cancel()
        previewDismissTask = nil
        seedPreviewCardFrames(from: source)
        previewSource = source
        // The overlay animates its own opening hero from 0 -> 1 on appear.
        // The settled viewer starts at progress 1 underneath it; keeping the
        // external progress at 1 also makes back/pull dismissal deterministic.
        previewProgress = 1
        previewDragOffset = .zero
        previewAnchor = nil
        previewSettle = 0
        previewSession = PreviewSession(initialItemID: source.item.id)
        // 清理页自己的顶栏/底栏用和 hero 起飞完全相同的时长与曲线退出。
        withAnimation(
            reduceMotion ? nil : AppMotion.heroIn
        ) {
            cleanupChromeOpacity = 0
        }
        previewPresentation = GalleryPreviewPresentation(
            items: session.remainingItems,
            initialItemID: source.item.id,
            sourceFrame: source.frame,
            imageAspectRatio: source.item.cleanupAspectRatio,
            initialImage: source.image
        )
    }

    private func closePreview() {
        guard previewPresentation != nil else { return }
        // 用户在预览里翻到别的一张，关掉后卡片要停在那张上。
        if let id = previewSession?.currentItemID {
            session.focus(on: id)
        }
        // The finger phase is frozen as it is; this only drives the settle
        // from the current rect into the card.
        animateSettle(duration: reduceMotion ? 0.20 : 0.30) {
            previewPresentation = nil
            previewSession = nil
            previewSource = nil
            previewCardFrames.removeAll()
        }
    }

    /// Steps the settle 0 -> 1 frame by frame (the overlay takes it as a plain
    /// parameter, so withAnimation would collapse into a cut).
    ///
    /// 清理页自己那套按钮的透明度是预览 chrome 的**补集**：预览用
    /// `PreviewHeroGeometry.chromeReveal(p * (1 - settle))` 淡出，这里就取
    /// `1 - 同一个值`。两边共用一条曲线，所以永远不会出现两个返回键叠在
    /// 一起、各半透明的中间态。
    private func animateSettle(duration: Double, then finish: @escaping () -> Void) {
        previewDismissTask?.cancel()
        previewSettle = 0
        let baseProgress = min(max(previewProgress, 0), 1)
        // 起点必须取自当前进度，不能直接归零：用户拖到一半松手时，清理页
        // 的按钮已经淡入了一部分，先置 0 会闪一帧再跳回来。
        cleanupChromeOpacity = 1 - PreviewHeroGeometry.chromeReveal(
            progress: baseProgress
        )
        previewDismissTask = Task { @MainActor in
            let span = max(duration, 0.12)
            let start = Date()
            while true {
                let t = min(Date().timeIntervalSince(start) / span, 1)
                let eased = 1 - pow(1 - t, 3)
                previewSettle = eased
                cleanupChromeOpacity = 1 - PreviewHeroGeometry.chromeReveal(
                    progress: baseProgress * (1 - eased)
                )
                if t >= 1 { break }
                try? await Task.sleep(for: .milliseconds(8))
            }
            guard !Task.isCancelled else { return }
            previewSettle = 1
            cleanupChromeOpacity = 1
            finish()
        }
    }

    /// Steps progress (and the finger offset back to zero) frame by frame.
    /// The overlay receives both as plain parameters, so an animated state
    /// change would collapse into a cut instead of a flight.
    private func animatePreview(
        to target: CGFloat,
        duration: Double,
        then finish: (() -> Void)? = nil
    ) {
        previewDismissTask?.cancel()
        let fromProgress = min(max(previewProgress, 0), 1)
        let fromOffset = previewDragOffset
        let span = max(duration, 0.12)
        previewDismissTask = Task { @MainActor in
            let start = Date()
            while true {
                let t = min(Date().timeIntervalSince(start) / span, 1)
                let eased = 1 - pow(1 - t, 3)
                let progress = fromProgress + (target - fromProgress) * eased
                previewProgress = progress
                // 清理页自己的按钮始终是预览 chrome 的补集，回弹过程中也要
                // 跟着走，否则松手瞬间会跳一下。
                cleanupChromeOpacity = 1 - PreviewHeroGeometry.chromeReveal(
                    progress: progress
                )
                previewDragOffset = CGSize(
                    width: fromOffset.width * (1 - eased),
                    height: fromOffset.height * (1 - eased)
                )
                if t >= 1 { break }
                try? await Task.sleep(for: .milliseconds(8))
            }
            guard !Task.isCancelled else { return }
            previewProgress = target
            previewDragOffset = .zero
            finish?()
        }
    }

    @ViewBuilder
    private var content: some View {
        if session.isLoading {
            AppLoadingState(title: "正在扫描文件夹")
        } else if session.items.isEmpty {
            CleanupStatusState(
                systemImage: "rectangle.stack.badge.minus",
                title: "这里没有可清理的文件",
                message: "返回照片页后可以更换文件夹"
            )
        } else if let item = session.currentItem ?? session.lastMarkedItem {
            GeometryReader { proxy in
                SwipeDeck(
                    previousItem: session.previousRemainingItem,
                    item: item,
                    nextItem: session.nextRemainingItem,
                    canBrowsePrevious: session.canBrowsePrevious,
                    canBrowseNext: session.canBrowseNext,
                    canUndoMark: session.canUndo,
                    // 只要预览在场，这张卡片就由 hero 代画：hero 与卡片同位置、
                    // 同图片、同圆角，所以第一帧看不出差异；而卡片一旦留在下面，
                    // 它的浮动阴影会在照片边缘留下一个不动的光晕。
                    // 这也是 `Docs/PreviewTransition.md` §4 的硬规则——同一张图在
                    // 同一帧只能出现一次。
                    hiddenItemID: previewPresentation != nil
                        ? previewSession?.currentItemID
                        : nil,
                    command: deckCommand,
                    onBrowse: { direction in
                        session.browse(direction)
                    },
                    onMarkForDeletion: { _ in
                        session.markCurrentForDeletion()
                    },
                    onMarkProgress: { progress in
                        markDragProgress = progress
                    },
                    onUndoMark: {
                        session.undoLastMark()
                    },
                    onUndoAction: { session.undoLastAction() },
                    hasCurrentItem: session.currentItem != nil,
                    onPreview: { source in
                        presentPreview(source)
                    },
                    pendingThumbFrameProvider: {
                        if pendingThumbFrame.width > 0 {
                            return pendingThumbFrame
                        }
                        if pillFrame.width > 0 {
                            // First mark: fly to the exact 24 pt slot inside
                            // the pill's 12 pt horizontal padding.
                            let slot: CGFloat = 24
                            return CGRect(
                                x: pillFrame.minX + 12,
                                y: pillFrame.midY - slot / 2,
                                width: slot,
                                height: slot
                            )
                        }
                        return nil
                    },
                    onMarkLandingCover: {
                        heldThumbItem = session.currentItem
                    },
                    onMarkFlightLanded: {
                        withAnimation(.easeOut(duration: 0.12)) {
                            heldThumbItem = nil
                        }
                        pulsePill()
                    },
                    onUndoThumbnailHandoff: {
                        undoFlightThumbItem = nil
                    },
                    onUndoFlightChange: { isFlying in
                        if isFlying {
                            // Pin the thumbnail of the item being undone; the
                            // container stays put for the whole flight.
                            undoFlightThumbItem = session.lastMarkedItem
                            heldThumbItem = nil
                            isUndoFlying = true
                        } else {
                            // Hand the thumb back to the list: if it is now
                            // empty the pill fades out, otherwise it simply
                            // shows the new last item.
                            withAnimation(.easeOut(duration: 0.15)) {
                                isUndoFlying = false
                            }
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
                                undoFlightThumbItem = nil
                            }
                        }
                    },
                    onUndoPullProgress: { progress in
                        undoPullProgress = progress
                    },

                )
                .frame(width: max(0, min(proxy.size.width - 40, 680)))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .opacity(session.currentItem == nil ? 0 : 1)
                .allowsHitTesting(session.currentItem != nil)
                .accessibilityHidden(session.currentItem == nil)
            }
            .overlay {
                if session.currentItem == nil {
                    CleanupStatusState(
                        systemImage: "checkmark.circle.fill",
                        title: "全部已标记",
                        message: "共标记 \(session.markedCount) 个文件"
                    )
                }
            }
        }
    }

    /// Show the post-mark count as soon as the flight starts, so the pill's
    /// width and slot frame stay fixed while the card is landing.
    private var displayedPendingCount: Int {
        session.markedCount + (markDragProgress >= 0.99 ? 1 : 0)
    }

    /// 清理页顶栏的横向内边距。
    ///
    /// 预览页的 chrome 读同一组值：两套返回键在同一个点上淡出/淡入，
    /// 视觉上是一个键留在原地换了材质，而不是换了个位置。
    private enum TopBarMetrics {
        static let leading: CGFloat = 24
        static let trailing: CGFloat = 20
    }

    private var topBar: some View {
        // The back and folder buttons are laid out independently and the pill
        // is overlaid in the exact horizontal centre, so its position never
        // shifts with the count's width. The pill sizes itself to its content.
        HStack(spacing: 0) {
            CircularGlassToolButton(
                systemImage: "chevron.left",
                accessibilityLabel: "返回",
                size: 50,
                action: onClose
            )
            .accessibilityIdentifier("cleanup.back")

            Spacer(minLength: 0)

            CircularGlassIconButton(
                accessibilityLabel: "切换文件夹",
                size: 50,
                action: {
                    Haptics.light()
                    onChooseFolder()
                }
            ) {
                SwitchFolderGlyph(color: AppColor.iconStroke, size: 24)
            }
            .accessibilityIdentifier("cleanup.folder")
        }
        .overlay {
            if session.markedCount > 0 || markDragProgress > 0 || isUndoFlying {
                Button {
                    Haptics.light()
                    showsMarkedItems = true
                } label: {
                    PendingDeletionPill(
                        // The pill keeps a thumbnail for as long as the list
                        // is non-empty; during an undo it keeps showing the
                        // item being undone instead of switching immediately.
                        item: undoFlightThumbItem
                            ?? heldThumbItem
                            ?? session.lastMarkedItem,
                        count: displayedPendingCount,
                        slotProgress: markDragProgress,
                        onThumbFrame: { pendingThumbFrame = $0 }
                    )
                }
                .buttonStyle(.plain)
                .disabled(session.markedCount == 0)
                .background {
                    GeometryReader { proxy in
                        Color.clear
                            .onAppear { pillFrame = proxy.frame(in: .global) }
                            .onChange(of: proxy.frame(in: .global)) { _, frame in
                                pillFrame = frame
                            }
                    }
                }
                .opacity(
                    session.markedCount > 0 || isUndoFlying
                        ? 1
                        : Double(markDragProgress)
                )
                .transition(.opacity)
                // A downward drag pulls the pill out a little: it grows and
                // slides down with the finger, up to 6 % / 3 pt.
                .scaleEffect(pillPulse + 0.06 * undoPullProgress)
                .offset(y: 3 * undoPullProgress)
                .accessibilityIdentifier("cleanup.pendingDeletion")
                .accessibilityLabel("待删除 \(displayedPendingCount) 项，查看已标记列表")
                .accessibilityHint("打开已标记删除列表")
            }
        }
        .padding(.leading, TopBarMetrics.leading)
        .padding(.trailing, TopBarMetrics.trailing)
        .padding(.top, 10)
    }

    private var bottomBar: some View {
        // No container here: the press scale changes the shape size, which
        // would re-blend the three circles and make the icons look off-centre.
        HStack(spacing: 40) {
                CleanupCommandButton(
                    accessibilityIdentifier: "cleanup.undo",
                    accessibilityLabel: "撤销",
                    isEnabled: session.canUndoAction,
                    action: {
                        guard let action = session.undoCommand else { return }
                        deckCommand = CleanupDeckCommand(action)
                    }
                ) {
                    CleanupUndoGlyph(
                        color: session.canUndoAction ? AppColor.undo : AppColor.textTertiary
                    )
                }

                CleanupCommandButton(
                    accessibilityIdentifier: "cleanup.mark",
                    accessibilityLabel: "标记删除",
                    isEnabled: session.currentItem != nil && !session.isDeleting && !session.isLoading,
                    action: {
                        deckCommand = CleanupDeckCommand(.mark)
                    }
                ) {
                    Image(systemName: "trash")
                        .font(.system(size: 19, weight: .regular))
                        .foregroundStyle(AppColor.delete)
                }

                CleanupCommandButton(
                    accessibilityIdentifier: "cleanup.next",
                    accessibilityLabel: "下一张",
                    isEnabled: session.canBrowseNext && !session.isDeleting,
                    action: {
                        deckCommand = CleanupDeckCommand(.next)
                    }
                ) {
                    CleanupNextGlyph(
                        color: session.canBrowseNext ? AppColor.forward : AppColor.textTertiary
                    )
                }
            }
        .frame(width: 260)
        .padding(.bottom, 2)
        .accessibilityIdentifier("cleanup.tools")
    }

    private func pulsePill() {
        guard !reduceMotion else { return }
        withAnimation(.easeOut(duration: 0.12)) {
            pillPulse = 1.06
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
            withAnimation(.spring(response: 0.34, dampingFraction: 0.55)) {
                pillPulse = 1
            }
        }
    }
}

/// 60 pt Liquid Glass command used by the cleanup action bar.
private struct CleanupCommandButton<Icon: View>: View {
    let accessibilityIdentifier: String
    let accessibilityLabel: String
    let isEnabled: Bool
    let action: () -> Void
    @ViewBuilder let icon: Icon

    var body: some View {
        Button(action: action) {
            icon
                .frame(
                    width: AppSize.commandBarButtonSize,
                    height: AppSize.commandBarButtonSize
                )
                .contentShape(Circle())
        }
        .buttonStyle(
            LiquidGlassPressStyle(
                shape: Circle(),
                disabledOpacity: 0.45
            )
        )
        .disabled(!isEnabled)
        .accessibilityIdentifier(accessibilityIdentifier)
        .accessibilityLabel(accessibilityLabel)
    }
}

private struct CleanupStatusState: View {
    let systemImage: String
    let title: String
    let message: String

    var body: some View {
        VStack(spacing: 35) {
            ZStack {
                Circle()
                    .fill(AppColor.brandSoft)
                    .frame(width: 90, height: 90)

                Image(systemName: systemImage)
                    .font(.system(size: 36, weight: .regular))
                    .foregroundStyle(AppColor.brandPrimary)
            }

            VStack(spacing: 12) {
                Text(title)
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(AppColor.textPrimary)

                Text(message)
                    .font(.system(size: 16, weight: .regular))
                    .foregroundStyle(AppColor.textSecondary)
            }
            .multilineTextAlignment(.center)
        }
        .padding(.horizontal, AppSpacing.x8)
        .padding(.top, 174)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

private struct PendingDeletionPill: View {
    let item: MediaItem?
    let count: Int
    var slotProgress: CGFloat = 1
    var onThumbFrame: (CGRect) -> Void = { _ in }

    private var slotWidth: CGFloat {
        item == nil ? 34 * min(max(slotProgress, 0), 1) : 34
    }

    var body: some View {
        HStack(spacing: 0) {
            slot
                .frame(width: slotWidth, height: 24)
                .background {
                    GeometryReader { proxy in
                        Color.clear
                            .onAppear {
                                reportSlotFrame(proxy.frame(in: .global))
                            }
                            .onChange(of: proxy.frame(in: .global)) { _, frame in
                                reportSlotFrame(frame)
                            }
                    }
                }

            Text("待删除 \(count) 项")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(AppColor.delete)
                .monospacedDigit()
                .contentTransition(.numericText())
                .lineLimit(1)
                .fixedSize()
        }
        .padding(.horizontal, 12)
        .frame(height: 50)
        .appGlass(in: Capsule(), tint: AppColor.delete.opacity(0.10))
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private var slot: some View {
        if let item {
            PillThumbnail(item: item)
                .padding(.trailing, 10)
        } else {
            Color.clear
        }
    }

    private func reportSlotFrame(_ frame: CGRect) {
        guard frame != .zero else { return }
        var rect = frame
        rect.size = CGSize(width: 24, height: 24)
        DispatchQueue.main.async {
            onThumbFrame(rect)
        }
    }
}
