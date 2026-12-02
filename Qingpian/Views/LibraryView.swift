import SwiftUI

struct LibraryView: View {
    let session: CleanupSession
    let onChooseFolder: () -> Void

    @State private var isCleanupPresented = false
    @State private var galleryFocusRequest: GalleryFocusRequest?
    @State private var galleryFilter: GalleryFilter = .all
    @State private var isGallerySettingsPresented = false
    @State private var previewPresentation: GalleryPreviewPresentation?
    @State private var previewProgress: CGFloat = 0
    /// Live finger translation during a pull; the hero follows it.
    @State private var previewDragOffset: CGSize = .zero
    /// Finger-down point in window space; the photo shrinks around it.
    @State private var previewAnchor: CGPoint?
    /// 0 while dragging, 0 -> 1 while the photo settles into its tile.
    @State private var previewSettle: CGFloat = 0
    /// 预览当前停留的那张；翻页时更新，关闭时用它定位缩回目标。
    @State private var previewSession: PreviewSession?
    @State private var tileFrameStore = GalleryTileFrameStore()
    @State private var previewDismissTask: Task<Void, Never>?
    @State private var isMorePresented = false
    @State private var isMoreIconExpanded = false
    @State private var moreTask: Task<Void, Never>?
    @State private var moreButtonFrame: CGRect = .zero
    @AppStorage("gallery.showsDateGroups")
    private var showsDateGroups = true
    @AppStorage("gallery.layout.magazine")
    private var isMagazineLayout = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            NavigationStack {
                ZStack {
                    AppBackground()

                    GalleryView(
                        session: session,
                        showsDateGroups: $showsDateGroups,
                        filter: $galleryFilter,
                        isInteractionEnabled: !isCleanupPresented
                            && !isGallerySettingsPresented,
                        isPreviewPresented: previewPresentation != nil,
                        previewFocusItemID: previewSession?.currentItemID,
                        previewHiddenTileID: previewPresentation != nil
                            && previewProgress < 0.999
                            ? previewSession?.currentItemID
                            : nil,
                        focusRequest: galleryFocusRequest,
                        tileFrameStore: tileFrameStore,
                        onPresentPreview: presentPreview,
                        onOpenCleanup: presentCleanup
                    )
                }
                // A custom bar, not a plain inset: the system adjusts the
                // safe area and extends the scroll view's edge effect under
                // it (official safeAreaBar behaviour).
                .safeAreaBar(edge: .bottom) {
                    libraryCommandBar
                }
                .toolbar(.hidden, for: .navigationBar)
            }
            .allowsHitTesting(!isCleanupPresented && previewPresentation == nil)
            .accessibilityHidden(isCleanupPresented || previewPresentation != nil)

            if isMorePresented {
                GeometryReader { proxy in
                    let panelWidth: CGFloat = 173
                    let panelHeight: CGFloat = 290
                    let globalOriginY = proxy.frame(in: .global).minY
                    let fallbackButtonTop = proxy.size.height
                        - AppSize.commandBarBottomInset
                        - AppSize.commandBarButtonSize
                    let buttonTop = moreButtonFrame == .zero
                        ? fallbackButtonTop
                        : moreButtonFrame.minY - globalOriginY

                    ZStack(alignment: .topLeading) {
                        Color.black.opacity(0.001)
                            .onTapGesture(perform: dismissMore)

                        GalleryMoreMenu(
                            filter: $galleryFilter,
                            isMagazineLayout: $isMagazineLayout,
                            onDismiss: dismissMore,
                            onSettings: {
                                dismissMore()
                                DispatchQueue.main.asyncAfter(
                                    deadline: .now() + 0.32
                                ) {
                                    presentGallerySettings()
                                }
                            }
                        )
                        .frame(width: panelWidth, height: panelHeight)
                        .position(
                            x: proxy.size.width - 30 - panelWidth / 2,
                            y: buttonTop - 18 - panelHeight / 2
                        )
                        .transition(
                            .opacity.combined(
                                with: .scale(
                                    scale: 0.96,
                                    anchor: .bottomTrailing
                                )
                            )
                        )
                    }
                }
                .ignoresSafeArea()
                .zIndex(3)
            }

