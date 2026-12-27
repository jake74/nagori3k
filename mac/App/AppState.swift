import SwiftUI
import AppKit

/// One playable file in the library.
struct Game: Identifiable, Hashable {
    let url: URL
    var id: URL { url }
    var title: String { url.deletingPathExtension().lastPathComponent }

    /// The one game the Per Game options are for. By the name written on the
    /// disc, so that a renamed file is still known; a .chd is compressed and
    /// does not show it, so there the file's name decides. As on Android and iPhone.
    var isTempest3000: Bool {
        if let file = try? FileHandle(forReadingFrom: url), (try? file.seek(toOffset: 16 * 2048)) != nil,
           let sector = try? file.read(upToCount: 72), sector.count == 72, sector[1..<6] == Data("CD001".utf8) {
            return String(decoding: sector[40..<72], as: UTF8.self).trimmingCharacters(in: .whitespaces) == "Tempest (NUON)"
        }
        return title.lowercased().filter { $0.isLetter || $0.isNumber }.contains("tempest3000")
    }
}

let nuonButtonNames = ["Up", "Down", "Left", "Right", "A", "B", "Start", "NUON", "L", "R", "C Up", "C Left", "C Down", "C Right"]
let padElementNames = ["D-pad Up", "D-pad Down", "D-pad Left", "D-pad Right",
                       "Cross / A", "Circle / B", "Square / X", "Triangle / Y",
                       "L1", "R1", "L2", "R2", "Menu / Options", "Create / View", "L3", "R3"]
// NUON A is Cross / A and NUON B is Circle / B, name for name.
let defaultPadMapping = [0, 1, 2, 3, 4, 5, 12, 13, 8, 9, 7, 6, 10, 11]
// Arrows, Z, X, Return, Tab, A, S, I, J, K, L.
let defaultKeyMapping = [126, 125, 123, 124, 6, 7, 36, 48, 0, 1, 34, 38, 40, 37]

@MainActor
final class AppState: ObservableObject {
    @Published var libraryPath: String { didSet { defaults.set(libraryPath, forKey: "libraryPath"); scanLibrary() } }
    @Published var games: [Game] = []
    @Published var playing: Game?
    @Published var loadError: String?
    @Published var isFullScreen = false
    weak var gameWindow: NSWindow?

    /// The toolbar (and with it the title bar) is put away while a game has the full screen.
    func updateWindowChrome() {
        gameWindow?.toolbar?.isVisible = !(isFullScreen && playing != nil)
    }

    // Settings. Each one is stored and, where the core has an option for it, passed on.
    @Published var stickEnabled: Bool { didSet { store("stickEnabled", stickEnabled) } }
    @Published var stickSensitivity: Double { didSet { store("stickSensitivity", stickSensitivity) } }
    @Published var stickWeight: Double { didSet { store("stickWeight", stickWeight) } }
    @Published var stickReversed: Bool { didSet { store("stickReversed", stickReversed) } }
    @Published var triggersSteer: Bool { didSet { store("triggersSteer", triggersSteer) } }
    @Published var scanlines: Bool { didSet { store("scanlines", scanlines) } }
    @Published var showFrameRate: Bool { didSet { store("showFrameRate", showFrameRate) } }
    @Published var stretchToFill: Bool { didSet { store("stretchToFill", stretchToFill) } }
    @Published var stretchTo16by9: Bool { didSet { store("stretchTo16by9", stretchTo16by9) } }
    /// Frames a second the game may draw: 0 for no limit, or 30, 24, 20.
    @Published var frameLimit: Int { didSet { store("frameLimit", frameLimit) } }
    @Published var skipControllerMessage: Bool { didSet { store("skipControllerMessage", skipControllerMessage) } }
    @Published var keepHighScores: Bool { didSet { store("keepHighScores", keepHighScores) } }
    @Published var checkForUpdates: Bool { didSet { defaults.set(checkForUpdates, forKey: "checkForUpdates") } }
    @Published var skippedUpdateVersion: String { didSet { defaults.set(skippedUpdateVersion, forKey: "skippedUpdateVersion") } }
    /// The newest release found, if it is newer than this one. See Updates.swift.
    @Published var availableUpdate: UpdateInfo?
    /// What "Check now" found, in words, for Options.
    @Published var updateStatus: String?
    @Published var checkingForUpdate = false
    @Published var padMapping: [Int] { didSet { defaults.set(padMapping, forKey: "padMapping"); applyMappings() } }
    @Published var keyMapping: [Int] { didSet { defaults.set(keyMapping, forKey: "keyMapping"); applyMappings() } }

