import AVKit
import ImageIO
import OSLog
import SwiftUI
import UIKit

struct MediaPreviewView: View {
    let items: [MediaItem]
    let initialItemID: MediaItem.ID
    /// Frame of the thumbnail that opened the preview. When present, dragging
    /// down shrinks the photo back into that thumbnail.
    var dismissTarget: CGRect?
    /// The cleanup preview is a focused single-card view; the gallery preview
    /// keeps the thumbnail rail for quick browsing.
    var showsThumbnailStrip = true
    /// Horizontal insets of the header. The gallery preview's grid starts at
    /// 16 pt, so the back button sits there too; the cleanup page's own top bar
    /// uses 24 / 20, and its preview must not jump sideways when the chrome
    /// swaps — the button has to stay in the exact spot it faded out from.
    var headerLeadingInset: CGFloat = AppSpacing.x4
    var headerTrailingInset: CGFloat = AppSpacing.x4
    /// 0 hides the viewer entirely (the hero photo is still flying), 1 shows
    /// the settled viewer. Non-gallery callers keep the default of 1.
    var presentationProgress: CGFloat = 1
    /// Drives the chrome from the opening flight itself: 0 at the tap, 1 when
    /// the hero lands. `nil` falls back to the pull-driven `chromeReveal`
    /// curve used while dismissing.
    var chromeRevealProgress: CGFloat?
    /// `false` keeps the pager (and its full-size photo) out of the hierarchy
    /// while the opening hero is still flying. A discrete flag, not a step on
    /// an animated number: SwiftUI would resolve `pagerReveal` to its final
    /// value and paint a second copy of the photo under the hero.
    var showsCanvas = true
    /// The gallery overlay paints its own backdrop and sits above the hero,
    /// so it must not carry a second translucent canvas that would wash the
    /// flying photo out.
    var drawsBackground = true
    /// Shared live-page state for the gallery transition.
    var session: PreviewSession? = nil
    /// 停稳到某一页时回调，供外层把关闭目标切到当前这张。
    var onCurrentItemIDChanged: ((MediaItem.ID) -> Void)? = nil
    /// Overlay callers route the close action back through the transition.
    var onClose: (() -> Void)? = nil
    /// Overlay callers drive the shared-element transition with the pull.
    var onPullBegan: ((MediaItem.ID) -> Void)? = nil
    var onPullChanged: ((CGFloat) -> Void)? = nil
    /// Full finger translation, so the overlay can move the photo with the
    /// hand instead of sliding it along a fixed straight line.
    var onPullOffset: ((CGSize) -> Void)? = nil
    /// The same translation, used to drag the visible pager while the pull
    /// has not shrunk it yet (an upward drag).
    var pullOffset: CGSize = .zero
    /// Where the finger first landed, so the photo can shrink around it.
    var onPullAnchor: ((CGPoint) -> Void)? = nil
    var onPullEnded: ((Bool) -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var systemColorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(AppAppearance.storageKey)
    private var appearanceRawValue = AppAppearance.defaultValue.rawValue
    @State private var selectedItemID: MediaItem.ID
    @StateObject private var coordinator: PreviewScrollCoordinator
    @StateObject private var playback: PreviewPlaybackState
    @State private var dragOffset: CGSize = .zero
    @State private var settlingScale: CGFloat?
    @State private var isDismissing = false
    @State private var isExternalPulling = false
    /// Deepest vertical pull reached during this gesture, so a downward pull
    /// followed by a sideways fling still counts as a dismiss.
    @State private var maxPullHeight: CGFloat = 0
    @State private var hidesChrome = false
    @Namespace private var controlsGlassNamespace
    @State private var chromeAutoHideTask: Task<Void, Never>?
    @State private var statusBarHiddenClaimID = UUID()

    @State private var player: AVPlayer?
    @State private var preparedItemID: MediaItem.ID?
    /// Live pager position in index units (0..count-1), not the settled page.
    @State private var pagerProgress: CGFloat = 0
    @State private var isPlaying = false
    @ObservedObject private var mute = PlaybackMuteModel.shared
    @State private var currentTime: Double = 0
    @State private var duration: Double = 0
    @State private var timeObserver: Any?
    /// Live scrub session: the thumb follows the finger, playback pauses and
    /// the floating time bubble shows until the finger lifts.
    @State private var isScrubbing = false
    @State private var scrubFraction: Double = 0
    @State private var wasPlayingBeforeScrub = false
    /// True from release until the precise seek lands. The periodic observer
    /// would otherwise report the player's pre-seek position and drag the
    /// filled progress back for a frame.
    @State private var isSeekSettling = false

    init(
        items: [MediaItem],
        initialItemID: MediaItem.ID,
        dismissTarget: CGRect? = nil,
        showsThumbnailStrip: Bool = true,
        headerLeadingInset: CGFloat = AppSpacing.x4,
        headerTrailingInset: CGFloat = AppSpacing.x4,
        presentationProgress: CGFloat = 1,
        chromeRevealProgress: CGFloat? = nil,
        showsCanvas: Bool = true,
        drawsBackground: Bool = true,
        session: PreviewSession? = nil,
        onCurrentItemIDChanged: ((MediaItem.ID) -> Void)? = nil,
        onClose: (() -> Void)? = nil,
        onPullBegan: ((MediaItem.ID) -> Void)? = nil,
        onPullChanged: ((CGFloat) -> Void)? = nil,
        onPullOffset: ((CGSize) -> Void)? = nil,
        pullOffset: CGSize = .zero,
        onPullAnchor: ((CGPoint) -> Void)? = nil,
        onPullEnded: ((Bool) -> Void)? = nil
    ) {
        self.items = items
        self.initialItemID = initialItemID
        self.dismissTarget = dismissTarget
        self.showsThumbnailStrip = showsThumbnailStrip
        self.headerLeadingInset = headerLeadingInset
        self.headerTrailingInset = headerTrailingInset
        self.presentationProgress = presentationProgress
        self.chromeRevealProgress = chromeRevealProgress
        self.showsCanvas = showsCanvas
        self.drawsBackground = drawsBackground
        self.session = session
        self.onCurrentItemIDChanged = onCurrentItemIDChanged
        self.onClose = onClose
        self.onPullBegan = onPullBegan
        self.onPullChanged = onPullChanged
        self.onPullOffset = onPullOffset
        self.pullOffset = pullOffset
        self.onPullAnchor = onPullAnchor
        self.onPullEnded = onPullEnded
        _selectedItemID = State(initialValue: initialItemID)
        let index = items.firstIndex { $0.id == initialItemID } ?? 0
        _pagerProgress = State(initialValue: CGFloat(index))
        _coordinator = StateObject(
            wrappedValue: PreviewScrollCoordinator(
                itemCount: items.count,
                initialIndex: index
            )
        )
        _playback = StateObject(
            wrappedValue: PreviewPlaybackState(activeID: initialItemID)
        )
    }

    init(
        item: MediaItem,
        dismissTarget: CGRect? = nil,
        showsThumbnailStrip: Bool = true
    ) {
        self.init(
            items: [item],
            initialItemID: item.id,
            dismissTarget: dismissTarget,
            showsThumbnailStrip: showsThumbnailStrip
        )
    }

    private let debugLog = Logger(subsystem: "com.qingpian.debug", category: "preview")

    private var currentItem: MediaItem? {
        items.first { $0.id == selectedItemID } ?? items.first
    }

    private var currentIndex: Int {
        guard let currentItem else { return 0 }
        return items.firstIndex { $0.id == currentItem.id } ?? 0
    }

    private var colorScheme: ColorScheme {
        let appearance = AppAppearance(rawValue: appearanceRawValue)
            ?? AppAppearance.defaultValue
        return appearance.colorScheme ?? systemColorScheme
    }

    var body: some View {
        ZStack {
            // The gallery overlay normally supplies the canvas, but when the
            // chrome hides we still need to paint the same canvas color so the
            // overlay's background cannot show through the status bar area.
            if drawsBackground || hidesChrome {
                previewBackgroundColor
                    .ignoresSafeArea()
                    .opacity(
                        Double(min(max(presentationProgress, 0), 1))
                            * Double(min(max(presentationProgress, 0), 1))
                    )
                    .animation(chromeAnimation, value: hidesChrome)
            }

            if let currentItem {
                PreviewPagerView(
                    items: items,
                    initialItemID: initialItemID,
                    playback: playback,
                    coordinator: coordinator,
                    onProgress: { progress in
                        coordinator.pagerDidScroll(progress: progress)
                        pagerProgress = progress
                        prefetchVideoIfNeeded()
                    },
                    onSettle: { index in
                        coordinator.pagerDidSettle(index: index)
                    },
                    onWillBeginDragging: {
                        coordinator.pagerWillBeginDragging()
                    },
                    onDidEndDragging: {
                        coordinator.pagerDidEndDragging()
                    },
                    onToggleChrome: toggleChrome,
                    onScrubBegan: beginScrub,
                    onScrubChanged: { fraction in
                        scrub(to: fraction)
                    },
                    onScrubEnded: endScrub
                )
                .ignoresSafeArea()
                .accessibilityIdentifier("mediaPreview.pager")
                .opacity(
                    showsCanvas
                        ? PreviewHeroGeometry.pagerReveal(
                            progress: presentationProgress
                        )
                        : 0
                )
                // The reveal is a hard step: without this, the enclosing
                // animation cross-fades a second full-size copy of the photo
                // under the flying hero.
                .animation(nil, value: presentationProgress)
                .scaleEffect(contentScale)
                .offset(dragOffset)
                .simultaneousGesture(dismissGesture)

                VStack(spacing: 0) {
                    previewHeader(for: currentItem)
                        .padding(.leading, headerLeadingInset)
                        .padding(.trailing, headerTrailingInset)
                        .padding(.top, 10)

                    Spacer(minLength: 0)

                    bottomChrome(for: currentItem)
                }
                .opacity(displayedChromeOpacity)
                .allowsHitTesting(!hidesChrome)
            } else {
                AppEmptyState(
                    systemImage: "exclamationmark.triangle",
                    title: "无法打开媒体",
                    message: "文件可能已被移动或删除。",
                    onDarkBackground: colorScheme == .dark
                )
            }
        }
        .background {
            // iOS 26 added swipe-anywhere pop gestures, and the zoom
            // transition has its own interactive dismissal. Both compete
            // with the horizontal thumbnail rail, so disable them here.
            PreviewPopGestureDisabler()
                .frame(width: 0, height: 0)
        }
        .toolbar(.hidden, for: .navigationBar)
        .navigationBarBackButtonHidden()
        .statusBarHidden(hidesChrome)
        .onAppear {
            coordinator.onSettled = { index in
                guard items.indices.contains(index) else { return }
                let id = items[index].id
                if selectedItemID != id {
                    var transaction = Transaction()
                    transaction.disablesAnimations = true
                    withTransaction(transaction) {
                        selectedItemID = id
                    }
                    session?.currentItemID = id
                    onCurrentItemIDChanged?(id)
                }
                playback.activeID = id
                scheduleChromeAutoHide()
            }
            playback.activeID = selectedItemID
            playback.player = player
            playback.pullOffset = pullOffset
            scheduleChromeAutoHide()
        }
        .onChange(of: pullOffset) { _, offset in
            playback.pullOffset = offset
        }
        .onChange(of: hidesChrome) { _, hidden in
            StatusBarStyleModel.shared.claimHidden(
                hidden,
                for: statusBarHiddenClaimID
            )
        }
        // Pressing volume up on a muted video unmutes the current player,
        // and the unmuted state intentionally carries over to the next video
        // in this preview session (system player behavior).
        .onReceive(
            NotificationCenter.default.publisher(
                for: .systemOutputVolumeIncreased
            )
        ) { _ in
            guard mute.isMuted else { return }
            mute.setMuted(false)
        }
        .onChange(of: mute.isMuted) {
            applyMute()
        }
        .onChange(of: selectedItemID) {
            scheduleChromeAutoHide()
            playback.activeID = selectedItemID
            session?.currentItemID = selectedItemID
            onCurrentItemIDChanged?(selectedItemID)
            Haptics.light()
        }
        .task(id: selectedItemID) {
            preparePlayer(for: currentItem)
        }
        .onDisappear {
            StatusBarStyleModel.shared.claimHidden(
                false,
                for: statusBarHiddenClaimID
            )
            chromeAutoHideTask?.cancel()
            coordinator.onSettled = nil
            playback.pullOffset = .zero
            coordinator.setPagingEnabled(true)
            teardownPlayer()
        }
    }

    private var dragProgress: CGFloat {
        min(max(dragOffset.height / PreviewDismissMath.fullTravel, 0), 1)
    }

    private var contentScale: CGFloat {
        if let settlingScale { return settlingScale }
        return 1 - 0.22 * dragProgress
    }

    /// The controls fade where they are; they never ride along with the photo.
    /// Opening uses the flight progress itself, so the chrome starts at 0 on
    /// the tap and reaches 1 exactly when the hero lands.
    private var chromeAnimation: Animation? {
        reduceMotion ? nil : .easeInOut(duration: 0.25)
    }

    private var displayedChromeOpacity: Double {
        chromeOpacity * (hidesChrome ? 0 : 1)
    }

    private func toggleChrome() {
        if hidesChrome {
            withAnimation(chromeAnimation) {
                hidesChrome = false
            }
            scheduleChromeAutoHide()
        } else {
            chromeAutoHideTask?.cancel()
            withAnimation(chromeAnimation) {
                hidesChrome = true
            }
        }
    }

    private func scheduleChromeAutoHide() {
        guard !hidesChrome else { return }
        chromeAutoHideTask?.cancel()
        chromeAutoHideTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled else { return }
            withAnimation(chromeAnimation) {
                hidesChrome = true
            }
        }
    }

