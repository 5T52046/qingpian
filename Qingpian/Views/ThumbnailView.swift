import AVFoundation
import ImageIO
import QuickLookThumbnailing
import SwiftUI
import UIKit

actor ThumbnailProvider {
    static let shared = ThumbnailProvider()

    private let cache = NSCache<NSString, UIImage>()
    private var loadingTasks: [String: Task<UIImage?, Never>] = [:]

    private init() {
        cache.countLimit = 80
    }

    /// Synchronous cache read, so a re-created tile can render its photo on
    /// the very first frame instead of flashing a placeholder.
    nonisolated func cachedImage(for item: MediaItem) -> UIImage? {
        cache.object(forKey: item.thumbnailCacheKey as NSString)
    }

    func image(for item: MediaItem) async -> UIImage? {
        let key = item.thumbnailCacheKey
        let cacheKey = key as NSString

        if let cached = cache.object(forKey: cacheKey) {
            return cached
        }

        if let loadingTask = loadingTasks[key] {
            return await loadingTask.value
        }

        let loadingTask = Task.detached(priority: .userInitiated) {
            await Self.loadImage(for: item)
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

    private nonisolated static func loadImage(for item: MediaItem) async -> UIImage? {
        for attempt in 0..<2 {
            guard !Task.isCancelled else { return nil }

            if let image = await loadNativeImage(for: item) {
                return image
            }
            if let image = await loadQuickLookImage(for: item) {
                return image
            }

            if attempt == 0 {
                try? await Task.sleep(nanoseconds: 180_000_000)
            }
        }
        return nil
    }

    private nonisolated static func loadNativeImage(for item: MediaItem) async -> UIImage? {
        switch item.kind {
        case .image:
            return imageThumbnail(for: item.url)
        case .video:
            return await videoThumbnail(for: item.url)
        }
    }

    private nonisolated static func imageThumbnail(for url: URL) -> UIImage? {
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
            kCGImageSourceThumbnailMaxPixelSize: 1_440
        ] as CFDictionary
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions) else {
            return nil
        }
        return UIImage(cgImage: image)
    }

    private nonisolated static func videoThumbnail(for url: URL) async -> UIImage? {
        let asset = AVURLAsset(url: url)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 1_440, height: 1_440)

        let requestedTime = CMTime(seconds: 0.1, preferredTimescale: 600)
        guard let image = try? await generator.image(at: requestedTime).image else {
            return nil
        }
        return UIImage(cgImage: image)
    }

    private nonisolated static func loadQuickLookImage(for item: MediaItem) async -> UIImage? {
        let request = QLThumbnailGenerator.Request(
            fileAt: item.url,
            size: CGSize(width: 720, height: 960),
            scale: 2,
            representationTypes: .thumbnail
        )
        request.iconMode = false

        return await withCheckedContinuation { continuation in
            QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { representation, _ in
                guard let representation, representation.type == .thumbnail else {
                    continuation.resume(returning: nil)
                    return
                }
                continuation.resume(returning: representation.uiImage)
            }
        }
    }
}

struct ThumbnailView: View {
    let item: MediaItem
    var contentMode: ContentMode = .fill
    var animateLoadingTransition = true
    var showsLoadingIndicator = true

    @State private var image: UIImage?
    @State private var failed = false

    init(
        item: MediaItem,
        contentMode: ContentMode = .fill,
        animateLoadingTransition: Bool = true,
        showsLoadingIndicator: Bool = true
    ) {
        self.item = item
        self.contentMode = contentMode
        self.animateLoadingTransition = animateLoadingTransition
        self.showsLoadingIndicator = showsLoadingIndicator
        _image = State(
            initialValue: ThumbnailProvider.shared.cachedImage(for: item)
        )
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                AppColor.surfaceSecondary

                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .aspectRatio(contentMode: contentMode)
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .clipped()
                        .transition(animateLoadingTransition ? .opacity : .identity)

                } else if failed {
                    VStack(spacing: AppSpacing.x3) {
                        Image(systemName: item.kind.systemImage)
                            .font(.system(size: 38, weight: .light))
                        Text("无法生成预览")
                            .font(AppType.caption)
                    }
                    .foregroundStyle(AppColor.textSecondary)
                } else if showsLoadingIndicator {
                    ProgressView()
                        .tint(AppColor.brandText)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .task(id: item.thumbnailCacheKey) {
            // Adopt this item's cached image synchronously. A SwiftUI view can
            // be reused for a different item (same structural identity), and
            // its @State would otherwise keep the previous photo on screen
            // until the async load finishes — the "previous card" flash.
            image = ThumbnailProvider.shared.cachedImage(for: item)
            failed = false
            let loaded = await ThumbnailProvider.shared.image(for: item)
            guard !Task.isCancelled else { return }
            if animateLoadingTransition {
                withAnimation(.easeOut(duration: 0.18)) {
                    image = loaded
                }
            } else {
                image = loaded
            }
            failed = loaded == nil
        }
    }
}


/// The exact rendering used inside the pending-deletion pill. The mark flight
/// uses this same view for its final frame so the handoff cannot change crop,
/// corner radius, border or loading state.
struct PillThumbnail: View {
    let item: MediaItem

    var body: some View {
        ThumbnailView(
            item: item,
            contentMode: .fill,
            animateLoadingTransition: false,
            showsLoadingIndicator: false
        )
        .frame(width: 24, height: 24)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(.white, lineWidth: 1)
        }
    }
}
