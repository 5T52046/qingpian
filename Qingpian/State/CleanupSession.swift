import Foundation
import Observation
import OSLog
import SwiftUI

struct SessionAlert: Identifiable {
    let id = UUID()
    let title: String
    let message: String
    var folderRecovery: FolderRecovery? = nil
}

enum FolderRecovery {
    case reauthorize
    case retry(@MainActor () async -> Void)

    static func requiresAuthorization(_ error: Error) -> Bool {
        let error = error as NSError
        if error.domain == NSCocoaErrorDomain && error.code == NSFileReadNoPermissionError {
            return true
        }
        if error.domain == NSPOSIXErrorDomain && [Int(EACCES), Int(EPERM)].contains(error.code) {
            return true
        }
        if let underlying = error.userInfo[NSUnderlyingErrorKey] as? NSError, underlying !== error {
            return requiresAuthorization(underlying)
        }
        return false
    }
}

private enum CleanupUndoStep {
    case mark(itemID: String)
    case browse(fromItemID: String)
}

private enum FolderLoadSource {
    case restored
    case selected
    case reloaded
}

@MainActor
@Observable
final class CleanupSession {
    private(set) var folders: [FolderRecord] = []
    private(set) var activeFolderID: UUID?
    private(set) var folderCovers: [UUID: MediaItem] = [:]
    private(set) var folderURL: URL?
    private(set) var items: [MediaItem] = []
    private(set) var currentItemID: String?
    private(set) var markedIDs: Set<String> = []
    private(set) var isLoading = false
    private(set) var isDeleting = false
    private(set) var hasRestored = false
    var alert: SessionAlert?

    private let scanner = MediaScanner()
    private let metadataCache = MediaMetadataCache.shared
    private let bookmarkStore: FolderBookmarkStore
    private var scopedURL: URL?
    private var didStartSecurityScope = false
    private var markHistory: [String] = []
    private var undoSteps: [CleanupUndoStep] = []
    private var coverLoadingIDs: Set<UUID> = []
    private var unavailableCoverIDs: Set<UUID> = []
    private var enrichmentTask: Task<Void, Never>?
    private var loadGeneration = 0
    private var cacheEntries: [String: MediaMetadataCache.Entry] = [:]
    private var pendingCacheWrites = 0
    /// Rendered while the folder's security scope is open; reading the file
    /// later (outside the scope) fails for every folder except the active one.
    private var folderCoverImages: [UUID: UIImage] = [:]

    init(bookmarkStore: FolderBookmarkStore = FolderBookmarkStore()) {
        self.bookmarkStore = bookmarkStore
    }

    var folderName: String {
        folderURL?.lastPathComponent ?? "未选择文件夹"
    }

    var hasFolderHistory: Bool {
        !folders.isEmpty
    }

    var currentItem: MediaItem? {
        guard let currentItemID else { return nil }
        return remainingItems.first { $0.id == currentItemID }
    }

    var remainingItems: [MediaItem] {
        items.filter { !markedIDs.contains($0.id) }
    }

    var remainingCount: Int {
        remainingItems.count
    }

    var previousRemainingItem: MediaItem? {
        guard
            let currentItemID,
            let currentIndex = remainingItems.firstIndex(where: { $0.id == currentItemID }),
            currentIndex > remainingItems.startIndex
        else {
            return nil
        }

        return remainingItems[remainingItems.index(before: currentIndex)]
    }

    var nextRemainingItem: MediaItem? {
        guard
            let currentItemID,
            let currentIndex = remainingItems.firstIndex(where: { $0.id == currentItemID })
        else {
            return nil
        }

        let nextIndex = remainingItems.index(after: currentIndex)
        guard nextIndex < remainingItems.endIndex else { return nil }
        return remainingItems[nextIndex]
    }

    var markedForDeletion: [MediaItem] {
        items.filter { markedIDs.contains($0.id) }
    }

    var markedCount: Int {
        markedForDeletion.count
    }

    /// The item marked most recently, shown in the pending-deletion pill.
    var lastMarkedItem: MediaItem? {
        guard let id = markHistory.last else { return nil }
        return items.first { $0.id == id }
    }

    var isAllMarked: Bool {
        !items.isEmpty && remainingItems.isEmpty
    }

    var canUndo: Bool {
        !markHistory.isEmpty && !isDeleting
    }

