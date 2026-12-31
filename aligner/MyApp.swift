import SwiftUI
import SwiftData

@main struct MyApp: App {
    init() {
        // Runs before any intent is performed, including background launches from widgets.
        AlignerStore.installIntentHandler()
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .modelContainer(AlignerStore.container)
    }
}
