import SwiftUI

/// The options, over the library or a paused game. The words are Android's
/// wherever the option is. Everything is stored as it is changed.
struct OptionsView: View {
    @ObservedObject var settings: Settings
    @ObservedObject var controllers: Controllers
    let deleteHighScores: () throws -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var tab = Tab.game
    @State private var isAsking = false
    @State private var problem: String?

    private enum Tab: String, CaseIterable { case game = "Game", controls = "Controls", perGame = "Per Game" }

    var body: some View {
        NavigationStack {
            Form {
                Picker("Options for", selection: $tab) { ForEach(Tab.allCases, id: \.self) { Text($0.rawValue) } }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear).listRowInsets(EdgeInsets())
                switch tab {
                case .game: game
                case .controls: controls
                case .perGame: tempest
                }
            }
            .navigationTitle("Options")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .onChange(of: tab) { controllers.capturing = nil }
        .onAppear { controllers.onBack = { dismiss() } }
        .onDisappear { controllers.capturing = nil; controllers.onBack = nil }
        .preferredColorScheme(.dark)
    }

    // MARK: Game

    @ViewBuilder private var game: some View {
        Section {
            Toggle("Stretch to fill the screen", isOn: $settings.stretch)
            Toggle("Scanlines", isOn: $settings.scanlines)
            Toggle("Show the frame rate", isOn: $settings.showFrameRate)
        } header: { Text("Picture") } footer: {
            VStack(alignment: .leading, spacing: 8) {
                Text("The game draws a 4:3 picture and has no widescreen mode. Stretched, it fills the screen up to 16:9, and everything is wider than it should be.")
                Text("Scanlines give the picture the look of a CRT television.")
            }
        }

        Section {
            Toggle("Play sound in Silent Mode", isOn: $settings.soundInSilentMode)
        } header: { Text("Sound") } footer: {
            Text("Games are heard even when the \(UIDevice.current.localizedModel) is silenced, and music from other apps stops. Switched off, Silent Mode silences games too, and other music can play along.")
        }

        Section {
            NavigationLink("Licences") { Licences() }
        } header: { Text("About") } footer: { Text("Built on Nuance, the NUON emulator by Mike Perry.") }

        Section {} footer: { Text("nagori3k \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")").frame(maxWidth: .infinity) }
    }

    // MARK: Per game

    /// Settings that reach one game only. Another game's go below, under a title of their own.
    @ViewBuilder private var tempest: some View {
        Section {} header: { Text("Tempest 3000").font(.title2.bold()).foregroundStyle(.primary).textCase(nil).accessibilityAddTraits(.isHeader) }

        let usual = Timing.tempest3000, isSlowed = settings.timing(isTempest: true).speed < 100
        Section {
            Chips("Speed of the processors", chosen: $settings.speed,
                  [("Default (\(name(speed: usual.speed)))", nil)] + Self.speeds.map { (name(speed: $0), $0) })
            Chips("Frame rate limit", chosen: $settings.frameLimit,
                  [("Default (\(name(limit: usual.frameLimit)))", nil)] + [0, 30, 24, 20].map { (name(limit: $0), $0) })
                .disabled(isSlowed)
        } header: { Text("Speed") } footer: {
            VStack(alignment: .leading, spacing: 8) {
                Text(isSlowed ? "The limit is not used with Console pace: the speed of the processors sets the pace instead."
                              : "Tempest 3000 plays faster the faster it draws, so the limit also sets the pace of the game.")
                Text("Console pace slows the processors until the game runs about as fast as on a real NUON, slowdowns included.")
                Text("A new limit counts at once. A new speed takes effect the next time the game is started: choose Back to library, then start it again.")
                Text("Default is what this version of the app recommends, and may change with a new one.")
                Text("Other games always run at 1× with no limit.")
            }
        }

        Section {
            Toggle("Turn the claw with the left stick", isOn: $settings.stickEnabled)
            Toggle("Turn the claw with the triggers (L2 left, R2 right)", isOn: $settings.triggersSteer)
            slider("Sensitivity", $settings.stickSensitivity, Settings.sensitivities, 10)
            slider("Weight", $settings.stickWeight, Settings.weights, 5)
            LabeledContent("Presets") {
                Lines {
                    // The game's own response, nothing added: full push is its top speed, no flywheel.
                    Button("T3K") { settings.stickSensitivity = 100; settings.stickWeight = 0 }
                    // The feel this app was tuned to.
                    Button("Nagori") { settings.stickSensitivity = 140; settings.stickWeight = 100 }
                }
                .buttonStyle(.bordered)
            }
            Toggle("Reverse direction", isOn: $settings.stickReversed)
            Toggle("Steer with the spinner on the screen", isOn: $settings.touchSpinner)
        } header: { Text("Steering") } footer: {
            VStack(alignment: .leading, spacing: 8) {
                Text("The stick and the triggers drive a weighted flywheel, like the knob on the arcade Tempest: the heavier it is, the longer the claw keeps moving after you let go. The d-pad always works as well. T3K sets the game’s own response with no flywheel (sensitivity 100%, weight 0%); Nagori sets the feel this app was tuned to (140%, 100%). In other games the triggers are buttons.")
                Text("Put a thumb down anywhere on the left half of the screen and move it left or right: the claw turns that way for as long as you hold it there, faster the further you go, and turning back takes effect at once. The spinner on screen goes where your thumb does. Sensitivity and Weight above apply as they do to a controller’s stick. Switched off, there is a larger d-pad in its place, and L and R buttons, as in other games.")
            }
        }

        Section {
            Toggle("Skip the “controller configuration has changed” screen", isOn: $settings.skipControllerMessage)
            Toggle("Keep high scores", isOn: $settings.keepHighScores)
            Button("Delete high scores…", role: .destructive) { isAsking = true }
                .alert("Delete the kept high scores?", isPresented: $isAsking) {
                    Button("Delete", role: .destructive) { do { try deleteHighScores(); problem = nil } catch { problem = error.localizedDescription } }
                } message: { Text("The table goes back to the one the game starts with. This cannot be undone.") }
            if let problem { Text("The high scores could not be deleted: \(problem)").foregroundStyle(.orange) }
        } header: { Text("Start and high scores") } footer: {
            Text("The original forgot its high scores when it was switched off. Enter your initials with the d-pad, not the stick. Changes to the first setting take effect the next time the game is started.")
        }
    }

    /// In percent of a real NUON's. Not Android's 150 and 200: they ask 81 and 108 million packets a second
    /// of each processor's thread, and an iPhone 15 Pro does about 55 (core/docs/wasm-port.md).
    private static let speeds = [60, 100]

    private func name(speed: Int) -> String { speed == 60 ? "Console pace" : (Double(speed) / 100).formatted(.number.precision(.fractionLength(0...2))) + "×" }
    private func name(limit: Int) -> String { limit > 0 ? "\(limit)" : "Uncapped" }

    // MARK: Controls

    @ViewBuilder private var controls: some View {
        Section {
            Chips("Show touch controls", chosen: $settings.touchControls, [("Auto", .auto), ("Always", .always), ("Never", .never)])
            Toggle("Auto-fire", isOn: $settings.autoFire)
        } header: { Text("Touch controls") } footer: {
            Text("Auto shows them when no controller is in use, and hides them as soon as a controller is; a tap brings them back. With Never, a tap opens the pause menu.")
        }

        Section {
            Label(controllers.name ?? "No controller connected", systemImage: controllers.name == nil ? "gamecontroller" : "gamecontroller.fill")
                .foregroundStyle(controllers.name == nil ? .secondary : .primary)
            ForEach(Array(NuonButton.allCases.enumerated()), id: \.element) { at, button in
                let isWaiting = controllers.capturing == button, now = isWaiting ? "Press a button…" : settings.padMapping[at].title
                Button { controllers.capturing = isWaiting ? nil : button } label: {
                    LabeledContent(button.rawValue) {
                        Text(now).foregroundStyle(Color.accentColor)
                            .padding(.horizontal, 12).padding(.vertical, 6)
                            .background(.quaternary, in: RoundedRectangle(cornerRadius: 16))
                    }
                }
                .foregroundStyle(.primary)
            }
            Button("Reset to defaults") { controllers.capturing = nil; settings.resetMapping() }
        } header: { Text("Buttons") } footer: {
            Text("Tap a box, then press the controller button to use. In Tempest 3000 with trigger steering on (Per Game), L2 and R2 turn the claw and do not press the buttons shown for them here.")
        }
    }

    private func slider(_ title: String, _ value: Binding<Int>, _ range: ClosedRange<Int>, _ step: Int) -> some View {
        VStack(alignment: .leading) {
            HStack { Text(title); Spacer(); Text("\(value.wrappedValue)%").monospacedDigit().foregroundStyle(.secondary) }.accessibilityHidden(true)
            Slider(value: Binding { Double(value.wrappedValue) } set: { value.wrappedValue = Int($0) },
                   in: Double(range.lowerBound)...Double(range.upperBound), step: Double(step))
                .accessibilityLabel(title).accessibilityValue("\(value.wrappedValue)%")
        }
    }
}

/// The notices of the software in the app, put together by licences/build.sh.
private struct Licences: View {
    private static let text = Bundle.main.url(forResource: "Licences", withExtension: "txt").flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""