    /// Whether the cleanup command bar can undo the most recent cleanup
    /// action, including moving to another item.
    var canUndoAction: Bool {
        !undoSteps.isEmpty && !isDeleting
    }

    var undoCommand: CleanupDeckCommand.Action? {
        guard canUndoAction, let step = undoSteps.last else { return nil }
        switch step {
        case .mark:
            return .undoMark
        case .browse(let fromItemID):
            if previousRemainingItem?.id == fromItemID { return .undoBrowse(.previous) }
            if nextRemainingItem?.id == fromItemID { return .undoBrowse(.next) }
            // Preview navigation may have moved focus without adding history.
            return .undoBrowse(nil)
        }
    }

    var canBrowsePrevious: Bool {
        guard let index = currentRemainingIndex else { return false }
        return index > 0
    }

    var canBrowseNext: Bool {
        guard let index = currentRemainingIndex else { return false }
        return index + 1 < remainingItems.count
    }

    func folderCover(for folder: FolderRecord) -> MediaItem? {
        folderCovers[folder.id]
    }

    func folderCoverImage(for folder: FolderRecord) -> UIImage? {
        folderCoverImages[folder.id]
    }

    func isActive(_ folder: FolderRecord) -> Bool {
        activeFolderID == folder.id
    }

    func restoreLastFolder() async {
        guard !hasRestored else { return }
        hasRestored = true

        #if DEBUG
        if let demoFolder = Self.demoFolderFromArguments() {
            let demoID = UUID()
            let demoRecord = FolderRecord(id: demoID, url: demoFolder)
            folders = [demoRecord]
            await loadFolder(
                demoFolder,
                source: .reloaded,
                recordID: demoID,
                persistBookmark: false
            )
            return
        }
        #endif

        do {
            let restoredBookmarks = try bookmarkStore.restoreAll()
            folders = restoredBookmarks.map {
                FolderRecord(id: $0.id, url: $0.url)
            }
            guard !folders.isEmpty else { return }

            let preferredID = bookmarkStore.activeFolderID()
            guard let activeFolder = folders.first(where: { $0.id == preferredID })
                ?? folders.first else {
                return
            }

            await loadFolder(
                activeFolder.url,
                source: .restored,
                recordID: activeFolder.id,
                persistBookmark: true
            )
        } catch {
            bookmarkStore.clear()
            folders = []
            alert = SessionAlert(
                title: "文件夹需要重新授权",
                message: "已保存的文件夹记录暂时无法读取。请重新选择文件夹。"
            )
        }
    }

    private var splitsSubfolders: Bool {
        UserDefaults.standard.bool(forKey: "folders.splitSubfolders")
    }

    func selectFolder(_ url: URL) async {
        if splitsSubfolders {
            await importFolderTree(url)
            return
        }

        let existingID = folders.first { $0.matches(url) }?.id
        await loadFolder(
            url,
            source: .selected,
            recordID: existingID ?? UUID(),
            persistBookmark: true
        )
    }

    /// Split mode: every directory with direct media becomes its own record.
    /// Nested files never leak into the root folder.
    private func importFolderTree(_ root: URL) async {
        let started = root.startAccessingSecurityScopedResource()
        defer {
            if started {
                root.stopAccessingSecurityScopedResource()
            }
        }

        let folderURLs = await Task.detached(priority: .userInitiated) {
            MediaScanner.foldersWithMedia(rootURL: root)
        }.value
        guard !folderURLs.isEmpty else {
            alert = SessionAlert(
                title: "没有找到媒体文件",
                message: "所选文件夹里没有可直接查看的图片或视频。"
            )
            return
        }

        var records: [FolderRecord] = []
        for folderURL in folderURLs {
            let existingID = folders.first {
                $0.matches(folderURL)
            }?.id
            let id = existingID ?? UUID()

            if existingID == nil {
                do {
                    try bookmarkStore.save(folderURL, id: id)
                } catch {
                    continue
                }
            }
            records.append(FolderRecord(id: id, url: folderURL))
        }

        guard !records.isEmpty else {
            alert = SessionAlert(
                title: "无法添加文件夹",
                message: "无法保存所选文件夹的访问权限。"
            )
            return
        }

        for record in records
        where !folders.contains(where: { $0.matches(record.url) }) {
            folders.append(record)
        }

        loadFolderCoversIfNeeded()

        let active = records.first { $0.matches(root) } ?? records[0]
        await loadFolder(
            active.url,
            source: .selected,
            recordID: active.id,
            persistBookmark: false
        )
    }

