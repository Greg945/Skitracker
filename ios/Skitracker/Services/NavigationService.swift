import Foundation
import Observation

/// Navigation auf der Piste: Netz einmal aufbauen, Route planen, unterwegs den Fortschritt halten und
/// bei mehr als `offRouteLimit` Abstand neu planen. Läuft nur im Vordergrund und komplett offline.
@Observable
final class NavigationService {
    private(set) var network: SkiNetwork?
    var ability: SkiNetwork.Ability {
        didSet { defaults.set(ability.rawValue, forKey: "navigationAbility") }
    }
    private(set) var route: SkiRoute?
    private(set) var goalKey: String?
    private(set) var progress: SkiRoute.Progress?
    /// Zählt hoch bei jedem neuen Schritt und kurz vor einer Abzweigung (für Haptik in der UI).
    private(set) var cue = 0
    /// Zählt hoch bei jeder Neuplanung.
    private(set) var reroutes = 0

    /// Abstand zur Route, ab dem neu geplant wird, m.
    static let offRouteLimit = 40.0
    /// Vorwarnung vor dem nächsten Schritt, m.
    static let cueDistance = 100.0

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var resort: Resort?
    @ObservationIgnored private var lastCueStep = -1
    @ObservationIgnored private var cuedAhead = false
    @ObservationIgnored private var building: Task<SkiNetwork, Never>?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        ability = defaults.string(forKey: "navigationAbility").flatMap(SkiNetwork.Ability.init(rawValue:)) ?? .intermediate
    }

    var isActive: Bool { route != nil }

    /// Netz im Hintergrund aufbauen (einmal je Skigebiet).
    @discardableResult
    func prepare(resort: Resort) async -> SkiNetwork {
        if let network, self.resort?.id == resort.id { return network }
        self.resort = resort
        let task = building ?? Task.detached(priority: .userInitiated) { SkiNetwork(resort: resort) }
        building = task
        let net = await task.value
        network = net
        building = nil
        return net
    }

    /// Route zu einer Piste (ihr Start) oder einem Lift (Talstation) planen. false, wenn es keinen Weg gibt.
    @discardableResult
    func navigate(to key: String, from start: GeoPoint, resort: Resort) async -> Bool {
        let net = await prepare(resort: resort)
        let ability = ability
        let hops = await Task.detached(priority: .userInitiated) {
            net.route(from: start, to: net.goalNodes(forGroup: key), ability: ability)
        }.value
        guard let hops else { return false }
        route = SkiRoute(hops: hops, resort: resort, goalTitle: resort.title(forGroup: key))
        goalKey = key
        lastCueStep = -1
        cuedAhead = false
        progress = route?.progress(at: start)
        cue += 1
        return true
    }

    /// Nur planen, ohne zu starten (Vorschau im Berg-Tab).
    func preview(to key: String, from start: GeoPoint, resort: Resort) async -> SkiRoute? {
        let net = await prepare(resort: resort)
        let ability = ability
        let hops = await Task.detached(priority: .userInitiated) {
            net.route(from: start, to: net.goalNodes(forGroup: key), ability: ability)
        }.value
        return hops.map { SkiRoute(hops: $0, resort: resort, goalTitle: resort.title(forGroup: key)) }
    }

    func start(_ route: SkiRoute, goalKey: String, at location: GeoPoint?) {
        self.route = route
        self.goalKey = goalKey
        lastCueStep = -1
        cuedAhead = false
        progress = location.map { route.progress(at: $0) }
        cue += 1
    }

    func stop() {
        route = nil
        goalKey = nil
        progress = nil
    }

    /// Neuer Standort: Fortschritt, Hinweise, bei Bedarf neu planen.
    func update(location: GeoPoint) {
        guard let route, let resort else { return }
        let p = route.progress(at: location, hint: progress?.along ?? 0)
        progress = p
        if p.stepIndex != lastCueStep { lastCueStep = p.stepIndex; cuedAhead = false; cue += 1 }
        if let next = p.toNext, next < Self.cueDistance, !cuedAhead { cuedAhead = true; cue += 1 }
        if p.offRoute > Self.offRouteLimit, let goalKey {
            reroutes += 1
            Task { await navigate(to: goalKey, from: location, resort: resort) }
        }
    }
}