    private var chromeOpacity: Double {
        let reveal = chromeRevealProgress.map {
            Double(min(max($0, 0), 1))
        } ?? PreviewHeroGeometry.chromeReveal(
            progress: presentationProgress
        )
        return Double(1 - min(dragProgress * 2.4, 1)) * reveal
    }

    private var usesExternalDismiss: Bool {
        onPullChanged != nil && onPullEnded != nil
    }

    private var dismissGesture: some Gesture {
        DragGesture(minimumDistance: 8)
            .onChanged { value in
                guard !isDismissing else { return }
                // Paging is a horizontal gesture inside the same view. Only a
                // clearly downward pull may start the dismiss drag, otherwise
                // a sideways swipe with a little vertical drift would shrink
                // and slide the pager, exposing the background on one side.
                guard
                    isExternalPulling
                        || dragOffset.height > 0
                        || PreviewDismissMath.isVerticalDrag(value.translation)
                else {
                    return
                }

                if usesExternalDismiss {
                    // The overlay owns the geometry: the photo shrinks back
                    // towards its thumbnail instead of scaling in place.
                    // Report the live page before the first pull frame so the
                    // hero cannot fall back to the initially tapped item.
                    if !isExternalPulling {
                        isExternalPulling = true
                        maxPullHeight = 0
                        // The pull owns this gesture: no paging until release.
                        coordinator.setPagingEnabled(false)
                        onPullAnchor?(value.startLocation)
                        // A fast flick followed by a downward pull can cancel
                        // the pager's deceleration, so `onSettled` may never
                        // fire for the page on screen. Read the live offset
                        // instead of trusting the last settled index.
                        let index = coordinator.liveIndex
                        if items.indices.contains(index) {
                            let id = items[index].id
                            if selectedItemID != id {
                                var transaction = Transaction()
                                transaction.disablesAnimations = true
                                withTransaction(transaction) {
                                    selectedItemID = id
                                }
                            }
                            session?.currentItemID = id
                            onPullBegan?(id)
                        } else {
                            session?.currentItemID = selectedItemID
                            onPullBegan?(selectedItemID)
                        }
                    }
                    maxPullHeight = max(maxPullHeight, value.translation.height)
                    onPullOffset?(value.translation)
                    onPullChanged?(
                        min(
                            max(
                                value.translation.height
                                    / PreviewDismissMath.fullTravel,
                                0
                            ),
                            1
                        )
                    )
                    return
                }

                dragOffset = CGSize(
                    width: value.translation.width,
                    height: max(0, value.translation.height)
                )
            }
            .onEnded { value in
                guard !isDismissing else { return }
                // A pull that went past the threshold counts even if the
                // finger finished on a sideways fling.
                let shouldDismiss = maxPullHeight
                    > PreviewDismissMath.dismissDistance
                    || PreviewDismissMath.shouldDismiss(
                        translation: value.translation,
                        predictedEnd: value.predictedEndTranslation
                    )
                maxPullHeight = 0

                if usesExternalDismiss {
                    isExternalPulling = false
                    coordinator.setPagingEnabled(true)
                    onPullEnded?(shouldDismiss)
                    return
                }

                if shouldDismiss {
                    if dismissTarget == nil {
                        // Pages opened inside the app's navigation stack use
                        // the same close path as the top-left back button.
                        closePreview()
                    } else {
                        shrinkBackIntoTarget()
                    }
                } else {
                    withAnimation(
                        .spring(response: 0.32, dampingFraction: 0.86)
                    ) {
                        dragOffset = .zero
                    }
                }
            }
    }

