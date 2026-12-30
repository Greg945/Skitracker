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
                .onOpenURL { environment.open($0) }
                .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in
                    environment.recordingLog.add(.system, "Speicherwarnung")
                }
                .task { await environment.tracking.restoreIfNeeded() }   // falls init zu früh war: harmlos
        }
        .onChange(of: scenePhase) { _, phase in
            let tracking = environment.tracking!
            tracking.isUIVisible = phase == .active
            environment.updateFriendWatching()
            if tracking.isRecording, phase != .inactive { environment.recordingLog.add(.app, phase == .active ? "sichtbar" : "im Hintergrund") }
            if phase == .background { tracking.flush() }   // vor dem Einfrieren sichern
            if phase == .active { environment.appBecameActive() }
        }
    }
}
