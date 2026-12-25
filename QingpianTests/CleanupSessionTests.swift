import AVFoundation
import XCTest
import SwiftUI
@testable import Qingpian

@MainActor
final class CleanupSessionTests: XCTestCase {
    func testFolderReadRecoveryOnlyRequestsAuthorizationForPermissionErrors() {
        let denied = NSError(domain: NSPOSIXErrorDomain, code: Int(EACCES))
        let wrapped = NSError(domain: NSCocoaErrorDomain, code: NSFileReadUnknownError,
                              userInfo: [NSUnderlyingErrorKey: denied])
        XCTAssertTrue(FolderRecovery.requiresAuthorization(wrapped))
        XCTAssertTrue(FolderRecovery.requiresAuthorization(
            NSError(domain: NSCocoaErrorDomain, code: NSFileReadNoPermissionError)
        ))
        XCTAssertFalse(FolderRecovery.requiresAuthorization(
            NSError(domain: NSPOSIXErrorDomain, code: Int(EIO))
        ))
        XCTAssertFalse(FolderRecovery.requiresAuthorization(
            NSError(domain: NSCocoaErrorDomain, code: NSFileReadNoSuchFileError)
        ))
    }

    func testCleanupAspectRatioPreservesValidSourceRatio() {
        let item = MediaItem(
            url: URL(fileURLWithPath: "/tmp/photo.jpg"),
            kind: .image,
            relativePath: "photo.jpg",
            fileSize: 1,
            modifiedAt: nil,
            aspectRatio: 0.42
        )

        XCTAssertEqual(item.cleanupAspectRatio, 0.42, accuracy: 0.001)
    }

    func testCleanupAspectRatioFallsBackForInvalidSourceRatio() {
        for ratio: CGFloat? in [nil, 0, -1, .infinity, .nan] {
            let item = MediaItem(
                url: URL(fileURLWithPath: "/tmp/photo.jpg"),
                kind: .image,
                relativePath: "photo.jpg",
                fileSize: 1,
                modifiedAt: nil,
                aspectRatio: ratio
            )

            XCTAssertEqual(item.cleanupAspectRatio, 1)
        }
    }

    func testGalleryAutoplayStartsFirstVisibleVideoAndAdvancesInOrder() {
        let playback = GalleryVideoPlayback()
        playback.setOrder(["one", "two", "three"])

        playback.setVisibility("one", true)
        playback.setVisibility("two", true)
        playback.setVisibility("three", true)
        XCTAssertEqual(playback.activeVideoID, "one")

        playback.playbackDidEnd("one")
        XCTAssertEqual(playback.activeVideoID, "two")

        playback.playbackDidEnd("two")
        XCTAssertEqual(playback.activeVideoID, "three")

        playback.playbackDidEnd("three")
        XCTAssertNil(playback.activeVideoID)
    }

    func testGalleryAutoplayPausesWhenHiddenAndResumesAtFirstUnplayedVisibleVideo() {
        let playback = GalleryVideoPlayback()
        playback.setOrder(["one", "two"])
        playback.setVisibility("one", true)
        playback.setVisibility("two", true)
        playback.playbackDidEnd("one")
        XCTAssertEqual(playback.activeVideoID, "two")

        playback.setPlaybackEnabled(false)
        XCTAssertNil(playback.activeVideoID)

        playback.setPlaybackEnabled(true)
        XCTAssertEqual(playback.activeVideoID, "two")
    }

    func testAppearanceDefaultsToSystemAndMapsEveryMode() {
        XCTAssertEqual(AppAppearance.defaultValue, .system)
        XCTAssertEqual(AppAppearance.light.colorScheme, .light)
        XCTAssertEqual(AppAppearance.dark.colorScheme, .dark)
        XCTAssertNil(AppAppearance.system.colorScheme)
        XCTAssertEqual(AppAppearance.light.title, "浅色")
        XCTAssertEqual(AppAppearance.dark.title, "深色")
        XCTAssertEqual(AppAppearance.system.title, "跟随系统")
    }

