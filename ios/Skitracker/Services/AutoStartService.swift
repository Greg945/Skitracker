import CoreLocation
import Foundation
import Observation
import UserNotifications

/// Optionaler Auto-Start (PLAN 3.1, Standard aus): überwacht die Region um das Skigebiet mit
/// `CLMonitor`. Beim Betreten kommt eine Mitteilung „Skitag starten?“ oder der Tag startet direkt.
///
/// Braucht Standort „Immer“; das wird erst beim Einschalten angefragt.
/// DEVICE-VERIFY: Region-Ereignisse nach Neustart des iPhones und ob ein direkter Start aus dem
/// Hintergrund (ohne Vordergrund) GPS-Updates bekommt.
@MainActor
@Observable
final class AutoStartService: NSObject {
    private(set) var isMonitoring = false
    private(set) var lastEvent: String?
    private(set) var notificationsAllowed: Bool?

    @ObservationIgnored private let tracking: TrackingService
    @ObservationIgnored private let settings: PowerSettingsStore
    @ObservationIgnored private let region: ResortRegion?
    @ObservationIgnored private var monitor: CLMonitor?
    @ObservationIgnored private var task: Task<Void, Never>?

    static let monitorName = "SkitrackerResorts"
    static let categoryID = "skiday.start"
    static let startActionID = "skiday.start.now"

    init(tracking: TrackingService, settings: PowerSettingsStore, region: ResortRegion?) {
        self.tracking = tracking
        self.settings = settings
        self.region = region
        super.init()
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        let start = UNNotificationAction(identifier: Self.startActionID, title: "Skitag starten", options: [.foreground])
        center.setNotificationCategories([UNNotificationCategory(identifier: Self.categoryID, actions: [start],
                                                                 intentIdentifiers: [])])
    }

    /// Beim App-Start und bei Änderungen der Einstellung aufrufen.
    func refresh() async {
        if settings.automation.autoStart, let region {
            await startMonitoring(region)
        } else {
            await stopMonitoring()
        }
    }

    /// Fragt die nötigen Berechtigungen an (beim Einschalten in den Einstellungen).
    func requestPermissions(_ permissions: PermissionsService) async {
        permissions.requestAlways()
        notificationsAllowed = (try? await UNUserNotificationCenter.current()
            .requestAuthorization(options: [.alert, .sound])) ?? false
    }

    private func startMonitoring(_ region: ResortRegion) async {
        guard task == nil else { return }
        let monitor = await CLMonitor(Self.monitorName)
        self.monitor = monitor
        let condition = CLMonitor.CircularGeographicCondition(
            center: CLLocationCoordinate2D(latitude: region.center.latitude, longitude: region.center.longitude),
            radius: region.radius)
        await monitor.add(condition, identifier: region.id, assuming: .unsatisfied)
        isMonitoring = true
        task = Task { [weak self] in
            do {
                for try await event in await monitor.events {
                    guard event.state == .satisfied else { continue }
                    await self?.enteredResort(event.identifier)
                }
            } catch {
                self?.lastEvent = "Überwachung beendet: \(error.localizedDescription)"
            }
        }
    }

    private func stopMonitoring() async {
        task?.cancel()
        task = nil
        if let monitor {
            for id in await monitor.identifiers { await monitor.remove(id) }
        }
        monitor = nil
        isMonitoring = false
    }

    private func enteredResort(_ id: String) async {
        lastEvent = "Skigebiet betreten: \(Date.now.formatted(date: .abbreviated, time: .shortened))"
        guard settings.automation.autoStart, tracking.state == .idle else { return }
        switch settings.automation.startMode {
        case .automatic:
            await tracking.start()
            await notify(title: "Skitag gestartet", body: "Die Aufzeichnung läuft. Viel Spaß auf der Piste!", ask: false)
        case .ask:
            await notify(title: "Skitag starten?", body: "Du bist im Skigebiet. Tippe, um die Aufzeichnung zu starten.", ask: true)
        }
    }

    private func notify(title: String, body: String, ask: Bool) async {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        if ask { content.categoryIdentifier = Self.categoryID }
        let request = UNNotificationRequest(identifier: "skiday.\(ask ? "ask" : "started")", content: content, trigger: nil)
        try? await UNUserNotificationCenter.current().add(request)
    }
}

extension AutoStartService: UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            didReceive response: UNNotificationResponse) async {
        let category = response.notification.request.content.categoryIdentifier
        guard category == Self.categoryID else { return }
        // Tipp auf die Mitteilung oder auf „Skitag starten“: App ist im Vordergrund, Start ist erlaubt.
        await MainActor.run {
            Task { if self.tracking.state == .idle { await self.tracking.start() } }
        }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}
