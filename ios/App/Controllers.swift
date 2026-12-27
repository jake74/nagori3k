import GameController

/// A NUON controller's buttons, in the order the Mac and Android apps list them.
enum NuonButton: String, CaseIterable {
    case up = "Up", down = "Down", left = "Left", right = "Right", a = "A", b = "B", start = "Start", nuon = "NUON", l = "L", r = "R"
    case cUp = "C Up", cLeft = "C Left", cDown = "C Down", cRight = "C Right"

    /// The bit of the libretro button the core knows it by.
    var bit: Int32 { 1 << [.up: 4, .down: 5, .left: 6, .right: 7, .a: 8, .b: 0, .start: 3, .nuon: 2, .l: 10, .r: 11, .cUp: 9, .cLeft: 1, .cDown: 12, .cRight: 13][self]! }

    /// The controller's button for it until the player chooses another.
    var usual: PadButton {
        [.up: .up, .down: .down, .left: .left, .right: .right, .a: .a, .b: .b, .start: .menu, .nuon: .options, .l: .l1, .r: .r1, .cUp: .y, .cLeft: .x, .cDown: .l2, .cRight: .r2][self]!
    }
}

/// A controller's buttons. The raw values are stored.
enum PadButton: String, CaseIterable {
    case up, down, left, right, a, b, x, y, l1, r1, l2, r2, menu, options, l3, r3

    var title: String {
        switch self {
        case .up: "D-pad Up"; case .down: "D-pad Down"; case .left: "D-pad Left"; case .right: "D-pad Right"
        case .a: "A / Cross"; case .b: "B / Circle"; case .x: "X / Square"; case .y: "Y / Triangle"
        case .menu: "Start / Options"; case .options: "Select / Create"
        default: rawValue.uppercased()
        }
    }

    func element(of pad: GCExtendedGamepad) -> GCControllerButtonInput? {
        switch self {
        case .up: pad.dpad.up; case .down: pad.dpad.down; case .left: pad.dpad.left; case .right: pad.dpad.right
        case .a: pad.buttonA; case .b: pad.buttonB; case .x: pad.buttonX; case .y: pad.buttonY
        case .l1: pad.leftShoulder; case .r1: pad.rightShoulder; case .l2: pad.leftTrigger; case .r2: pad.rightTrigger
        case .menu: pad.buttonMenu; case .options: pad.buttonOptions
        case .l3: pad.leftThumbstickButton; case .r3: pad.rightThumbstickButton
        }
    }
}

/// Game controllers: what is held on the one in use, for the game, the pause
/// menu and the mapping in Options.
@MainActor
final class Controllers: ObservableObject {
    /// What the buttons do just now: play, move about the pause menu, or nothing.
    enum Use { case play, menu, none }

    @Published private(set) var name: String?
    /// The Options screen waits for a button to use for this one.
    @Published var capturing: NuonButton?

    let settings: Settings
    weak var session: GameSession? { didSet { release(); keepSystemGestures(session == nil) } }
    /// B, while the Options screen is over a game.
    var onBack: (() -> Void)?

    private var known: [GCController] = []
    private var current: GCController?         // the one last used
    private var wasUsed = false                // since the game last went on
    private var held: Set<PadButton> = [], stick = (x: 0.0, y: 0.0), left = 0.0, right = 0.0
    /// Held since before the game went on, like the A that chose Continue: nothing to the game until let go.
    private var stale: Set<PadButton> = []
    private var holding: Task<Void, Never>?

    init(settings: Settings) {
        self.settings = settings
        let center = NotificationCenter.default
        center.addObserver(forName: .GCControllerDidConnect, object: nil, queue: .main) { [weak self] note in
            MainActor.assumeIsolated { if let controller = note.object as? GCController { self?.connect(controller) } }
        }
        center.addObserver(forName: .GCControllerDidDisconnect, object: nil, queue: .main) { [weak self] note in
            MainActor.assumeIsolated { if let controller = note.object as? GCController { self?.disconnect(controller) } }
        }
        GCController.controllers().forEach(connect)
    }

    private func connect(_ controller: GCController) {
        #if targetEnvironment(simulator)
        if controller.vendorName == "Gamepad" { return } // the Simulator's own, always there
        #endif
        guard let pad = controller.extendedGamepad, !known.contains(controller) else { return }
        known.append(controller)
        name = controller.vendorName ?? "Controller"
        Automation.note("app", "controller: \(name!), \(controller.productCategory), attached \(controller.isAttachedToDevice)")
        pad.valueChangedHandler = { [weak self, weak controller] pad, _ in
            MainActor.assumeIsolated { if let controller { self?.changed(controller, pad) } }
        }
        keepSystemGestures(session == nil)
    }

