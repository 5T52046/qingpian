import AVFoundation
import UIKit
import XCTest
@testable import Qingpian

final class MediaScannerTests: XCTestCase {
    func testMediaKindRecognizesImageAndVideoExtensions() {
        XCTAssertEqual(MediaKind.resolve(for: URL(fileURLWithPath: "photo.HEIC")), .image)
        XCTAssertEqual(MediaKind.resolve(for: URL(fileURLWithPath: "clip.MOV")), .video)
        XCTAssertEqual(MediaKind.resolve(for: URL(fileURLWithPath: "animation.gif")), .image)
        XCTAssertNil(MediaKind.resolve(for: URL(fileURLWithPath: "notes.txt")))
        XCTAssertNil(MediaKind.resolve(for: URL(fileURLWithPath: "README")))
    }

    func testScannerFindsNestedMediaAndIgnoresOtherFiles() async throws {
        let root = try makeTemporaryFolder()
        defer { try? FileManager.default.removeItem(at: root) }

        try writeFile(named: "one.jpg", in: root)
        try writeFile(named: "two.mp4", in: root)
        try writeFile(named: "notes.txt", in: root)

        let nested = root.appendingPathComponent("Trips", isDirectory: true)
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        try writeFile(named: "three.png", in: nested)

        let items = try await MediaScanner().scan(rootURL: root)

        XCTAssertEqual(items.count, 3)
        XCTAssertEqual(Set(items.map(\.name)), ["one.jpg", "two.mp4", "three.png"])
        XCTAssertTrue(items.contains { $0.relativePath == "Trips/three.png" })
    }

    func testScannerReadsStableAspectRatiosForImageAndVideo() async throws {
        let root = try makeTemporaryFolder()
        defer { try? FileManager.default.removeItem(at: root) }

        let imageURL = root.appendingPathComponent("landscape.png")
        try writeTestImage(to: imageURL, size: CGSize(width: 80, height: 64))

        let videoURL = root.appendingPathComponent("portrait.mov")
        try await writeTestMovie(to: videoURL, width: 48, height: 72)

        let items = try await MediaScanner().scan(rootURL: root)
        let imageItem = try XCTUnwrap(items.first { $0.url == imageURL })
        let videoItem = try XCTUnwrap(items.first { $0.url == videoURL })
        let imageRatio = try XCTUnwrap(imageItem.aspectRatio)
        let videoRatio = try XCTUnwrap(videoItem.aspectRatio)

        XCTAssertEqual(imageRatio, 1.25, accuracy: 0.001)
        XCTAssertEqual(videoRatio, 2.0 / 3.0, accuracy: 0.001)
    }

    func testEnumeratePublishesItemsBeforeMetadataIsDecoded() async throws {
        let root = try makeTemporaryFolder()
        defer { try? FileManager.default.removeItem(at: root) }

        let imageURL = root.appendingPathComponent("landscape.png")
        try writeTestImage(to: imageURL, size: CGSize(width: 80, height: 64))

        let scanner = MediaScanner()
        let enumerated = try await scanner.enumerate(rootURL: root)
        let item = try XCTUnwrap(enumerated.first)
        XCTAssertNil(item.aspectRatio)
        XCTAssertNil(item.luminance)

        var enriched = enumerated
        for await batch in scanner.enrich(enumerated) {
            for update in batch {
                enriched[update.index] = enriched[update.index]
                    .withAspectRatio(update.aspectRatio)
                    .withLuminance(update.luminance)
            }
        }

        let ratio = try XCTUnwrap(enriched.first?.aspectRatio)
        XCTAssertEqual(ratio, 1.25, accuracy: 0.001)
        XCTAssertNotNil(enriched.first?.luminance)
    }