    func activateFolder(_ folder: FolderRecord) async {
        await loadFolder(
            folder.url,
            source: .selected,
            recordID: folder.id,
            persistBookmark: true
        )
    }

    func deleteFolderRecord(_ folder: FolderRecord) async {
        bookmarkStore.delete(folder.id)
        folders.removeAll { $0.id == folder.id }
        folderCovers.removeValue(forKey: folder.id)
        folderCoverImages.removeValue(forKey: folder.id)
        coverLoadingIDs.remove(folder.id)
        unavailableCoverIDs.remove(folder.id)

        guard activeFolderID == folder.id else { return }

        loadGeneration += 1
        enrichmentTask?.cancel()
        enrichmentTask = nil
        stopSecurityScope()
        activeFolderID = nil
        folderURL = nil
        items = []
        markedIDs = []
        markHistory = []
        undoSteps = []
        currentItemID = nil

        if let nextFolder = folders.first {
            await activateFolder(nextFolder)
        }
    }

    func loadFolderCoversIfNeeded() {
        for folder in folders {
            guard
                folderCoverImages[folder.id] == nil,
                !unavailableCoverIDs.contains(folder.id),
                coverLoadingIDs.insert(folder.id).inserted
            else {
                continue
            }

            Task { [weak self] in
                await self?.loadCover(for: folder)
            }
        }
    }

    func reload() async {
        guard
            let currentURL = folderURL,
            let activeFolderID
        else {
            return
        }
        await loadFolder(
            currentURL,
            source: .reloaded,
            recordID: activeFolderID,
            persistBookmark: true
        )
    }

    func markCurrentForDeletion() {
        guard let item = currentItem, !isDeleting else { return }

        markedIDs.insert(item.id)
        markHistory.append(item.id)
        undoSteps.append(.mark(itemID: item.id))

        let remainingAfterMarking = remainingItems
        guard !remainingAfterMarking.isEmpty else {
            currentItemID = nil
            return
        }

        let currentPosition = items.firstIndex { $0.id == item.id }
        let followingItem = currentPosition.flatMap { position in
            items.dropFirst(position + 1).first {
                !markedIDs.contains($0.id)
            }
        }
        currentItemID = (followingItem ?? remainingAfterMarking[0]).id
    }

    /// Moves the deck onto a specific item the user browsed to inside the
    /// preview, without recording an undo step.
    ///
    /// Paging through the preview is navigation, not a cleanup action: the
    /// deck should simply end up on the photo the user was looking at when
    /// they closed it, and ⌘Z must not rewind that.
    func focus(on itemID: MediaItem.ID) {
        guard
            !isDeleting,
            items.contains(where: { $0.id == itemID }),
            !markedIDs.contains(itemID),
            currentItemID != itemID
        else {
            return
        }
        currentItemID = itemID
    }

    func browse(_ direction: BrowseDirection) {
        guard
            !isDeleting,
            let currentIndex = currentRemainingIndex
        else {
            return
        }

        let targetIndex: Int
        let sourceItemID = remainingItems[currentIndex].id
        switch direction {
        case .previous:
            guard currentIndex > 0 else { return }
            targetIndex = currentIndex - 1
        case .next:
            guard currentIndex + 1 < remainingItems.count else { return }
            targetIndex = currentIndex + 1
        }

        currentItemID = remainingItems[targetIndex].id
        undoSteps.append(.browse(fromItemID: sourceItemID))
    }

    func undoLastAction() {
        guard !isDeleting, let step = undoSteps.popLast() else { return }

        switch step {
        case .mark(let itemID):
            markedIDs.remove(itemID)
            markHistory.removeAll { $0 == itemID }
            if items.contains(where: { $0.id == itemID }) {
                currentItemID = itemID
            }
        case .browse(let fromItemID):
            if items.contains(where: { $0.id == fromItemID }),
               !markedIDs.contains(fromItemID) {
                currentItemID = fromItemID
            }
        }
    }