    func testBrowsingChangesItemWithoutCreatingDeletionMark() async throws {
        let root = try makeTemporaryFolder()
        defer { try? FileManager.default.removeItem(at: root) }

        try writeFile(named: "one.jpg", in: root)
        try writeFile(named: "two.mov", in: root)

        let session = CleanupSession()
        await session.selectFolder(root)

        XCTAssertEqual(session.items.count, 2)
        let firstItem = try XCTUnwrap(session.currentItem)
        XCTAssertNil(session.previousRemainingItem)
        XCTAssertEqual(session.nextRemainingItem?.id, session.remainingItems[1].id)

        session.browse(.next)
        XCTAssertNotEqual(session.currentItem?.id, firstItem.id)
        XCTAssertEqual(session.previousRemainingItem?.id, firstItem.id)
        XCTAssertNil(session.nextRemainingItem)
        XCTAssertEqual(session.markedCount, 0)

        session.browse(.previous)
        XCTAssertEqual(session.currentItem?.id, firstItem.id)
        XCTAssertNil(session.previousRemainingItem)
        XCTAssertEqual(session.nextRemainingItem?.id, session.remainingItems[1].id)
        XCTAssertEqual(session.markedCount, 0)
    }

    func testUndoCommandReversesBrowseWithoutRecordingAnotherStep() async throws {
        let root = try makeTemporaryFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        try writeFile(named: "one.jpg", in: root)
        try writeFile(named: "two.mov", in: root)

        let session = CleanupSession()
        await session.selectFolder(root)
        let first = try XCTUnwrap(session.currentItem)
        session.markCurrentForDeletion()
        XCTAssertEqual(session.undoCommand, .undoMark)
        session.undoLastAction()
        XCTAssertNil(session.undoCommand)

        session.browse(.next)
        let second = try XCTUnwrap(session.currentItem)
        session.browse(.previous)
        XCTAssertEqual(session.undoCommand, .undoBrowse(.next))
        session.undoLastAction()
        XCTAssertEqual(session.currentItem?.id, second.id)
        XCTAssertEqual(session.undoCommand, .undoBrowse(.previous))
        session.undoLastAction()
        XCTAssertEqual(session.currentItem?.id, first.id)
        XCTAssertNil(session.undoCommand)
    }

    /// 预览里翻页只是导航：卡片要跟到当前这张，但 ⌘Z 不能把这次「翻页」
    /// 当成一次清理动作撤回去。
    func testFocusMovesDeckWithoutRecordingUndoStep() async throws {
        let root = try makeTemporaryFolder()
        defer { try? FileManager.default.removeItem(at: root) }

        try writeFile(named: "one.jpg", in: root)
        try writeFile(named: "two.jpg", in: root)
        try writeFile(named: "three.jpg", in: root)

        let session = CleanupSession()
        await session.selectFolder(root)
        let firstItem = try XCTUnwrap(session.currentItem)
        let thirdItem = session.remainingItems[2]

        XCTAssertFalse(session.canUndoAction)

        session.focus(on: thirdItem.id)
        XCTAssertEqual(session.currentItem?.id, thirdItem.id)
        // 没有产生 undo 步骤：撤销不会把用户从第三张拽回第一张。
        XCTAssertFalse(session.canUndoAction)
        XCTAssertEqual(session.markedCount, 0)

        // 同一张再 focus 一次是空操作，不改变任何状态。
        session.focus(on: thirdItem.id)
        XCTAssertEqual(session.currentItem?.id, thirdItem.id)

        // 已标记的照片不能被 focus 回来。
        session.focus(on: firstItem.id)
        session.markCurrentForDeletion()
        XCTAssertTrue(session.markedIDs.contains(firstItem.id))
        session.focus(on: firstItem.id)
        XCTAssertNotEqual(session.currentItem?.id, firstItem.id)
    }

    func testMarkingCurrentItemAdvancesAndUndoRestoresIt() async throws {
        let root = try makeTemporaryFolder()
        defer { try? FileManager.default.removeItem(at: root) }

        try writeFile(named: "one.jpg", in: root)
        try writeFile(named: "two.jpg", in: root)

        let session = CleanupSession()
        await session.selectFolder(root)
        let firstItem = try XCTUnwrap(session.currentItem)

        session.markCurrentForDeletion()
        XCTAssertEqual(session.markedCount, 1)
        XCTAssertNotEqual(session.currentItem?.id, firstItem.id)

        session.undoLastMark()
        XCTAssertEqual(session.markedCount, 0)
        XCTAssertEqual(session.currentItem?.id, firstItem.id)
    }

    func testBatchRemovingDeletionMarksAlsoClearsUndoHistory() async throws {
        let root = try makeTemporaryFolder()
        defer { try? FileManager.default.removeItem(at: root) }

        try writeFile(named: "one.jpg", in: root)
        try writeFile(named: "two.jpg", in: root)
        try writeFile(named: "three.jpg", in: root)

        let session = CleanupSession()
        await session.selectFolder(root)

        session.markCurrentForDeletion()
        session.markCurrentForDeletion()
        let markedIDs = Set(session.markedForDeletion.map(\.id))

        XCTAssertEqual(markedIDs.count, 2)
        XCTAssertTrue(session.canUndo)

        session.unmarkForDeletion(ids: markedIDs)

        XCTAssertEqual(session.markedCount, 0)
        XCTAssertFalse(session.canUndo)
        XCTAssertNotNil(session.currentItem)
    }