            if let previewPresentation, let previewSession, !isCleanupPresented {
                GalleryPreviewOverlay(
                    presentation: previewPresentation,
                    progress: previewProgress,
                    dragOffset: previewDragOffset,
                    pullAnchor: previewAnchor,
                    settle: previewSettle,
                    tileFrameStore: tileFrameStore,
                    reduceMotion: reduceMotion,
                    session: previewSession,
                    onClose: closePreview,
                    onPullChanged: { pull in
                        previewProgress = max(0, 1 - pull)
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
                            animatePreview(to: 1, duration: 0.22)
                        }
                    }
                )
                .zIndex(2)
            }

            if isCleanupPresented {
                CleanupView(
                    session: session,
                    onClose: dismissCleanup,
                    onChooseFolder: onChooseFolder
                )
                .accessibilityAddTraits(.isModal)
                .transition(
                    .asymmetric(
                        insertion: .move(edge: .trailing),
                        removal: .move(edge: .trailing)
                    )
                )
                .zIndex(1)
            }

        }
        .sheet(isPresented: $isGallerySettingsPresented) {
            GallerySettingsView(
                showsDateGroups: $showsDateGroups,
                onClose: dismissGallerySettings
            )
                .presentationDetents([.large])
                .presentationDragIndicator(.hidden)
                .presentationCornerRadius(AppRadius.xl)
        }
    }

    private func presentPreview(_ presentation: GalleryPreviewPresentation) {
        previewDismissTask?.cancel()
        previewDismissTask = nil
        // The overlay animates its own opening hero from 0 -> 1 on appear.
        // The settled viewer starts at progress 1 underneath it; keeping the
        // external progress at 1 also makes back/pull dismissal deterministic.
        previewProgress = 1
        previewDragOffset = .zero
        previewAnchor = nil
        previewSettle = 0
        previewSession = PreviewSession(
            initialItemID: presentation.initialItemID
        )
        previewPresentation = presentation
    }

    private func closePreview() {
        guard previewPresentation != nil else { return }
        // The finger phase is frozen as it is; this only drives the settle
        // from the current rect into the tile.
        animateSettle(duration: reduceMotion ? 0.20 : 0.30) {
            previewPresentation = nil
            previewSession = nil
        }
    }

    /// Steps the settle 0 -> 1 frame by frame (the overlay takes it as a plain
    /// parameter, so withAnimation would collapse into a cut).
    private func animateSettle(duration: Double, then finish: @escaping () -> Void) {
        previewDismissTask?.cancel()
        previewSettle = 0
        previewDismissTask = Task { @MainActor in
            let span = max(duration, 0.12)
            let start = Date()
            while true {
                let t = min(Date().timeIntervalSince(start) / span, 1)
                previewSettle = 1 - pow(1 - t, 3)
                if t >= 1 { break }
                try? await Task.sleep(for: .milliseconds(8))
            }
            guard !Task.isCancelled else { return }
            previewSettle = 1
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
                previewProgress = fromProgress + (target - fromProgress) * eased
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

    private func presentMore() {
        guard !isMoreIconExpanded else { return }
        Haptics.light()
        moreTask?.cancel()
        // Swap the glyph first; only then reveal the panel.
        withAnimation(.easeOut(duration: 0.12)) {
            isMoreIconExpanded = true
        }
        moreTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled else { return }
            withAnimation(AppMotion.panelIn) {
                isMorePresented = true
            }
        }
    }

    private func dismissMore() {
        guard isMorePresented || isMoreIconExpanded else { return }
        moreTask?.cancel()
        // Swap the glyph back first; only then hide the panel.
        withAnimation(.easeOut(duration: 0.12)) {
            isMoreIconExpanded = false
        }
        moreTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled else { return }
            withAnimation(AppMotion.panelOut) {
                isMorePresented = false
            }
        }
    }

    private func presentGallerySettings() {
        isGallerySettingsPresented = true
    }

    private func dismissGallerySettings() {
        isGallerySettingsPresented = false
    }

    private var libraryCommandBar: some View {
        HStack(spacing: 29) {
                CommandBarCleanupButton {
                    presentCleanup()
                }
                .accessibilityIdentifier("library.cleanup")

                AppBrandActionButton(
                    title: "选择文件夹",
                    width: 164,
                    action: {
                        Haptics.light()
                        onChooseFolder()
                    }
                )
                .accessibilityLabel("更换文件夹或文件，当前为 \(session.folderName)")

                CommandBarMoreButton(
                    isExpanded: isMoreIconExpanded,
                    onTap: {
                        if isMoreIconExpanded {
                            dismissMore()
                        } else {
                            presentMore()
                        }
                    },
                    onFrameChange: { moreButtonFrame = $0 }
                )
                .accessibilityIdentifier("library.more")
        }
        .frame(width: 342, height: AppSize.commandBarButtonSize)
        .frame(maxWidth: .infinity)
        .accessibilityIdentifier("library.toolBar")
    }

    private func presentCleanup() {
        guard !isCleanupPresented else { return }
        Haptics.light()
        withAnimation(
            reduceMotion
                ? nil
                : AppMotion.pageIn
        ) {
            isCleanupPresented = true
        }
    }

    private func dismissCleanup() {
        if let focusItemID = session.currentItem?.id ?? session.currentItemID {
            galleryFocusRequest = GalleryFocusRequest(itemID: focusItemID)
        }

        withAnimation(
            reduceMotion
                ? nil
                : AppMotion.pageOut
        ) {
            isCleanupPresented = false
        }
    }
}

private struct CommandBarCircleLabel: View {
    let systemImage: String
    let isDark: Bool

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: 25, weight: .regular))
            // Clear glass sits on media, so its glyph is always white;
            // regular glass follows the semantic label color and turns
            // white by itself in dark mode.
            .foregroundStyle(isDark ? Color.white : Color.primary)
            .frame(
                width: AppSize.commandBarButtonSize,
                height: AppSize.commandBarButtonSize
            )
            .contentShape(Circle())
    }
}

