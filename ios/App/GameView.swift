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

    private var pauseButton: some View {
        Button { session.pause() } label: {
            Image(systemName: "pause.fill").foregroundStyle(.white.opacity(0.6))
                .frame(width: 48, height: 48).background(.white.opacity(0.13), in: Circle())
        }
        .accessibilityLabel("Pause")
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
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

private struct WebView: UIViewRepresentable {
    let view: WKWebView
    func makeUIView(context: Context) -> WKWebView { view }
    func updateUIView(_ view: WKWebView, context: Context) {}
}
