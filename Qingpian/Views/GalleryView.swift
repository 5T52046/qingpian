import AVFoundation
import Observation
import SwiftUI
import UIKit

struct GalleryFocusRequest: Equatable {
    let itemID: MediaItem.ID
    let token: UUID

    init(itemID: MediaItem.ID) {
        self.itemID = itemID
        self.token = UUID()
    }
}

struct GalleryView: View {
    let session: CleanupSession
    @Binding var showsDateGroups: Bool
    @Binding var filter: GalleryFilter
    let isInteractionEnabled: Bool
    /// True while the shared-element preview overlay is on screen.
    let isPreviewPresented: Bool
    /// Current page in the preview, used to keep the grid aligned with the
    /// page the user will return to.
    let previewFocusItemID: MediaItem.ID?
    /// Tile that must stay hidden while the shared-element transition is in
    /// flight. The hero is that tile's stand-in; leaving it drawn puts a
    /// second, smaller copy of the photo right under the flying one.
    let previewHiddenTileID: MediaItem.ID?
    /// One-shot request from the cleanup page to park the grid on an item.
    let focusRequest: GalleryFocusRequest?
    /// 网格缩略图的坐标缓存，与 LibraryView 共享，供关闭时的 hero 使用。
    let tileFrameStore: GalleryTileFrameStore
    let onPresentPreview: (GalleryPreviewPresentation) -> Void
    let onOpenCleanup: () -> Void

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("gallery.density") private var densityRawValue =
        GalleryDensity.standard.rawValue
    @AppStorage("gallery.layout.magazine") private var isMagazineLayout = false
    @AppStorage("settings.hideStatusBar") private var hideStatusBar = false
    @AppStorage("gallery.magazine.spacing") private var magazineSpacing = 8.0
    @AppStorage("gallery.magazine.cornerRadius")
    private var magazineCornerRadius = 20.0
    @AppStorage(GalleryLayoutKeys.tileSpacing)
    private var showsTileSpacing = false
    @AppStorage(AppAppearance.storageKey)
    private var appearanceRawValue = AppAppearance.defaultValue.rawValue
    @State private var videoPlayback = GalleryVideoPlayback()
    /// 本视图在状态栏声明栈里的身份。
    @State private var statusBarClaimID = UUID()
    @State private var visibleItemIDs: Set<MediaItem.ID> = []
    @State private var visibilityBuffer = VisibilityBuffer()
    @State private var isPinching = false
    @State private var pinchAnchor: GalleryPinchAnchor?
    @State private var pinchTileWidth: CGFloat?
    @State private var pinchColumnCount: Int?
    @State private var pinchHorizontalOffset: CGFloat = 0
    /// Keeps the scroll content tall enough for the one-column layout while
    /// the pinch is in flight. Without it a scroll target computed for the
    /// taller layout can exceed the current content height for one frame and
    /// flash an empty canvas.
    @State private var pinchScrollPadding: CGFloat = 0
    @State private var scrollPosition = ScrollPosition()
    @State private var scrollMetrics = ScrollMetrics()
    @State private var topBarOpacityValue: Double = 0
    /// Item the grid was last parked for. The tapped tile is already on
    /// screen when the preview opens, so it needs no parking — and parking it
    /// now would slide the grid while the backdrop is still see-through.
    @State private var lastParkedItemID: MediaItem.ID?
    @State private var galleryGlobalFrame: CGRect = .zero
    @State private var pinchSettleTask: Task<Void, Never>?

    private var density: GalleryDensity {
        GalleryDensity(rawValue: densityRawValue) ?? .standard
    }

    private var displayedColumnCount: Int {
        if isMagazineLayout { return 2 }
        return pinchColumnCount ?? density.columnCount
    }

    private var displayedDensity: GalleryDensity {
        GalleryDensity(columnCount: displayedColumnCount) ?? density
    }

    private var appearance: AppAppearance {
        AppAppearance(rawValue: appearanceRawValue) ?? .defaultValue
    }

    private func topBarOpacity(for offset: CGFloat) -> Double {
        min(max((offset - 8) / 16, 0), 1)
    }

    /// Optional 1 pt gutter between photos and videos.
    private var tileSpacing: CGFloat {
        if isMagazineLayout {
            return CGFloat(min(max(magazineSpacing, 0), 24))
        }
        return showsTileSpacing ? 1 : 0
    }

    private var magazineInset: CGFloat {
        CGFloat(min(max(magazineSpacing, 0), 24))
    }

    private var magazineRadius: CGFloat {
        CGFloat(min(max(magazineCornerRadius, 0), 32))
    }

    private var filteredItems: [MediaItem] {
        switch filter {
        case .all:
            session.items
        case .images:
            session.items.filter { $0.kind == .image }
        case .videos:
            session.items.filter { $0.kind == .video }
        case .markedImages:
            session.items.filter {
                $0.kind == .image && session.markedIDs.contains($0.id)
            }
        }
    }

    private var filteredVideoIDs: [String] {
        filteredItems.filter { $0.kind == .video }.map(\.id)
    }

    private var sections: [GalleryDaySection] {
        var result: [GalleryDaySection] = []

        for item in filteredItems {
            let day = item.modifiedAt.map(Calendar.current.startOfDay)
            let id = day.map { String($0.timeIntervalSinceReferenceDate) } ?? "unknown"

            if let lastIndex = result.indices.last, result[lastIndex].id == id {
                result[lastIndex].items.append(item)
            } else {
                result.append(
                    GalleryDaySection(
                        id: id,
                        day: day,
                        items: [item]
                    )
                )
            }
        }

        return result
    }

    private var visibleDateRangeText: String {
        let visibleItems = filteredItems.filter { visibleItemIDs.contains($0.id) }
        let dates = (visibleItems.isEmpty ? filteredItems : visibleItems)
            .compactMap(\.modifiedAt)

        guard let first = dates.min(), let last = dates.max() else {
            return "日期未知"
        }

        let calendar = Calendar.current
        if calendar.isDate(first, inSameDayAs: last) {
            return first.formatted(
                .dateTime
                    .year()
                    .month(.abbreviated)
                    .day()
                    .weekday(.abbreviated)
                    .locale(Locale(identifier: "zh_CN"))
            )
        }

        if calendar.component(.year, from: first) ==
            calendar.component(.year, from: last) {
            return "\(dateLabel(first)) – \(dateLabel(last))"
        }

        return "\(fullDateLabel(first)) – \(fullDateLabel(last))"
    }

