import AVFoundation
import UIKit
import WebKit

/// One run of one game: the web view the core runs in, the server its page
/// comes from, pausing, and the saves. Closing it lets go of all of them, and
/// with the web view goes the web process and the game's memory.
@MainActor
final class GameSession: NSObject, ObservableObject, WKScriptMessageHandler, WKNavigationDelegate {
    enum Phase { case starting, running, pausing, paused }

    let game: Game
    let view: WKWebView
    @Published private(set) var phase = Phase.starting
    @Published private(set) var saveProblem: String?

    /// Called once, when it is over. With a message if that was not asked for.
    var onEnd: (String?) -> Void = { _ in }

    /// The controls on the screen are showing. In Auto they go while a controller is in use.
    @Published private(set) var isTouchShown = true
    /// Over the paused game, by a controller: which line of the menu it is on.
    enum Choice: Int, CaseIterable { case resume, options, leave }
    @Published private(set) var choice: Choice?
    @Published var isShowingOptions = false

    let isTempest: Bool

    private let settings: Settings, controllers: Controllers
    private let saves: Saves
    private var site: GameServer.Site = [:]
    private var server: GameServer?, port: UInt16 = 0, serving = 0
    private var grace = UIBackgroundTaskIdentifier.invalid
    private var observers: [NSObjectProtocol] = []
    private var isAway = false, isStill = false, isOver = false
    private var hasStarted = false          // the core has run, so there is a game to lose
    private var endedWhileAway = false, mustReload = false
    private var coreHas: [String: String] = [:] // the options as last told
    private var isErasing = false

    /// Throws if the game has saves that cannot be read.
    init(_ game: Game, settings: Settings, controllers: Controllers) throws {
        self.game = game
        self.settings = settings
        self.controllers = controllers
        isTempest = game.isTempest3000
        saves = Saves(title: game.title)

        let web = WKWebViewConfiguration()
        web.websiteDataStore = .nonPersistent() // the page keeps nothing of its own
        web.mediaTypesRequiringUserActionForPlayback = []
        web.allowsInlineMediaPlayback = true
        view = WKWebView(frame: .zero, configuration: web)
        super.init()
        isTouchShown = settings.touchControls == .always || (settings.touchControls == .auto && controllers.name == nil)
        try makeSite()
        web.userContentController.add(self, name: "app")
        view.navigationDelegate = self
        view.isOpaque = false
        view.backgroundColor = .black
        view.scrollView.isScrollEnabled = false
        view.scrollView.contentInsetAdjustmentBehavior = .never

        setSoundCategory()
        try? AVAudioSession.sharedInstance().setActive(true)
        observe(UIApplication.willResignActiveNotification) { $0.leave() }
        observe(UIApplication.didEnterBackgroundNotification) { if $0.isStill { $0.closeServer() } }
        observe(UIApplication.didBecomeActiveNotification) { $0.comeBack() }
        begin()
    }