    func undoLastMark() {
        guard canUndo, let itemID = markHistory.popLast() else { return }
        markedIDs.remove(itemID)
        undoSteps.removeAll {
            if case .mark(let undoItemID) = $0 {
                return undoItemID == itemID
            }
            return false
        }

        if items.contains(where: { $0.id == itemID }) {
            currentItemID = itemID
        }
    }

    func unmarkForDeletion(ids: Set<String>) {
        let validIDs = ids.intersection(Set(items.map(\.id)))
        guard !validIDs.isEmpty, !isDeleting else { return }

        markedIDs.subtract(validIDs)
        markHistory.removeAll { validIDs.contains($0) }
        undoSteps.removeAll {
            if case .mark(let itemID) = $0 {
                return validIDs.contains(itemID)
            }
            return false
        }

        if currentItem == nil, let firstRemainingItem = remainingItems.first {
            currentItemID = firstRemainingItem.id
        }
    }

    func restartReview() {
        guard !isDeleting else { return }
        markedIDs.removeAll()
        markHistory.removeAll()
        undoSteps = []
        currentItemID = items.first?.id
    }

    func deleteMarkedFiles() async {
        let markedItems = markedForDeletion
        guard !markedItems.isEmpty, !isDeleting else { return }

        isDeleting = true
        defer { isDeleting = false }

        let report = await MediaDeletionService.delete(markedItems)
        let previousCurrentItemID = currentItemID
        items.removeAll { report.deletedIDs.contains($0.id) }
        markedIDs.subtract(report.deletedIDs)
        markHistory.removeAll { report.deletedIDs.contains($0) }
        undoSteps = []

        if let previousCurrentItemID,
           items.contains(where: { $0.id == previousCurrentItemID }),
           !markedIDs.contains(previousCurrentItemID) {
            currentItemID = previousCurrentItemID
        } else {
            currentItemID = remainingItems.first?.id
        }

        if report.failures.isEmpty {
            Haptics.success()
            alert = SessionAlert(
                title: "已删除 \(report.deletedIDs.count) 个文件",
                message: "文件已从所选文件夹中移除，其他项目保持不变。"
            )
        } else if report.deletedIDs.isEmpty {
            Haptics.warning()
            alert = SessionAlert(
                title: "删除失败",
                message: "可能需要在 Files 中重新授权该文件夹，或文件正被其他应用使用。"
            )
        } else {
            Haptics.warning()
            alert = SessionAlert(
                title: "部分文件未删除",
                message: "成功删除 \(report.deletedIDs.count) 个，另有 \(report.failures.count) 个失败。失败项目仍保留为待删除状态。"
            )
        }
    }

