import Foundation

struct DeletionFailure: Identifiable, Sendable {
    let id: String
    let name: String
    let message: String
}

struct DeletionReport: Sendable {
    let deletedIDs: Set<String>
    let failures: [DeletionFailure]
}

enum MediaDeletionService {
    static func delete(_ items: [MediaItem]) async -> DeletionReport {
        await Task.detached(priority: .userInitiated) {
            var deletedIDs = Set<String>()
            var failures: [DeletionFailure] = []

            for item in items {
                do {
                    try coordinateDeletion(for: item.url)
                    deletedIDs.insert(item.id)
                } catch {
                    failures.append(
                        DeletionFailure(
                            id: item.id,
                            name: item.name,
                            message: error.localizedDescription
                        )
                    )
                }
            }

            return DeletionReport(deletedIDs: deletedIDs, failures: failures)
        }.value
    }

    private static func coordinateDeletion(for url: URL) throws {
        var coordinationError: NSError?
        var deletionError: Error?
        let coordinator = NSFileCoordinator()

        coordinator.coordinate(
            writingItemAt: url,
            options: .forDeleting,
            error: &coordinationError
        ) { coordinatedURL in
            do {
                try FileManager.default.removeItem(at: coordinatedURL)
            } catch {
                deletionError = error
            }
        }

        if let coordinationError {
            throw coordinationError
        }
        if let deletionError {
            throw deletionError
        }
    }
}
