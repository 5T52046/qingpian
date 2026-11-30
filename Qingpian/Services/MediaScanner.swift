import AVFoundation
import CoreImage
import Foundation
import ImageIO

enum MediaScannerError: LocalizedError {
    case cannotEnumerate

    var errorDescription: String? {
        switch self {
        case .cannotEnumerate:
            "无法读取这个文件夹。请重新选择，并确认该文件夹允许 Files 访问。"
        }
    }
}

struct MediaMetadataUpdate: Sendable {
    let index: Int
    let aspectRatio: CGFloat?
    let luminance: CGFloat?
}

struct MediaScanner: Sendable {
    private let resourceKeys: Set<URLResourceKey> = [
        .isRegularFileKey,
        .isDirectoryKey,
        .isHiddenKey,
        .fileSizeKey,
        .contentModificationDateKey
    ]

    /// Enumerates the folder without decoding any media. Callers can publish
    /// these items immediately and fill in aspect ratio / luminance later.
    func enumerate(
        rootURL: URL,
        directOnly: Bool = false
    ) async throws -> [MediaItem] {
        if let fileItem = Self.mediaFileItemIfFile(rootURL) {
            return [fileItem]
        }
        let root = rootURL
        let keys = resourceKeys

        return try await Task.detached(priority: .userInitiated) {
            try Self.coordinateAndEnumerate(
                root: root,
                keys: keys,
                recursive: !directOnly
            )
        }.value
    }

    /// Full scan kept for callers that need every metadata field up front.
    func scan(
        rootURL: URL,
        directOnly: Bool = false
    ) async throws -> [MediaItem] {
        var result = try await enumerate(
            rootURL: rootURL,
            directOnly: directOnly
        )

        for await batch in enrich(result) {
            for update in batch {
                result[update.index] = result[update.index]
                    .withAspectRatio(update.aspectRatio)
                    .withLuminance(update.luminance)
            }
        }

        return result
    }