    func testPrewarmReadsFirstScreenAspectRatiosOnly() async throws {
        let root = try makeTemporaryFolder()
        defer { try? FileManager.default.removeItem(at: root) }

        try writeTestImage(
            to: root.appendingPathComponent("a.png"),
            size: CGSize(width: 80, height: 64)
        )
        try writeTestImage(
            to: root.appendingPathComponent("b.png"),
            size: CGSize(width: 64, height: 80)
        )

        let scanner = MediaScanner()
        let items = try await scanner.enumerate(rootURL: root)
        let prewarmed = await scanner.prewarmAspectRatios(items, limit: 1)

        XCTAssertEqual(prewarmed.count, 1)
        let ratio = try XCTUnwrap(prewarmed.values.first)
        XCTAssertTrue(
            abs(ratio - 1.25) < 0.001 || abs(ratio - 0.8) < 0.001
        )
    }

    func testMetadataCachePersistsAndPrunesFolderEntries() async throws {
        let root = try makeTemporaryFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        let cacheURL = root.appendingPathComponent("metadata.json")
        let folderID = UUID()
        let entry = MediaMetadataCache.Entry(
            fileSize: 42,
            modifiedAt: 1234,
            aspectRatio: 1.5,
            luminance: 0.4
        )

        let writer = MediaMetadataCache(fileURL: cacheURL)
        await writer.replace(
            folderID: folderID,
            entries: ["a.jpg": entry]
        )

        let reader = MediaMetadataCache(fileURL: cacheURL)
        let reloaded = await reader.entries(folderID: folderID)
        XCTAssertEqual(reloaded["a.jpg"], entry)

        await reader.replace(folderID: folderID, entries: [:])
        let pruned = await MediaMetadataCache(fileURL: cacheURL)
            .entries(folderID: folderID)
        XCTAssertTrue(pruned.isEmpty)
    }