    private func loadFolder(
        _ url: URL,
        source: FolderLoadSource,
        recordID: UUID,
        persistBookmark: Bool
    ) async {
        loadGeneration += 1
        let generation = loadGeneration
        enrichmentTask?.cancel()
        enrichmentTask = nil
        isLoading = true
        alert = nil

        let usesActiveScope = source != .selected && (scopedURL.map {
            FolderRecord.normalized($0).path == FolderRecord.normalized(url).path
        } ?? false)
        let candidateStarted = usesActiveScope
            ? false
            : url.startAccessingSecurityScopedResource()

        #if DEBUG
        let accessMessage = "QINGPIAN security scope started=\(candidateStarted) "
            + "url=\(url.absoluteString)\n"
        FileHandle.standardError.write(Data(accessMessage.utf8))
        #endif

        do {
            // Merge cached ratios before the first layout, then read only
            // the first screen's image headers. The gallery opens with real
            // geometry instead of fallback tiles that reflow moments later.
            let scannedItems = try await scanner.enumerate(
                rootURL: url,
                directOnly: splitsSubfolders
            )
            guard generation == loadGeneration else {
                if candidateStarted {
                    url.stopAccessingSecurityScopedResource()
                }
                return
            }

            if !usesActiveScope {
                stopSecurityScope()
                scopedURL = url
                didStartSecurityScope = candidateStarted
            }

            let cachedEntries = await metadataCache.entries(folderID: recordID)
            guard generation == loadGeneration else { return }

            var prepared = Self.applying(cachedEntries, to: scannedItems)
            let prewarmed = await scanner.prewarmAspectRatios(
                prepared,
                limit: 60
            )
            guard generation == loadGeneration else { return }

            for (index, ratio) in prewarmed
            where prepared.indices.contains(index) {
                prepared[index] = prepared[index].withAspectRatio(ratio)
            }
            cacheEntries = Self.makeCacheEntries(from: prepared)
            pendingCacheWrites = 0

            folderURL = url
            items = prepared
            markedIDs = []
            markHistory = []
            undoSteps = []
            currentItemID = prepared.first?.id
            activeFolderID = recordID
            unavailableCoverIDs.remove(recordID)
            if let firstItem = prepared.first {
                folderCovers[recordID] = firstItem
                Task { [weak self] in
                    guard let self else { return }
                    guard
                        let image = await ThumbnailProvider.shared.image(
                            for: firstItem
                        ),
                        self.activeFolderID == recordID
                    else {
                        return
                    }
                    self.folderCoverImages[recordID] = image
                }
            } else {
                folderCovers.removeValue(forKey: recordID)
                folderCoverImages.removeValue(forKey: recordID)
            }
            moveFolderToFront(
                FolderRecord(id: recordID, url: url)
            )

            if persistBookmark {
                do {
                    try bookmarkStore.save(url, id: recordID)
                } catch {
                    alert = SessionAlert(
                        title: "无法保存文件夹记录",
                        message: "当前文件夹仍可使用，但重新打开应用后可能需要再次选择。"
                    )
                }
            }

            isLoading = false
            if !prepared.isEmpty {
                startEnrichment(
                    for: prepared,
                    generation: generation
                )
            }
        } catch {
            if candidateStarted {
                url.stopAccessingSecurityScopedResource()
            }

            guard generation == loadGeneration else { return }

            let nsError = error as NSError
            Logger(subsystem: "com.edy.qingpian", category: "FolderAccess")
                .error("Folder read failed: domain=\(nsError.domain, privacy: .public) code=\(nsError.code) scopeStarted=\(candidateStarted) reusedScope=\(usesActiveScope)")
            if FolderRecovery.requiresAuthorization(error) {
                alert = SessionAlert(
                    title: "文件夹需要重新授权",
                    message: "请在文件中重新选择这个文件夹，允许清片访问。",
                    folderRecovery: .reauthorize
                )
            } else {
                alert = SessionAlert(
                    title: "无法读取文件夹",
                    message: "可以再试一次。若仍失败，请先确认能在「文件」中打开这个文件夹。",
                    folderRecovery: .retry { [weak self] in
                        await self?.loadFolder(
                            url, source: source, recordID: recordID,
                            persistBookmark: persistBookmark
                        )
                    }
                )
            }
        }

        isLoading = false
    }

    private func startEnrichment(
        for items: [MediaItem],
        generation: Int
    ) {
        let scanner = self.scanner
        let snapshot = items
        enrichmentTask?.cancel()
        enrichmentTask = Task { [weak self] in
            guard let self else { return }

            var pending: [Int: MediaMetadataUpdate] = [:]
            var lastPublish = ContinuousClock.now

            for await batch in scanner.enrich(snapshot) {
                guard
                    !Task.isCancelled,
                    self.loadGeneration == generation
                else {
                    return
                }

                for update in batch {
                    pending[update.index] = update
                }

                let now = ContinuousClock.now
                if pending.count >= 16
                    || now - lastPublish >= Duration.milliseconds(250) {
                    self.applyMetadata(pending, generation: generation)
                    pending.removeAll(keepingCapacity: true)
                    lastPublish = now
                }
            }

            guard
                !Task.isCancelled,
                self.loadGeneration == generation
            else {
                return
            }
            if !pending.isEmpty {
                self.applyMetadata(pending, generation: generation)
            }
            self.persistMetadataCache()
        }
    }

    private func applyMetadata(
        _ updates: [Int: MediaMetadataUpdate],
        generation: Int
    ) {
        guard generation == loadGeneration, !updates.isEmpty else { return }

        var updated = items
        var didChange = false

        for (index, update) in updates {
            guard updated.indices.contains(index) else { continue }
            let current = updated[index]
            guard
                current.aspectRatio != update.aspectRatio
                    || current.luminance != update.luminance
            else {
                continue
            }

            updated[index] = current
                .withAspectRatio(update.aspectRatio)
                .withLuminance(update.luminance)
            recordCacheEntry(for: updated[index])
            didChange = true
        }

        if didChange {
            items = updated
        }
    }

