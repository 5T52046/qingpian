import Foundation

struct RestoredFolderBookmark {
    let id: UUID
    let url: URL
    let isStale: Bool
}

struct FolderBookmarkStore {
    private let defaults: UserDefaults
    private let bookmarksKey = "qingpian.folderBookmarks"
    private let activeFolderKey = "qingpian.activeFolderRecordID"
    private let legacyBookmarkKey = "qingpian.selectedFolderBookmark"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    @discardableResult
    func save(_ url: URL, id: UUID = UUID()) throws -> UUID {
        let bookmarkData = try makeBookmarkData(for: url)
        var entries = loadEntries()
        entries.removeAll { $0.id == id }
        entries.insert(
            BookmarkEntry(
                id: id,
                bookmarkData: bookmarkData,
                lastOpenedAt: Date()
            ),
            at: 0
        )
        persist(entries)
        select(id)
        defaults.removeObject(forKey: legacyBookmarkKey)
        return id
    }

    func restore() throws -> RestoredFolderBookmark? {
        try restoreAll().first
    }

    func restoreAll() throws -> [RestoredFolderBookmark] {
        var entries = loadEntries()
        var restored: [RestoredFolderBookmark] = []
        var didRefreshBookmark = false

        for index in entries.indices {
            var isStale = false
            guard let url = try? URL(
                resolvingBookmarkData: entries[index].bookmarkData,
                options: [.withoutUI, .withoutImplicitStartAccessing],
                relativeTo: nil,
                bookmarkDataIsStale: &isStale
            ) else {
                continue
            }

            if isStale,
               let refreshedData = try? makeBookmarkData(for: url) {
                entries[index].bookmarkData = refreshedData
                didRefreshBookmark = true
            }

            restored.append(
                RestoredFolderBookmark(
                    id: entries[index].id,
                    url: url,
                    isStale: isStale
                )
            )
        }

        if didRefreshBookmark {
            persist(entries)
        }
        return restored
    }

    func activeFolderID() -> UUID? {
        guard let rawValue = defaults.string(forKey: activeFolderKey) else {
            return nil
        }
        return UUID(uuidString: rawValue)
    }

    func select(_ id: UUID) {
        defaults.set(id.uuidString, forKey: activeFolderKey)
    }

    func delete(_ id: UUID) {
        var entries = loadEntries()
        entries.removeAll { $0.id == id }
        persist(entries)

        if activeFolderID() == id {
            defaults.removeObject(forKey: activeFolderKey)
        }
    }

    func clear() {
        defaults.removeObject(forKey: bookmarksKey)
        defaults.removeObject(forKey: activeFolderKey)
        defaults.removeObject(forKey: legacyBookmarkKey)
    }

    private func makeBookmarkData(for url: URL) throws -> Data {
        try url.bookmarkData(
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        )
    }

    private func loadEntries() -> [BookmarkEntry] {
        if let data = defaults.data(forKey: bookmarksKey),
           let entries = try? JSONDecoder().decode([BookmarkEntry].self, from: data) {
            return entries
        }

        guard let legacyData = defaults.data(forKey: legacyBookmarkKey) else {
            return []
        }

        let migratedEntries = [
            BookmarkEntry(
                id: UUID(),
                bookmarkData: legacyData,
                lastOpenedAt: Date()
            )
        ]
        persist(migratedEntries)
        if let migratedID = migratedEntries.first?.id {
            select(migratedID)
        }
        defaults.removeObject(forKey: legacyBookmarkKey)
        return migratedEntries
    }

    private func persist(_ entries: [BookmarkEntry]) {
        guard let data = try? JSONEncoder().encode(entries) else { return }
        defaults.set(data, forKey: bookmarksKey)
    }
}

private struct BookmarkEntry: Codable {
    let id: UUID
    var bookmarkData: Data
    let lastOpenedAt: Date
}
