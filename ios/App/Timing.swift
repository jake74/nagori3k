import Foundation

/// How fast a game's processors run and how often it may draw. This table is
/// the only place that decides it: change the numbers here.
///
/// - threads: a thread for each of the NUON's four processors.
/// - speed: "100%" is the real chip's rate, 54 million packets a second each
///   ("25%" upwards; below 100% the frame limit is ignored by the core).
/// - frameLimit: "24", "30", "20", "15" or "unlimited".
struct Timing {
    var threads: Bool, speed: String, frameLimit: String

    // The game's own speed follows its frame rate. The pace is still to be
    // settled against a real console (core/docs/wasm-port.md, "Console pace").
    static let tempest3000 = Timing(threads: true, speed: "100%", frameLimit: "24")
    // Merlin Racing hangs on its first screens with any frame limit.
    static let otherGames  = Timing(threads: true, speed: "100%", frameLimit: "unlimited")

    static func of(_ game: Game) -> Timing { game.isTempest3000 ? tempest3000 : otherGames }

    var coreOptions: [String] {
        ["nuance_mpe_threads=\(threads ? "enabled" : "disabled")", "nuance_mpe_speed=\(speed)", "nuance_max_fps=\(frameLimit)"]
    }
}

extension Game {
    /// By the name written on the disc, so that a renamed file is still known.
    /// A .chd is compressed and does not show it: there the file's name decides.
    var isTempest3000: Bool {
        if let label = volumeLabel { return label == "Tempest (NUON)" }
        return BoxArt.key(title).contains("tempest3000")
    }

    /// The volume label of a plain ISO 9660 image: 32 letters, 40 bytes into sector 16.
    private var volumeLabel: String? {
        guard let file = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? file.close() }
        guard (try? file.seek(toOffset: 16 * 2048)) != nil, let sector = try? file.read(upToCount: 72), sector.count == 72,
              sector[1..<6] == Data("CD001".utf8) else { return nil }
        return String(decoding: sector[40..<72], as: UTF8.self).trimmingCharacters(in: .whitespaces)
    }
}