    var body: some View {
        ZStack(alignment: .top) {
            // The photo surface follows the appearance setting: white in
            // light mode, black in dark mode (AppColor.canvas).
            AppBackground()

            if session.isLoading {
                loadingState
            } else if filteredItems.isEmpty {
                emptyState
            } else {
                gallery
                    .allowsHitTesting(!isPreviewPresented)
                    .accessibilityHidden(isPreviewPresented)
            }
        }
        .coordinateSpace(name: GalleryCoordinateSpace.viewport)
        .overlay(alignment: .top) {
            if hideStatusBar, !isPreviewPresented {
                Color.clear
                    .frame(height: 120)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        withAnimation(
                            reduceMotion ? nil : .easeOut(duration: 0.35)
                        ) {
                            scrollPosition.scrollTo(y: 0)
                        }
                    }
                    .accessibilityHidden(true)
            }
        }
        // Follow the app's appearance setting instead of forcing dark: the
        // canvas is white in light mode and black in dark mode.
        .preferredColorScheme(appearance.colorScheme)
        .onAppear {
            StatusBarStyleModel.shared.claim(
                style: statusBarStyle(for: 0),
                for: statusBarClaimID
            )
            CommandBarStyleModel.shared.leftIsWhite = false
            CommandBarStyleModel.shared.rightIsWhite = false
            updateCommandBarStyle(offset: 0)
            videoPlayback.setOrder(filteredVideoIDs)
            videoPlayback.setPlaybackEnabled(scenePhase == .active && !isPreviewPresented)
            // `scenePhase` can still read `.background` during the launch
            // appear pass, and its later change may be missed. Re-check the
            // real application state once the launch transition settles.
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(400))
                videoPlayback.setPlaybackEnabled(
                    UIApplication.shared.applicationState == .active
                        && !isPreviewPresented
                )
            }
        }
        .onDisappear {
            StatusBarStyleModel.shared.release(statusBarClaimID)
            CommandBarStyleModel.shared.leftIsWhite = false
            CommandBarStyleModel.shared.rightIsWhite = false
            videoPlayback.setPlaybackEnabled(false)
            pinchSettleTask?.cancel()
            finishPinch()
        }
        .onChange(of: filteredVideoIDs) { _, videoIDs in
            videoPlayback.setOrder(videoIDs)
        }
        .onChange(of: scenePhase) { _, phase in
            videoPlayback.setPlaybackEnabled(phase == .active && !isPreviewPresented)
        }
        .onChange(of: isPreviewPresented) { _, presented in
            videoPlayback.setPlaybackEnabled(!presented && scenePhase == .active)
        }
        .onChange(of: previewFocusItemID) { _, itemID in
            guard let itemID else { return }
            // While the preview is returning, the grid must stay put: a page
            // change in that window (live-index correction after fast paging)
            // would re-park instantly and drag the hero's landing frame out
            // from under the photo mid-flight.
            guard previewHiddenTileID == nil else { return }
            // The tile that opened the preview is already on screen; moving
            // the grid for it would be visible under the transparent backdrop
            // before the hero has grown to full size.
            guard itemID != lastParkedItemID else { return }
            lastParkedItemID = itemID
            scrollToItem(itemID)
        }
        .onChange(of: focusRequest) { _, request in
            guard let request else { return }
            focusGallery(on: request.itemID)
        }
        .onChange(of: filter) {
            visibleItemIDs.removeAll()
            visibilityBuffer.ids.removeAll()
            visibilityBuffer.seeded = true
            tileFrameStore.removeAll()
        }
        .onChange(of: filteredItems.map(\.id)) {
            tileFrameStore.removeAll()
            updateCommandBarStyle(offset: scrollMetrics.geometry?.contentOffset.y ?? 0)
        }
        .onChange(of: galleryGlobalFrame) { _, _ in
            updateCommandBarStyle(offset: scrollMetrics.geometry?.contentOffset.y ?? 0)
        }
        .task {
            for _ in 0..<10 {
                try? await Task.sleep(for: .milliseconds(150))
                if !tileFrameStore.globalFrames.isEmpty {
                    updateCommandBarStyle(
                        offset: scrollMetrics.geometry?.contentOffset.y ?? 0
                    )
                    return
                }
            }
        }
        .onChange(of: isInteractionEnabled) { _, isEnabled in
            if !isEnabled {
                videoPlayback.setPlaybackEnabled(false)
            }
        }
    }

    private var gallery: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                if showsDateGroups {
                    ForEach(sections) { section in
                        sectionHeader(for: section)

                        GalleryMasonryGrid(
                            items: section.items,
                            markedIDs: session.markedIDs,
                            activeAutoplayVideoID: videoPlayback.activeVideoID,
                            featuredEvery: isMagazineLayout ? 6 : nil,
                            showsVideoBadge: isMagazineLayout,
                            cornerRadius: isMagazineLayout ? magazineRadius : 0,
                            columnCount: displayedColumnCount,
                            tileWidth: pinchTileWidth,
                            spacing: tileSpacing,
                            horizontalOffset: pinchHorizontalOffset,
                            hiddenItemID: previewHiddenTileID,
                            onPreview: presentPreview,
                            onVisibilityChange: setItemVisibility,
                            onVideoVisibilityChange: videoPlayback.setVisibility,
                            onVideoPlaybackEnded: videoPlayback.playbackDidEnd,
                            onTileFrameChange: cacheTileFrame,
                            onGlobalTileFrameChange: { id, frame in
                                tileFrameStore.globalFrames[id] = frame
                            }
                        )
                        .padding(.horizontal, isMagazineLayout ? magazineInset : 0)
                        .padding(.top, 8)
                        .animation(
                            reduceMotion
                                ? nil
                                : .interactiveSpring(
                                    response: 0.24,
                                    dampingFraction: 0.88,
                                    blendDuration: 0.08
                                ),
                            value: displayedColumnCount
                        )
                    }
                } else {
                    GalleryMasonryGrid(
                        items: filteredItems,
                        markedIDs: session.markedIDs,
                        activeAutoplayVideoID: videoPlayback.activeVideoID,
                        featuredEvery: isMagazineLayout ? 6 : nil,
                        showsVideoBadge: isMagazineLayout,
                        cornerRadius: isMagazineLayout ? magazineRadius : 0,
                        columnCount: displayedColumnCount,
                        tileWidth: pinchTileWidth,
                        spacing: tileSpacing,
                        horizontalOffset: pinchHorizontalOffset,
                        hiddenItemID: previewHiddenTileID,
                        onPreview: presentPreview,
                        onVisibilityChange: setItemVisibility,
                        onVideoVisibilityChange: videoPlayback.setVisibility,
                        onVideoPlaybackEnded: videoPlayback.playbackDidEnd,
                        onTileFrameChange: cacheTileFrame,
                        onGlobalTileFrameChange: { id, frame in
                            tileFrameStore.globalFrames[id] = frame
                        }
                    )
                    .padding(.horizontal, isMagazineLayout ? magazineInset : 0)
                    .animation(
                        reduceMotion
                            ? nil
                            : .interactiveSpring(
                                response: 0.24,
                                dampingFraction: 0.88,
                                blendDuration: 0.08
                            ),
                        value: displayedColumnCount
                    )
                }

                if pinchScrollPadding > 0 {
                    Color.clear
                        .frame(height: pinchScrollPadding)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            // Keep the first row of photos clear of the status bar and
            // Dynamic Island unless the status bar is hidden.
            .padding(.top, hideStatusBar ? 0 : 62)
            .padding(.bottom, AppSpacing.x3)
        }
        .scrollPosition($scrollPosition)
        .background {
            GalleryScrollToTopEnabler()
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .onGeometryChange(for: CGRect.self) { proxy in
            proxy.frame(in: .global)
        } action: { frame in
            galleryGlobalFrame = frame
        }
        .accessibilityIdentifier("gallery.scroll")
        .accessibilityValue(displayedDensity.accessibilityValue)
        .accessibilityHint("双指捏合调整照片大小")
        .accessibilityAction(named: "进入清理页", onOpenCleanup)
        .scrollIndicators(.hidden)
        // The command bar is a floating group of glass controls, not a
        // system bar. Keep the system edge effect off: otherwise opening the
        // "more" menu promotes the safeAreaBar and paints a full-width white
        // material behind all three controls.
        .scrollEdgeEffectHidden(true, for: .bottom)
        .background(
            GalleryPinchInstaller(
                isEnabled: isInteractionEnabled && !isPreviewPresented,
                onBegan: { point, viewportSize in
                    guard viewportSize.width > 0, viewportSize.height > 0 else {
                        return
                    }
                    beginPinchIfNeeded(
                        at: UnitPoint(
                            x: point.x / viewportSize.width,
                            y: point.y / viewportSize.height
                        )
                    )
                },
                onChanged: { scale in
                    updatePinch(magnification: scale)
                },
                onEnded: { scale, velocity in
                    settlePinch(magnification: scale, velocity: velocity)
                }
            )
        )
        .onScrollGeometryChange(for: ScrollGeometry.self) { geometry in
            geometry
        } action: { _, geometry in
            // Keep the live geometry in a plain reference so scrolling does
            // not invalidate the gallery body. Only the top-bar opacity is
            // observable, and it only changes between 8 and 24 pt.
            scrollMetrics.geometry = geometry
            let opacity = topBarOpacity(for: geometry.contentOffset.y)
            if abs(opacity - topBarOpacityValue) > 0.005 {
                topBarOpacityValue = opacity
            }
            StatusBarStyleModel.shared.setStyle(
                statusBarStyle(for: geometry.contentOffset.y),
                for: statusBarClaimID
            )
            updateCommandBarStyle(offset: geometry.contentOffset.y)
            // While the preview is open the grid is parked on the current
            // page, so the return frame must use the offset the scroll view
            // actually reached. `scrollToItem` publishes a snapshot
            // from the requested offset up front (the tile may not exist
            // yet); near the end of the content the request is clamped, and
            // the snapshot has to follow the real offset or the hero flies
            // to a place the thumbnail never occupies.
            guard isPreviewPresented, geometry.contentOffset.y.isFinite else {
                return
            }
            tileFrameStore.layout = tileFrameStore.layout?
                .withContentOffsetY(geometry.contentOffset.y)
        }
        .overlay(alignment: .top) {
            GalleryTopBarBackground()
                .opacity(hideStatusBar ? 0 : topBarOpacityValue)
                .animation(
                    reduceMotion ? nil : .easeOut(duration: 0.2),
                    value: topBarOpacityValue
                )
        }
        .ignoresSafeArea(edges: .top)
        .overlay(alignment: .top) {
            // Only the transient pinch feedback shows this capsule; compact
            // and immersive layouts keep the photo surface clean.
            if isPinching {
                GalleryZoomStatus(
                    dateRange: visibleDateRangeText,
                    density: displayedDensity
                )
                .padding(.top, 54)
                .padding(.horizontal, 20)
                .allowsHitTesting(false)
                .transition(
                    .opacity.combined(with: .offset(y: -6))
                )
            }
        }
        .animation(
            reduceMotion ? nil : .easeOut(duration: 0.16),
            value: isPinching
        )
    }

    private var galleryLastItemBottom: CGFloat {
        let defaults = UserDefaults.standard
        let densityRaw = defaults.string(forKey: "gallery.density")
        let density = GalleryDensity(rawValue: densityRaw ?? "")
            ?? .standard
        let columnCount = density.columnCount
        let spacing: CGFloat = showsTileSpacing ? 1 : 0
        let screen = UIScreen.main.bounds
        let tileWidth = GalleryMasonryMath.restingTileWidth(
            containerWidth: screen.width,
            columnCount: columnCount,
            spacing: spacing
        )
        let frames = GalleryMasonryMath.frames(
            aspectRatios: filteredItems.map(\.galleryAspectRatio),
            containerWidth: screen.width,
            tileWidth: tileWidth,
            columnCount: columnCount,
            spacing: spacing
        )
        return (frames.map(\.maxY).max() ?? 0) + 62
    }

    private func updateCommandBarStyle(offset: CGFloat) {
        let screen = UIScreen.main.bounds
        let barTop = screen.height
            - AppSize.commandBarBottomInset
            - AppSize.commandBarButtonSize
        let remaining = galleryLastItemBottom - max(offset, 0)
        let hasContent = remaining > barTop

        let model = CommandBarStyleModel.shared
        if model.leftIsWhite != hasContent { model.leftIsWhite = hasContent }
        if model.rightIsWhite != hasContent { model.rightIsWhite = hasContent }
    }

    private func statusBarStyle(for offset: CGFloat) -> UIStatusBarStyle {
        let scrim = min(max((offset - 8) / 16, 0), 1)
        if scrim > 0.5 { return .lightContent }

        let screen = UIScreen.main.bounds
        let probe = CGRect(x: 0, y: 0, width: screen.width, height: 60)
        for (id, frame) in tileFrameStore.globalFrames
        where frame.intersects(probe) {
            guard
                let item = filteredItems.first(where: { $0.id == id }),
                let luminance = item.luminance
            else {
                continue
            }
            return luminance < 0.5 ? .lightContent : .darkContent
        }

        let dark = appearance.colorScheme == .dark
            || (appearance.colorScheme == nil
                && UITraitCollection.current.userInterfaceStyle == .dark)
        return dark ? .lightContent : .darkContent
    }

    private func beginPinchIfNeeded(at startAnchor: UnitPoint) {
        guard !isMagazineLayout else { return }
        if pinchAnchor != nil {
            // A new pinch may start while the previous spring is still
            // settling. Finish that hand-off immediately so the new gesture
            // gets a fresh anchor instead of being swallowed for 700 ms.
            guard !isPinching else {
                return
            }
            pinchSettleTask?.cancel()
            finishPinch()
        }
        guard let scrollGeometry = scrollMetrics.geometry else {
            return
        }

        let viewportSize = scrollGeometry.containerSize
        guard viewportSize.width > 0, viewportSize.height > 0 else { return }

        let viewportPoint = CGPoint(
            x: startAnchor.x * viewportSize.width,
            y: startAnchor.y * viewportSize.height
        )
        guard let (itemID, tileFrame) = closestCachedTile(to: viewportPoint) else {
            return
        }
        guard let location = itemLocation(for: itemID) else { return }

        let unitPoint = CGPoint(
            x: min(max((viewportPoint.x - tileFrame.minX) / tileFrame.width, 0), 1),
            y: min(max((viewportPoint.y - tileFrame.minY) / tileFrame.height, 0), 1)
        )
        let model = GalleryPinchLayoutModel(
            sectionRatios: gallerySectionItems.map {
                $0.map(\.galleryAspectRatio)
            },
            showsSections: showsDateGroups,
            spacing: tileSpacing,
            containerWidth: viewportSize.width
        )
        let startColumnCount = density.columnCount
        let baseTileWidth = GalleryMasonryMath.restingTileWidth(
            containerWidth: viewportSize.width,
            columnCount: startColumnCount,
            spacing: tileSpacing
        )
        guard
            baseTileWidth > 0,
            let startModelFrame = model.frame(
                sectionIndex: location.sectionIndex,
                itemIndex: location.itemIndex,
                tileWidth: baseTileWidth,
                columnCount: startColumnCount
            )
        else {
            return
        }

        let startModelPoint = CGPoint(
            x: startModelFrame.minX + unitPoint.x * startModelFrame.width,
            y: startModelFrame.minY + unitPoint.y * startModelFrame.height
        )
        let actualContentPoint = CGPoint(
            x: viewportPoint.x,
            y: scrollGeometry.contentOffset.y + viewportPoint.y
        )

        pinchSettleTask?.cancel()
        pinchAnchor = GalleryPinchAnchor(
            sectionIndex: location.sectionIndex,
            itemIndex: location.itemIndex,
            unitPoint: unitPoint,
            viewportPoint: viewportPoint,
            contentOffsetFromModel: CGPoint(
                x: actualContentPoint.x - startModelPoint.x,
                y: actualContentPoint.y - startModelPoint.y
            ),
            startColumnCount: startColumnCount,
            baseTileWidth: baseTileWidth,
            containerWidth: viewportSize.width,
            model: model
        )
        pinchColumnCount = startColumnCount
        pinchTileWidth = baseTileWidth
        pinchHorizontalOffset = 0
        pinchScrollPadding = max(
            model.contentHeight(
                tileWidth: viewportSize.width,
                columnCount: 1
            ) - model.contentHeight(
                tileWidth: baseTileWidth,
                columnCount: startColumnCount
            ),
            0
        )
        isPinching = true
    }

    private func updatePinch(magnification: CGFloat) {
        guard let anchor = pinchAnchor else { return }

        let tileWidth = GalleryPinchMath.scaledTileWidth(
            baseWidth: anchor.baseTileWidth,
            magnification: magnification,
            containerWidth: anchor.containerWidth,
            spacing: tileSpacing
        )
        let columnCount = GalleryMasonryMath.columnCount(
            forTileWidth: tileWidth,
            containerWidth: anchor.containerWidth,
            spacing: tileSpacing,
            maximumColumnCount: GalleryPinchMath.maximumColumnCount
        )
        let columnsChanged = pinchColumnCount != columnCount
        guard let modelFrame = anchor.model.frame(
            sectionIndex: anchor.sectionIndex,
            itemIndex: anchor.itemIndex,
            tileWidth: tileWidth,
            columnCount: columnCount
        ) else {
            return
        }

        let modelPoint = CGPoint(
            x: modelFrame.minX + anchor.unitPoint.x * modelFrame.width,
            y: modelFrame.minY + anchor.unitPoint.y * modelFrame.height
        )
        let desiredHorizontalOffset =
            anchor.viewportPoint.x
            - (modelPoint.x + anchor.contentOffsetFromModel.x)
        let gridWidth =
            tileWidth * CGFloat(columnCount)
            + tileSpacing * CGFloat(columnCount - 1)
        // Keep the grid edge-to-edge while it overflows. A full-width tile
        // has no room to translate; clamping there avoids exposing canvas
        // beside the photos while still anchoring every position that can
        // physically stay under the fingers.
        let horizontalLimit = max((gridWidth - anchor.containerWidth) / 2, 0)
        let horizontalOffset = min(
            max(desiredHorizontalOffset, -horizontalLimit),
            horizontalLimit
        )
        let scrollY =
            modelPoint.y
            + anchor.contentOffsetFromModel.y
            - anchor.viewportPoint.y

        pinchTileWidth = tileWidth
        pinchColumnCount = columnCount
        pinchHorizontalOffset = horizontalOffset
        scrollPosition.scrollTo(y: max(scrollY, 0))

        if columnsChanged {
            Haptics.light()
        }
    }

    private func settlePinch(
        magnification: CGFloat,
        velocity: CGFloat
    ) {
        guard let anchor = pinchAnchor else {
            finishPinch()
            return
        }

        let currentWidth = GalleryPinchMath.scaledTileWidth(
            baseWidth: anchor.baseTileWidth,
            magnification: magnification,
            containerWidth: anchor.containerWidth,
            spacing: tileSpacing
        )
        let velocityInfluence = min(max(velocity, -2.5), 2.5) * 0.06
        let minimumWidth = GalleryMasonryMath.restingTileWidth(
            containerWidth: anchor.containerWidth,
            columnCount: GalleryPinchMath.maximumColumnCount,
            spacing: tileSpacing
        )
        let projectedWidth = min(
            max(currentWidth * (1 + velocityInfluence), minimumWidth),
            anchor.containerWidth
        )
        let targetColumnCount = GalleryMasonryMath.nearestColumnCount(
            forTileWidth: projectedWidth,
            containerWidth: anchor.containerWidth,
            spacing: tileSpacing,
            maximumColumnCount: GalleryPinchMath.maximumColumnCount
        )
        let targetWidth = GalleryPinchMath.releasedTileWidth(
            forColumnCount: targetColumnCount,
            containerWidth: anchor.containerWidth,
            spacing: tileSpacing
        )
        let targetDensity =
            GalleryDensity(columnCount: targetColumnCount) ?? density
        let targetScrollY: CGFloat
        if let targetFrame = anchor.model.frame(
            sectionIndex: anchor.sectionIndex,
            itemIndex: anchor.itemIndex,
            tileWidth: targetWidth,
            columnCount: targetColumnCount
        ) {
            let targetPoint = CGPoint(
                x: targetFrame.minX + anchor.unitPoint.x * targetFrame.width,
                y: targetFrame.minY + anchor.unitPoint.y * targetFrame.height
            )
            targetScrollY = max(
                targetPoint.y
                + anchor.contentOffsetFromModel.y
                - anchor.viewportPoint.y,
                0
            )
        } else {
            targetScrollY = max(scrollMetrics.geometry?.contentOffset.y ?? 0, 0)
        }

        if targetDensity != density {
            Haptics.light()
        }
        densityRawValue = targetDensity.rawValue
        isPinching = false

        let applySettledLayout = {
            pinchColumnCount = targetColumnCount
            pinchTileWidth = targetWidth
            pinchHorizontalOffset = 0
            // The settled layout supplies its full content height; the
            // temporary spacer must not survive into the resting state.
            pinchScrollPadding = 0
            scrollPosition.scrollTo(y: targetScrollY)
        }

        if reduceMotion {
            applySettledLayout()
            finishPinch()
        } else {
            let currentTileWidth = pinchTileWidth ?? currentWidth
            // A shrinking spring can undershoot below the three-column
            // resting width. Keep that direction critically damped so three
            // columns remain a hard lower bound, while an expanding snap
            // keeps its light rebound.
            let releaseAnimation: Animation =
                targetWidth < currentTileWidth
                ? .spring(response: 0.38, dampingFraction: 1)
                : .spring(
                    response: 0.42,
                    dampingFraction: 0.74,
                    blendDuration: 0.12
                )

            withAnimation(releaseAnimation) {
                applySettledLayout()
            }
            pinchSettleTask?.cancel()
            pinchSettleTask = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(700))
                guard !Task.isCancelled else { return }
                finishPinch()
            }
        }
    }

    private func finishPinch() {
        pinchSettleTask = nil
        pinchAnchor = nil
        pinchTileWidth = nil
        pinchColumnCount = nil
        pinchHorizontalOffset = 0
        pinchScrollPadding = 0
        isPinching = false
    }

    private func cacheTileFrame(_ itemID: MediaItem.ID, _ frame: CGRect) {
        tileFrameStore.frames[itemID] = frame
    }

    private func closestCachedTile(to point: CGPoint) -> (MediaItem.ID, CGRect)? {
        tileFrameStore.frames.min { first, second in
            distance(from: point, to: first.value)
                < distance(from: point, to: second.value)
        }.map { ($0.key, $0.value) }
    }

    private func distance(from point: CGPoint, to rect: CGRect) -> CGFloat {
        let dx = max(rect.minX - point.x, 0, point.x - rect.maxX)
        let dy = max(rect.minY - point.y, 0, point.y - rect.maxY)
        return hypot(dx, dy)
    }

    private func focusGallery(on itemID: MediaItem.ID) {
        guard let resolved = resolvedFocusItemID(for: itemID) else { return }
        scrollToItem(resolved, publishesReturnGeometry: false)
    }

    /// The cleanup page can land on an item hidden by the current gallery
    /// filter. Walk outward in source order so the grid still moves to the
    /// nearest visible neighbour instead of silently staying put.
    private func resolvedFocusItemID(for itemID: MediaItem.ID) -> MediaItem.ID? {
        let visibleIDs = Set(filteredItems.map(\.id))
        if visibleIDs.contains(itemID) {
            return itemID
        }

        guard
            let index = session.items.firstIndex(where: { $0.id == itemID })
        else {
            return nil
        }

        for distance in 1..<session.items.count {
            let before = index - distance
            if session.items.indices.contains(before) {
                let candidate = session.items[before].id
                if visibleIDs.contains(candidate) {
                    return candidate
                }
            }

            let after = index + distance
            if session.items.indices.contains(after) {
                let candidate = session.items[after].id
                if visibleIDs.contains(candidate) {
                    return candidate
                }
            }
        }

        return nil
    }

    private func itemLocation(
        for itemID: MediaItem.ID
    ) -> (sectionIndex: Int, itemIndex: Int)? {
        for (sectionIndex, items) in gallerySectionItems.enumerated() {
            if let itemIndex = items.firstIndex(where: { $0.id == itemID }) {
                return (sectionIndex, itemIndex)
            }
        }
        return nil
    }

    private var gallerySectionItems: [[MediaItem]] {
        showsDateGroups ? sections.map(\.items) : [filteredItems]
    }

    private func presentPreview(
        _ item: MediaItem,
        image: UIImage?,
        sourceFrame: CGRect
    ) {
        // A two-finger pinch also ends the touches of the tile button under
        // the fingers. While a pinch is in flight (and while it settles) those
        // activations must not open the full-screen preview.
        guard pinchAnchor == nil, !isPinching else { return }

        // Mark the tapped item as already parked: it is under the finger, so
        // the grid must not move until the preview covers it completely.
        lastParkedItemID = item.id

        onPresentPreview(
            GalleryPreviewPresentation(
                items: filteredItems,
                initialItemID: item.id,
                sourceFrame: sourceFrame,
                imageAspectRatio: image.map {
                    $0.size.width / max($0.size.height, 1)
                } ?? item.aspectRatio ?? item.galleryAspectRatio,
                initialImage: image
            )
        )
    }

    /// Keep the grid parked on the page being previewed so its window frame
    /// exists before the user pulls down. The masonry grid lives inside a
    /// custom Layout, so id-based scroll positions do not resolve its tiles;
    /// compute the y offset from the same layout model instead.
    private func scrollToItem(
        _ itemID: MediaItem.ID,
        publishesReturnGeometry: Bool = true
    ) {
        guard
            let scrollGeometry = scrollMetrics.geometry,
            let location = itemLocation(for: itemID)
        else { return }

        let width = scrollGeometry.containerSize.width
        guard width > 0 else { return }
        let tileWidth = GalleryMasonryMath.restingTileWidth(
            containerWidth: width,
            columnCount: displayedColumnCount,
            spacing: tileSpacing
        )
        let model = GalleryPinchLayoutModel(
            sectionRatios: gallerySectionItems.map { $0.map(\.galleryAspectRatio) },
            showsSections: showsDateGroups,
            spacing: tileSpacing,
            containerWidth: width
        )
        guard let frame = model.frame(
            sectionIndex: location.sectionIndex,
            itemIndex: location.itemIndex,
            tileWidth: tileWidth,
            columnCount: displayedColumnCount
        ) else { return }

        let targetY = max(
            frame.midY + 62 - scrollGeometry.containerSize.height / 2,
            0
        )
        if publishesReturnGeometry {
            // Publish a computed return geometry immediately. The masonry
            // grid may not have instantiated the current tile yet, so waiting
            // for onGeometryChange would make the overlay fall back to the
            // first tile.
            tileFrameStore.layout = GalleryLayoutSnapshot(
                sections: gallerySectionItems,
                showsSections: showsDateGroups,
                tileWidth: tileWidth,
                columnCount: displayedColumnCount,
                spacing: tileSpacing,
                containerWidth: width,
                // The real offset usually lands a frame later; this is the
                // best guess so a pull in the same frame still has geometry.
                contentOffsetY: scrollGeometry.contentOffset.y,
                origin: galleryGlobalFrame.origin
            )
        }
        scrollPosition.scrollTo(y: targetY)
    }

    private func setItemVisibility(_ itemID: MediaItem.ID, isVisible: Bool) {
        if !visibilityBuffer.seeded {
            visibilityBuffer.ids = visibleItemIDs
            visibilityBuffer.seeded = true
        }
        if isVisible {
            visibilityBuffer.ids.insert(itemID)
        } else {
            visibilityBuffer.ids.remove(itemID)
        }
        guard !visibilityBuffer.flushScheduled else { return }
        visibilityBuffer.flushScheduled = true
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(100))
            visibilityBuffer.flushScheduled = false
            if visibleItemIDs != visibilityBuffer.ids {
                visibleItemIDs = visibilityBuffer.ids
            }
        }
    }

    private func dateLabel(_ date: Date) -> String {
        date.formatted(
            .dateTime
                .month(.abbreviated)
                .day()
                .locale(Locale(identifier: "zh_CN"))
        )
    }

    private func fullDateLabel(_ date: Date) -> String {
        date.formatted(
            .dateTime
                .year()
                .month(.abbreviated)
                .day()
                .locale(Locale(identifier: "zh_CN"))
        )
    }

    private func sectionHeader(for section: GalleryDaySection) -> some View {
        HStack(spacing: AppSpacing.x2) {
            Text(section.title)
                .font(AppType.label)
                .foregroundStyle(AppColor.textPrimary)
                .accessibilityIdentifier("gallery.dateHeader")

            Text("\(section.items.count)")
                .font(AppType.caption)
                .foregroundStyle(AppColor.textSecondary)
                .monospacedDigit()
        }
        .padding(.horizontal, AppSpacing.x3)
        .padding(.vertical, AppSpacing.x2)
        .background(AppColor.surfaceSecondary, in: Capsule())
        .accessibilityElement(children: .contain)
        .frame(maxWidth: .infinity)
        .padding(.top, AppSpacing.x2)
        .padding(.bottom, AppSpacing.x2)
    }

    private var loadingState: some View {
        AppLoadingState(
            title: "正在读取本地媒体",
            subtitle: "本地处理，不会上传"
        )
    }

    private var emptyState: some View {
        AppEmptyState(
            systemImage: filter.systemImage,
            title: filter.emptyTitle,
            message: filter.emptyDescription,
            topInset: 234
        )
    }
}

