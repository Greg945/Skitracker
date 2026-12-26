import Foundation
import Observation

/// Navigation auf der Piste: Netz einmal aufbauen, Route planen, unterwegs den Fortschritt halten und
/// bei mehr als `offRouteLimit` Abstand neu planen. Läuft komplett offline; während einer Aufzeichnung auch
/// in der Tasche, dann mit Ansagen. Heute geschlossene Lifte und Pisten werden gemieden, solange der Stand frisch ist.
@Observable
final class NavigationService {
    private(set) var network: SkiNetwork?
    /// Pisten ab jeder Bergstation; da, sobald `prepare` fertig ist.
    private(set) var exits: LiftExits?
    var ability: SkiNetwork.Ability {
        didSet { defaults.set(ability.rawValue, forKey: "navigationAbility") }
    }
    /// Ansagen sprechen.
    var speaks: Bool {
        didSet { defaults.set(speaks, forKey: "navigationVoice"); if !speaks { voice.stop() } }
    }
    /// Im Lift die Abfahrt davor ansagen (Standard aus: Niemand soll in der Gondel überrascht werden).
    var announcesRuns: Bool {
        didSet { defaults.set(announcesRuns, forKey: "runVoice"); if !announcesRuns { voice.stop() } }
    }
    /// Selbst gewählter Start für die Planung; nil = eigener Standort. Gilt bis zum Beenden der App, damit
    /// morgen niemand versehentlich von der Hütte von gestern losgeschickt wird.
    var origin: NavigationOrigin?
    /// Zuletzt gestartete Ziele, das neueste zuerst: `groupKey`, bei Orten der Titel.
    private(set) var recentGoals: [String]
    static let recentLimit = 8
    private(set) var route: SkiRoute?
    private(set) var goal: Goal?
    var goalKey: String? { if case .group(let key)? = goal { key } else { nil } }
    var isTour: Bool { if case .tour? = goal { true } else { false } }
    private(set) var progress: SkiRoute.Progress?
    /// Zählt hoch bei jedem neuen Schritt und kurz vor einer Abzweigung (für Haptik in der UI).
    private(set) var cue = 0
    /// Titel der Lifte und Pisten auf der Route, die inzwischen zu sind und für die es keinen anderen Weg gibt; leer = alles gut.
    private(set) var blocked: [String] = []
    /// Zählt hoch bei jeder Neuplanung.
    private(set) var reroutes = 0

    /// Abstand zur Route, ab dem neu geplant wird, m.
    static let offRouteLimit = 40.0
    /// Vorwarnung vor dem nächsten Schritt, m.
    static let cueDistance = 100.0