    private func disconnect(_ controller: GCController) {
        guard let at = known.firstIndex(of: controller) else { return }
        known.remove(at: at)
        name = known.last.map { $0.vendorName ?? "Controller" }
        guard controller === current else { return }
        current = nil
        held = []; stick = (0, 0); left = 0; right = 0
        Automation.note("app", "controller gone")
        session?.controllerGone(wasInUse: wasUsed)
        release()
    }

    /// iOS keeps a long or double press of some buttons for screenshots and holds the press back
    /// meanwhile. In a game those buttons are the game's. The Home button stays the system's.
    private func keepSystemGestures(_ isKept: Bool) {
        for pad in known.compactMap(\.extendedGamepad) {
            for button in [pad.buttonMenu, pad.buttonOptions].compactMap({ $0 }) { button.preferredSystemGestureState = isKept ? .enabled : .disabled }
        }
    }

    // MARK: What is held

    private func changed(_ controller: GCController, _ pad: GCExtendedGamepad) {
        let before = held, stickBefore = stick.y
        var now = Set(PadButton.allCases.filter { $0.element(of: pad)?.isPressed ?? false })
        // The triggers give a little before they count.
        for (button, trigger) in [(PadButton.l2, pad.leftTrigger), (.r2, pad.rightTrigger)] { if trigger.value > 0.5 { now.insert(button) } else { now.remove(button) } }
        if controller !== current {
            guard !now.isEmpty || Self.isPush(pad) else { return } // drift is not use
            current = controller
            stale = []
        }
        held = now
        stick = (Double(pad.leftThumbstick.xAxis.value), Double(pad.leftThumbstick.yAxis.value))
        left = Double(pad.leftTrigger.value); right = Double(pad.rightTrigger.value)
        stale.formIntersection(held)
        let pressed = held.subtracting(before)

        if let button = capturing {
            guard let choice = PadButton.allCases.first(where: pressed.contains) else { return }
            capturing = nil
            settings.padMapping[NuonButton.allCases.firstIndex(of: button)!] = choice
            return
        }
        switch session?.controllerUse ?? .none {
        case .play:
            if !pressed.isEmpty || Self.isPush(pad) { wasUsed = true; session?.controllerUsed() }
            if pad.buttonHome?.isPressed ?? false { session?.pause(); return } // where iOS lets it through
            if !pressed.isDisjoint(with: [.menu, .options]) {
                if held.isSuperset(of: [.menu, .options]) { session?.pause(); return }
                if pad.buttonOptions == nil { holdMenu() }
            }
            send()
        case .menu:
            if pressed.contains(.up) || (stick.y > 0.5 && stickBefore <= 0.5) { session?.moveChoice(-1) }
            if pressed.contains(.down) || (stick.y < -0.5 && stickBefore >= -0.5) { session?.moveChoice(1) }
            if pressed.contains(.a) { session?.takeChoice() } else if pressed.contains(.b) { session?.resume() }
        case .none:
            if pressed.contains(.b) { onBack?() }
        }
    }

    private static func isPush(_ pad: GCExtendedGamepad) -> Bool {
        max(abs(pad.leftThumbstick.xAxis.value), abs(pad.leftThumbstick.yAxis.value), pad.leftTrigger.value, pad.rightTrigger.value) > 0.3
    }

    /// A controller with no Select has one button for both: START at once, the pause menu if it is held.
    private func holdMenu() {
        holding?.cancel()
        holding = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled, let self, self.held.contains(.menu), self.session?.controllerUse == .play { self.session?.pause() }
        }
    }

    var hasSelect: Bool { (current ?? known.last)?.extendedGamepad?.buttonOptions != nil }

    // MARK: To the game

    private func send() {
        guard let session else { return }
        // Only Tempest 3000 has a claw to turn: elsewhere the triggers stay buttons.
        let isSteering = settings.triggersSteer && session.isTempest
        var buttons: Int32 = 0
        let live = held.subtracting(stale).subtracting(isSteering ? [.l2, .r2] : [])
        for (button, mapped) in zip(NuonButton.allCases, settings.padMapping) where live.contains(mapped) { buttons |= button.bit }
        let turn = (settings.stickEnabled ? stick.x : 0) + (isSteering ? right - left : 0)
        session.sendPad(buttons, min(max(turn, -1), 1))
    }

    /// Lets go of everything in the game, for a pause.
    func release() {
        holding?.cancel()
        session?.sendPad(0, 0)
    }

    /// The game goes on: what is held now does not count, where the stick is does.
    func goOn() {
        stale = held
        wasUsed = false
        send()
    }
}