private struct GalleryTopBarBackground: View {
    var body: some View {
        LinearGradient(
            stops: [
                .init(color: .black.opacity(0.64), location: 0),
                .init(color: .black.opacity(0.32), location: 0.48),
                .init(color: .clear, location: 1)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
        .frame(height: 98)
        .frame(maxWidth: .infinity)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct GallerySettingsView: View {
    @Binding var showsDateGroups: Bool
    let onClose: () -> Void

    @AppStorage(AppAppearance.storageKey)
    private var appearanceRawValue = AppAppearance.defaultValue.rawValue

    @AppStorage("gallery.density")
    private var densityRawValue = GalleryDensity.standard.rawValue

    @AppStorage(GalleryLayoutKeys.tileSpacing)
    private var showsTileSpacing = false

    @AppStorage("gallery.magazine.spacing")
    private var magazineSpacing = 8.0
    @AppStorage("gallery.magazine.cornerRadius")
    private var magazineCornerRadius = 20.0
    @AppStorage("folders.splitSubfolders")
    private var splitSubfolders = false

    @ObservedObject private var lock = AppLockController.shared
    @ObservedObject private var statusBar = StatusBarStyleModel.shared

    private var appearance: AppAppearance {
        AppAppearance(rawValue: appearanceRawValue) ?? .defaultValue
    }

    private var density: GalleryDensity {
        GalleryDensity(rawValue: densityRawValue) ?? .standard
    }

    var body: some View {
        ZStack(alignment: .top) {
            ScrollView {
                VStack(spacing: 20) {
                    settingsCard
                    densityCard
                    magazineCard
                    privacyCard
                    buildInfoCard
                }
                .frame(maxWidth: 354)
                // 30 pt below the title + close row.
                .padding(.top, 104)
                .padding(.horizontal, 24)
                .padding(.bottom, 24)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
            .scrollEdgeEffectStyle(.automatic, for: .top)
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            SheetTopScrim(background: AppColor.surfaceSecondary)

            VStack(spacing: 0) {
                SheetHeader(
                    title: "设置",
                    titleAccessibilityLabel: "照片页设置",
                    onClose: onClose
                )
                .padding(.top, 24)

                Spacer(minLength: 0)
            }
        }
        .background(AppColor.surfaceSecondary.ignoresSafeArea())
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Button("完成", action: onClose)
                .buttonStyle(AppContentPrimaryButtonStyle())
                .frame(maxWidth: 354)
                .padding(.horizontal, 24)
        }
        .preferredColorScheme(appearance.colorScheme)
    }

    private var settingsCard: some View {
        VStack(spacing: 0) {
            appearanceRow
                .frame(height: 60)

            dateGroupRow
                .frame(height: 60)

            tileSpacingRow
                .frame(height: 60)

            statusBarRow
                .frame(height: 60)

            splitSubfoldersRow
                .frame(height: 60)
        }
        .padding(.horizontal, 21)
        .padding(.vertical, 17)
        .frame(maxWidth: .infinity)
        .frame(height: 334)
        .background(
            AppColor.surfacePrimary,
            in: RoundedRectangle(cornerRadius: AppRadius.lg, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: AppRadius.lg, style: .continuous)
                .stroke(AppColor.divider, lineWidth: 1)
        }
    }

    private var appearanceRow: some View {
        Menu {
            ForEach(AppAppearance.allCases) { item in
                Button(item.title) {
                    appearanceRawValue = item.rawValue
                    Haptics.light()
                }
            }
        } label: {
            HStack(spacing: 10) {
                settingsIcon(appearance.systemImage)

                Text("外观模式")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(AppColor.textPrimary)

                Spacer(minLength: 0)

                Text(appearance.title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(AppColor.textSecondary)

                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .regular))
                    .foregroundStyle(AppColor.textTertiary)
                    .frame(width: 18, height: 18)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("外观模式")
        .accessibilityValue(appearance.title)
        .accessibilityIdentifier("appearance.mode")
    }

    private var dateGroupRow: some View {
        HStack(spacing: 10) {
            settingsIcon("calendar")

            Text("显示日期分组")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(AppColor.textPrimary)

            Spacer(minLength: 0)

            Toggle("显示日期分组", isOn: $showsDateGroups)
                .labelsHidden()
                .tint(AppColor.brandPrimary)
                .fixedSize()
                .accessibilityIdentifier("gallery.showDateGroups")
        }
    }

    private var splitSubfoldersRow: some View {
        HStack(spacing: 10) {
            settingsIcon("folder.badge.plus")

            VStack(alignment: .leading, spacing: 2) {
                Text("拆分子文件夹")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(AppColor.textPrimary)

                Text("子文件夹单独成项，内容不并入当前文件夹")
                    .font(.system(size: 11, weight: .regular))
                    .foregroundStyle(AppColor.textSecondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 0)

            Toggle("拆分子文件夹", isOn: $splitSubfolders)
                .labelsHidden()
                .tint(AppColor.brandPrimary)
                .fixedSize()
                .accessibilityIdentifier("settings.splitSubfolders")
        }
    }

    private var statusBarRow: some View {
        HStack(spacing: 10) {
            settingsIcon("rectangle.topthird.inset.filled")

            Text("隐藏状态栏")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(AppColor.textPrimary)

            Spacer(minLength: 0)

            Toggle(
                "隐藏状态栏",
                isOn: Binding(
                    get: { statusBar.hideForPreference },
                    set: { statusBar.setHideForPreference($0) }
                )
            )
            .labelsHidden()
            .tint(AppColor.brandPrimary)
            .fixedSize()
            .accessibilityIdentifier("settings.hideStatusBar")
        }
    }

    private var tileSpacingRow: some View {
        HStack(spacing: 10) {
            settingsIcon("square.grid.2x2")

            Text("1pt 间距")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(AppColor.textPrimary)

            Spacer(minLength: 0)

            Toggle("1pt 间距", isOn: $showsTileSpacing)
                .labelsHidden()
                .tint(AppColor.brandPrimary)
                .fixedSize()
                .accessibilityIdentifier("gallery.tileSpacing")
        }
    }

    private func settingsIcon(_ systemImage: String) -> some View {
        Image(systemName: systemImage)
            .font(.system(size: 16, weight: .regular))
            .foregroundStyle(AppColor.brandPrimary)
            .frame(width: 28, height: 28)
    }

    private var magazineCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                settingsIcon("rectangle.grid.2x2")

                Text("杂志布局")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(AppColor.textPrimary)

                Text("首页更多菜单开启")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(AppColor.textSecondary)

                Spacer(minLength: 0)
            }

            magazineSlider(
                title: "间距",
                value: $magazineSpacing,
                range: 0...24,
                valueText: "\(Int(magazineSpacing))pt",
                identifier: "gallery.magazineSpacing"
            )

            magazineSlider(
                title: "圆角",
                value: $magazineCornerRadius,
                range: 0...32,
                valueText: "\(Int(magazineCornerRadius))pt",
                identifier: "gallery.magazineCornerRadius"
            )
        }
        .padding(.horizontal, 21)
        .padding(.vertical, 17)
        .frame(maxWidth: .infinity)
        .background(
            AppColor.surfacePrimary,
            in: RoundedRectangle(cornerRadius: AppRadius.lg, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: AppRadius.lg, style: .continuous)
                .stroke(AppColor.divider, lineWidth: 1)
        }
    }

    private func magazineSlider(
        title: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        valueText: String,
        identifier: String
    ) -> some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                Text(title)
                    .font(.system(size: 15, weight: .regular))
                    .foregroundStyle(AppColor.textPrimary)

                Spacer(minLength: 0)

                Text(valueText)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(AppColor.textSecondary)
                    .monospacedDigit()
            }

            Slider(value: value, in: range, step: 1)
                .tint(AppColor.brandPrimary)
                .accessibilityLabel(title)
                .accessibilityValue(valueText)
                .accessibilityIdentifier(identifier)
        }
    }