    private func recordCacheEntry(for item: MediaItem) {
        guard let entry = Self.makeCacheEntry(for: item) else { return }
        cacheEntries[item.relativePath] = entry
        pendingCacheWrites += 1

        if pendingCacheWrites >= 500 {
            pendingCacheWrites = 0
            persistMetadataCache()
        }
    }

    private func persistMetadataCache() {
        guard let folderID = activeFolderID else { return }
        let entries = cacheEntries
        let cache = metadataCache

        Task {
            await cache.replace(folderID: folderID, entries: entries)
        }
    }

    private static func applying(
        _ entries: [String: MediaMetadataCache.Entry],
        to items: [MediaItem]
    ) -> [MediaItem] {
        guard !entries.isEmpty else { return items }

        var result = items
        for index in result.indices {
            let item = result[index]
            guard
                let entry = entries[item.relativePath],
                entry.fileSize == item.fileSize,
                entry.modifiedAt == item.modifiedAt?.timeIntervalSince1970
            else {
                continue
            }

            result[index] = item
                .withAspectRatio(entry.aspectRatio.map { CGFloat($0) })
                .withLuminance(entry.luminance.map { CGFloat($0) })
        }
        return result
    }

    private static func makeCacheEntries(
        from items: [MediaItem]
    ) -> [String: MediaMetadataCache.Entry] {
        var entries: [String: MediaMetadataCache.Entry] = [:]
        entries.reserveCapacity(items.count)

        for item in items {
            guard let entry = makeCacheEntry(for: item) else { continue }
            entries[item.relativePath] = entry
        }
        return entries
    }

    private static func makeCacheEntry(
        for item: MediaItem
    ) -> MediaMetadataCache.Entry? {
        guard item.aspectRatio != nil || item.luminance != nil else {
            return nil
        }

        return MediaMetadataCache.Entry(
            fileSize: item.fileSize,
            modifiedAt: item.modifiedAt?.timeIntervalSince1970,
            aspectRatio: item.aspectRatio.map { Double($0) },
            luminance: item.luminance.map { Double($0) }
        )
    }

    private func loadCover(for folder: FolderRecord) async {
        defer { coverLoadingIDs.remove(folder.id) }

        let usesActiveScope = scopedURL.map {
            FolderRecord.normalized($0).path == FolderRecord.normalized(folder.url).path
        } ?? false
        let started = usesActiveScope
            ? false
            : folder.url.startAccessingSecurityScopedResource()
        defer {
            if started {
                folder.url.stopAccessingSecurityScopedResource()
            }
        }

        guard
            let item = try? await scanner.firstMedia(
                rootURL: folder.url,
                directOnly: splitsSubfolders
            ),
            !Task.isCancelled,
            folders.contains(where: { $0.id == folder.id })
        else {
            if folders.contains(where: { $0.id == folder.id }) {
                unavailableCoverIDs.insert(folder.id)
            }
            return
        }

        folderCovers[folder.id] = item

        // Generate the thumbnail while access is still granted.
        if let image = await ThumbnailProvider.shared.image(for: item) {
            folderCoverImages[folder.id] = image
        }

        unavailableCoverIDs.remove(folder.id)
    }

    private func moveFolderToFront(_ folder: FolderRecord) {
        folders.removeAll {
            $0.id == folder.id || $0.matches(folder.url)
        }
        folders.insert(folder, at: 0)
    }

    private func stopSecurityScope() {
        guard didStartSecurityScope, let scopedURL else {
            self.scopedURL = nil
            didStartSecurityScope = false
            return
        }
        scopedURL.stopAccessingSecurityScopedResource()
        self.scopedURL = nil
        didStartSecurityScope = false
    }

    private var currentRemainingIndex: Int? {
        guard let currentItemID else { return nil }
        return remainingItems.firstIndex { $0.id == currentItemID }
    }

    #if DEBUG
    private static func demoFolderFromArguments() -> URL? {
        let arguments = ProcessInfo.processInfo.arguments
        guard
            let flagIndex = arguments.firstIndex(of: "--demo-folder"),
            arguments.indices.contains(flagIndex + 1)
        else {
            return nil
        }
        return URL(fileURLWithPath: arguments[flagIndex + 1], isDirectory: true)
    }
    #endif
}