    private func closePreview() {
        if let onClose {
            onClose()
        } else {
            dismiss()
        }
    }

    private func shrinkBackIntoTarget() {
        isDismissing = true
        let screen = PreviewGeometry.screenBounds
        let target = dismissTarget ?? CGRect(
            x: screen.midX,
            y: screen.maxY,
            width: 1,
            height: 1
        )

        withAnimation(.easeOut(duration: 0.26)) {
            dragOffset = CGSize(
                width: target.midX - screen.midX,
                height: target.midY - screen.midY
            )
            settlingScale = 0.12
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.24) {
            dismiss()
        }
    }

    // MARK: - Bottom chrome

    private var previewBackgroundColor: Color {
        colorScheme == .dark ? .black : .white
    }

    private var chromeForegroundColor: Color {
        colorScheme == .dark ? .white : .black
    }

    private func bottomChrome(for item: MediaItem) -> some View {
        bottomControls(for: item)
            .padding(.top, 12)
            .padding(.bottom, 12)
            .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private func bottomControls(for item: MediaItem) -> some View {
        VStack(spacing: 14) {
            if let videoIndex = videoControlsIndex {
                // Ride the pager relative to the video's own page, so the bar
                // slides in together with the video instead of waiting for the
                // settle callback (and leaves with it the same way).
                let drift = pagerProgress - CGFloat(videoIndex)
                videoControls
                    .padding(.horizontal, AppSpacing.x4)
                    .offset(x: -drift * PreviewGeometry.screenBounds.width)
                    .opacity(max(0, 1 - abs(drift)))
            }

            if showsThumbnailStrip {
                // The rail stays full-bleed so the neighbouring thumbnails
                // run off the screen edge instead of being cut 16pt inside
                // it, which reads as a broken photo.
                thumbnailStrip
            }
        }
    }

    /// Page whose video controls belong on screen. Uses the pages adjacent to
    /// the live scroll position, so the bar exists while the video page is
    /// still sliding in — not only after `selectedItemID` catches up.
    private var videoControlsIndex: Int? {
        let lower = Int(pagerProgress.rounded(.down))
        let upper = Int(pagerProgress.rounded(.up))
        return [lower, upper]
            .filter { items.indices.contains($0) && items[$0].kind == .video }
            .min {
                abs(CGFloat($0) - pagerProgress) < abs(CGFloat($1) - pagerProgress)
            }
    }

    /// Starts decoding a video the moment it becomes the live page, so the
    /// first frame is ready before the swipe settles.
    private func prefetchVideoIfNeeded() {
        guard player == nil else { return }
        let index = coordinator.liveIndex
        guard items.indices.contains(index) else { return }
        let item = items[index]
        guard item.kind == .video else { return }
        preparePlayer(for: item)
    }

    private var videoControls: some View {
        GlassEffectContainer(spacing: 0) {
            controlsBody
        }
    }

    private var controlsBody: some View {
        VStack(spacing: isScrubbing ? 8 : 0) {
            if isScrubbing {
                HStack(spacing: 8) {
                    Text(scrubElapsedText)
                    Spacer(minLength: 0)
                    Text(scrubRemainingText)
                }
                .font(.system(size: 11, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(chromeForegroundColor)
                // Match the inset progress bar below so both times sit on
                // its exact leading/trailing edges while scrubbing.
                .padding(.horizontal, 16)
                // The Spacer makes the row horizontally flexible; without
                // this the row also stretches vertically and steals the
                // capsule's spare height, pushing the track to the bottom.
                .fixedSize(horizontal: false, vertical: true)
                // Fade in with the capsule, but disappear instantly on
                // release: a fading row lingers inside the shrinking capsule
                // and reads as a ghost over the buttons.
                .transition(
                    .asymmetric(insertion: .opacity, removal: .identity)
                )
            }

            // The buttons stay in the hierarchy and collapse to zero width,
            // so the progress bar keeps its identity and stretches in place
            // instead of reading as a second, different bar.
            HStack(spacing: isScrubbing ? 0 : 12) {
                playButton
                    // Collapse height too, otherwise the 36 pt button keeps
                    // the row tall and leaves phantom space around the bar.
                    .frame(
                        width: isScrubbing ? 0 : 36,
                        height: isScrubbing ? 0 : 36
                    )
                    // Clip the 36 pt icon to its animating frame, otherwise
                    // it spills out of the collapsed slot for a frame while
                    // the button grows back after a scrub.
                    .clipped()
                    .opacity(isScrubbing ? 0 : 1)

                progressBar
                    .padding(.horizontal, isScrubbing ? 16 : 0)

                muteButton
                    .frame(
                        width: isScrubbing ? 0 : 36,
                        height: isScrubbing ? 0 : 36
                    )
                    // Clip the 36 pt icon to its animating frame, otherwise
                    // it spills out of the collapsed slot for a frame while
                    // the button grows back after a scrub.
                    .clipped()
                    .opacity(isScrubbing ? 0 : 1)
            }
        }
        .padding(.horizontal, 12)
        // Time row and bar read as one block, centered in the capsule.
        .frame(height: isScrubbing ? 78 : 52)
        // Not interactive: the capsule itself is not a button, and the
        // built-in press highlight/scale reads as a glow trail while the
        // capsule is resizing around the dragging finger.
        .appGlass(in: Capsule(), interactive: false)
        .glassEffectID("preview.videoControls", in: controlsGlassNamespace)
        .animation(controlsMorphAnimation, value: isScrubbing)
        .accessibilityIdentifier("preview.videoControls")
    }

    private var playButton: some View {
        Button(action: togglePlayback) {
            Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(chromeForegroundColor)
                .frame(width: 36, height: 36)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isPlaying ? "暂停视频" : "播放视频")
    }

    private var muteButton: some View {
        Button(action: toggleMute) {
            Image(
                systemName: mute.isMuted
                    ? "speaker.slash.fill"
                    : "speaker.wave.2.fill"
            )
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(chromeForegroundColor)
            .frame(width: 36, height: 36)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(mute.isMuted ? "打开声音" : "静音")
    }

    private var progressBar: some View {
        GeometryReader { proxy in
            let width = max(proxy.size.width, 1)
            let fraction = progressFraction
            let trackHeight: CGFloat = isScrubbing ? 12 : 8
            let progressX = width * CGFloat(fraction)
            // Keep a 44 pt touch target around the thin track, the way the
            // system player does, so the bar is easy to grab without making
            // the visual track heavier.
            // While scrubbing the finger is already down and owns the
            // gesture, so the frame can hug the track; the 44 pt target only
            // matters for starting the drag from the resting state.
            let hitHeight: CGFloat = isScrubbing ? trackHeight : 44

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(chromeForegroundColor.opacity(0.28))
                    .frame(height: trackHeight)

                Capsule()
                    .fill(chromeForegroundColor)
                    .frame(
                        width: max(trackHeight, progressX),
                        height: trackHeight
                    )
            }
            .frame(width: width, height: hitHeight)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        if !isScrubbing { beginScrub() }
                        scrub(to: value.location.x / width)
                    }
                    .onEnded { _ in
                        endScrub()
                    }
            )
        }
        // Hug the track while scrubbing so the time row + track group is the
        // thing that gets centered (the 44 pt hit area only matters before
        // the drag starts).
        .frame(height: isScrubbing ? 12 : 44)
                .accessibilityIdentifier("preview.videoProgress")
    }

    /// Expand fast so the bar tracks the finger; collapse a little softer.
    private var controlsMorphAnimation: Animation {
        isScrubbing
            ? .easeOut(duration: 0.14)
            : .easeInOut(duration: 0.22)
    }

    /// While scrubbing the thumb must follow the finger, not the periodic time
    /// observer (which reports the player's lagging position).
    private var progressFraction: Double {
        let raw = isScrubbing && duration > 0
            ? scrubFraction
            : (duration > 0 ? currentTime / duration : 0)
        return min(max(raw, 0), 1)
    }

    private var scrubElapsedText: String {
        let hundredths = Int((max(currentTime, 0) * 100).rounded())
        let hours = hundredths / 360_000
        let minutes = (hundredths / 6_000) % 60
        let seconds = (hundredths / 100) % 60
        let fraction = hundredths % 100
        if hours > 0 {
            return String(
                format: "%d:%02d:%02d.%02d",
                hours, minutes, seconds, fraction
            )
        }
        return String(
            format: "%02d:%02d.%02d",
            minutes, seconds, fraction
        )
    }

    private var scrubRemainingText: String {
        let total = Int(max(duration - currentTime, 0).rounded(.down))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%02d:%02d", minutes, seconds)
    }

    private var thumbnailStrip: some View {
        ThumbnailRailView(
            items: items,
            selectedID: selectedItemID,
            coordinator: coordinator,
            onSelect: { index in
                coordinator.select(index: index, animated: true)
            },
            onProgress: { progress in
                coordinator.railDidScroll(progress: progress)
            },
            onSettle: { index in
                coordinator.railDidSettle(index: index)
            },
            onWillBeginDragging: {
                coordinator.railWillBeginDragging()
            },
            onDidEndDragging: {
                coordinator.railDidEndDragging()
            }
        )
        .frame(height: 50)
        .accessibilityIdentifier("preview.thumbnailStrip")
    }

    // MARK: - Playback

    private func preparePlayer(for item: MediaItem?) {
        if player != nil, preparedItemID == item?.id { return }

        teardownPlayer(
            isDisappearing: false,
            updatesAudioSession: false
        )

        guard let item, item.kind == .video else {
            syncAudioSession()
            return
        }

        let newPlayer = AVPlayer(url: item.url)
        newPlayer.isMuted = mute.isMuted
        // Belt and suspenders: even if a hardware volume change or the
        // system flips `isMuted`, a muted preview must stay silent.
        newPlayer.volume = mute.isMuted ? 0 : 1
        newPlayer.actionAtItemEnd = .pause
        player = newPlayer
        preparedItemID = item.id
        playback.player = newPlayer
        // Own the page now, so the incoming video can draw its first frame
        // while it is still sliding in instead of waiting for settle.
        playback.activeID = item.id
        isPlaying = true
        currentTime = 0
        duration = 0
        newPlayer.play()
        syncAudioSession()

        timeObserver = newPlayer.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.2, preferredTimescale: 600),
            queue: .main
        ) { time in
            // The finger owns the thumb while scrubbing, and the precise
            // post-scrub seek owns it until it lands.
            guard !isScrubbing, !isSeekSettling else { return }
            currentTime = max(0, time.seconds)
            if let seconds = newPlayer.currentItem?.duration.seconds,
               seconds.isFinite, seconds > 0 {
                duration = seconds
            }
        }