    private var densityCard: some View {
        VStack(spacing: 0) {
            HStack(spacing: 7) {
                Text("浏览")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(AppColor.textPrimary)

                Text("双指缩放照片大小")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(AppColor.textSecondary)

                Spacer(minLength: 0)
            }
            .padding(.top, 28)

            HStack(spacing: 56) {
                ForEach(GalleryDensity.allCases) { option in
                    densityOption(option)
                }
            }
            .padding(.top, 26)

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20)
        .frame(maxWidth: .infinity)
        .frame(height: 190)
        .background(
            AppColor.surfacePrimary,
            in: RoundedRectangle(cornerRadius: AppRadius.lg, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: AppRadius.lg, style: .continuous)
                .stroke(AppColor.divider, lineWidth: 1)
        }
    }

    private var privacyCard: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                settingsIcon("faceid")

                Text("面容解锁")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(AppColor.textPrimary)

                Spacer(minLength: 0)

                Toggle(
                    "面容解锁",
                    isOn: Binding(
                        get: { lock.isEnabled },
                        set: { lock.setEnabled($0) }
                    )
                )
                .labelsHidden()
                .tint(AppColor.brandPrimary)
                .fixedSize()
                .accessibilityIdentifier("settings.faceID")
            }
            .frame(height: 60)

            HStack(spacing: 10) {
                settingsIcon("clock")

                Text("免验证时长")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(AppColor.textPrimary)

                Spacer(minLength: 0)

                Menu {
                    ForEach(lock.graceOptions, id: \.self) { minutes in
                        Button("\(minutes) 分钟") {
                            lock.setGraceMinutes(minutes)
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text("\(lock.graceMinutes) 分钟")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(AppColor.textSecondary)
                            .monospacedDigit()

                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .regular))
                            .foregroundStyle(AppColor.textTertiary)
                    }
                }
                .accessibilityIdentifier("settings.faceIDGrace")
            }
            .frame(height: 60)

            if !lock.isEnabled {
                Text("开启面容解锁后生效")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(AppColor.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.bottom, 8)
            }

            if let error = lock.errorMessage {
                Text(error)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(AppColor.delete)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 6)
            }
        }
        .padding(.horizontal, 21)
        .padding(.vertical, 17)
        .frame(maxWidth: .infinity)
        .background(
            AppColor.surfacePrimary,
            in: RoundedRectangle(cornerRadius: AppRadius.lg, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: AppRadius.lg, style: .continuous)
                .stroke(AppColor.divider, lineWidth: 1)
        }
    }

    private var buildInfoCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("版本 \(appVersion)")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(AppColor.textPrimary)

            Text("commit \(gitCommitHash)")
                .font(.system(size: 12, weight: .medium, design: .monospaced))
                .foregroundStyle(AppColor.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .background(
            AppColor.surfacePrimary,
            in: RoundedRectangle(cornerRadius: AppRadius.lg, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: AppRadius.lg, style: .continuous)
                .stroke(AppColor.divider, lineWidth: 1)
        }
        .accessibilityIdentifier("app.buildInfo")
    }

    private var appVersion: String {
        let version = Bundle.main.object(
            forInfoDictionaryKey: "CFBundleShortVersionString"
        ) as? String ?? "?"
        let build = Bundle.main.object(
            forInfoDictionaryKey: "CFBundleVersion"
        ) as? String ?? "?"
        return "\(version) (\(build))"
    }

    private var gitCommitHash: String {
        Bundle.main.object(forInfoDictionaryKey: "GitCommitHash") as? String ?? "dev"
    }

    private func densityOption(_ option: GalleryDensity) -> some View {
        let isSelected = density == option

        return Button {
            withAnimation(.easeInOut(duration: AppDuration.selection)) {
                densityRawValue = option.rawValue
            }
            Haptics.light()
        } label: {
            VStack(spacing: 10) {
                Image(systemName: option.systemImage)
                    .font(.system(size: 19, weight: .regular))
                    .foregroundStyle(
                        isSelected ? AppColor.brandPrimary : AppColor.textSecondary
                    )
                    .frame(width: 60, height: 60)
                    .background(
                        isSelected ? AppColor.brandSoft : AppColor.surfaceSecondary,
                        in: Circle()
                    )

                Text(option.title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(AppColor.textSecondary)
            }
            .frame(width: 60)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(option.title)排列")
        .accessibilityValue(isSelected ? "已选择" : "未选择")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

enum GalleryFilter: String, CaseIterable, Identifiable {
    case all
    case images
    case videos
    case markedImages

    var id: Self { self }

    var title: String {
        switch self {
        case .all: "全部媒体"
        case .images: "只看图片"
        case .videos: "只看视频"
        case .markedImages: "只看已标记删除的图片"
        }
    }

    /// Compact label for the photo page's "更多" panel, where the row has to
    /// stay narrow enough to read as a small popover.
    var menuTitle: String {
        switch self {
        case .all: "全部媒体"
        case .images: "只看图片"
        case .videos: "只看视频"
        case .markedImages: "只看已标记"
        }
    }

    var emptyTitle: String {
        switch self {
        case .all: "这里还没有照片或视频"
        case .images: "没有图片"
        case .videos: "没有视频"
        case .markedImages: "没有已标记删除的图片"
        }
    }

    var emptyDescription: String {
        switch self {
        case .markedImages:
            "在清理页标记要删除的图片后，会显示在这里。"
        default:
            "选择一个包含图片或视频的本地文件夹。"
        }
    }

    var systemImage: String {
        switch self {
        case .all: "photo.on.rectangle.angled"
        case .images: "photo"
        case .videos: "video"
        case .markedImages: "trash"
        }
    }
}

enum GalleryLayoutKeys {
    static let tileSpacing = "gallery.tileSpacing"
}

private enum GalleryDensity: String, CaseIterable, Identifiable {
    case compact
    case standard
    case immersive

    var id: Self { self }

    init?(columnCount: Int) {
        switch columnCount {
        case 3: self = .compact
        case 2: self = .standard
        case 1: self = .immersive
        default: return nil
        }
    }

    var columnCount: Int {
        switch self {
        case .compact: 3
        case .standard: 2
        case .immersive: 1
        }
    }

    var spacing: CGFloat { 0 }

    var title: String {
        switch self {
        case .compact: "紧凑"
        case .standard: "标准"
        case .immersive: "沉浸"
        }
    }

    var systemImage: String {
        switch self {
        case .compact: "square.grid.3x3"
        case .standard: "rectangle.grid.2x2"
        case .immersive: "rectangle.grid.1x2"
        }
    }

    var accessibilityValue: String {
        switch self {
        case .compact: "三列紧凑网格"
        case .standard: "两列标准网格"
        case .immersive: "单列大图"
        }
    }

    func advanced(by direction: Int) -> Self {
        let values = Self.allCases
        guard let index = values.firstIndex(of: self) else {
            return .standard
        }
        let nextIndex = min(max(index + direction, 0), values.count - 1)
        return values[nextIndex]
    }
}

private struct GalleryZoomStatus: View {
    let dateRange: String
    let density: GalleryDensity

    var body: some View {
        HStack(spacing: AppSpacing.x2) {
            Text(dateRange)
                .font(AppType.caption)
                .foregroundStyle(AppColor.textPrimary)
                .lineLimit(1)

            Rectangle()
                .fill(AppColor.divider)
                .frame(width: 1, height: AppSpacing.x3)

            Image(systemName: density.systemImage)
                .font(AppType.micro)
                .foregroundStyle(AppColor.textSecondary)
                .contentTransition(.symbolEffect(.replace))
        }
        .padding(.horizontal, AppSpacing.x3)
        .padding(.vertical, AppSpacing.x2)
        .glassEffect(.regular, in: Capsule())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(dateRange)，\(density.accessibilityValue)")
        .accessibilityIdentifier("gallery.zoomStatus")
    }
}

private struct GalleryDaySection: Identifiable {
    let id: String
    let day: Date?
    var items: [MediaItem]

    var title: String {
        guard let day else { return "日期未知" }
        let date = day.formatted(
            .dateTime
                .month(.abbreviated)
                .day()
                .locale(Locale(identifier: "zh_CN"))
        )
        let weekday = day.formatted(
            .dateTime
                .weekday(.abbreviated)
                .locale(Locale(identifier: "zh_CN"))
        )
        return "\(date) \(weekday)"
    }
}

private enum GalleryCoordinateSpace {
    static let viewport = "gallery.viewport"
}

private struct GalleryPinchAnchor {
    let sectionIndex: Int
    let itemIndex: Int
    let unitPoint: CGPoint
    let viewportPoint: CGPoint
    let contentOffsetFromModel: CGPoint
    let startColumnCount: Int
    let baseTileWidth: CGFloat
    let containerWidth: CGFloat
    let model: GalleryPinchLayoutModel
}

@MainActor
final class GalleryTileFrameStore {
    /// viewport 坐标，捏合定位用。
    var frames: [MediaItem.ID: CGRect] = [:]
    /// window 坐标，共享元素转场（打开/关闭）用。
    var globalFrames: [MediaItem.ID: CGRect] = [:]
    /// 当前网格布局快照，可为尚未实体化的 tile 计算 window frame。
    var layout: GalleryLayoutSnapshot?

    func frame(for itemID: MediaItem.ID) -> CGRect? {
        globalFrames[itemID] ?? layout?.frame(for: itemID)
    }

    func removeAll() {
        frames.removeAll()
        globalFrames.removeAll()
        layout = nil
    }
}

struct GalleryLayoutSnapshot {
    let sections: [[MediaItem]]
    let showsSections: Bool
    let tileWidth: CGFloat
    let columnCount: Int
    let spacing: CGFloat
    let containerWidth: CGFloat
    let contentOffsetY: CGFloat
    let origin: CGPoint

    func withContentOffsetY(_ offsetY: CGFloat) -> GalleryLayoutSnapshot {
        GalleryLayoutSnapshot(
            sections: sections,
            showsSections: showsSections,
            tileWidth: tileWidth,
            columnCount: columnCount,
            spacing: spacing,
            containerWidth: containerWidth,
            contentOffsetY: offsetY,
            origin: origin
        )
    }

    func frame(for itemID: MediaItem.ID) -> CGRect? {
        let ratios = sections.map { $0.map(\.galleryAspectRatio) }
        let model = GalleryPinchLayoutModel(
            sectionRatios: ratios,
            showsSections: showsSections,
            spacing: spacing,
            containerWidth: containerWidth
        )
        for (sectionIndex, items) in sections.enumerated() {
            guard let itemIndex = items.firstIndex(where: { $0.id == itemID }) else {
                continue
            }
            guard let frame = model.frame(
                sectionIndex: sectionIndex,
                itemIndex: itemIndex,
                tileWidth: tileWidth,
                columnCount: columnCount
            ) else { return nil }
            return frame.offsetBy(
                dx: origin.x,
                dy: origin.y + 62 - contentOffsetY
            )
        }
        return nil
    }
}

/// Installs a UIKit pinch recognizer on the window so the gallery pinch can be
/// started any number of times.
///
/// SwiftUI's `MagnifyGesture` bound to the gallery `ScrollView` only reported
/// its first gesture: once a pinch had settled into a new column count the
/// recognizer never delivered another `onChanged`, so a second pinch did
/// nothing. A UIKit recognizer resets reliably and can be re-used.
/// Enables the native status-bar tap-to-scroll-to-top behavior.
///
/// SwiftUI does not expose `UIScrollView.scrollsToTop`. When several scroll
/// views coexist, UIKit also disables the gesture unless exactly one opts in.
private struct GalleryScrollToTopEnabler: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        for delay in [0.0, 0.1, 0.4, 0.8, 1.5, 3.0] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                enable(in: uiView)
            }
        }
    }

    private func enable(in host: UIView) {
        guard let window = host.window else { return }

        var scrollViews: [UIScrollView] = []
        func collect(_ view: UIView) {
            if let scrollView = view as? UIScrollView {
                scrollViews.append(scrollView)
            }
            for subview in view.subviews {
                collect(subview)
            }
        }
        collect(window)

        let identified = scrollViews.first {
            $0.accessibilityIdentifier == "gallery.scroll"
        }
        let target = identified ?? scrollViews
            .filter {
                $0.bounds.height > 0
                    && $0.contentSize.height > $0.bounds.height + 1
            }
            .max {
                $0.bounds.width * $0.bounds.height
                    < $1.bounds.width * $1.bounds.height
            }
        guard let target else { return }

        for scrollView in scrollViews {
            scrollView.scrollsToTop = scrollView === target
        }
    }
}

