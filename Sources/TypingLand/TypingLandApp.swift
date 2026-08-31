import SwiftUI
import TypingLandCore

@main
struct TypingLandApp: App {
    @State private var appModel = AppModel()

    var body: some Scene {
        WindowGroup("Typing Land") {
            AppRoot()
                .environment(appModel)
        }
        .windowResizability(.contentMinSize)
    }
}
