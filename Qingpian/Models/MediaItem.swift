import CoreGraphics
import Foundation
import UniformTypeIdentifiers

enum MediaKind: String, Hashable, Sendable {
    case image
    case video

    var label: String {
        switch self {
        case .image: "图片"
        case .video: "视频"
        }
    }

    var systemImage: String {
        switch self {
        case .image: "photo"
        case .video: "video"
        }
    }

    static func resolve(for url: URL) -> MediaKind? {
        guard !url.pathExtension.isEmpty else { return nil }

        if let type = UTType(filenameExtension: url.pathExtension) {
            if type.conforms(to: .image) {
                return .image
            }
            if type.conforms(to: .movie) {
                return .video
            }
        }

        switch url.pathExtension.lowercased() {
        case "jpg", "jpeg", "png", "heic", "heif", "gif", "tif", "tiff",
             "webp", "bmp", "dng", "raw", "cr2", "cr3", "nef", "arw":
            return .image
        case "mov", "mp4", "m4v", "avi", "mkv", "webm", "3gp":
            return .video
        default:
            return nil
        }
    }
}

struct MediaItem: Identifiable, Hashable, Sendable {
    let id: String
    let url: URL
    let kind: MediaKind
    let name: String
    let relativePath: String
    let fileSize: Int64
    let modifiedAt: Date?
    let aspectRatio: CGFloat?
    let luminance: CGFloat?

    init(
        url: URL,
        kind: MediaKind,
        relativePath: String,
        fileSize: Int64,
        modifiedAt: Date?,
        aspectRatio: CGFloat? = nil,
        luminance: CGFloat? = nil
    ) {
        self.id = url.standardizedFileURL.path
        self.url = url
        self.kind = kind
        self.name = url.lastPathComponent
        self.relativePath = relativePath
        self.fileSize = fileSize
        self.modifiedAt = modifiedAt
        self.aspectRatio = aspectRatio
        self.luminance = luminance
    }

    var formattedSize: String {
        ByteCountFormatter.string(fromByteCount: fileSize, countStyle: .file)
    }

    var formattedDate: String {
        guard let modifiedAt else { return "未知日期" }
        return modifiedAt.formatted(
            .dateTime
                .year()
                .month(.abbreviated)
                .day()
                .hour()
                .minute()
                .locale(Locale(identifier: "zh_CN"))
        )
    }

    var thumbnailCacheKey: String {
        "\(id)|\(fileSize)|\(modifiedAt?.timeIntervalSince1970 ?? 0)"
    }

    /// The scanned source ratio used by the cleanup deck. Unlike the masonry
    /// gallery, cleanup must not clamp the ratio to a presentation-friendly range.
    var cleanupAspectRatio: CGFloat {
        guard let aspectRatio, aspectRatio.isFinite, aspectRatio > 0 else {
            return 1
        }
        return aspectRatio
    }

    var galleryAspectRatio: CGFloat {
        let fallbackRatios: [CGFloat] = [0.72, 1.08, 0.82, 1.24, 0.68, 0.96]
        let checksum = relativePath.unicodeScalars.reduce(0) {
            ($0 + Int($1.value)) % fallbackRatios.count
        }
        let ratio = aspectRatio ?? fallbackRatios[checksum]
        guard ratio.isFinite, ratio > 0 else {
            return fallbackRatios[checksum]
        }
        return min(max(ratio, 0.1), 1.8)
    }

    func withAspectRatio(_ aspectRatio: CGFloat?) -> MediaItem {
        MediaItem(
            url: url,
            kind: kind,
            relativePath: relativePath,
            fileSize: fileSize,
            modifiedAt: modifiedAt,
            aspectRatio: aspectRatio,
            luminance: luminance
        )
    }

    func withLuminance(_ luminance: CGFloat?) -> MediaItem {
        MediaItem(
            url: url,
            kind: kind,
            relativePath: relativePath,
            fileSize: fileSize,
            modifiedAt: modifiedAt,
            aspectRatio: aspectRatio,
            luminance: luminance
        )
    }
}

enum BrowseDirection: Sendable {
    case previous
    case next
}

struct FolderRecord: Identifiable, Equatable, Sendable {
    let id: UUID
    let url: URL

    var name: String {
        let name = url.lastPathComponent
        return name.isEmpty ? url.path : name
    }

    var parentName: String {
        let name = url.deletingLastPathComponent().lastPathComponent
        return name.isEmpty ? "本地文件夹" : name
    }

    private var normalizedURL: URL {
        Self.normalized(url)
    }

    func matches(_ otherURL: URL) -> Bool {
        normalizedURL.path == Self.normalized(otherURL).path
    }

    static func normalized(_ url: URL) -> URL {
        url.standardizedFileURL.resolvingSymlinksInPath()
    }
}
