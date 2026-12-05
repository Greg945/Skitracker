import SwiftData
import SwiftUI

@main
struct SkitrackerApp: App {
    @State private var environment = AppEnvironment.live
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(environment)
                .modelContainer(environment.modelContainer)
                .task { await environment.tracking.restoreIfNeeded() }
        }
        .onChange(of: scenePhase) { _, phase in
            let tracking = environment.tracking!
            tracking.isUIVisible = phase == .active
            if phase == .background { tracking.flush() }   // vor dem Einfrieren sichern
        }
    }
}
