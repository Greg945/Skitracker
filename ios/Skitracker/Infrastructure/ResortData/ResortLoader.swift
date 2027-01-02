import Foundation

/// Lädt Skigebiets-Pakete aus dem App-Paket (`<id>.resort.json`, `<id>.runs.geojson`, …).
/// Neues Skigebiet = neues Paket von `Tools/fetch_resort.py`, kein Code.
nonisolated struct ResortLoader: Sendable {
    var bundle: Bundle = .main

    enum LoadError: LocalizedError {
        case missingFile(String)
        var errorDescription: String? {
            switch self { case .missingFile(let f): "Skigebiets-Datei fehlt: \(f)" }
        }
    }

    /// IDs aller mitgelieferten Skigebiete.
    func availableIDs() -> [String] {
        (bundle.urls(forResourcesWithExtension: "json", subdirectory: nil) ?? [])
            .map(\.lastPathComponent)
            .filter { $0.hasSuffix(".resort.json") }
            .map { String($0.dropLast(".resort.json".count)) }
            .sorted()
    }

    func url(_ id: String, _ suffix: String) throws -> URL {
        let name = "\(id).\(suffix)"
        guard let url = bundle.url(forResource: name, withExtension: nil) else { throw LoadError.missingFile(name) }
        return url
    }

    func load(_ id: String) throws -> Resort {
        let manifest = try JSONDecoder().decode(ResortManifest.self, from: Data(contentsOf: url(id, "resort.json")))
        let runs = try JSONDecoder().decode(FeatureCollection<RunProperties>.self,
                                            from: Data(contentsOf: url(id, "runs.geojson")))
        let lifts = try JSONDecoder().decode(FeatureCollection<LiftProperties>.self,
                                             from: Data(contentsOf: url(id, "lifts.geojson")))
        let pistes = runs.features.compactMap { f -> Piste? in
            let line = f.geometry.mainLine
            guard line.count >= 2 else { return nil }
            let p = f.properties
            return Piste(id: p.id, ref: p.ref, name: p.name, difficulty: PisteDifficulty(osmValue: p.difficulty),
                         isArea: p.area ?? false, isConnection: p.connection ?? false, line: line,
                         length: p.length ?? GeoMath.length(of: line),
                         minElevation: p.minEle, maxElevation: p.maxEle, elevations: f.geometry.mainElevations)
        }
        let liftList = lifts.features.compactMap { f -> Lift? in
            let line = f.geometry.mainLine
            guard line.count >= 2 else { return nil }
            let p = f.properties
            return Lift(id: p.id, ref: p.ref, name: p.name, kind: LiftKind(osmValue: p.liftType), line: line,
                        length: p.length ?? GeoMath.length(of: line), bottomElevation: p.bottomEle,
                        topElevation: p.topEle, duration: p.duration, capacity: p.capacity,
                        heated: p.heating, bubble: p.bubble)
        }
        return Resort(manifest: manifest, pistes: pistes, lifts: liftList)
    }

    /// Passpunkte des Pistenplans (`<id>.pistenplan.json`), nil wenn keine hinterlegt sind.
    func planGeoreference(_ id: String) -> PlanGeoreference? {
        guard let url = try? url(id, "pistenplan.json"), let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(PlanGeoreference.self, from: data)
    }

    /// Pisten-Videos (`<id>.videos.json`), nil wenn das Paket keine hat.
    func videos(_ id: String) -> PisteVideoCatalog? {
        guard let url = try? url(id, "videos.json"), let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(PisteVideoCatalog.self, from: data)
    }

    /// Übliche Betriebszeiten der Lifte (`<id>.hours.json`), für den Heimweg ohne Netz.
    func liftHours(_ id: String) -> LiftHours? {
        guard let url = try? url(id, "hours.json"), let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(LiftHours.self, from: data)
    }

    /// Hütten, WCs und Pistenrettung (`<id>.pois.json`), nach Namen sortiert; leer, wenn das Paket keine hat.
    func places(_ id: String) -> [ResortPlace] {
        guard let url = try? url(id, "pois.json"), let data = try? Data(contentsOf: url),
              let file = try? JSONDecoder().decode(ResortPlace.File.self, from: data) else { return [] }
        return file.places.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    /// Busplan im Tal (`<id>.bus.json`), nil wenn das Paket keinen hat.
    func bus(_ id: String) -> BusPlan? {
        guard let url = try? url(id, "bus.json"), let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(BusPlan.self, from: data)
    }

    /// Webcams (`<id>.webcams.json`), höchste zuerst; leer, wenn das Paket keine hat.
    func webcams(_ id: String) -> [ResortWebcam] {
        guard let url = try? url(id, "webcams.json"), let data = try? Data(contentsOf: url),
              let file = try? JSONDecoder().decode(ResortWebcam.File.self, from: data) else { return [] }
        return file.webcams.filter { $0.url.scheme == "https" }
    }

    /// Speisekarten und Infos zu den Hütten (`<id>.restaurants.json`), nach `ResortPlace.id`; leer, wenn das Paket keine hat.
    func restaurants(_ id: String) -> [String: ResortRestaurant] {
        guard let url = try? url(id, "restaurants.json"), let data = try? Data(contentsOf: url),
              let file = try? JSONDecoder().decode(ResortRestaurant.File.self, from: data) else { return [:] }
        return Dictionary(file.restaurants.map { ($0.id, $0) }) { first, _ in first }
    }

    /// Das Skigebiet, in dem die Punkte (überwiegend) liegen.
    func resort(containing points: [TrackPoint]) -> Resort? {
        guard !points.isEmpty else { return nil }
        let sample = points[points.count / 2].coordinate
        for id in availableIDs() {
            if let r = try? load(id), r.manifest.contains(sample) { return r }
        }
        return nil
    }
}

// MARK: GeoJSON (nur was das Paket braucht)

nonisolated struct FeatureCollection<P: Decodable & Sendable>: Decodable, Sendable {
    var features: [Feature<P>]
}

nonisolated struct Feature<P: Decodable & Sendable>: Decodable, Sendable {
    var geometry: Geometry
    var properties: P
}

nonisolated enum Geometry: Decodable, Sendable {
    case lineString([GeoPoint], elevations: [Double]?)
    case polygon([[GeoPoint]])
    case other

    private enum Keys: String, CodingKey { case type, coordinates }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        func point(_ v: [Double]) -> GeoPoint { GeoPoint(latitude: v[1], longitude: v[0]) }
        switch try c.decode(String.self, forKey: .type) {
        case "LineString":
            let raw = try c.decode([[Double]].self, forKey: .coordinates)
            let elevations = raw.allSatisfy { $0.count > 2 } ? raw.map { $0[2] } : nil
            self = .lineString(raw.map(point), elevations: elevations)
        case "Polygon":
            self = .polygon(try c.decode([[[Double]]].self, forKey: .coordinates).map { $0.map(point) })
        default:
            self = .other
        }
    }

    var mainLine: [GeoPoint] {
        switch self {
        case .lineString(let l, _): l
        case .polygon(let rings): rings.first ?? []
        case .other: []
        }
    }

    /// Höhe je Punkt der Linie (nur bei Linien mit dritter Koordinate).
    var mainElevations: [Double]? {
        if case .lineString(_, let e) = self { return e }
        return nil
    }
}

nonisolated struct RunProperties: Decodable, Sendable {
    var id: String
    var ref: String?
    var name: String?
    var difficulty: String?
    var area: Bool?
    var connection: Bool?
    var length: Double?
    var minEle: Double?
    var maxEle: Double?
}

nonisolated struct LiftProperties: Decodable, Sendable {
    var id: String
    var ref: String?
    var name: String?
    var liftType: String?
    var capacity: Double?
    var duration: Double?
    var bubble: Bool?
    var heating: Bool?
    var length: Double?
    var bottomEle: Double?
    var topEle: Double?
}
