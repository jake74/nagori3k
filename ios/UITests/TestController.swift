import GameController

// A controller for tests, which none has in its hand. No part of the app:
// ios/build.sh puts it in only when TEST_TOUCHES is set. It is one of Apple's
// own GCController objects, of the kind an app can write to, and is pressed by
// Darwin notifications, which the UI tests, `simctl spawn <id> notifyutil -p`
// and `devicectl device notification post` can all send:
//
//   gg.dekiru.nagori3k.test.connect, .disconnect
//   gg.dekiru.nagori3k.test.<button>.<0 or 1>         PadButton's names
//   gg.dekiru.nagori3k.test.<lx, ly, l2 or r2>.<-100 to 100, in fifties>
//   gg.dekiru.nagori3k.test.sweep                     20 s of the stick going round, 125 changes a second
@MainActor
enum TestController {
    static let controller = GCController.withExtendedGamepad()
    private static var pad: GCExtendedGamepad { controller.extendedGamepad! }

    static func start() {
        on("connect") { NotificationCenter.default.post(name: .GCControllerDidConnect, object: controller) }
        on("disconnect") { NotificationCenter.default.post(name: .GCControllerDidDisconnect, object: controller) }
        for button in PadButton.allCases {
            for value in [0, 1] where ![.up, .down, .left, .right].contains(button) { on("\(button.rawValue).\(value)") { set(button.element(of: pad), Float(value)) } }
        }
        // The d-pad can only be written as a whole.
        for (name, x, y) in [("up", 0, 1), ("down", 0, -1), ("left", -1, 0), ("right", 1, 0)] {
            on(name + ".1") { pad.dpad.setValueForXAxis(Float(x), yAxis: Float(y)); told() }
            on(name + ".0") { pad.dpad.setValueForXAxis(0, yAxis: 0); told() }
        }
        for value in stride(from: -100, through: 100, by: 50) {
            let part = Float(value) / 100
            on("lx.\(value)") { stick(part, pad.leftThumbstick.yAxis.value) }
            on("ly.\(value)") { stick(pad.leftThumbstick.xAxis.value, part) }
            if value >= 0 { on("l2.\(value)") { set(pad.leftTrigger, part) }; on("r2.\(value)") { set(pad.rightTrigger, part) } }
        }
        on("sweep") {
            Task {
                for step in 0..<2500 { stick(Float(sin(Double(step) / 40)), 0); try? await Task.sleep(for: .milliseconds(8)) }
                stick(0, 0)
            }
        }
    }

    private static func set(_ element: GCControllerButtonInput?, _ value: Float) { element?.setValue(value); told() }
    private static func stick(_ x: Float, _ y: Float) { pad.leftThumbstick.setValueForXAxis(x, yAxis: y); told() }
    private static func told() { pad.valueChangedHandler?(pad, pad.leftThumbstick) }

    private static var acts: [String: @MainActor () -> Void] = [:]

    private static func on(_ name: String, _ act: @escaping @MainActor () -> Void) {
        acts["gg.dekiru.nagori3k.test." + name] = act
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), nil, { _, _, name, _, _ in
            MainActor.assumeIsolated { TestController.acts[name!.rawValue as String]?() }
        }, "gg.dekiru.nagori3k.test." + name as CFString, nil, .deliverImmediately)
    }
}