        NotificationCenter.default.addObserver(
            forName: AVPlayerItem.didPlayToEndTimeNotification,
            object: newPlayer.currentItem,
            queue: .main
        ) { _ in
            isPlaying = false
            syncAudioSession()
        }
    }

    private func teardownPlayer(
        isDisappearing: Bool = true,
        updatesAudioSession: Bool = true
    ) {
        if let timeObserver, let player {
            player.removeTimeObserver(timeObserver)
        }
        timeObserver = nil
        player?.pause()
        player = nil
        preparedItemID = nil
        playback.player = nil
        isPlaying = false
        isSeekSettling = false
        if updatesAudioSession {
            syncAudioSession()
        }
        if isDisappearing {
            currentTime = 0
            duration = 0
        }
    }

    private var audioOwner: String {
        "preview"
    }

    private func togglePlayback() {
        guard let player else { return }
        Haptics.light()
        if isPlaying {
            player.pause()
        } else {
            player.play()
        }
        isPlaying.toggle()
        syncAudioSession()
    }

    private func toggleMute() {
        Haptics.light()
        mute.toggle()
        applyMute()
    }

    private func applyMute() {
        player?.isMuted = mute.isMuted
        player?.volume = mute.isMuted ? 0 : 1
        syncAudioSession()
    }

    private func syncAudioSession() {
        AudioSessionController.shared.setAudible(
            !mute.isMuted && isPlaying && player != nil,
            owner: audioOwner
        )
    }

    private func beginScrub() {
        guard player != nil else { return }
        chromeAutoHideTask?.cancel()
        isScrubbing = true
        isSeekSettling = false
        scrubFraction = duration > 0 ? currentTime / duration : 0
        wasPlayingBeforeScrub = isPlaying
        if isPlaying {
            player?.pause()
            isPlaying = false
            syncAudioSession()
        }
        Haptics.light()
    }

    /// Dragging only needs a close-enough frame, so it seeks with infinite
    /// tolerance (nearest keyframe) and stays smooth; the exact seek happens
    /// once, on release.
    private func scrub(to fraction: CGFloat) {
        guard let player, duration > 0 else { return }
        let clamped = Double(min(max(fraction, 0), 1))
        scrubFraction = clamped
        currentTime = clamped * duration
        player.seek(
            to: CMTime(
                seconds: currentTime,
                preferredTimescale: 600
            ),
            toleranceBefore: .positiveInfinity,
            toleranceAfter: .positiveInfinity
        )
    }

    private func endScrub() {
        guard isScrubbing else { return }
        isScrubbing = false
        if let player, duration > 0 {
            let target = CMTime(
                seconds: scrubFraction * duration,
                preferredTimescale: 600
            )
            isSeekSettling = true
            player.seek(
                to: target,
                toleranceBefore: .zero,
                toleranceAfter: .zero
            ) { _ in
                Task { @MainActor in
                    guard self.player === player else { return }
                    currentTime = max(0, target.seconds)
                    isSeekSettling = false
                }
            }
        }
        if wasPlayingBeforeScrub {
            player?.play()
            isPlaying = true
        }
        wasPlayingBeforeScrub = false
        syncAudioSession()
        scheduleChromeAutoHide()
    }

    private func previewHeader(for item: MediaItem) -> some View {
        ZStack(alignment: .top) {
            previewInfo(for: item)

            HStack(spacing: 0) {
                CircularGlassToolButton(
                    systemImage: "chevron.left",
                    accessibilityLabel: "返回",
                    size: 50,
                    iconColor: chromeForegroundColor,
                    action: closePreview
                )
                .accessibilityIdentifier("preview.back")

                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func previewInfo(for item: MediaItem) -> some View {
        VStack(spacing: 0) {
            Text(item.name)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(chromeForegroundColor)
                .lineLimit(1)
                .truncationMode(.middle)
                .accessibilityIdentifier("preview.title")

            Text("\(currentIndex + 1) / \(items.count)")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(chromeForegroundColor)
                .monospacedDigit()
                .contentTransition(.numericText())
                .accessibilityIdentifier("preview.pageCounter")
        }
        .padding(.horizontal, 12)
        .frame(width: 180, height: 50)
        .appGlass(
            in: RoundedRectangle(cornerRadius: 25, style: .continuous)
        )
        .animation(.snappy(duration: AppDuration.selection), value: selectedItemID)
    }
}

/// Decides when the preview may be dragged away with a downward pull.
///
/// The preview pager is a horizontal scroll view, so the same drag gesture
/// also sees sideways swipes. Requiring a vertically dominant pull keeps
/// paging from shrinking the page and exposing the background beside it.
enum PreviewDismissMath {
    /// Pull distance that maps to a fully collapsed photo (progress 0).
    static let fullTravel: CGFloat = 320
    /// Pull distance past which releasing dismisses the preview.
    static let dismissDistance: CGFloat = 140

    /// Any vertical drag, in either direction. Upward drags must still move
    /// the photo with the hand (they just never dismiss), so the gesture gate
    /// cannot require a positive height.
    static func isVerticalDrag(_ translation: CGSize) -> Bool {
        let height = abs(translation.height)
        guard height > 0 else { return false }
        return height >= 6 && height >= abs(translation.width) * 1.2
    }

    static func isVerticalPull(_ translation: CGSize) -> Bool {
        let height = translation.height
        guard height > 0 else { return false }
        return height >= 6 && height >= abs(translation.width) * 1.2
    }

    static func shouldDismiss(
        translation: CGSize,
        predictedEnd: CGSize
    ) -> Bool {
        guard isVerticalPull(translation) else { return false }
        // Judged by distance so a diagonal fling still closes; the vertical
        // gate above keeps horizontal paging from being stolen.
        let distance = hypot(translation.width, translation.height)
        let predicted = hypot(predictedEnd.width, predictedEnd.height)
        return distance > dismissDistance || predicted > 360
    }
}

struct MediaPreviewPage: View {
    let item: MediaItem
    @ObservedObject var playback: PreviewPlaybackState

    private var isZoomed: Bool {
        playback.zoomedItemID == item.id
    }

    var body: some View {
        GeometryReader { proxy in
            Group {
                switch item.kind {
                case .image:
                    PreviewStillImage(item: item)
                case .video:
                    PreviewVideo(item: item, playback: playback)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .scaleEffect(
                isZoomed ? playback.zoomScale : 1,
                anchor: isZoomed ? playback.zoomAnchor : .center
            )
            .animation(
                .spring(response: 0.34, dampingFraction: 0.86),
                value: playback.zoomedItemID
            )
            .offset(
                y: PreviewGeometry.screenBounds.midY
                    - proxy.frame(in: .global).midY
            )
            .offset(x: playback.pullOffset.width, y: playback.pullOffset.height)
        }
    }
}

private enum PreviewGeometry {
    static let playbackControlsBottomInset: CGFloat = 36

    static var screenBounds: CGRect {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first(where: \.isKeyWindow)?
            .bounds ?? .zero
    }
}

private struct PreviewStillImage: View {
    let item: MediaItem

    @Environment(\.colorScheme) private var colorScheme
    @State private var image: UIImage?
    @State private var failed = false

    init(item: MediaItem) {
        self.item = item
        // Adopt the tile's cached thumbnail synchronously. Otherwise the
        // pager paints its blank background for one frame at handoff.
        _image = State(
            initialValue: ThumbnailProvider.shared.cachedImage(for: item)
        )
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                Color.clear

                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(
                            width: proxy.size.width,
                            height: proxy.size.height
                        )
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(item.name)
                        .accessibilityIdentifier("preview.image")
                } else if failed {
                    VStack(spacing: 12) {
                        Image(systemName: "photo.badge.exclamationmark")
                            .font(.system(size: 36, weight: .light))
                        Text("无法显示图片")
                            .font(.subheadline)
                    }
                    .foregroundStyle(
                        (colorScheme == .dark ? Color.white : Color.black)
                            .opacity(0.68)
                    )
                } else {
                    ProgressView()
                        .controlSize(.large)
                        .tint(AppColor.brandPrimary)
                }
            }
        }
        .task(id: item.thumbnailCacheKey) {
            failed = false

            if image == nil {
                let thumbnail = await ThumbnailProvider.shared.image(for: item)
                guard !Task.isCancelled else { return }
                if let thumbnail {
                    image = thumbnail
                }
            }

            let fullImage = await PreviewImageProvider.shared.image(for: item)
            guard !Task.isCancelled else { return }
            if let fullImage {
                image = fullImage
            } else {
                failed = image == nil
            }
        }
    }
}

private struct PreviewVideo: View {
    let item: MediaItem
    @ObservedObject var playback: PreviewPlaybackState

    @Environment(\.colorScheme) private var colorScheme
    @State private var poster: UIImage?

    init(item: MediaItem, playback: PreviewPlaybackState) {
        self.item = item
        self.playback = playback
        // The thumbnail is already decoded from the grid; showing it means a
        // video page never flashes the blank canvas before its first frame.
        _poster = State(initialValue: ThumbnailProvider.shared.cachedImage(for: item))
    }

    var body: some View {
        ZStack {
            Color.clear

            if let poster {
                Image(uiImage: poster)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            if playback.activeID == item.id, let player = playback.player {
                PlayerSurface(player: player)
            }

            if playback.activeID == item.id, playback.isFastForwarding {
                Text("2×")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(.black.opacity(0.55), in: Capsule())
                    .allowsHitTesting(false)
                    .accessibilityIdentifier("preview.fastForward")
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .padding(.top, 84)
            }
        }
        .task(id: item.thumbnailCacheKey) {
            guard poster == nil else { return }
            poster = await ThumbnailProvider.shared.image(for: item)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(item.name)
        .accessibilityIdentifier("preview.video")
    }
}

/// Bare AVPlayerLayer: no system chrome, so there is no AirPlay route,
/// playback-speed menu or transport bar to fight with our controls.
private final class PlayerSurfaceView: UIView {
    override static var layerClass: AnyClass { AVPlayerLayer.self }

    var playerLayer: AVPlayerLayer {
        layer as! AVPlayerLayer
    }
}

private struct PlayerSurface: UIViewRepresentable {
    let player: AVPlayer

    func makeUIView(context: Context) -> PlayerSurfaceView {
        let view = PlayerSurfaceView()
        view.backgroundColor = .clear
        view.playerLayer.player = player
        view.playerLayer.videoGravity = .resizeAspect
        return view
    }

    func updateUIView(_ uiView: PlayerSurfaceView, context: Context) {
        if uiView.playerLayer.player !== player {
            uiView.playerLayer.player = player
        }
    }
}

actor PreviewImageProvider {
    static let shared = PreviewImageProvider()

    private let cache = NSCache<NSString, UIImage>()
    private var loadingTasks: [String: Task<UIImage?, Never>] = [:]

    private init() {
        cache.countLimit = 8
    }

    /// Synchronous read of an already decoded full-size image. `NSCache` is
    /// thread-safe, so the transition overlay can ask for the exact image the
    /// pager is showing without awaiting.
    nonisolated func cachedImage(for item: MediaItem) -> UIImage? {
        cache.object(forKey: "preview|\(item.thumbnailCacheKey)" as NSString)
    }

    func image(for item: MediaItem) async -> UIImage? {
        guard item.kind == .image else { return nil }

        let key = "preview|\(item.thumbnailCacheKey)"
        let cacheKey = key as NSString

        if let cached = cache.object(forKey: cacheKey) {
            return cached
        }

        if let loadingTask = loadingTasks[key] {
            return await loadingTask.value
        }

        let url = item.url
        let loadingTask = Task.detached(priority: .userInitiated) {
            Self.loadImage(at: url)
        }
        loadingTasks[key] = loadingTask

        let image = await loadingTask.value
        loadingTasks.removeValue(forKey: key)

        if let image {
            let cost = Int(image.size.width * image.size.height * image.scale * image.scale * 4)
            cache.setObject(image, forKey: cacheKey, cost: cost)
        }
        return image
    }

    private nonisolated static func loadImage(at url: URL) -> UIImage? {
        let sourceOptions = [
            kCGImageSourceShouldCache: false
        ] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(url as CFURL, sourceOptions) else {
            return nil
        }

        let thumbnailOptions = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: 3_072
        ] as CFDictionary
        guard let image = CGImageSourceCreateThumbnailAtIndex(
            source,
            0,
            thumbnailOptions
        ) else {
            return nil
        }
        return UIImage(cgImage: image)
    }
}

/// Disables the navigation stack's interactive pop gestures and the zoom
/// transition's interactive dismissal while the preview is on screen.
/// iOS 26/27 otherwise pops the preview when the horizontal thumbnail rail
/// reaches its leading edge and the finger keeps dragging right.
private struct PreviewPopGestureDisabler: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Controller {
        Controller()
    }

    func updateUIViewController(_ controller: Controller, context: Context) {}

    final class Controller: UIViewController {
        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            // The zoom transition installs its own dismissal gesture, which
            // is independent of the navigation controller's pop gestures.
            zoomOptions?.interactiveDismissShouldBegin = { _ in false }
            setPopGestures(enabled: false)
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            setPopGestures(enabled: true)
        }

        private var zoomOptions: UIViewController.Transition.ZoomOptions? {
            parent?.preferredTransition?.value(forKey: "options")
                as? UIViewController.Transition.ZoomOptions
        }

        private func setPopGestures(enabled: Bool) {
            navigationController?.interactivePopGestureRecognizer?.isEnabled = enabled
            navigationController?.interactiveContentPopGestureRecognizer?.isEnabled = enabled
        }
    }
}