    /// Streams metadata in display order so the first visible rows settle
    /// first. The detached worker is cancelled when the stream is terminated.
    func enrich(
        _ items: [MediaItem],
        batchSize: Int = 8
    ) -> AsyncStream<[MediaMetadataUpdate]> {
        AsyncStream { continuation in
            let task = Task.detached(priority: .utility) {
                for batchStart in stride(
                    from: 0,
                    to: items.count,
                    by: batchSize
                ) {
                    if Task.isCancelled { break }

                    let batchEnd = min(batchStart + batchSize, items.count)
                    var updates: [MediaMetadataUpdate] = []
                    updates.reserveCapacity(batchEnd - batchStart)

                    await withTaskGroup(
                        of: MediaMetadataUpdate.self
                    ) { group in
                        for index in batchStart..<batchEnd {
                            let item = items[index]
                            let hasCompleteMetadata = item.aspectRatio != nil
                                && (item.kind == .video || item.luminance != nil)
                            guard !hasCompleteMetadata else { continue }

                            group.addTask {
                                let ratio = await Self.aspectRatio(for: item)
                                let luminance = item.kind == .image
                                    ? Self.imageLuminance(for: item.url)
                                    : nil
                                return MediaMetadataUpdate(
                                    index: index,
                                    aspectRatio: ratio,
                                    luminance: luminance
                                )
                            }
                        }

                        for await update in group {
                            updates.append(update)
                        }
                    }

                    if Task.isCancelled { break }
                    continuation.yield(updates)
                }

                continuation.finish()
            }

            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    /// Reads only image headers for the first screen, so the initial masonry
    /// layout can use real ratios without decoding thumbnails.
    func prewarmAspectRatios(
        _ items: [MediaItem],
        limit: Int,
        batchSize: Int = 8
    ) async -> [Int: CGFloat] {
        guard limit > 0 else { return [:] }

        let candidates = Array(
            items.prefix(limit).enumerated().filter {
                $0.element.aspectRatio == nil
            }
        )
        guard !candidates.isEmpty else { return [:] }

        var result: [Int: CGFloat] = [:]

        for batchStart in stride(
            from: 0,
            to: candidates.count,
            by: batchSize
        ) {
            if Task.isCancelled { break }

            let batchEnd = min(batchStart + batchSize, candidates.count)
            let batch = candidates[batchStart..<batchEnd]

            await withTaskGroup(of: (Int, CGFloat?).self) { group in
                for (index, item) in batch {
                    group.addTask {
                        (index, await Self.aspectRatio(for: item))
                    }
                }

                for await (index, ratio) in group {
                    if let ratio {
                        result[index] = ratio
                    }
                }
            }
        }

        return result
    }

    func firstMedia(
        rootURL: URL,
        directOnly: Bool = false
    ) async throws -> MediaItem? {
        if let fileItem = Self.mediaFileItemIfFile(rootURL) {
            return fileItem
        }
        let root = rootURL
        let keys = resourceKeys

        return try await Task.detached(priority: .utility) {
            try Self.coordinateAndEnumerate(
                root: root,
                keys: keys,
                recursive: !directOnly
            ).first
        }.value
    }

    private static func coordinateAndEnumerate(
        root: URL,
        keys: Set<URLResourceKey>,
        recursive: Bool = true
    ) throws -> [MediaItem] {
        logDirectAccess(for: root)

        var coordinationError: NSError?
        var enumerationResult: Result<[MediaItem], Error>?
        let coordinator = NSFileCoordinator()

        coordinator.coordinate(
            readingItemAt: root,
            options: [],
            error: &coordinationError
        ) { coordinatedURL in
            debugLog("coordinated URL: \(coordinatedURL.absoluteString)")
            enumerationResult = Result {
                try enumerateMedia(root: coordinatedURL, keys: keys, recursive: recursive)
            }
        }

        if coordinationError != nil {
            debugLog("coordination failed: \(describe(coordinationError))")
            throw MediaScannerError.cannotEnumerate
        }
        guard let enumerationResult else {
            debugLog("coordination produced no enumeration result")
            throw MediaScannerError.cannotEnumerate
        }
        do {
            let items = try enumerationResult.get()
            debugLog("scan succeeded with \(items.count) media item(s)")
            return items
        } catch {
            debugLog("enumeration failed: \(describe(error))")
            throw error
        }
    }

    private static func enumerateMedia(
        root: URL,
        keys: Set<URLResourceKey>,
        recursive: Bool
    ) throws -> [MediaItem] {
        var enumerationError: Error?
        var items: [MediaItem] = []

        let appendItem: (URL) -> Void = { fileURL in
            guard
                let values = try? fileURL.resourceValues(forKeys: keys),
                values.isRegularFile == true,
                values.isDirectory != true,
                values.isHidden != true,
                let kind = MediaKind.resolve(for: fileURL)
            else {
                return
            }
            items.append(
                MediaItem(
                    url: fileURL,
                    kind: kind,
                    relativePath: relativePath(for: fileURL, under: root),
                    fileSize: Int64(values.fileSize ?? 0),
                    modifiedAt: values.contentModificationDate
                )
            )
        }

        if recursive {
            guard let enumerator = FileManager.default.enumerator(
                at: root,
                includingPropertiesForKeys: Array(keys),
                options: [.skipsHiddenFiles, .skipsPackageDescendants],
                errorHandler: { _, error in
                    enumerationError = error
                    return true
                }
            ) else {
                throw MediaScannerError.cannotEnumerate
            }

            while let fileURL = enumerator.nextObject() as? URL {
                appendItem(fileURL)
            }
        } else {
            let contents = try FileManager.default.contentsOfDirectory(
                at: root,
                includingPropertiesForKeys: Array(keys),
                options: [.skipsHiddenFiles, .skipsPackageDescendants]
            )
            for fileURL in contents {
                appendItem(fileURL)
            }
        }

        if items.isEmpty, enumerationError != nil {
            debugLog("directory enumeration failed: \(describe(enumerationError))")
            throw MediaScannerError.cannotEnumerate
        }

        if let enumerationError {
            debugLog("directory enumeration partially failed: \(describe(enumerationError))")
        }
        return items.sorted {
            let leftDate = $0.modifiedAt ?? .distantPast
            let rightDate = $1.modifiedAt ?? .distantPast
            if leftDate == rightDate {
                return $0.relativePath.localizedStandardCompare($1.relativePath) == .orderedAscending
            }
            return leftDate > rightDate
        }
    }

    private static func mediaFileItemIfFile(_ url: URL) -> MediaItem? {
        let values = try? url.resourceValues(
            forKeys: [.isDirectoryKey, .isRegularFileKey, .fileSizeKey, .contentModificationDateKey]
        )
        guard
            values?.isDirectory != true,
            values?.isRegularFile == true,
            let kind = MediaKind.resolve(for: url)
        else {
            return nil
        }
        return MediaItem(
            url: url,
            kind: kind,
            relativePath: url.lastPathComponent,
            fileSize: Int64(values?.fileSize ?? 0),
            modifiedAt: values?.contentModificationDate
        )
    }

    /// Directories that contain at least one direct media file. A file URL
    /// yields itself, which is how single-file selection is represented.
    static func foldersWithMedia(rootURL: URL) -> [URL] {
        let fileManager = FileManager.default
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(
            atPath: rootURL.path,
            isDirectory: &isDirectory
        ) else {
            return []
        }
        if !isDirectory.boolValue {
            return MediaKind.resolve(for: rootURL) == nil ? [] : [rootURL]
        }

        let keys: [URLResourceKey] = [
            .isDirectoryKey,
            .isRegularFileKey,
            .isHiddenKey,
            .isPackageKey,
            .isSymbolicLinkKey
        ]
        var result: [URL] = []

        func visit(_ directory: URL) {
            guard let children = try? fileManager.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: keys,
                options: [.skipsHiddenFiles]
            ) else {
                return
            }

            var hasMedia = false
            var subdirectories: [URL] = []
            for child in children {
                let values = try? child.resourceValues(forKeys: Set(keys))
                if values?.isSymbolicLink == true { continue }
                if values?.isDirectory == true {
                    if values?.isPackage != true {
                        subdirectories.append(child)
                    }
                } else if values?.isRegularFile == true,
                          MediaKind.resolve(for: child) != nil {
                    hasMedia = true
                }
            }

            if hasMedia {
                result.append(directory)
            }
            for subdirectory in subdirectories.sorted(by: {
                $0.path.localizedStandardCompare($1.path) == .orderedAscending
            }) {
                visit(subdirectory)
            }
        }

        visit(rootURL)
        return result
    }

    private static let luminanceContext = CIContext()

    private static func imageLuminance(for url: URL) -> CGFloat? {
        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 32,
            kCGImageSourceShouldCacheImmediately: false
        ] as CFDictionary

        guard
            let source = CGImageSourceCreateWithURL(url as CFURL, nil),
            let thumbnail = CGImageSourceCreateThumbnailAtIndex(
                source,
                0,
                options
            )
        else {
            return nil
        }

        let input = CIImage(cgImage: thumbnail)
        guard
            let filter = CIFilter(
                name: "CIAreaAverage",
                parameters: [
                    kCIInputImageKey: input,
                    kCIInputExtentKey: CIVector(cgRect: input.extent)
                ]
            ),
            let output = filter.outputImage
        else {
            return nil
        }

        var bitmap = [UInt8](repeating: 0, count: 4)
        luminanceContext.render(
            output,
            toBitmap: &bitmap,
            rowBytes: 4,
            bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
            format: .RGBA8,
            colorSpace: CGColorSpaceCreateDeviceRGB()
        )
        let red = CGFloat(bitmap[0]) / 255
        let green = CGFloat(bitmap[1]) / 255
        let blue = CGFloat(bitmap[2]) / 255
        return 0.2126 * red + 0.7152 * green + 0.0722 * blue
    }