private struct GalleryPinchInstaller: UIViewRepresentable {
    let isEnabled: Bool
    let onBegan: (CGPoint, CGSize) -> Void
    let onChanged: (CGFloat) -> Void
    let onEnded: (CGFloat, CGFloat) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(
            isEnabled: isEnabled,
            onBegan: onBegan,
            onChanged: onChanged,
            onEnded: onEnded
        )
    }

    func makeUIView(context: Context) -> WindowTrackingView {
        let view = WindowTrackingView()
        view.isUserInteractionEnabled = false
        view.onWindowChange = { [weak coordinator = context.coordinator] window in
            coordinator?.attach(to: window)
        }
        return view
    }

    func updateUIView(_ uiView: WindowTrackingView, context: Context) {
        context.coordinator.update(
            isEnabled: isEnabled,
            onBegan: onBegan,
            onChanged: onChanged,
            onEnded: onEnded
        )
        context.coordinator.attach(to: uiView.window)
    }

    static func dismantleUIView(
        _ uiView: WindowTrackingView,
        coordinator: Coordinator
    ) {
        uiView.onWindowChange = nil
        coordinator.detach()
    }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        private weak var window: UIWindow?
        private var recognizer: UIPinchGestureRecognizer?
        private var isEnabled: Bool
        private var onBegan: (CGPoint, CGSize) -> Void
        private var onChanged: (CGFloat) -> Void
        private var onEnded: (CGFloat, CGFloat) -> Void

        init(
            isEnabled: Bool,
            onBegan: @escaping (CGPoint, CGSize) -> Void,
            onChanged: @escaping (CGFloat) -> Void,
            onEnded: @escaping (CGFloat, CGFloat) -> Void
        ) {
            self.isEnabled = isEnabled
            self.onBegan = onBegan
            self.onChanged = onChanged
            self.onEnded = onEnded
        }

        func update(
            isEnabled: Bool,
            onBegan: @escaping (CGPoint, CGSize) -> Void,
            onChanged: @escaping (CGFloat) -> Void,
            onEnded: @escaping (CGFloat, CGFloat) -> Void
        ) {
            self.isEnabled = isEnabled
            self.onBegan = onBegan
            self.onChanged = onChanged
            self.onEnded = onEnded
            recognizer?.isEnabled = isEnabled
        }

        func attach(to window: UIWindow?) {
            guard self.window !== window || recognizer == nil else {
                recognizer?.isEnabled = isEnabled
                return
            }

            detach()
            guard let window else { return }

            let recognizer = UIPinchGestureRecognizer(
                target: self,
                action: #selector(handlePinch)
            )
            // A two-finger pinch must not also activate the tile button.
            recognizer.cancelsTouchesInView = true
            recognizer.delaysTouchesBegan = false
            recognizer.delaysTouchesEnded = true
            recognizer.delegate = self
            recognizer.isEnabled = isEnabled
            window.addGestureRecognizer(recognizer)

            self.window = window
            self.recognizer = recognizer
        }

        func detach() {
            if let recognizer {
                recognizer.view?.removeGestureRecognizer(recognizer)
            }
            recognizer = nil
            window = nil
        }

        func gestureRecognizerShouldBegin(
            _ gestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            // Never zoom the gallery that is covered by a sheet.
            guard isEnabled else { return false }
            return window?.rootViewController?.presentedViewController == nil
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer:
                UIGestureRecognizer
        ) -> Bool {
            true
        }

        @objc
        private func handlePinch(_ recognizer: UIPinchGestureRecognizer) {
            guard isEnabled else { return }

            switch recognizer.state {
            case .began:
                guard let rootView = recognizer.view else { return }
                let window = (rootView as? UIWindow) ?? rootView.window
                guard let window else { return }
                let windowPoint = recognizer.location(in: window)
                if let gallery = Self.galleryScrollView(
                    at: recognizer.location(in: rootView),
                    in: rootView
                ) {
                    let contentPoint = gallery.convert(windowPoint, from: window)
                    let viewportPoint = CGPoint(
                        x: contentPoint.x - gallery.contentOffset.x,
                        y: contentPoint.y - gallery.contentOffset.y
                    )
                    onBegan(viewportPoint, gallery.bounds.size)
                } else {
                    // The gallery is edge-to-edge, so window coordinates are
                    // the viewport coordinates when no scroll view is found.
                    onBegan(windowPoint, window.bounds.size)
                }
            case .changed:
                onChanged(recognizer.scale)
            case .ended:
                onEnded(recognizer.scale, recognizer.velocity)
            case .cancelled, .failed:
                onEnded(recognizer.scale, 0)
            default:
                break
            }
        }

        /// The gallery is the full-screen scroll view under the pinch.
        private static func galleryScrollView(
            at point: CGPoint,
            in rootView: UIView
        ) -> UIScrollView? {
            var best: UIScrollView?

            func visit(_ view: UIView) {
                if let scrollView = view as? UIScrollView {
                    let localPoint = scrollView.convert(point, from: rootView)
                    let viewport = scrollView.bounds
                    if viewport.contains(localPoint) {
                        let area = viewport.width * viewport.height
                        if area > (best.map { $0.bounds.width * $0.bounds.height } ?? 0) {
                            best = scrollView
                        }
                    }
                }
                for subview in view.subviews {
                    visit(subview)
                }
            }

            visit(rootView)
            return best
        }
    }
}

