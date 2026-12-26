import SwiftUI

/// Cover art, by the same rule as the Mac and Android apps. In order: a
/// picture beside the game (same name, or cover/folder/boxart, .png or .jpg); a
/// picture fetched before; Wikipedia's cover for an article with exactly the
/// game's title. A game without a match gets a plain tile: no art is better
/// than the wrong art.
@MainActor
final class BoxArt: ObservableObject {
    @Published private(set) var images: [URL: UIImage] = [:]
    private var requested: Set<URL> = []

    private static let cache: URL = {
        let folder = URL.cachesDirectory.appending(path: "boxart", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }()

    /// Asked for by each tile as it appears.
    func fetch(_ game: Game) async {
        guard requested.insert(game.url).inserted else { return }
        images[game.url] = await Self.load(game, cache: Self.cache)
    }

    /// For a game that is gone: another of the same name is looked up afresh.
    func forget(_ game: Game) {
        images[game.url] = nil
        requested.remove(game.url)
    }

    nonisolated private static func load(_ game: Game, cache: URL) async -> UIImage? {
        let folder = game.url.deletingLastPathComponent()
        for name in [game.title, "cover", "folder", "boxart"] {
            for ext in ["png", "jpg", "jpeg"] {
                if let image = UIImage(contentsOfFile: folder.appending(path: name + "." + ext).path) { return image }
            }
        }
        let cached = cache.appending(path: key(game.title) + ".img")
        if let image = UIImage(contentsOfFile: cached.path) { return image }
        // A title that had no match is asked about again after a week.
        let missing = cached.appendingPathExtension("none")
        if let date = (try? FileManager.default.attributesOfItem(atPath: missing.path))?[.modificationDate] as? Date,
           Date().timeIntervalSince(date) < 7 * 86400 { return nil }

        // No answer (offline, say) is not "no match": it is asked again next time.
        let data: Data?
        do { data = try await fetchFromWikipedia(title: game.title) } catch { return nil }
        if let data, let image = UIImage(data: data) {
            try? data.write(to: cached, options: .atomic)
            return image
        }
        FileManager.default.createFile(atPath: missing.path, contents: Data())
        return nil
    }

    /// Letters and digits only, lower case: "FreeFall 3050 A.D" and "Freefall 3050 A.D." are the same title.
    nonisolated static func key(_ title: String) -> String {
        String(String.UnicodeScalarView(title.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }))
    }

    nonisolated private static func get(_ url: URL, timeout: TimeInterval) async throws -> Data {
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.setValue("nagori3k/0.1 (https://github.com/jake74/nagori3k)", forHTTPHeaderField: "User-Agent") // as the other apps
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return data
    }

    /// Nil when Wikipedia answered and has no match; throws when it did not answer.
    nonisolated private static func fetchFromWikipedia(title: String) async throws -> Data? {
        var components = URLComponents(string: "https://en.wikipedia.org/w/api.php")!
        components.queryItems = [
            .init(name: "action", value: "query"), .init(name: "format", value: "json"),
            .init(name: "prop", value: "pageimages"), .init(name: "piprop", value: "thumbnail"),
            .init(name: "pithumbsize", value: "600"), .init(name: "pilicense", value: "any"),
            .init(name: "generator", value: "search"), .init(name: "gsrsearch", value: "\(title) Nuon video game"),
            .init(name: "gsrlimit", value: "5"),
        ]
        guard let url = components.url else { return nil }
        guard let json = try JSONSerialization.jsonObject(with: try await get(url, timeout: 15)) as? [String: Any],
              json["error"] == nil else { throw URLError(.cannotParseResponse) }
        guard let query = json["query"] as? [String: Any], let pages = query["pages"] as? [String: [String: Any]] else { return nil }
        let wanted = key(title)
        for page in pages.values {
            guard let pageTitle = page["title"] as? String, key(pageTitle) == wanted,
                  let source = (page["thumbnail"] as? [String: Any])?["source"] as? String, let image = URL(string: source) else { continue }
            return try await get(image, timeout: 20)
        }
        return nil
    }
}