    private let defaults = UserDefaults.standard
    private var coreStarted = false
    /// The game being played is Tempest 3000: the Per Game options count for that game only.
    private var isTempest = false

    static let supportDirectory: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("nagori3k", isDirectory: true)
    }()
    static var saveDirectory: URL { supportDirectory.appendingPathComponent("saves", isDirectory: true) }

    init() {
        let d = UserDefaults.standard
        d.register(defaults: [
            "stickEnabled": true, "stickSensitivity": 140.0, "stickWeight": 100.0, "stickReversed": false, "triggersSteer": false,
            "scanlines": false, "showFrameRate": false, "stretchToFill": false, "stretchTo16by9": true, "skipControllerMessage": true, "keepHighScores": true, "checkForUpdates": true,
        ])
        libraryPath = d.string(forKey: "libraryPath") ?? ""
        stickEnabled = d.bool(forKey: "stickEnabled")
        stickSensitivity = d.double(forKey: "stickSensitivity")
        stickWeight = d.double(forKey: "stickWeight")
        stickReversed = d.bool(forKey: "stickReversed")
        triggersSteer = d.bool(forKey: "triggersSteer")
        scanlines = d.bool(forKey: "scanlines")
        showFrameRate = d.bool(forKey: "showFrameRate")
        stretchToFill = d.bool(forKey: "stretchToFill")
        stretchTo16by9 = d.bool(forKey: "stretchTo16by9")
        // Before there was a choice of rates this was a switch, on for 30.
        // The default is here, not registered above: a registered one would hide
        // that nothing has been stored yet.
        if let stored = d.object(forKey: "frameLimit") as? Int {
            frameLimit = stored
        } else {
            frameLimit = d.object(forKey: "limitTo30") as? Bool == false ? 0 : 30
        }
        skipControllerMessage = d.bool(forKey: "skipControllerMessage")
        keepHighScores = d.bool(forKey: "keepHighScores")
        checkForUpdates = d.bool(forKey: "checkForUpdates")
        skippedUpdateVersion = d.string(forKey: "skippedUpdateVersion") ?? ""
        let pad = d.array(forKey: "padMapping") as? [Int] ?? defaultPadMapping
        let keys = d.array(forKey: "keyMapping") as? [Int] ?? defaultKeyMapping
        padMapping = pad.count == nuonButtonNames.count ? pad : defaultPadMapping
        keyMapping = keys.count == nuonButtonNames.count ? keys : defaultKeyMapping
        try? FileManager.default.createDirectory(at: Self.saveDirectory, withIntermediateDirectories: true)
        applyOptions()
        applyMappings()
        scanLibrary()
    }

    private func store(_ key: String, _ value: Any) {
        defaults.set(value, forKey: key)
        applyOptions()
    }

    /// Everything the core is told, in its own option names.
    func applyOptions() {
        func set(_ key: String, _ value: String) { NagoriGameView.setOption(key, value: value) }
        // The triggers go through the same flywheel as the stick, so either one needs it.
        set("nuance_controller", isTempest && (stickEnabled || triggersSteer) ? "analog stick" : "d-pad only")
        NagoriGameView.setStickSteers(stickEnabled)
        NagoriGameView.setTriggersSteer(triggersSteer && isTempest) // buttons in any other game
        set("nuance_spinner_sensitivity", "\(Int(stickSensitivity))%")
        set("nuance_spinner_inertia", "\(Int(stickWeight))%")
        set("nuance_spinner_invert", stickReversed ? "reversed" : "normal")
        set("nuance_scanlines", scanlines ? "enabled" : "disabled")
        NagoriGameView.setStretchToFill(stretchToFill)
        NagoriGameView.setShowsFrameRate(showFrameRate)
        NagoriGameView.setStretchOnlyTo16by9InFullScreen(stretchTo16by9)
        // Other games get no limit: Merlin Racing hangs on its first screens with any.
        set("nuance_max_fps", isTempest && frameLimit > 0 ? "\(frameLimit)" : "unlimited")
        set("nuance_skip_controller_message", skipControllerMessage ? "enabled" : "disabled")
        set("nuance_t3k_high_scores", keepHighScores ? "keep" : "do not keep")
    }

    func applyMappings() {
        NagoriGameView.setPadMapping(padMapping.map { NSNumber(value: $0) })
        NagoriGameView.setKeyMapping(keyMapping.map { NSNumber(value: $0) })
    }

    func resetMappings() {
        padMapping = defaultPadMapping
        keyMapping = defaultKeyMapping
    }

    // MARK: Library

    func chooseLibraryFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Choose"
        panel.message = "Choose the folder that holds your NUON disc images."
        if panel.runModal() == .OK, let url = panel.url { libraryPath = url.path }
    }

    /// Disc images and programs the core can load, in the folder and up to two
    /// levels below it. One entry per title: an .iso wins over anything else
    /// of the same name.
    func scanLibrary() {
        guard !libraryPath.isEmpty else { games = []; return }
        let root = URL(fileURLWithPath: libraryPath, isDirectory: true)
        let wanted = ["iso": 0, "chd": 1, "cof": 2, "run": 3]
        var best: [String: (rank: Int, url: URL)] = [:]
        let fm = FileManager.default
        func visit(_ dir: URL, depth: Int) {
            guard let items = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) else { return }
            for item in items {
                let isDir = (try? item.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
                if isDir { if depth < 2 { visit(item, depth: depth + 1) }; continue }
                guard let rank = wanted[item.pathExtension.lowercased()] else { continue }
                let key = item.deletingPathExtension().lastPathComponent.lowercased()
                if let existing = best[key], existing.rank <= rank { continue }
                best[key] = (rank, item)
            }
        }
        visit(root, depth: 0)
        games = best.values.map { Game(url: $0.url) }.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }

    // MARK: Playing

    /// A folder of this run's own for the core's temporary files, with
    /// those of runs that ended without warning deleted. Named by process, so
    /// that a second copy of the app does not lose the files it is using.
    private func prepareUnpackFolder() {
        let fm = FileManager.default
        let base = fm.temporaryDirectory
        let prefix = "nagori3k-unpacked-"
        for name in (try? fm.contentsOfDirectory(atPath: base.path)) ?? [] where name.hasPrefix(prefix) {
            guard let pid = pid_t(name.dropFirst(prefix.count)), pid > 0 else { continue }
            if pid == getpid() || (kill(pid, 0) != 0 && errno == ESRCH) { try? fm.removeItem(at: base.appendingPathComponent(name)) }
        }
        let folder = base.appendingPathComponent(prefix + "\(getpid())", isDirectory: true)
        if (try? fm.createDirectory(at: folder, withIntermediateDirectories: true)) != nil { setenv("TMPDIR", folder.path, 1) }
    }

    func startCoreIfNeeded() -> Bool {
        if coreStarted { return true }
        prepareUnpackFolder()
        let bundle = Bundle.main
        let core = (bundle.privateFrameworksPath ?? "") + "/nuance_libretro.dylib"
        let system = (bundle.resourcePath ?? "") + "/system"
        coreStarted = NagoriGameView.startCore(at: core, systemDirectory: system, saveDirectory: Self.saveDirectory.path)
        if !coreStarted { loadError = "The emulator core could not be loaded." }
        return coreStarted
    }

    func play(_ game: Game) {
        guard startCoreIfNeeded() else { return }
        isTempest = game.isTempest3000
        applyOptions()
        loadError = nil
        playing = game
    }

    func stop() { playing = nil }

    /// Removes the kept high scores. With a game running, the core also puts
    /// the game's original table back.
    func deleteHighScores() {
        if playing != nil {
            NagoriGameView.setOption("nuance_t3k_high_scores", value: "erase")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.applyOptions() }
        }
        let fm = FileManager.default
        for file in (try? fm.contentsOfDirectory(at: Self.saveDirectory, includingPropertiesForKeys: nil)) ?? []
        where file.pathExtension == "hiscores" {
            try? fm.removeItem(at: file)
        }
    }
}