    private static func aspectRatio(for item: MediaItem) async -> CGFloat? {
        switch item.kind {
        case .image:
            imageAspectRatio(for: item.url)
        case .video:
            await videoAspectRatio(for: item.url)
        }
    }

    private static func imageAspectRatio(for url: URL) -> CGFloat? {
        let options = [
            kCGImageSourceShouldCache: false
        ] as CFDictionary
        guard
            let source = CGImageSourceCreateWithURL(url as CFURL, options),
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil)
                as NSDictionary?,
            let width = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue,
            let height = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue,
            width > 0,
            height > 0
        else {
            return nil
        }

        let orientation = (properties[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1
        if (5...8).contains(orientation) {
            return height / width
        }
        return width / height
    }

    private static func videoAspectRatio(for url: URL) async -> CGFloat? {
        let asset = AVURLAsset(url: url)
        guard
            let track = try? await asset.loadTracks(withMediaType: .video).first,
            let naturalSize = try? await track.load(.naturalSize),
            let preferredTransform = try? await track.load(.preferredTransform)
        else {
            return nil
        }

        let transformedSize = naturalSize.applying(preferredTransform)
        let width = abs(transformedSize.width)
        let height = abs(transformedSize.height)
        guard width > 0, height > 0 else { return nil }
        return width / height
    }

    static func relativePath(for fileURL: URL, under rootURL: URL) -> String {
        let rootPath = rootURL.standardizedFileURL.path
        let filePath = fileURL.standardizedFileURL.path
        guard filePath.hasPrefix(rootPath) else {
            return fileURL.lastPathComponent
        }

        let suffix = filePath.dropFirst(rootPath.count)
        return suffix.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    }

    private static func logDirectAccess(for root: URL) {
        let fileManager = FileManager.default
        debugLog("scanning URL: \(root.absoluteString)")
        debugLog("path exists: \(fileManager.fileExists(atPath: root.path))")
        debugLog("path readable: \(fileManager.isReadableFile(atPath: root.path))")

        do {
            let values = try root.resourceValues(forKeys: [
                .isDirectoryKey,
                .isReadableKey,
                .isWritableKey,
                .isUbiquitousItemKey,
                .ubiquitousItemIsUploadedKey,
                .ubiquitousItemIsDownloadingKey
            ])
            debugLog(
                "resource values directory=\(String(describing: values.isDirectory)) "
                    + "readable=\(String(describing: values.isReadable)) "
                    + "writable=\(String(describing: values.isWritable)) "
                    + "ubiquitous=\(String(describing: values.isUbiquitousItem)) "
                    + "uploaded=\(String(describing: values.ubiquitousItemIsUploaded)) "
                    + "downloading=\(String(describing: values.ubiquitousItemIsDownloading))"
            )
        } catch {
            debugLog("resource values failed: \(describe(error))")
        }

        do {
            let children = try fileManager.contentsOfDirectory(atPath: root.path)
            debugLog("direct enumeration succeeded with \(children.count) child item(s)")
        } catch {
            debugLog("direct enumeration failed: \(describe(error))")
        }
    }

    private static func describe(_ error: Error?) -> String {
        guard let error else { return "none" }
        let nsError = error as NSError
        return "\(nsError.domain)(\(nsError.code)): \(nsError.localizedDescription)"
    }

    private static func debugLog(_ message: String) {
        #if DEBUG
        guard let data = "QINGPIAN \(message)\n".data(using: .utf8) else { return }
        FileHandle.standardError.write(data)
        #endif
    }
}

/// Persistent per-folder metadata so relaunches can lay out the first frame
/// with real aspect ratios instead of fallback tiles that reflow later.
actor MediaMetadataCache {
    struct Entry: Codable, Sendable, Equatable {
        let fileSize: Int64
        let modifiedAt: TimeInterval?
        let aspectRatio: Double?
        let luminance: Double?
    }

    private struct Store: Codable, Sendable {
        var version: Int
        var folders: [String: [String: Entry]]

        static let empty = Store(version: 1, folders: [:])
    }

    static let shared = MediaMetadataCache()

    private let fileURL: URL
    private var store: Store?

    init(fileURL: URL? = nil) {
        self.fileURL = fileURL ?? Self.defaultFileURL()
    }

    func entries(folderID: UUID) -> [String: Entry] {
        loadedStore().folders[folderID.uuidString] ?? [:]
    }

    func replace(folderID: UUID, entries: [String: Entry]) {
        var current = loadedStore()
        current.folders[folderID.uuidString] = entries
        store = current
        persist(current)
    }

    private func loadedStore() -> Store {
        if let store {
            return store
        }
        let loaded = Self.load(from: fileURL)
        store = loaded
        return loaded
    }

    private func persist(_ store: Store) {
        do {
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            let data = try JSONEncoder().encode(store)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            #if DEBUG
            let message = "QINGPIAN metadata cache write failed: \(error)\n"
            FileHandle.standardError.write(Data(message.utf8))
            #endif
        }
    }

    private static func load(from url: URL) -> Store {
        guard
            let data = try? Data(contentsOf: url),
            let store = try? JSONDecoder().decode(Store.self, from: data),
            store.version == 1
        else {
            return .empty
        }
        return store
    }

    private static func defaultFileURL() -> URL {
        let base = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first ?? FileManager.default.temporaryDirectory
        return base
            .appendingPathComponent("Qingpian", isDirectory: true)
            .appendingPathComponent("media-metadata-v1.json")
    }
}
