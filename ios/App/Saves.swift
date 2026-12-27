import Foundation

/// A game's saves, kept in Application Support under the game's title, so that
/// they outlive the disc image. In the page the core knows them as game.<kind>.
struct Saves {
    /// Tempest 3000's table of high scores, and the console's flash memory. Nothing else is taken from the page.
    static let kinds = ["hiscores": 4096, "nuonsave": 2 * 1024 * 1024] // the most each may hold

    let title: String

    private static var folder: URL { .applicationSupportDirectory.appending(path: "saves", directoryHint: .isDirectory) }
    private func file(_ kind: String) -> URL {
        // One name for "Tempest 3000" and "TEMPEST 3000", however its accents are spelt.
        Self.folder.appending(path: title.lowercased().precomposedStringWithCanonicalMapping + "." + kind)
    }

    /// By the name the core looks for. Throws if one is there but cannot be read:
    /// the game must not start without it and then write over it.
    func load() throws -> [String: Data] {
        var found: [String: Data] = [:]
        for kind in Self.kinds.keys where FileManager.default.fileExists(atPath: file(kind).path) {
            found["game." + kind] = try Data(contentsOf: file(kind))
        }
        return found
    }

    /// Every game's kept high scores: only Tempest 3000 has any.
    static func deleteHighScores() throws {
        guard FileManager.default.fileExists(atPath: folder.path) else { return }
        for file in try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) where file.pathExtension == "hiscores" {
            try FileManager.default.removeItem(at: file)
        }
    }

    /// `name` comes from the page and is only compared, never used as a path.
    func store(_ name: String, _ data: Data) throws {
        guard let (kind, most) = Self.kinds.first(where: { "game." + $0.key == name }), !data.isEmpty, data.count <= most else {
            throw CocoaError(.fileWriteInvalidFileName)
        }
        try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        try data.write(to: file(kind), options: .atomic)
    }
}
