import SwiftUI

@main
struct ClapApp: App {
    @StateObject private var library: Library
    @StateObject private var settings = AppSettings()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        Paths.prepare()
        _library = StateObject(wrappedValue: Library())
    }

    var body: some Scene {
        WindowGroup {
            LibraryView()
                .environmentObject(library)
                .environmentObject(settings)
        }
        .onChange(of: scenePhase) { phase in
            // Pick up games that were copied in via the Files app.
            if phase == .active { library.refresh() }
        }
    }
}
