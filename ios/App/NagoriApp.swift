import SwiftUI

@main
struct NagoriApp: App {
    @UIApplicationDelegateAdaptor private var delegate: AppDelegate
    @StateObject private var state = AppState()

    var body: some Scene {
        WindowGroup {
            Group {
                if let session = state.session { GameView(session: session, controllers: state.controllers, settings: state.settings, options: options) } else { LibraryView(library: state.library, art: state.art, play: state.play, options: options) }
            }
            .preferredColorScheme(.dark)
            .task { await Automation.perform(state) }
        }
    }

    private func options() -> OptionsView { OptionsView(settings: state.settings, controllers: state.controllers, deleteHighScores: state.deleteHighScores) }
}

@MainActor
final class AppState: ObservableObject {
    @Published private(set) var session: GameSession? { didSet { controllers.session = session } }
    let library = Library(), art = BoxArt(), settings = Settings()
    let controllers: Controllers

    init() {
        controllers = Controllers(settings: settings)
        settings.onChange = { [weak self] in self?.session?.settingsChanged() }
        #if TEST_INPUT
        TestController.start()
        #endif
    }

    func play(_ game: Game) {
        guard session == nil else { return }
        library.message = nil
        do {
            let session = try GameSession(game, settings: settings, controllers: controllers)
            session.onEnd = { [weak self] message in
                self?.session = nil
                self?.library.message = message
                AppDelegate.turn(.all)
            }
            AppDelegate.turn(.landscape)
            self.session = session
        } catch { library.message = "The saves of \(game.title) could not be read, so it was not started. \(error.localizedDescription)" }
    }

    func deleteHighScores() throws {
        try Saves.deleteHighScores()
        session?.eraseHighScores()
    }
}

/// Games are played in landscape; the library turns with the device.
final class AppDelegate: NSObject, UIApplicationDelegate {
    private static var allowed = UIInterfaceOrientationMask.all

    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask { Self.allowed }

    static func turn(_ orientations: UIInterfaceOrientationMask) {
        allowed = orientations
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            scene.keyWindow?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
            scene.requestGeometryUpdate(.iOS(interfaceOrientations: orientations))
        }
    }
}