    var body: some View {
        ScrollView {
            Text(Self.text).font(.footnote).textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading).padding()
        }
        .navigationTitle("Licences")
    }
}

/// One of a few, as buttons side by side that go on to a new line where there is no room.
private struct Chips<Value: Hashable>: View {
    let title: String, choices: [(String, Value)]
    @Binding var chosen: Value

    init(_ title: String, chosen: Binding<Value>, _ choices: [(String, Value)]) { self.title = title; _chosen = chosen; self.choices = choices }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).accessibilityHidden(true)
            Lines {
                ForEach(choices, id: \.1) { name, value in
                    Button(name) { chosen = value }
                        .buttonStyle(.bordered)
                        .tint(value == chosen ? .accentColor : .primary)
                        .accessibilityLabel("\(title), \(name)")
                        .accessibilityAddTraits(value == chosen ? .isSelected : [])
                }
            }
        }
        .padding(.vertical, 4)
    }
}

private struct Lines: Layout {
    private let gap = 8.0

    private func places(_ width: Double, _ subviews: Subviews) -> (points: [CGPoint], size: CGSize) {
        var points: [CGPoint] = [], x = 0.0, y = 0.0, line = 0.0, most = 0.0
        for view in subviews {
            let size = view.sizeThatFits(ProposedViewSize(width: width, height: nil))
            if x > 0, x + size.width > width { x = 0; y += line + gap; line = 0 }
            points.append(CGPoint(x: x, y: y))
            most = max(most, x + size.width)
            x += size.width + gap
            line = max(line, size.height)
        }
        return (points, CGSize(width: most, height: y + line))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { places(proposal.width ?? .infinity, subviews).size }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, point) in zip(subviews, places(bounds.width, subviews).points) {
            view.place(at: CGPoint(x: bounds.minX + point.x, y: bounds.minY + point.y), proposal: ProposedViewSize(width: bounds.width, height: nil))
        }
    }
}
