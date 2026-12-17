import SwiftData
import SwiftUI

@main
struct SkitrackerApp: App {
    @State private var environment = AppEnvironment.live
    @Environment(\.scenePhase) private var scenePhase

    init() {
        // Nicht auf die Oberfläche warten: Startet iOS die App im Hintergrund neu (Standort,
        // Region), gibt es eventuell keine sichtbare Szene, die Aufzeichnung muss trotzdem weiterlaufen.
        let environment = AppEnvironment.live
        Task { await environment.launch() }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(environment)
                .modelContainer(environment.modelContainer)
                .task { await environment.tracking.restoreIfNeeded() }   // falls init zu früh war: harmlos
        }
        .onChange(of: scenePhase) { _, phase in
            let tracking = environment.tracking!
            tracking.isUIVisible = phase == .active
            if phase == .background { tracking.flush() }   // vor dem Einfrieren sichern
            if phase == .active { environment.appBecameActive() }
        }
    }
}
