import SwiftUI
import WebKit

/// The running game, full screen, with a pause button in the corner that the
/// page leaves free for it and the pause menu over both.
struct GameView: View {
    @ObservedObject var session: GameSession

    var body: some View {
        ZStack {
            WebView(view: session.view).ignoresSafeArea()
            switch session.phase {
            case .starting:
                ProgressView("Starting…").controlSize(.large)
                pauseButton
            case .running: pauseButton
            case .pausing, .paused: menu
            }
        }
        .background(.black)
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .defersSystemGestures(on: .all) // a thumb near the edge is playing
    }

    // The app's own rather than the page's, so that there is a way out of a page
    // that does not answer. Placed and drawn as Android's: see web/touch.js.
    private var pauseButton: some View {
        Button("Pause") { session.pause() }
            .buttonStyle(PauseStyle())
            .accessibilityLabel("Pause") // the style draws no text
            .position(x: 38, y: 34)
    }

    private var menu: some View {
        ZStack {
            Color.black.opacity(0.7).ignoresSafeArea()
            VStack(spacing: 14) {
                Text("Paused").font(.title2)
                Button { session.resume() } label: { Text("Continue").frame(maxWidth: .infinity) }.buttonStyle(.borderedProminent)
                Button { session.leaveGame() } label: { Text("Back to library").frame(maxWidth: .infinity) }.buttonStyle(.bordered)
                if let problem = session.saveProblem { Text(problem).font(.footnote).foregroundStyle(.orange).multilineTextAlignment(.center) }
            }
            .controlSize(.large)
            .padding(24)
            .frame(width: 300)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
        }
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
