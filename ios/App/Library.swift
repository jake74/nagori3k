import SwiftUI
import UniformTypeIdentifiers

/// One playable file in the library.
struct Game: Identifiable, Hashable {
    let url: URL
    var id: URL { url }
    var title: String { url.deletingPathExtension().lastPathComponent }
}

/// The games: disc images in the app's Documents folder, which is also
/// "nagori3k" in the Files app, and up to two levels of folders below it.
@MainActor
final class Library: ObservableObject {
    struct Adding { let name: String; var done = 0.0 }

    @Published private(set) var games: [Game] = []
    @Published private(set) var adding: Adding?
    @Published var message: String?

    static let folder = URL.documentsDirectory
    static let extensions = ["iso", "chd"]
    static let types = extensions.compactMap { UTType(filenameExtension: $0) }

    /// Where an image is while it is being copied: never in the library's folder.
    nonisolated private static let copying = URL.temporaryDirectory.appending(path: "adding", directoryHint: .isDirectory)
    private var copy: Task<Void, Never>?

    init() {
        try? FileManager.default.removeItem(at: Self.copying) // of a copy that the app did not live to finish
        scan()
    }

    /// One entry per title: an .iso wins over a .chd of the same name.
    func scan() {
        var best: [String: URL] = [:]
        func visit(_ folder: URL, _ depth: Int) {
            for item in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isDirectoryKey], options: .skipsHiddenFiles)) ?? [] {
                if (try? item.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true { if depth < 2 { visit(item, depth + 1) }; continue }
                let type = item.pathExtension.lowercased(), key = item.deletingPathExtension().lastPathComponent.lowercased()
                guard Self.extensions.contains(type) else { continue }
                Self.keepOutOfBackup(item)
                if best[key] == nil || type == "iso" { best[key] = item }
            }
        }
        visit(Self.folder, 0)
        games = best.values.map { Game(url: $0) }.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    /// Hundreds of megabytes that the player has elsewhere. The saves are backed up.
    nonisolated private static func keepOutOfBackup(_ file: URL) {
        var file = file, values = URLResourceValues()
        guard (try? file.resourceValues(forKeys: [.isExcludedFromBackupKey]))?.isExcludedFromBackup != true else { return }
        values.isExcludedFromBackup = true
        try? file.setResourceValues(values)
    }

    /// The disc image only: its saves stay for when it comes back.
    func delete(_ game: Game) {
        do { try FileManager.default.removeItem(at: game.url) } catch { message = "\(game.title) could not be deleted: \(error.localizedDescription)" }
        scan()
    }

    // MARK: Adding

    func add(_ source: URL) {
        guard adding == nil else { return }
        let title = source.deletingPathExtension().lastPathComponent
        guard Self.extensions.contains(source.pathExtension.lowercased()) else {
            message = "\(source.lastPathComponent) is not a disc image. nagori3k plays .iso and .chd files."
            return
        }
        guard !games.contains(where: { $0.title.lowercased() == title.lowercased() }) else {
            message = "\(title) is already in your library. To replace it, delete it first."
            return
        }
        adding = Adding(name: title)
        message = nil
        UIApplication.shared.isIdleTimerDisabled = true
        // A short look at another app does not stop the copy; a long one only holds it up.
        var grace = UIBackgroundTaskIdentifier.invalid
        func endGrace() { UIApplication.shared.endBackgroundTask(grace); grace = .invalid }
        grace = UIApplication.shared.beginBackgroundTask(withName: "copy") { MainActor.assumeIsolated { endGrace() } }

        copy = Task {
            do {
                try await Self.copy(source, to: Self.folder.appending(path: source.lastPathComponent)) { done in
                    Task { @MainActor in self.adding?.done = done }
                }
                Automation.note("app", "added \(title)")
            } catch {
                let isCancelled = Task.isCancelled || error is CancellationError
                Automation.note("app", isCancelled ? "adding cancelled" : "adding failed: \(error)")
                if !isCancelled { message = "\(title) could not be added. \(error.localizedDescription)" }
            }
            adding = nil
            UIApplication.shared.isIdleTimerDisabled = false
            endGrace()
            scan()
        }
    }

    func cancelAdding() { copy?.cancel() }

    struct NoRoom: LocalizedError {
        let needed: Int64, free: Int64
        var errorDescription: String? {
            "It needs \(needed.formatted(.byteCount(style: .file))) and only \(free.formatted(.byteCount(style: .file))) is free."
        }
    }

    /// Off the main thread, a few megabytes at a time, to a temporary file that
    /// is moved into the library when it is whole.
    nonisolated private static func copy(_ source: URL, to target: URL, progress: @escaping @Sendable (Double) -> Void) async throws {
        let isOurs = source.startAccessingSecurityScopedResource()
        defer { if isOurs { source.stopAccessingSecurityScopedResource() } }
        // The coordinator fetches a file that is still in iCloud or on a server.
        let coordinator = NSFileCoordinator()
        try await withTaskCancellationHandler {
            var problem: NSError?, result = Result<Void, Error>.success(())
            coordinator.coordinate(readingItemAt: source, error: &problem) { source in
                result = Result { try copyPieces(source, to: target, progress: progress) }
            }
            if let problem { throw problem }
            try result.get()
        } onCancel: { coordinator.cancel() }
    }

    nonisolated private static func copyPieces(_ source: URL, to target: URL, progress: (Double) -> Void) throws {
        let input = try FileHandle(forReadingFrom: source)
        defer { try? input.close() }
        let size = Int64(try input.seekToEnd())
        try input.seek(toOffset: 0)

        let margin: Int64 = 200_000_000 // iOS does badly with a full disk
        if let free = try folderCapacity(), free < size + margin { throw NoRoom(needed: size + margin, free: free) }

        try FileManager.default.createDirectory(at: copying, withIntermediateDirectories: true)
        let partial = copying.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: partial) } // once moved it is no longer there
        guard FileManager.default.createFile(atPath: partial.path, contents: nil) else { throw CocoaError(.fileWriteUnknown) }
        let output = try FileHandle(forWritingTo: partial)
        defer { try? output.close() }
        var done: Int64 = 0
        while true {
            try Task.checkCancellation()
            let count = try autoreleasepool {
                let piece = try input.read(upToCount: 4 * 1024 * 1024) ?? Data()
                try output.write(contentsOf: piece)
                return piece.count
            }
            if count == 0 { break }
            done += Int64(count)
            progress(Double(done) / Double(max(size, 1)))
        }
        guard done == size else { throw CocoaError(.fileReadCorruptFile) }
        try output.close()
        keepOutOfBackup(partial)
        try FileManager.default.moveItem(at: partial, to: target)
    }

    nonisolated private static func folderCapacity() throws -> Int64? {
        try URL.documentsDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage
    }
}