    func testUnmarkedItemsDoNotEnterPermanentDeletion() async throws {
        let root = try makeTemporaryFolder()
        defer { try? FileManager.default.removeItem(at: root) }

        try writeFile(named: "one.jpg", in: root)
        try writeFile(named: "two.jpg", in: root)

        let session = CleanupSession()
        await session.selectFolder(root)
        let itemToKeep = try XCTUnwrap(session.currentItem)

        session.markCurrentForDeletion()
        let markedIDs = Set(session.markedForDeletion.map(\.id))
        session.unmarkForDeletion(ids: markedIDs)
        await session.deleteMarkedFiles()

        XCTAssertTrue(FileManager.default.fileExists(atPath: itemToKeep.url.path))
        XCTAssertEqual(session.items.count, 2)
        XCTAssertEqual(session.markedCount, 0)
    }

    func testDeletingMarkedItemRemovesFileAndKeepsQueueConsistent() async throws {
        let root = try makeTemporaryFolder()
        defer { try? FileManager.default.removeItem(at: root) }

        try writeFile(named: "one.jpg", in: root)
        try writeFile(named: "two.jpg", in: root)
        try writeFile(named: "three.jpg", in: root)

        let session = CleanupSession()
        await session.selectFolder(root)
        let itemToDelete = try XCTUnwrap(session.currentItem)

        session.markCurrentForDeletion()
        await session.deleteMarkedFiles()

        XCTAssertFalse(FileManager.default.fileExists(atPath: itemToDelete.url.path))
        XCTAssertEqual(session.items.count, 2)
        XCTAssertEqual(session.markedCount, 0)
        XCTAssertNotNil(session.currentItem)
    }

    func testFailedReloadPreservesFolderAndCanRetry() async throws {
        let root = try makeTemporaryFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        try writeFile(named: "one.jpg", in: root)

        let session = CleanupSession()
        await session.selectFolder(root)
        let folderURL = try XCTUnwrap(session.folderURL)

        try FileManager.default.removeItem(at: root)
        await session.reload()

        XCTAssertEqual(session.folderURL, folderURL)
        XCTAssertEqual(session.items.count, 1)
        XCTAssertEqual(session.alert?.title, "无法读取文件夹")
        guard case .retry(let retry)? = session.alert?.folderRecovery else {
            return XCTFail("Expected a retry action")
        }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try writeFile(named: "two.jpg", in: root)
        await retry()
        XCTAssertNil(session.alert)
        XCTAssertEqual(session.items.map { $0.url.lastPathComponent }, ["two.jpg"])
    }

    func testFolderBookmarkRestoresSelectedFolder() throws {
        let root = try makeTemporaryFolder()
        defer { try? FileManager.default.removeItem(at: root) }

        let suiteName = "FolderBookmarkStoreTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = FolderBookmarkStore(defaults: defaults)
        try store.save(root)

        let restoredBookmark = try XCTUnwrap(store.restore())
        XCTAssertEqual(
            restoredBookmark.url.standardizedFileURL.path,
            root.standardizedFileURL.path
        )
        XCTAssertFalse(restoredBookmark.isStale)
    }

    func testFolderBookmarkStoreSupportsMultipleRecordsAndRecordOnlyDeletion() throws {
        let firstFolder = try makeTemporaryFolder()
        let secondFolder = try makeTemporaryFolder()
        defer {
            try? FileManager.default.removeItem(at: firstFolder)
            try? FileManager.default.removeItem(at: secondFolder)
        }

        let suiteName = "FolderBookmarkStoreTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = FolderBookmarkStore(defaults: defaults)
        let firstID = UUID()
        let secondID = UUID()
        try store.save(firstFolder, id: firstID)
        try store.save(secondFolder, id: secondID)

        let restored = try store.restoreAll()
        XCTAssertEqual(restored.map(\.id), [secondID, firstID])
        XCTAssertEqual(
            Set(restored.map { $0.url.standardizedFileURL.path }),
            Set([
                firstFolder.standardizedFileURL.path,
                secondFolder.standardizedFileURL.path
            ])
        )

        store.delete(firstID)

        XCTAssertTrue(FileManager.default.fileExists(atPath: firstFolder.path))
        XCTAssertEqual(try store.restoreAll().map(\.id), [secondID])
        XCTAssertEqual(store.activeFolderID(), secondID)
    }