    private func observe(_ name: Notification.Name, _ act: @escaping @MainActor (GameSession) -> Void) {
        observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { if let self { act(self) } }
        })
    }

    /// What the server has to give. Made again for every loading of the page: settings and saves may have changed.
    private func makeSite() throws {
        // The core names its saves after the image, so in the page every image is "game".
        let disc = "/disc/game." + game.url.pathExtension.lowercased()
        coreHas = settings.coreOptions(isTempest: isTempest)
        // Of an option given twice the core takes the first.
        let options = (Automation.run?.options ?? []) + coreHas.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }
        Automation.note("app", "\(game.title): \(options.joined(separator: " "))")
        var config: [String: Any] = [
            "game": disc,
            "options": options,
            "env": ["NUANCE_ARM64_JIT": "1"].merging(Automation.run?.env ?? [:]) { $1 },
            "saves": try saves.load().mapValues { $0.base64EncodedString() },
            "volume": Automation.run?.volume ?? 1,
            "report": Automation.run != nil,
        ]
        config.merge(forPage) { $1 }
        config["controls"] = settings.forTouch(isTempest: isTempest).merging(["knob": settings.knob ?? NSNull(), "shown": isTouchShown]) { $1 }
        let resources = Bundle.main.bundleURL
        site = [
            "/": .file(resources.appending(path: "web/index.html")),
            "/game.js": .file(resources.appending(path: "web/game.js")),
            "/touch.js": .file(resources.appending(path: "web/touch.js")),
            "/nuance_wasm.js": .file(resources.appending(path: "core/nuance_wasm.js")),
            "/nuance_wasm.wasm": .file(resources.appending(path: "core/nuance_wasm.wasm")),
            "/config.json": .data(try JSONSerialization.data(withJSONObject: config)),
            disc: .file(game.url),
        ]
    }

    private func begin() {
        phase = .starting
        UIApplication.shared.isIdleTimerDisabled = true
        serve { [weak self] in
            guard let self else { return }
            view.load(URLRequest(url: URL(string: "http://localhost:\(port)/")!))
        }
    }

    // MARK: The server

    // The page keeps its address, so a new server takes the old one's port,
    // which can need a moment to come free. A server that a later call has
    // replaced says nothing more.
    private func serve(_ then: @escaping @MainActor () -> Void) {
        serving += 1
        let mine = serving
        let again: @MainActor (String) -> Void = { [weak self] why in
            Automation.note("app", "no server yet: \(why)")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { if let self, mine == self.serving { self.serve(then) } }
        }
        do {
            server = try GameServer(port: port, site: site, ready: { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, mine == self.serving, let server = self.server else { return }
                    self.port = server.port
                    then()
                }
            }, failed: { [weak self] why in
                MainActor.assumeIsolated { if mine == self?.serving { again(why) } }
            })
        } catch { again("\(error)") }
    }

    private func closeServer() {
        serving += 1
        server?.close()
        server = nil
    }

    // MARK: Pausing

    /// The page answers "paused" once the core stands still and its saves have been sent.
    func pause() {
        guard !isOver else { return }
        if phase != .paused { phase = .pausing }
        controllers.release()
        UIApplication.shared.isIdleTimerDisabled = false
        view.evaluateJavaScript("nuancePause()") { [weak self] _, error in
            // The page is not there yet. It is loaded again when it is wanted.
            if error != nil, let self, !self.isOver { self.mustReload = true; self.stoodStill() }
        }
    }

    func resume() {
        guard phase == .paused || phase == .pausing, !isAway else { return }
        isStill = false
        UIApplication.shared.isIdleTimerDisabled = true
        choice = nil
        // The mode may have been changed in Options; Auto leaves things as they are.
        if settings.touchControls != .auto { showTouch(settings.touchControls == .always) }
        if mustReload {
            mustReload = false
            closeServer()
            do { try makeSite() } catch { end("The saves of \(game.title) could not be read. \(error.localizedDescription)"); return }
            begin()
            return
        }
        phase = hasStarted ? .running : .starting
        view.evaluateJavaScript("nuanceResume()")
        controllers.goOn()
    }

    private func stoodStill() {
        guard phase == .pausing || phase == .paused else { return }
        phase = .paused
        isStill = true
        if UIApplication.shared.applicationState == .background { closeServer() }
        endGrace()
    }

    // MARK: Settings

    private var forPage: [String: Any] { ["stretch": settings.stretch, "showRate": settings.showFrameRate, "soundInSilentMode": settings.soundInSilentMode] }

    /// The page has an audio session of its own, which game.js sets the same way: that is the one the game is heard through.
    private func setSoundCategory() {
        try? AVAudioSession.sharedInstance().setCategory(settings.soundInSilentMode ? .playback : .ambient, options: .mixWithOthers)
    }

    /// A setting has changed, which only happens while the game is paused.
    func settingsChanged() {
        guard !isOver else { return }
        setSoundCategory()
        let options = settings.coreOptions(isTempest: isTempest)
        let changed = options.filter { coreHas[$0.key] != $0.value }.map { "\($0.key)=\($0.value)" }
        coreHas = options
        tellPage("nuanceSet", forPage.merging(["options": changed, "controls": settings.forTouch(isTempest: isTempest)]) { $1 })
    }

    /// The stored file has been deleted. The core and the page still have the table, and must not send it again.
    func eraseHighScores() {
        guard !isOver else { return }
        isErasing = true // what was on its way
        tellPage("nuanceErase", settings.keepHighScores ? "keep" : "do not keep") { [weak self] in self?.isErasing = false }
    }

    /// A page that is not there yet gets it all when it is loaded again.
    private func tellPage(_ function: String, _ value: Any, then: @escaping () -> Void = {}) {
        guard let data = try? JSONSerialization.data(withJSONObject: value, options: .fragmentsAllowed) else { return }
        view.evaluateJavaScript("\(function)(\(String(decoding: data, as: UTF8.self)));0") { [weak self] _, error in
            if error != nil, let self, !self.isOver, self.phase == .paused || self.phase == .pausing { self.mustReload = true }
            then()
        }
    }

    private func showTouch(_ isShown: Bool) {
        guard isShown != isTouchShown else { return }
        isTouchShown = isShown
        Automation.note("app", "touch controls \(isShown ? "shown" : "hidden")")
        view.evaluateJavaScript("nuanceTouch(\(isShown))")
    }

    /// A tap on the game while the controls are not showing.
    func tapped() { if settings.touchControls == .never { pause() } else { showTouch(true) } }

    // MARK: The controller

    var controllerUse: Controllers.Use {
        if isAway || isShowingOptions || isOver { return .none }
        return phase == .paused || phase == .pausing ? .menu : .play
    }

    func controllerUsed() { if settings.touchControls == .auto { showTouch(false) } }

    func controllerGone(wasInUse: Bool) {
        if settings.touchControls == .auto { showTouch(true) }
        if wasInUse, controllerUse == .play { pause() }
    }

    func moveChoice(_ by: Int) { choice = choice.map { Choice(rawValue: min(max($0.rawValue + by, 0), Choice.allCases.count - 1))! } ?? .resume }

    func takeChoice() {
        switch choice ?? .resume {
        case .resume: resume()
        case .options: isShowingOptions = true
        case .leave: leaveGame()
        }
    }

    private var padWord: (buttons: Int32, stick: Double) = (0, 0), padSent: (buttons: Int32, stick: Double) = (0, 0), padCalls = 0

    /// Only changes go to the page: buttons at once, the stick when the call before has been answered.
    func sendPad(_ buttons: Int32, _ stick: Double) {
        let isPress = buttons != padWord.buttons
        padWord = (buttons, stick)
        if isPress || padCalls == 0 { passPad() }
    }

    private func passPad() {
        guard padWord != padSent, !isOver else { return }
        padSent = padWord
        padCalls += 1
        let time = Automation.run == nil ? "" : ",\(Date().timeIntervalSince1970)"
        view.evaluateJavaScript("nuancePad(\(padWord.buttons),\(padWord.stick)\(time))") { [weak self] _, _ in
            guard let self else { return }
            padCalls -= 1
            if padCalls == 0 { passPad() }
        }
    }

    // On the way out the game is stopped and all drawing finished before iOS
    // suspends the app: WebKit ends a page that was drawing. A suspended app's
    // server is dead when it wakes, so it is closed and opened again.
    private func leave() {
        guard !isAway else { return }
        isAway = true
        Automation.note("app", "leaving")
        if grace == .invalid {
            grace = UIApplication.shared.beginBackgroundTask(withName: "pause") { [weak self] in MainActor.assumeIsolated { self?.endGrace() } }
        }
        pause()
    }

    private func comeBack() {
        guard isAway else { return }
        isAway = false
        Automation.note("app", "back in front")
        endGrace()
        if endedWhileAway { end(lostMessage); return }
        try? AVAudioSession.sharedInstance().setActive(true)
        if server == nil { serve {} } // a disc read that fails meanwhile is tried again by the core
    }

    private func endGrace() {
        if grace != .invalid { UIApplication.shared.endBackgroundTask(grace); grace = .invalid }
    }

    // MARK: The end

    /// Back to the library. The game is paused first if it is not already, for its saves.
    func leaveGame() {
        guard phase != .paused else { end(nil); return }
        pause()
        Task { // a page that no longer answers does not keep the player here
            for _ in 0..<40 where phase != .paused && !isOver { try? await Task.sleep(for: .milliseconds(50)) }
            end(nil)
        }
    }

    private var lostMessage: String { hasStarted
        ? "iOS closed \(game.title), so the game in progress was lost. Saved high scores are kept."
        : "iOS closed \(game.title) while it was starting." }

    private func end(_ message: String?) {
        guard !isOver else { return }
        isOver = true
        Automation.note("app", "the game is over: \(message ?? "asked for")")
        observers.forEach(NotificationCenter.default.removeObserver)
        closeServer()
        endGrace()
        UIApplication.shared.isIdleTimerDisabled = false
        view.stopLoading()
        view.navigationDelegate = nil
        view.configuration.userContentController.removeAllScriptMessageHandlers() // it holds on to this object
        view.removeFromSuperview()
        isShowingOptions = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        onEnd(message)
    }

    // MARK: What the page says

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard !isOver, let body = message.body as? [String: Any], let kind = body["kind"] as? String, let text = body["text"] as? String else { return }
        Automation.note(kind, text)
        switch kind {
        case "running":
            hasStarted = true
            if phase == .starting { phase = .running }
            // What changed while there was no page to tell.
            view.evaluateJavaScript("nuanceTouch(\(isTouchShown))")
            padSent = (0, 0)
            passPad()
        case "paused": stoodStill()
        case "failed": end("\(game.title) could not be started. Is it a NUON disc image?")
        case "save" where isErasing && text.hasSuffix(".hiscores"): break
        case "save":
            do {
                guard let data = (body["data"] as? String).flatMap({ Data(base64Encoded: $0) }) else { throw CocoaError(.fileWriteUnknown) }
                try saves.store(text, data)
                saveProblem = nil
            } catch {
                Automation.note("app", "could not store \(text): \(error)")
                saveProblem = "Your scores could not be saved: \(error.localizedDescription)"
            }
        case "knob":
            let place = text.split(separator: ",").compactMap { Double($0) }
            if place.count == 2, place.allSatisfy({ (0...10000).contains($0) }) { settings.knob = place }
        default: break
        }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        // Leaving while the page loads can end the loading; it starts again when the game goes on.
        if isAway || phase == .paused || phase == .pausing { mustReload = true; stoodStill() } else { end("\(game.title) could not be started: \(error.localizedDescription)") }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        Automation.note("app", "the web process ended")
        // Told at once if someone is looking, otherwise on the way back.
        if isAway { endedWhileAway = true; endGrace() } else { end(lostMessage) }
    }
}