    func testThumbnailProviderDecodesPNGContents() async throws {
        let root = try makeTemporaryFolder()
        defer { try? FileManager.default.removeItem(at: root) }

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(
            size: CGSize(width: 64, height: 48),
            format: format
        ).image { context in
            UIColor.systemTeal.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 64, height: 48))
            UIColor.systemOrange.setFill()
            context.fill(CGRect(x: 24, y: 12, width: 32, height: 24))
        }
        let url = root.appendingPathComponent("sample.png")
        try XCTUnwrap(image.pngData()).write(to: url)

        let item = try makeItem(at: url, kind: .image)
        let generatedImage = await ThumbnailProvider.shared.image(for: item)
        let thumbnail = try XCTUnwrap(generatedImage)

        XCTAssertEqual(thumbnail.size, CGSize(width: 64, height: 48))
    }

    func testThumbnailProviderDecodesMovieContents() async throws {
        let root = try makeTemporaryFolder()
        defer { try? FileManager.default.removeItem(at: root) }

        let url = root.appendingPathComponent("sample.mov")
        try await writeTestMovie(to: url)

        let item = try makeItem(at: url, kind: .video)
        let generatedImage = await ThumbnailProvider.shared.image(for: item)
        let thumbnail = try XCTUnwrap(generatedImage)

        XCTAssertEqual(thumbnail.size, CGSize(width: 64, height: 48))
    }

    func testDirectOnlyScanIgnoresNestedFolders() async throws {
        let root = try makeTemporaryFolder()
        defer { try? FileManager.default.removeItem(at: root) }

        try writeFile(named: "root.jpg", in: root)
        let sub = root.appendingPathComponent("Sub", isDirectory: true)
        try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
        try writeFile(named: "sub.jpg", in: sub)
        let deep = sub.appendingPathComponent("Deep", isDirectory: true)
        try FileManager.default.createDirectory(at: deep, withIntermediateDirectories: true)
        try writeFile(named: "deep.jpg", in: deep)

        let direct = try await MediaScanner().enumerate(
            rootURL: root,
            directOnly: true
        )
        XCTAssertEqual(Set(direct.map(\.name)), ["root.jpg"])

        let all = try await MediaScanner().enumerate(rootURL: root)
        XCTAssertEqual(
            Set(all.map(\.name)),
            ["root.jpg", "sub.jpg", "deep.jpg"]
        )
    }

    func testFoldersWithMediaSkipsEmptyAndWalksAllDepths() throws {
        let root = try makeTemporaryFolder()
        defer { try? FileManager.default.removeItem(at: root) }

        try writeFile(named: "root.jpg", in: root)
        let sub = root.appendingPathComponent("Sub", isDirectory: true)
        try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
        try writeFile(named: "sub.jpg", in: sub)
        let deep = sub.appendingPathComponent("Deep", isDirectory: true)
        try FileManager.default.createDirectory(at: deep, withIntermediateDirectories: true)
        try writeFile(named: "deep.jpg", in: deep)
        let empty = root.appendingPathComponent("Empty", isDirectory: true)
        try FileManager.default.createDirectory(at: empty, withIntermediateDirectories: true)

        let folders = MediaScanner.foldersWithMedia(rootURL: root)

        XCTAssertEqual(folders, [root, sub, deep])
        XCTAssertFalse(folders.contains(empty))
    }

    func testSingleFileIsAValidScanRoot() async throws {
        let root = try makeTemporaryFolder()
        defer { try? FileManager.default.removeItem(at: root) }

        try writeFile(named: "single.jpg", in: root)
        let file = root.appendingPathComponent("single.jpg")

        let items = try await MediaScanner().enumerate(
            rootURL: file,
            directOnly: true
        )

        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items.first?.name, "single.jpg")
        XCTAssertEqual(items.first?.relativePath, "single.jpg")
    }

    private func makeTemporaryFolder() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func writeFile(named name: String, in folder: URL) throws {
        let data = Data(name.utf8)
        try data.write(to: folder.appendingPathComponent(name))
    }

    private func writeTestImage(to url: URL, size: CGSize) throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.systemTeal.setFill()
            context.fill(CGRect(origin: .zero, size: size))
        }
        try XCTUnwrap(image.pngData()).write(to: url)
    }

    private func makeItem(at url: URL, kind: MediaKind) throws -> MediaItem {
        let values = try url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
        return MediaItem(
            url: url,
            kind: kind,
            relativePath: url.lastPathComponent,
            fileSize: Int64(values.fileSize ?? 0),
            modifiedAt: values.contentModificationDate
        )
    }

    private func writeTestMovie(
        to url: URL,
        width: Int = 64,
        height: Int = 48
    ) async throws {
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let input = AVAssetWriterInput(
            mediaType: .video,
            outputSettings: [
                AVVideoCodecKey: AVVideoCodecType.h264,
                AVVideoWidthKey: width,
                AVVideoHeightKey: height
            ]
        )
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: input,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32ARGB,
                kCVPixelBufferWidthKey as String: width,
                kCVPixelBufferHeightKey as String: height
            ]
        )

        XCTAssertTrue(writer.canAdd(input))
        writer.add(input)
        XCTAssertTrue(writer.startWriting())
        writer.startSession(atSourceTime: .zero)

        let pixelBuffer = try makePixelBuffer(width: width, height: height)
        for frame in 0..<15 {
            while !input.isReadyForMoreMediaData {
                try await Task.sleep(nanoseconds: 10_000_000)
            }
            XCTAssertTrue(
                adaptor.append(
                    pixelBuffer,
                    withPresentationTime: CMTime(value: Int64(frame), timescale: 15)
                )
            )
        }

        input.markAsFinished()
        await withCheckedContinuation { continuation in
            writer.finishWriting {
                continuation.resume()
            }
        }
        XCTAssertEqual(writer.status, .completed)
    }

    private func makePixelBuffer(width: Int, height: Int) throws -> CVPixelBuffer {
        var optionalBuffer: CVPixelBuffer?
        let attributes = [
            kCVPixelBufferCGImageCompatibilityKey: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey: true
        ] as CFDictionary
        let status = CVPixelBufferCreate(
            kCFAllocatorDefault,
            width,
            height,
            kCVPixelFormatType_32ARGB,
            attributes,
            &optionalBuffer
        )
        XCTAssertEqual(status, kCVReturnSuccess)

        let buffer = try XCTUnwrap(optionalBuffer)
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }

        let context = try XCTUnwrap(
            CGContext(
                data: CVPixelBufferGetBaseAddress(buffer),
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue
            )
        )
        context.setFillColor(UIColor.systemIndigo.cgColor)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(UIColor.systemYellow.cgColor)
        context.fill(CGRect(x: 20, y: 10, width: 24, height: 28))
        return buffer
    }
}