private final class WindowTrackingView: UIView {
    var onWindowChange: ((UIWindow?) -> Void)?

    override func didMoveToWindow() {
        super.didMoveToWindow()
        onWindowChange?(window)
    }
}

private struct GalleryMasonryGrid: View {
    let items: [MediaItem]
    let markedIDs: Set<String>
    let activeAutoplayVideoID: String?
    let featuredEvery: Int?
    let showsVideoBadge: Bool
    let cornerRadius: CGFloat
    let columnCount: Int
    /// `nil` uses the exact resting width for `columnCount`.
    let tileWidth: CGFloat?
    let spacing: CGFloat
    let horizontalOffset: CGFloat
    let hiddenItemID: MediaItem.ID?
    let onPreview: (MediaItem, UIImage?, CGRect) -> Void
    let onVisibilityChange: (MediaItem.ID, Bool) -> Void
    let onVideoVisibilityChange: (String, Bool) -> Void
    let onVideoPlaybackEnded: (String) -> Void
    let onTileFrameChange: (MediaItem.ID, CGRect) -> Void
    let onGlobalTileFrameChange: (MediaItem.ID, CGRect) -> Void

    private var aspectRatios: [CGFloat] {
        items.enumerated().map { index, item in
            if let featuredEvery, featuredEvery > 0,
               index % featuredEvery == 0 {
                return 0.8
            }
            return item.galleryAspectRatio
        }
    }