    /// Heute geschlossen (`groupKey`), leer ohne frischen Stand.
    @ObservationIgnored var closedGroups: () -> Set<String> = { [] }
    /// Ob man gerade im Lift sitzt (aus der laufenden Aufzeichnung).
    @ObservationIgnored var isOnLift: () -> Bool = { false }
    /// Lift, der auf dem Rest der Route zu früh schließt (Route, gefahrene Strecke, Ziel).
    @ObservationIgnored var closingRisk: (SkiRoute, Double, String?) -> RouteTimetable.Risk? = { _, _, _ in nil }
    /// Für diese Lifte wurde der Betriebsschluss schon angesagt.
    @ObservationIgnored private var warnedClosings: Set<String> = []
    @ObservationIgnored private let voice = VoiceGuide()
    @ObservationIgnored private var rerouting = false
    /// Zählt hoch, wenn jemand eine Route startet oder beendet.
    @ObservationIgnored private var startCount = 0
    @ObservationIgnored private var lastReroute = Date.distantPast
    /// Höchstens so oft neu planen, s.
    static let rerouteInterval: TimeInterval = 8
    @ObservationIgnored private var saidArrived = false
    /// Für diese Sperren auf der Route wurde schon neu geplant.
    @ObservationIgnored private var handledClosures: Set<String> = []
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var resort: Resort?
    @ObservationIgnored private var lastCueStep = -1
    @ObservationIgnored private var cuedAhead = false
    @ObservationIgnored private var building: Task<(SkiNetwork, LiftExits), Never>?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        ability = defaults.string(forKey: "navigationAbility").flatMap(SkiNetwork.Ability.init(rawValue:)) ?? .intermediate
        speaks = defaults.object(forKey: "navigationVoice") as? Bool ?? true
        announcesRuns = defaults.bool(forKey: "runVoice")
        recentGoals = defaults.stringArray(forKey: "navigationRecent") ?? []
    }

    var isActive: Bool { route != nil }

    /// Netz im Hintergrund aufbauen (einmal je Skigebiet).
    @discardableResult
    func prepare(resort: Resort) async -> SkiNetwork {
        if let network, self.resort?.id == resort.id { return network }
        self.resort = resort
        let task = building ?? Task.detached(priority: .userInitiated) {
            let net = SkiNetwork(resort: resort)
            return (net, LiftExits(resort: resort, network: net))
        }
        building = task
        let (net, exits) = await task.value
        network = net
        self.exits = exits
        building = nil
        return net
    }

    /// Ziel einer Route: Piste (ihr Start), Lift (Talstation) oder ein fester Punkt.
    enum Goal: Hashable {
        case group(String)
        case point(GeoPoint, title: String)
        /// Runde über diese Pisten, in dieser Reihenfolge.
        case tour([String])
    }

    /// Runde über Pisten, die noch fehlen: so viele wie möglich in dieser Zeit (reine Fahrzeit), nur offene und passend zum Können.
    func planTour(over wanted: Set<String>, from start: GeoPoint, resort: Resort, maxTime: TimeInterval, maxCount: Int = 12,
                  limits: PisteTour.Limits? = nil) async -> PisteTour? {
        let net = await prepare(resort: resort)
        let ability = ability, closed = closedGroups()
        return await Task.detached(priority: .userInitiated) {
            PisteTour.plan(in: net, from: start, wanted: wanted, ability: ability, avoiding: closed, maxTime: maxTime, maxCount: maxCount, limits: limits)
        }.value
    }

    static func tourTitle(_ count: Int) -> String {
        count == 1 ? String(localized: "1 neue Piste") : String(localized: "\(count) neue Pisten")
    }

    /// Nur planen, ohne zu starten.
    func preview(to goal: Goal, from start: GeoPoint, resort: Resort) async -> SkiRoute? {
        let net = await prepare(resort: resort)
        let ability = ability, closed = closedGroups()
        let (hops, tourCount) = await Task.detached(priority: .userInitiated) { () -> ([SkiNetwork.Hop]?, Int) in
            switch goal {
            case .group(let key):
                // Zum gewählten Ziel selbst darf man auch, wenn es zu ist.
                return (net.route(from: start, to: net.goalNodes(forGroup: key), ability: ability, avoiding: closed.subtracting([key])), 0)
            case .point(let p, _):
                return (net.route(from: start, to: net.near(p, radius: Self.pointGoalRadius), ability: ability, avoiding: closed), 0)
            case .tour(let keys):
                let tour = PisteTour.along(keys, in: net, from: start, ability: ability, avoiding: closed)
                return (tour?.hops, tour?.keys.count ?? 0)
            }
        }.value
        let title = switch goal {
        case .group(let key): resort.title(forGroup: key)
        case .point(_, let title): title
        case .tour: Self.tourTitle(tourCount)
        }
        return hops.map { SkiRoute(hops: $0, resort: resort, goalTitle: title) }
    }

    /// Schnellster Weg zu einem dieser Orte (nächste Hütte, nächstes WC). Luftlinie sagt am Berg wenig, deshalb wird
    /// zu jedem geplant.
    func nearest(of places: [ResortPlace], from start: GeoPoint, resort: Resort) async -> (goal: Goal, route: SkiRoute)? {
        var best: (goal: Goal, route: SkiRoute)?
        for place in places {
            let goal = Goal.point(place.point, title: place.title)
            guard let route = await preview(to: goal, from: start, resort: resort) else { continue }
            if route.time < best?.route.time ?? .infinity { best = (goal, route) }
        }
        return best
    }

    func preview(to key: String, from start: GeoPoint, resort: Resort) async -> SkiRoute? {
        await preview(to: .group(key), from: start, resort: resort)
    }

    /// Umkreis, in dem ein Punkt neben der Piste noch als Ziel erreichbar ist, m.
    nonisolated static let pointGoalRadius = 150.0

    /// Route planen und starten. false, wenn es keinen Weg gibt.
    @discardableResult
    func navigate(to goal: Goal, from start: GeoPoint, resort: Resort) async -> Bool {
        guard let new = await preview(to: goal, from: start, resort: resort) else { return false }
        self.start(new, goal: goal, at: start)
        return true
    }

    @discardableResult
    func navigate(to key: String, from start: GeoPoint, resort: Resort) async -> Bool {
        await navigate(to: .group(key), from: start, resort: resort)
    }

    func start(_ route: SkiRoute, goalKey: String, at location: GeoPoint?) {
        start(route, goal: .group(goalKey), at: location)
    }

    func start(_ route: SkiRoute, goal: Goal, at location: GeoPoint?) {
        startCount += 1
        warnedClosings = []
        remember(goal)
        set(route, goal: goal, at: location)
        say(.start, step: route.steps.first)
    }

    /// Runden zählen nicht: Ihre Pisten hat man danach ja gefahren.
    func remember(_ goal: Goal) {
        let key: String
        switch goal {
        case .group(let group): key = group
        case .point(_, let title): key = title
        case .tour: return
        }
        recentGoals = Array(([key] + recentGoals.filter { $0 != key }).prefix(Self.recentLimit))
        defaults.set(recentGoals, forKey: "navigationRecent")
    }

    private func set(_ route: SkiRoute, goal: Goal, at location: GeoPoint?) {
        self.route = route
        self.goal = goal
        lastCueStep = 0
        cuedAhead = false
        saidArrived = false
        handledClosures = []
        if !blocked.isEmpty { blocked = [] }
        progress = location.map { route.progress(at: $0) }
        cue += 1
    }

    func stop() {
        startCount += 1
        route = nil
        goal = nil
        progress = nil
        handledClosures = []
        blocked = []
        voice.stop()
    }

    /// Neuer Standort: Fortschritt, Hinweise, bei Bedarf neu planen.
    func update(location: GeoPoint) {
        // Außerhalb des Skigebiets (z. B. daheim) kein Fortschritt und kein Neuplanen: Sonst springt die Anzeige auf den nächsten
        // Routenpunkt (oft das Ziel), und jede Messung plant neu.
        guard let route, let resort, resort.manifest.contains(location) else { return }
        let p = route.progress(at: location, hint: progress?.along ?? 0)
        progress = p
        if p.arrived {
            if !saidArrived { saidArrived = true; cue += 1; say(.arrived, step: nil) }
            return
        }
        if p.stepIndex != lastCueStep {
            lastCueStep = p.stepIndex
            cuedAhead = false
            cue += 1
            say(.now, step: route.steps.indices.contains(p.stepIndex) ? route.steps[p.stepIndex] : nil)
        } else if let next = p.toNext, next < Self.cueDistance, !cuedAhead {
            cuedAhead = true
            cue += 1
            say(.ahead(meters: next), step: route.steps.indices.contains(p.stepIndex + 1) ? route.steps[p.stepIndex + 1] : nil)
        }
        if speaks, let risk = closingRisk(route, p.along, goalKey), warnedClosings.insert(risk.key).inserted {
            cue += 1
            voice.say(NavigationVoice.text(.closing(risk), step: nil, goal: route.goalTitle), interrupts: false)
        }
        // Im Lift kann man nicht abbiegen, und unter ihm liegen fremde Pisten
        guard !isOnLift(), !rerouting else { return }
        let closed = closures(on: route, after: p.stepIndex)
        if closed.isEmpty, !blocked.isEmpty { blocked = [] }   // wieder offen
        if !closed.isSubset(of: handledClosures) {
            handledClosures = closed
            replan(route, from: location, along: p.along, resort: resort, closed: closed)
        } else if p.offRoute > Self.offRouteLimit, Date.now.timeIntervalSince(lastReroute) >= Self.rerouteInterval {
            replan(route, from: location, along: p.along, resort: resort, closed: [])
        }
    }

    /// Was nach diesem Schritt noch auf der Route liegt und inzwischen zu ist. Das Ziel selbst darf zu sein.
    private func closures(on route: SkiRoute, after step: Int) -> Set<String> {
        let closed = closedGroups()
        guard !closed.isEmpty else { return [] }
        return Set(route.steps.dropFirst(step + 1).compactMap(\.key)).intersection(closed).subtracting([goalKey].compactMap { $0 })
    }

    /// `closed`: der Grund, wenn auf der Route etwas zugemacht hat; leer = von der Route abgekommen.
    private func replan(_ route: SkiRoute, from location: GeoPoint, along: Double, resort: Resort, closed: Set<String>) {
        guard var next = goal else { return }
        if case .tour(let keys) = next {
            // Schon gefahrene Pisten der Runde nicht noch einmal ansteuern
            let left = route.remaining(of: keys, along: along)
            guard !left.isEmpty else { return }
            next = .tour(left)
        }
        let goal = next, started = startCount
        rerouting = true
        lastReroute = .now
        Task {
            defer { rerouting = false }
            let new = await preview(to: goal, from: location, resort: resort)
            // Inzwischen beendet oder ein anderes Ziel gewählt: Die neue Wahl gilt.
            guard self.route != nil, startCount == started else { return }
            let titles = closed.map { resort.title(forGroup: $0) }.sorted()
            guard let new else {
                guard !titles.isEmpty else { return }
                blocked = titles
                cue += 1
                say(.blocked(titles), step: nil)
                return
            }
            guard new != self.route else { return }
            set(new, goal: goal, at: location)
            reroutes += 1
            say(titles.isEmpty ? .reroute : .detour(titles), step: nil)
        }
    }

    /// Etwas anderes als eine Anweisung sagen. Eine Anweisung danach hat Vorrang und bricht es ab.
    func announce(_ text: String) { voice.say(text) }

    private func say(_ moment: NavigationVoice.Moment, step: SkiRoute.Step?) {
        guard speaks else { return }
        voice.say(NavigationVoice.text(moment, step: step, goal: route?.goalTitle ?? ""))
    }
}