private struct CommandBarCleanupButton: View {
    @ObservedObject private var style = CommandBarStyleModel.shared
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            CommandBarCircleLabel(
                systemImage: "rectangle.stack.badge.minus",
                isDark: style.leftIsWhite
            )
        }
        .buttonStyle(
            LiquidGlassPressStyle(
                shape: Circle(),
                variant: style.leftIsWhite ? .clear : .regular,
                dimsBackdrop: style.leftIsWhite
            )
        )
        .animation(.easeOut(duration: 0.2), value: style.leftIsWhite)
        .accessibilityLabel("进入清理页")
    }
}

/// Keep the menu and its trigger on the same glass variant and contrast state.
private struct GalleryMoreGlassAppearance {
    let overlaysMedia: Bool

    var variant: AppGlassVariant { overlaysMedia ? .clear : .regular }
    var foreground: Color { overlaysMedia ? .white : .primary }
}

private struct CommandBarMoreButton: View {
    @ObservedObject private var style = CommandBarStyleModel.shared
    let isExpanded: Bool
    let onTap: () -> Void
    let onFrameChange: (CGRect) -> Void

    var body: some View {
        let appearance = GalleryMoreGlassAppearance(overlaysMedia: style.rightIsWhite)
        Button(action: onTap) {
            ZStack {
                CommandBarCircleLabel(
                    systemImage: "ellipsis",
                    isDark: appearance.overlaysMedia
                )
                .opacity(isExpanded ? 0 : 1)

                CommandBarCircleLabel(
                    systemImage: "xmark",
                    isDark: appearance.overlaysMedia
                )
                .opacity(isExpanded ? 1 : 0)
            }
        }
        .animation(.easeInOut(duration: 0.12), value: isExpanded)
        .buttonStyle(
            LiquidGlassPressStyle(
                shape: Circle(),
                variant: appearance.variant,
                dimsBackdrop: appearance.overlaysMedia
            )
        )
        .animation(.easeOut(duration: 0.2), value: style.rightIsWhite)
        .accessibilityLabel("更多")
        .onGeometryChange(for: CGRect.self) { proxy in
            proxy.frame(in: .global)
        } action: { frame in
            onFrameChange(frame)
        }
    }
}

private struct GalleryMoreMenu: View {
    @ObservedObject private var style = CommandBarStyleModel.shared
    @Binding var filter: GalleryFilter
    @Binding var isMagazineLayout: Bool
    let onDismiss: () -> Void
    let onSettings: () -> Void

    private var designFilters: [GalleryFilter] {
        [.all, .images, .videos]
    }

    private var appearance: GalleryMoreGlassAppearance {
        GalleryMoreGlassAppearance(overlaysMedia: style.rightIsWhite)
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)
        ZStack {
            shape.fill(.clear)
                .appGlass(in: shape, variant: appearance.variant, interactive: false)
                .background {
                    if appearance.overlaysMedia {
                        shape.fill(.black.opacity(0.35))
                    }
                }
                .allowsHitTesting(false)

            VStack(spacing: 0) {
                ForEach(
                    Array(designFilters.enumerated()),
                    id: \.element.id
                ) { index, option in
                    row(
                        title: menuTitle(for: option),
                        selected: filter == option,
                        showsChevron: false
                    ) {
                        filter = option
                        onDismiss()
                    }

                    if index < designFilters.count - 1 {
                        Spacer().frame(height: 6)
                    }
                }

                Spacer().frame(height: 14)

                Rectangle()
                    .fill(appearance.foreground.opacity(0.16))
                    .frame(height: 0.5)

                Spacer().frame(height: 14)

                row(
                    title: "杂志布局",
                    selected: isMagazineLayout,
                    showsChevron: false
                ) {
                    isMagazineLayout.toggle()
                    onDismiss()
                }

                Spacer().frame(height: 14)

                Rectangle()
                    .fill(appearance.foreground.opacity(0.16))
                    .frame(height: 0.5)

                Spacer().frame(height: 14)

                row(
                    title: "设置",
                    selected: false,
                    showsChevron: true
                ) {
                    onSettings()
                }
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 14)
        }
        .frame(width: 173, height: 290)
        .animation(.easeOut(duration: 0.2), value: appearance.overlaysMedia)
    }

    private func menuTitle(for option: GalleryFilter) -> String {
        switch option {
        case .all: "全部"
        case .images: "图片"
        case .videos: "视频"
        case .markedImages: "已标记"
        }
    }

    private func row(
        title: String,
        selected: Bool,
        showsChevron: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 0) {
                Image(systemName: "checkmark")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(appearance.foreground)
                    .frame(width: 20, height: 22)
                    .opacity(selected ? 1 : 0)

                Text(title)
                    .font(.system(size: 17, weight: .regular))
                    .foregroundStyle(appearance.foreground)
                    .padding(.leading, 12)

                Spacer(minLength: 0)

                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(appearance.foreground.opacity(0.85))
                    .frame(width: 13, height: 22)
                    .opacity(showsChevron ? 1 : 0)
            }
            .frame(height: 38)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