    var body: some View {
        GalleryMasonryLayout(
            aspectRatios: aspectRatios,
            columnCount: columnCount,
            tileWidth: tileWidth,
            spacing: spacing,
            horizontalOffset: horizontalOffset
        ) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                GalleryTile(
                    item: item,
                    aspectRatio: aspectRatios[index],
                    showsVideoBadge: showsVideoBadge,
                    cornerRadius: cornerRadius,
                    isMarked: markedIDs.contains(item.id),
                    isAutoplaying: activeAutoplayVideoID == item.id,
                    onPreview: { image, frame in
                        onPreview(item, image, frame)
                    },
                    onVisibilityChange: { isVisible in
                        onVisibilityChange(item.id, isVisible)
                    },
                    onVideoVisibilityChange: { isVisible in
                        onVideoVisibilityChange(item.id, isVisible)
                    },
                    onVideoPlaybackEnded: { onVideoPlaybackEnded(item.id) },
                    onFrameChange: { frame in
                        onTileFrameChange(item.id, frame)
                    },
                    onGlobalFrameChange: { frame in
                        onGlobalTileFrameChange(item.id, frame)
                    }
                )
                .opacity(item.id == hiddenItemID ? 0 : 1)
            }
        }
    }
}

private struct GalleryTile: View {
    let item: MediaItem
    let aspectRatio: CGFloat
    let showsVideoBadge: Bool
    let cornerRadius: CGFloat
    let isMarked: Bool
    let isAutoplaying: Bool
    let onPreview: (UIImage?, CGRect) -> Void
    let onVisibilityChange: (Bool) -> Void
    let onVideoVisibilityChange: (Bool) -> Void
    let onVideoPlaybackEnded: () -> Void
    let onFrameChange: (CGRect) -> Void
    let onGlobalFrameChange: (CGRect) -> Void

    @State private var image: UIImage?
    @State private var failed = false
    /// The tile's rect in window space, captured for the shared-element flight.
    @State private var tapFrameBox = FrameBox()

    init(
        item: MediaItem,
        aspectRatio: CGFloat,
        showsVideoBadge: Bool,
        cornerRadius: CGFloat,
        isMarked: Bool,
        isAutoplaying: Bool,
        onPreview: @escaping (UIImage?, CGRect) -> Void,
        onVisibilityChange: @escaping (Bool) -> Void,
        onVideoVisibilityChange: @escaping (Bool) -> Void,
        onVideoPlaybackEnded: @escaping () -> Void,
        onFrameChange: @escaping (CGRect) -> Void,
        onGlobalFrameChange: @escaping (CGRect) -> Void
    ) {
        self.item = item
        self.aspectRatio = aspectRatio
        self.showsVideoBadge = showsVideoBadge
        self.cornerRadius = cornerRadius
        self.isMarked = isMarked
        self.isAutoplaying = isAutoplaying
        self.onPreview = onPreview
        self.onVisibilityChange = onVisibilityChange
        self.onVideoVisibilityChange = onVideoVisibilityChange
        self.onVideoPlaybackEnded = onVideoPlaybackEnded
        self.onFrameChange = onFrameChange
        self.onGlobalFrameChange = onGlobalFrameChange
        _image = State(
            initialValue: ThumbnailProvider.shared.cachedImage(for: item)
        )
    }

