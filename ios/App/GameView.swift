import SwiftUI
import WebKit

/// The running game, full screen, with a pause button in the corner that the
/// page leaves free for it and the pause menu over both.
struct GameView: View {
    @ObservedObject var session: GameSession
    @ObservedObject var controllers: Controllers
    @ObservedObject var settings: Settings
    let options: () -> OptionsView

    var body: some View {
        ZStack {
            WebView(view: session.view).ignoresSafeArea()
            switch session.phase {
            case .starting:
                ProgressView("Starting…").controlSize(.large)
                overGame
            case .running: overGame
            case .pausing, .paused: menu
            }
        }
        .background(.black)
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .defersSystemGestures(on: .all) // a thumb near the edge is playing
        .sheet(isPresented: $session.isShowingOptions, content: options)
    }

    /// The pause button goes with the controls on the screen; without them the whole screen is one.
    @ViewBuilder private var overGame: some View {
        if session.isTouchShown { pauseButton } else {
            Button { session.tapped() } label: { Color.clear.contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .ignoresSafeArea()
                .accessibilityLabel(settings.touchControls == .never ? "Pause" : "Show the touch controls")
        }
    }

    // The app's own rather than the page's, so that there is a way out of a page
    // that does not answer. Placed and drawn as Android's: see web/touch.js.
    private var pauseButton: some View {
        Button("Pause") { session.pause() }
            .buttonStyle(PauseStyle())
            .accessibilityLabel("Pause") // the style draws no text
            .position(x: 38, y: 34)
    }

    @Environment(\.dynamicTypeSize) private var textSize

    private var menu: some View {
        ZStack {
            Color.black.opacity(0.7).ignoresSafeArea()
            // Large letters need more room than there is: then it scrolls, along with the controller's choice.
            ViewThatFits(in: .vertical) {
                menuLines
                ScrollViewReader { reader in
                    ScrollView { menuLines }.onChange(of: session.choice) { withAnimation { reader.scrollTo(session.choice, anchor: .center) } }
                }
            }
            .frame(width: textSize.isAccessibilitySize ? 520 : 320)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
        }
    }

    private var menuLines: some View {
        VStack(spacing: 14) {
            Text("Paused").font(.title2)
            choice(.resume, "Continue") { session.resume() }.buttonStyle(.borderedProminent)
            choice(.options, "Options") { session.isShowingOptions = true }.buttonStyle(.bordered)
            choice(.leave, "Back to library") { session.leaveGame() }.buttonStyle(.bordered)
            if let problem = session.saveProblem { Text(problem).font(.footnote).foregroundStyle(.orange) }
            if controllers.name != nil {
                Text("On the controller: \(controllers.hasSelect ? "Start and Select together open" : "holding Menu for a second opens") this menu, the d-pad and A choose, B continues.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .multilineTextAlignment(.center)
        .controlSize(.large)
        .padding(24)
    }

    /// A line of the menu, with a ring round it when the controller is on it.
    private func choice(_ choice: GameSession.Choice, _ title: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { Text(title).frame(maxWidth: .infinity) }
            .overlay { if session.choice == choice { Capsule().strokeBorder(.white, lineWidth: 3).padding(-4) } }
            .id(GameSession.Choice?.some(choice))
    }
}

private struct PauseStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        let line = Color.white.opacity((configuration.isPressed ? 0.87 : 0.44) * 0.8)
        RoundedRectangle(cornerRadius: 8)
            .fill(.white.opacity((configuration.isPressed ? 0.4 : 0.094) * 0.8))
            .stroke(line, lineWidth: 1.5)
            .overlay { HStack(spacing: 8.8) { ForEach(0..<2, id: \.self) { _ in line.frame(width: 4.4, height: 17.6) } } }
            .frame(width: 44, height: 44)
            .contentShape(Rectangle().inset(by: -6))
    }
}

private struct WebView: UIViewRepresentable {
    let view: WKWebView
    func makeUIView(context: Context) -> WKWebView { view }
    func updateUIView(_ view: WKWebView, context: Context) {}
}
