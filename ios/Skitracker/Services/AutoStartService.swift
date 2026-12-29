import CoreLocation
import Foundation
import Observation
import UserNotifications

/// Optionaler Auto-Start (PLAN 3.1, Standard aus): überwacht Talstationen und Drehkreuze am Berg (`AutoStartRule`) mit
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
    @ObservationIgnored private let zones: [ResortRegion]
    /// Beginn des letzten aufgezeichneten Skitags.
    @ObservationIgnored var lastDayStart: () -> Date? = { nil }
    @ObservationIgnored var log: (String) -> Void = { _ in }
    @ObservationIgnored private let rule = AutoStartRule()
    private static let lastTriggerKey = "autoStart.lastTrigger"
    @ObservationIgnored private var monitor: CLMonitor?
    @ObservationIgnored private var task: Task<Void, Never>?

    /// Antwort auf „Wie war die Piste?“: Sterne, oder nil, wenn die Mitteilung nur angetippt wurde.
    @ObservationIgnored var onRate: ((String, Int?) -> Void)?
    /// Mitteilung zu einem angekommenen Clip angetippt.
    @ObservationIgnored var onOpenClip: ((String) -> Void)?

    static let monitorName = "SkitrackerResorts"
    static let categoryID = "skiday.start"
    static let startActionID = "skiday.start.now"

    init(tracking: TrackingService, settings: PowerSettingsStore, zones: [ResortRegion]) {
        self.tracking = tracking
        self.settings = settings
        self.zones = zones
        super.init()
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        let start = UNNotificationAction(identifier: Self.startActionID, title: "Skitag starten", options: [.foreground])
        center.setNotificationCategories([UNNotificationCategory(identifier: Self.categoryID, actions: [start], intentIdentifiers: []),
                                          RatingPromptService.category])
    }

    /// Beim App-Start und bei Änderungen der Einstellung aufrufen.
    func refresh() async {
        if settings.automation.autoStart, !zones.isEmpty {
            await startMonitoring()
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

    private func startMonitoring() async {
        guard task == nil else { return }
        let monitor = await CLMonitor(Self.monitorName)
        self.monitor = monitor
        // iOS merkt sich die Zonen über App-Starts hinweg. Neu angelegt wird nur, was fehlt, sonst gilt man bei jedem
        // Öffnen der App als gerade erst angekommen. Alte Zonen (bis 4.14 der Kreis um das ganze Gebiet) fallen weg.
        let known = Set(await monitor.identifiers), wanted = Set(zones.map(\.id))
        for id in known.subtracting(wanted) { await monitor.remove(id) }
        for zone in zones where !known.contains(zone.id) {
            let condition = CLMonitor.CircularGeographicCondition(
                center: CLLocationCoordinate2D(latitude: zone.center.latitude, longitude: zone.center.longitude),
                radius: zone.radius)
            await monitor.add(condition, identifier: zone.id, assuming: .unsatisfied)
        }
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
        let last = UserDefaults.standard.object(forKey: Self.lastTriggerKey) as? Date
        let triggers = rule.shouldTrigger(at: .now, lastTrigger: last, lastDayStart: lastDayStart())
        log("Auto-Start: Zone \(id), \(triggers ? "löst aus" : "heute schon erledigt oder außerhalb der Zeit")")
        guard settings.automation.autoStart, tracking.state == .idle, triggers else { return }
        markTriggered()
        switch settings.automation.startMode {
        case .automatic:
            await tracking.start()
            if tracking.isRecording {
                await notify(title: "Skitag gestartet", body: "Die Aufzeichnung läuft. Viel Spaß auf der Piste!", ask: false)
            } else {
                // Aus dem Hintergrund erlaubt iOS den Start nicht immer: dann wenigstens fragen.
                await notify(title: "Skitag starten?", body: "Der direkte Start ging nicht. Tippe, um die Aufzeichnung zu starten.", ask: true)
            }
        case .ask:
            await notify(title: "Skitag starten?", body: "Du bist im Skigebiet. Tippe, um die Aufzeichnung zu starten.", ask: true)
        }
    }

    private func markTriggered() { UserDefaults.standard.set(Date.now, forKey: Self.lastTriggerKey) }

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
        let content = response.notification.request.content, category = content.categoryIdentifier
        if category == RatingPromptService.categoryID, let piste = content.userInfo[RatingPromptService.pisteKey] as? String {
            let action = response.actionIdentifier
            guard action != UNNotificationDismissActionIdentifier else { return }
            let stars = RatingPromptService.stars(from: action)
            await MainActor.run { _ = self.onRate?(piste, stars) }
            return
        }
        if category == ClipNotifier.categoryID, let clip = content.userInfo[ClipNotifier.clipKey] as? String {
            await MainActor.run { _ = self.onOpenClip?(clip) }
            return
        }
        guard category == Self.categoryID else { return }
        // Tipp auf die Mitteilung oder auf „Skitag starten“: App ist im Vordergrund, Start ist erlaubt.
        await MainActor.run {
            _ = Task { if self.tracking.state == .idle { await self.tracking.start() } }
        }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}
