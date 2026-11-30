import AVFoundation
import Combine
import SwiftUI
import UIKit

struct MediaCardView: View {
    let item: MediaItem
    let onPreview: () -> Void
    var contentMode: ContentMode = .fill
    var animateThumbnailLoad = true
    /// Plays video inline with glass pause / mute controls.
    var playsVideoInline = false
    /// Corner radius of the card. The cleanup mark animation shrinks the card
    /// while the radius eases from 24 down to 8, matching the design.
    var cornerRadius: CGFloat = AppRadius.lg

    var body: some View {
        ZStack {
            // Keep the poster underneath the player at all times. A freshly
            // created AVPlayerLayer has no decoded frame yet, so replacing the
            // thumbnail with a black-backed video view caused a visible flash
            // whenever the deck landed on a video.
            ThumbnailView(
                item: item,
                contentMode: contentMode,
                animateLoadingTransition: animateThumbnailLoad
            )

            if playsVideoInline, item.kind == .video {
                CardVideoView(item: item)
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .onTapGesture(perform: onPreview)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(item.name)
        .accessibilityAction(named: "打开预览", onPreview)
    }
}

/// Inline video surface for the cleanup card: muted autoplay with a Liquid
/// Glass pause / sound control in the corner.
private struct CardVideoView: View {
    let item: MediaItem

    @State private var player: AVPlayer?
    @State private var isPlaying = true
    @State private var isMuted = true
    @State private var playerIsReady = false

    var body: some View {
        ZStack {
            if let player {
                PlayerLayerView(
                    player: player,
                    onReadyForDisplay: { isReady in
                        playerIsReady = isReady
                    }
                )
                // The poster remains visible until AVPlayerLayer actually has
                // a decoded frame; fading in only then prevents a black frame
                // from being shown while the player prepares.
                .opacity(playerIsReady ? 1 : 0)
                .animation(.easeOut(duration: 0.12), value: playerIsReady)
            }

            VStack(spacing: 0) {
                Spacer(minLength: 0)

                HStack(spacing: 0) {
                    controls
                    Spacer(minLength: 0)
                }
                .padding(AppSpacing.x4)
            }
        }
        .task(id: item.id) {
            playerIsReady = false
            AudioSessionController.shared.setAudible(false, owner: audioOwner)
            let newPlayer = AVPlayer(url: item.url)
            newPlayer.isMuted = true
            newPlayer.volume = 0
            newPlayer.actionAtItemEnd = .pause
            player = newPlayer
            isPlaying = true
            isMuted = true
            newPlayer.play()
            syncAudioSession()
        }
        .onReceive(
            NotificationCenter.default.publisher(
                for: .mutedPlaybackShouldReassert
            )
        ) { _ in
            guard isMuted, let player else { return }
            player.isMuted = true
            player.volume = 0
        }
        .onReceive(
            NotificationCenter.default.publisher(
                for: AVPlayerItem.didPlayToEndTimeNotification
            )
        ) { notification in
            guard
                let endedItem = notification.object as? AVPlayerItem,
                endedItem === player?.currentItem
            else {
                return
            }
            isPlaying = false
            syncAudioSession()
        }
        .onDisappear {
            player?.pause()
            isPlaying = false
            AudioSessionController.shared.setAudible(false, owner: audioOwner)
        }
    }

    private var controls: some View {
        HStack(spacing: 2) {
            Button(action: togglePlayback) {
                Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 38, height: 38)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isPlaying ? "暂停视频" : "播放视频")

            Button(action: toggleMute) {
                Image(
                    systemName: isMuted
                        ? "speaker.slash.fill"
                        : "speaker.wave.2.fill"
                )
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 38, height: 38)
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isMuted ? "打开声音" : "静音")
        }
        .padding(.horizontal, 4)
        // HIG: no Liquid Glass in the content layer; media controls use a
        // standard dimming fill instead (same idea as AVKit's scrim).
        .background(.black.opacity(0.35), in: Capsule())
    }

    private var audioOwner: String {
        "cleanup-card-\(item.id)"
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
        isMuted.toggle()
        player?.isMuted = isMuted
        player?.volume = isMuted ? 0 : 1
        syncAudioSession()
    }

    private func syncAudioSession() {
        AudioSessionController.shared.setAudible(
            !isMuted && isPlaying && player != nil,
            owner: audioOwner
        )
    }
}

private final class PlayerUIView: UIView {
    override static var layerClass: AnyClass { AVPlayerLayer.self }

    var onReadyForDisplay: ((Bool) -> Void)?
    private var readyObservation: NSKeyValueObservation?

    var playerLayer: AVPlayerLayer {
        layer as! AVPlayerLayer
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        playerLayer.backgroundColor = UIColor.clear.cgColor
        readyObservation = playerLayer.observe(
            \.isReadyForDisplay,
            options: [.initial, .new]
        ) { [weak self] _, _ in
            DispatchQueue.main.async {
                guard let self else { return }
                self.onReadyForDisplay?(self.playerLayer.isReadyForDisplay)
            }
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        readyObservation?.invalidate()
    }
}

private struct PlayerLayerView: UIViewRepresentable {
    let player: AVPlayer
    let onReadyForDisplay: (Bool) -> Void

    func makeUIView(context: Context) -> PlayerUIView {
        let view = PlayerUIView()
        view.onReadyForDisplay = onReadyForDisplay
        view.playerLayer.player = player
        view.playerLayer.videoGravity = .resizeAspectFill
        return view
    }

    func updateUIView(_ uiView: PlayerUIView, context: Context) {
        // Keep the latest SwiftUI state callback without recreating the layer.
        uiView.onReadyForDisplay = onReadyForDisplay
        if uiView.playerLayer.player !== player {
            uiView.playerLayer.player = player
        }
    }

    static func dismantleUIView(_ uiView: PlayerUIView, coordinator: ()) {
        uiView.onReadyForDisplay = nil
        uiView.playerLayer.player?.pause()
        uiView.playerLayer.player = nil
    }
}
