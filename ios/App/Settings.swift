import Foundation

/// Every setting, under the names and with the defaults of the Mac and Android
/// apps. A setting is stored only once the player has chosen it, so a default
/// changed here or in Timing.swift reaches everyone who has not.
@MainActor
final class Settings: ObservableObject {
    private let store = UserDefaults.standard

    /// Called after every change, for a game that is loaded.
    var onChange: () -> Void = {}

    private func choose(_ key: String, _ value: Any?) {
        objectWillChange.send()
        store.set(value, forKey: key) // nil takes it away
        onChange()
    }
    private func bool(_ key: String, _ usual: Bool) -> Bool { store.object(forKey: key) == nil ? usual : store.bool(forKey: key) }
    private func int(_ key: String, _ allowed: ClosedRange<Int>) -> Int? {
        store.object(forKey: key) == nil ? nil : min(max(store.integer(forKey: key), allowed.lowerBound), allowed.upperBound)
    }

    // Tempest 3000's timing: nil for what Timing.swift says.
    var speed: Int? { get { int("processorSpeed", 25...200) } set { choose("processorSpeed", newValue) } }
    var frameLimit: Int? { get { int("frameLimit", 0...60) } set { choose("frameLimit", newValue) } }

    var stretch: Bool { get { bool("stretchToFill", false) } set { choose("stretchToFill", newValue) } }
    var scanlines: Bool { get { bool("scanlines", false) } set { choose("scanlines", newValue) } }
    var showFrameRate: Bool { get { bool("showFrameRate", false) } set { choose("showFrameRate", newValue) } }
    /// Choosing to play is asking to hear it, so the ring switch does not count unless the player says so.
    var soundInSilentMode: Bool { get { bool("soundInSilentMode", true) } set { choose("soundInSilentMode", newValue) } }
    var skipControllerMessage: Bool { get { bool("skipControllerMessage", true) } set { choose("skipControllerMessage", newValue) } }
    var keepHighScores: Bool { get { bool("keepHighScores", true) } set { choose("keepHighScores", newValue) } }

    // The stick on the screen and a controller's drive the same flywheel in the core.
    static let sensitivities = 10...400, weights = 0...200
    var stickEnabled: Bool { get { bool("stickEnabled", true) } set { choose("stickEnabled", newValue) } }
    var triggersSteer: Bool { get { bool("triggersSteer", true) } set { choose("triggersSteer", newValue) } }
    var stickSensitivity: Int { get { int("stickSensitivity", Self.sensitivities) ?? 140 } set { choose("stickSensitivity", newValue) } }
    var stickWeight: Int { get { int("stickWeight", Self.weights) ?? 100 } set { choose("stickWeight", newValue) } }
    var stickReversed: Bool { get { bool("stickReversed", false) } set { choose("stickReversed", newValue) } }

    /// When the controls on the screen show. auto: when no controller is in use.
    enum Touch: String { case auto, always, never }
    var touchControls: Touch { get { store.string(forKey: "touchControls").flatMap(Touch.init) ?? .auto } set { choose("touchControls", newValue.rawValue) } }
    var touchSpinner: Bool { get { bool("touchSpinner", true) } set { choose("touchSpinner", newValue) } }
    var autoFire: Bool { get { bool("autoFire", false) } set { choose("autoFire", newValue) } }

    /// For each NUON button the controller's.
    var padMapping: [PadButton] {
        get {
            let stored = (store.stringArray(forKey: "padMapping") ?? []).compactMap(PadButton.init)
            return stored.count == NuonButton.allCases.count ? stored : NuonButton.allCases.map(\.usual)
        }
        set { choose("padMapping", newValue.map(\.rawValue)) }
    }
    func resetMapping() { choose("padMapping", nil) }

    /// Where the thumb last left the knob, in points from the left and the bottom. No setting: nothing is told of it.
    var knob: [Double]? {
        get { (store.array(forKey: "touchKnob") as? [Double]).flatMap { $0.count == 2 ? $0 : nil } }
        set { store.set(newValue, forKey: "touchKnob") }
    }

    // MARK: For the core and the page

    /// Speed and limit are the player's for Tempest 3000 only: Merlin Racing hangs with any limit.
    func timing(isTempest: Bool) -> Timing {
        guard isTempest else { return .otherGames }
        var timing = Timing.tempest3000
        if let speed { timing.speed = speed }
        if let frameLimit { timing.frameLimit = frameLimit }
        return timing
    }

    func coreOptions(isTempest: Bool) -> [String: String] {
        let timing = timing(isTempest: isTempest)
        return [
            "nuance_scanlines": scanlines ? "enabled" : "disabled",
            "nuance_mpe_threads": timing.threads ? "enabled" : "disabled",
            "nuance_mpe_speed": "\(timing.speed)%",
            "nuance_max_fps": timing.frameLimit > 0 ? "\(timing.frameLimit)" : "unlimited",
            // Not by the settings: a stick that is never pushed is no different from none, and to
            // change this during play would bring up the game's "controller configuration has changed".
            "nuance_controller": isTempest ? "analog stick" : "d-pad only",
            "nuance_spinner_sensitivity": "\(stickSensitivity)%",
            "nuance_spinner_inertia": "\(stickWeight)%",
            "nuance_spinner_invert": stickReversed ? "reversed" : "normal",
            "nuance_skip_controller_message": skipControllerMessage ? "enabled" : "disabled",
            "nuance_t3k_high_scores": keepHighScores ? "keep" : "do not keep",
        ]
    }

    /// Of the controls on the screen. The spinner is for Tempest 3000: no other game uses one.
    func forTouch(isTempest: Bool) -> [String: Any] { ["spinner": isTempest && touchSpinner, "weight": stickWeight, "autoFire": autoFire] }
}