    var body: some View {
        Button {
            onPreview(image, tapFrameBox.frame)
        } label: {
            Color.clear
                .aspectRatio(aspectRatio, contentMode: .fit)
                .frame(maxWidth: .infinity)
                .overlay {
                    ZStack {
                        AppColor.surfaceSecondary

                        if let image {
                            Image(uiImage: image)
                                .resizable()
                                .scaledToFill()
                                .frame(
                                    maxWidth: .infinity,
                                    maxHeight: .infinity
                                )
                        } else if failed {
                            Image(systemName: item.kind.systemImage)
                                .font(.system(size: 24, weight: .light))
                                .foregroundStyle(AppColor.textSecondary)
                        } else {
                            ProgressView()
                                .tint(AppColor.brandText)
                        }

                        if item.kind == .video, isAutoplaying {
                            GalleryAutoplayVideo(
                                url: item.url,
                                onPlaybackEnded: onVideoPlaybackEnded
                            )
                        }
                    }
                    .clipped()
                }
                .clipShape(
                    RoundedRectangle(
                        cornerRadius: cornerRadius,
                        style: .continuous
                    )
                )
            .overlay(alignment: .topLeading) {
                if isMarked {
                    Image(systemName: "trash.fill")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(AppColor.onDelete)
                        .frame(width: 27, height: 27)
                        .background(AppColor.delete, in: Circle())
                        .padding(AppSpacing.x2)
                }
            }
            .overlay(alignment: .topTrailing) {
                if showsVideoBadge, item.kind == .video {
                    Image(systemName: "play.fill")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 26, height: 26)
                        .background(.black.opacity(0.35), in: Circle())
                        .padding(AppSpacing.x2)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onGeometryChange(for: CGRect.self) { proxy in
            proxy.frame(in: .named(GalleryCoordinateSpace.viewport))
        } action: { frame in
            onFrameChange(frame)
        }
        .onGeometryChange(for: CGRect.self) { proxy in
            proxy.frame(in: .global)
        } action: { frame in
            tapFrameBox.frame = frame
            onGlobalFrameChange(frame)
        }
        .accessibilityLabel(accessibilityLabel)
        .accessibilityHint("轻点全屏查看")
        .onScrollVisibilityChange(threshold: 0.2) { isVisible in
            onVisibilityChange(isVisible)
            if item.kind == .video {
                onVideoVisibilityChange(isVisible)
            }
        }
        .task(id: item.thumbnailCacheKey) {
            failed = false

            let loadedImage = await ThumbnailProvider.shared.image(for: item)

            guard !Task.isCancelled else { return }

            if let loadedImage {
                image = loadedImage
            }
            failed = loadedImage == nil
        }
    }

    private var accessibilityLabel: String {
        var label = "\(item.name)，\(item.kind.label)"
        if isMarked {
            label += "，已标记删除"
        }
        return label
    }

}

/// Drives the one-at-a-time autoplay in the photo grid.
///
/// Videos that stay on screen join a first-in, first-out queue: a lone visible
/// video plays right away, and when several are visible the first one plays and
/// each following video starts as soon as the previous one finishes. Scrolling
/// a long way off a finished video makes it eligible again, and mirroring the
/// video list (newest first / oldest first) lets everything replay.
@MainActor
@Observable
final class GalleryVideoPlayback {
    private(set) var activeVideoID: String?

    private var orderedVideoIDs: [String] = []
    private var completedVideoIDs: Set<String> = []
    private var visibleVideoIDs: Set<String> = []
    /// Videos awaiting their turn, in the order they appeared on screen.
    private var pendingVideoIDs: [String] = []
    /// Videos that just finished and were taken off screen to replay.
    private var replayVideoIDs: Set<String> = []
    private var isPlaybackEnabled = true

    func setOrder(_ videoIDs: [String]) {
        guard orderedVideoIDs != videoIDs else { return }

        orderedVideoIDs = videoIDs
        let allowedIDs = Set(videoIDs)
        completedVideoIDs.formIntersection(allowedIDs)
        visibleVideoIDs.formIntersection(allowedIDs)
        pendingVideoIDs.removeAll { !allowedIDs.contains($0) }
        replayVideoIDs.formIntersection(allowedIDs)

        if let activeVideoID, !allowedIDs.contains(activeVideoID) {
            self.activeVideoID = nil
        }
        advanceIfNeeded()
    }

    func setVisibility(_ videoID: String, _ isVisible: Bool) {
        guard isPlaybackEnabled else {
            // Keep tracking what is on screen while paused (backgrounded or
            // previewing), so resuming continues with the first unplayed one.
            if isVisible {
                visibleVideoIDs.insert(videoID)
            } else {
                visibleVideoIDs.remove(videoID)
                if replayVideoIDs.remove(videoID) != nil {
                    completedVideoIDs.remove(videoID)
                }
            }
            return
        }

        if isVisible {
            visibleVideoIDs.insert(videoID)
            if orderedVideoIDs.contains(videoID),
               !pendingVideoIDs.contains(videoID),
               !completedVideoIDs.contains(videoID) {
                pendingVideoIDs.append(videoID)
            }
        } else {
            visibleVideoIDs.remove(videoID)
            if activeVideoID == videoID {
                // Scrolled away mid-playback: pause it and let the next
                // on-screen video take over.
                activeVideoID = nil
            }
            if replayVideoIDs.contains(videoID) {
                // Off screen again, so it may autoplay on a later visit.
                replayVideoIDs.remove(videoID)
                completedVideoIDs.remove(videoID)
            }
        }
        advanceIfNeeded()
    }

    func setPlaybackEnabled(_ isEnabled: Bool) {
        guard isPlaybackEnabled != isEnabled else { return }

        isPlaybackEnabled = isEnabled
        activeVideoID = nil
        advanceIfNeeded()
    }

    func playbackDidEnd(_ videoID: String) {
        // Ignore late callbacks from a video that is no longer the active one.
        guard activeVideoID == videoID else { return }

        completedVideoIDs.insert(videoID)
        activeVideoID = nil

        if isPlaybackEnabled, visibleVideoIDs.contains(videoID) {
            // Keep it visible without replaying in a loop; it becomes
            // eligible again only once it really scrolls off screen (not
            // merely while playback is paused).
            replayVideoIDs.insert(videoID)
        }
        advanceIfNeeded()
    }

    /// Picks the next on-screen video that has not played yet; the queue keeps
    /// the first-visible-first order even when newer videos appear.
    private func advanceIfNeeded() {
        guard isPlaybackEnabled, activeVideoID == nil else { return }

        // A video that became visible while playback was paused (launch,
        // background, or preview) was only recorded in visibleVideoIDs.
        // Queue it now so resuming starts the first on-screen video again.
        for videoID in orderedVideoIDs
        where visibleVideoIDs.contains(videoID)
            && !pendingVideoIDs.contains(videoID)
            && !completedVideoIDs.contains(videoID) {
            pendingVideoIDs.append(videoID)
        }

        let allowedIDs = Set(orderedVideoIDs)
        pendingVideoIDs.removeAll {
            !allowedIDs.contains($0) || !visibleVideoIDs.contains($0)
        }

        while let nextVideoID = pendingVideoIDs.first {
            guard !completedVideoIDs.contains(nextVideoID) else {
                // Already played this visit; drop it from the queue.
                pendingVideoIDs.removeFirst()
                continue
            }
            activeVideoID = nextVideoID
            return
        }
    }
}

private struct GalleryAutoplayVideo: UIViewRepresentable {
    let url: URL
    let onPlaybackEnded: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onPlaybackEnded: onPlaybackEnded)
    }

    func makeUIView(context: Context) -> GalleryVideoLayerView {
        let view = GalleryVideoLayerView()
        view.isUserInteractionEnabled = false
        let item = AVPlayerItem(url: url)
        let player = AVPlayer(playerItem: item)
        player.isMuted = true
        player.volume = 0
        view.playerLayer.player = player

        let coordinator = context.coordinator
        coordinator.player = player
        coordinator.endObserver = NotificationCenter.default.addObserver(
            forName: AVPlayerItem.didPlayToEndTimeNotification,
            object: item,
            queue: .main
        ) { [weak coordinator] _ in
            coordinator?.onPlaybackEnded()
        }
        coordinator.muteObserver = NotificationCenter.default.addObserver(
            forName: .mutedPlaybackShouldReassert,
            object: nil,
            queue: .main
        ) { [weak coordinator] _ in
            coordinator?.player?.isMuted = true
            coordinator?.player?.volume = 0
        }
        player.play()
        return view
    }

    func updateUIView(_ uiView: GalleryVideoLayerView, context: Context) {
        context.coordinator.onPlaybackEnded = onPlaybackEnded
    }

    static func dismantleUIView(
        _ uiView: GalleryVideoLayerView,
        coordinator: Coordinator
    ) {
        coordinator.player?.pause()
        if let endObserver = coordinator.endObserver {
            NotificationCenter.default.removeObserver(endObserver)
        }
        if let muteObserver = coordinator.muteObserver {
            NotificationCenter.default.removeObserver(muteObserver)
        }
        uiView.playerLayer.player = nil
    }

    @MainActor
    final class Coordinator {
        var onPlaybackEnded: () -> Void
        var player: AVPlayer?
        var endObserver: NSObjectProtocol?
        var muteObserver: NSObjectProtocol?

        init(onPlaybackEnded: @escaping () -> Void) {
            self.onPlaybackEnded = onPlaybackEnded
        }
    }
}

private final class GalleryVideoLayerView: UIView {
    override class var layerClass: AnyClass {
        AVPlayerLayer.self
    }

    var playerLayer: AVPlayerLayer {
        layer as! AVPlayerLayer
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        playerLayer.videoGravity = .resizeAspectFill
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

private final class FrameBox {
    var frame: CGRect = .zero
}

private final class VisibilityBuffer {
    var ids: Set<MediaItem.ID> = []
    var seeded = false
    var flushScheduled = false
}

private final class ScrollMetrics {
    var geometry: ScrollGeometry?
}