    func testSessionRestoresAllFolderRecordsAndPreferredFolder() async throws {
        let firstFolder = try makeTemporaryFolder()
        let secondFolder = try makeTemporaryFolder()
        defer {
            try? FileManager.default.removeItem(at: firstFolder)
            try? FileManager.default.removeItem(at: secondFolder)
        }

        try writeFile(named: "first.jpg", in: firstFolder)
        try writeFile(named: "second.jpg", in: secondFolder)

        let suiteName = "CleanupSessionRestore.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = FolderBookmarkStore(defaults: defaults)
        let firstSession = CleanupSession(bookmarkStore: store)
        await firstSession.selectFolder(firstFolder)
        await firstSession.selectFolder(secondFolder)

        let expectedFolderIDs = firstSession.folders.map(\.id)
        let expectedActiveID = try XCTUnwrap(firstSession.activeFolderID)

        let restoredSession = CleanupSession(bookmarkStore: store)
        await restoredSession.restoreLastFolder()

        XCTAssertTrue(restoredSession.hasRestored)
        XCTAssertEqual(restoredSession.folders.map(\.id), expectedFolderIDs)
        XCTAssertEqual(restoredSession.activeFolderID, expectedActiveID)
        XCTAssertEqual(
            restoredSession.folderURL?.standardizedFileURL.path,
            secondFolder.standardizedFileURL.path
        )
        XCTAssertNotNil(
            restoredSession.folderCover(for: restoredSession.folders[0])
        )
    }

    func testSessionKeepsEverySelectedFolderAndCoverThenDeletesOnlyRecords() async throws {
        let firstFolder = try makeTemporaryFolder()
        let secondFolder = try makeTemporaryFolder()
        defer {
            try? FileManager.default.removeItem(at: firstFolder)
            try? FileManager.default.removeItem(at: secondFolder)
        }

        try writeFile(named: "first.jpg", in: firstFolder)
        try writeFile(named: "second.mov", in: secondFolder)

        let suiteName = "CleanupSessionFolderRecords.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = FolderBookmarkStore(defaults: defaults)
        let session = CleanupSession(bookmarkStore: store)
        await session.selectFolder(firstFolder)
        await session.selectFolder(secondFolder)

        XCTAssertEqual(session.folders.count, 2)
        XCTAssertEqual(session.folderURL, secondFolder)
        let activeCover = try XCTUnwrap(
            session.folderCover(for: session.folders[0])
        )
        XCTAssertEqual(activeCover.id, session.items.first?.id)

        let firstRecord = try XCTUnwrap(
            session.folders.first { $0.matches(firstFolder) }
        )
        await session.deleteFolderRecord(firstRecord)

        XCTAssertTrue(FileManager.default.fileExists(atPath: firstFolder.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: secondFolder.path))
        XCTAssertEqual(session.folders.count, 1)
        XCTAssertEqual(try store.restoreAll().count, 1)

        let activeRecord = try XCTUnwrap(session.folders.first)
        await session.deleteFolderRecord(activeRecord)

        XCTAssertTrue(FileManager.default.fileExists(atPath: secondFolder.path))
        XCTAssertTrue(session.folders.isEmpty)
        XCTAssertNil(session.folderURL)
        XCTAssertTrue(try store.restoreAll().isEmpty)
    }

    private func makeTemporaryFolder() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func writeFile(named name: String, in folder: URL) throws {
        try Data(name.utf8).write(to: folder.appendingPathComponent(name))
    }
}


@MainActor
final class AudioSessionControllerTests: XCTestCase {
    func testMutedPlaybackMixesAndAudiblePlaybackIsExclusive() async {
        let controller = AudioSessionController.shared
        let session = AVAudioSession.sharedInstance()

        controller.configureForMutedPlayback()
        XCTAssertEqual(session.category, .ambient)

        controller.setAudible(true, owner: "test")
        await waitForCategory(.playback, session: session)

        controller.setAudible(false, owner: "test")
        await waitForCategory(.ambient, session: session)
    }

    private func waitForCategory(
        _ category: AVAudioSession.Category,
        session: AVAudioSession
    ) async {
        for _ in 0..<100 {
            if session.category == category {
                return
            }
            try? await Task.sleep(for: .milliseconds(20))
        }
        XCTFail("audio session category did not become \(category.rawValue)")
    }
}
