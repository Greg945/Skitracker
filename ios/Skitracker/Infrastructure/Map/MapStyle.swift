import Foundation

/// Baut den Kartenstil: Weltkarte, Alpenraum und Skigebiet (Basiskarte und Gelände) als PMTiles
/// aus dem App-Paket, Schriften aus „Application Support/MapAssets“. Ohne `online` kein Netzzugriff.
///
/// Pisten, Lifte und Tracks kommen nicht hierher, sondern werden zur Laufzeit als eigene
/// Ebenen hinzugefügt (`ResortMapView`).
nonisolated enum MapStyle {
    enum StyleError: LocalizedError {
        case missing(String)
        var errorDescription: String? {
            switch self { case .missing(let f): "Kartendatei fehlt: \(f)" }
        }
    }

    static let fonts = ["NotoSansRegular", "NotoSansMedium", "NotoSansItalic"]

    /// Online-Vektorkacheln für Details außerhalb der Offline-Daten: OpenFreeMap (OSM, OpenMapTiles-
    /// Schema), frei und ohne Schlüssel. Nur wenn in den Einstellungen erlaubt; MapLibre speichert
    /// angesehene Kacheln zwischen, dann gehen sie auch offline.
    static let onlineTileJSON = "https://tiles.openfreemap.org/planet"

    /// Eine Offline-Basiskarte (Protomaps-Schema) mit Zoombereich.
    struct Basemap {
        var id: String
        var url: URL
        /// Ebenen erst ab diesem Zoom zeigen (darunter deckt eine gröbere Karte ab).
        var minzoom: Double
        /// Linien und Beschriftungen nur bis zu diesem Zoom (darüber übernimmt die Online-Karte,
        /// sonst lägen grobe, hochgezoomte Straßen unter den genauen).
        var detailMaxzoom: Double?
    }

    /// Schreibt Glyphen und `style.json` (falls nötig) und gibt die Stil-URL zurück.
    /// Weltkarte offline: Welt bis Zoom 5, Alpenraum bis Zoom 7, das Skigebiet bis Zoom 15.
    /// `online`: Details überall aus dem Netz nachladen.
    static func prepare(resortID: String, online: Bool = false, bundle: Bundle = .main,
                        directory: URL = .applicationSupportDirectory.appending(path: "MapAssets")) throws -> URL {
        let fm = FileManager.default
        let glyphDir = directory.appending(path: "glyphs")
        // Glyphen aus dem flachen App-Paket in die von MapLibre erwartete Ordnerstruktur kopieren.
        for url in bundle.urls(forResourcesWithExtension: "pbf", subdirectory: nil) ?? [] {
            let parts = url.deletingPathExtension().lastPathComponent.split(separator: "~")
            guard parts.count == 3, parts[0] == "glyph" else { continue }
            let target = glyphDir.appending(path: String(parts[1])).appending(path: "\(parts[2]).pbf")
            if !fm.fileExists(atPath: target.path) {
                try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                try fm.copyItem(at: url, to: target)
            }
        }
        guard let resortMap = bundle.url(forResource: "\(resortID).basemap", withExtension: "pmtiles") else {
            throw StyleError.missing("\(resortID).basemap.pmtiles")
        }
        var basemaps: [Basemap] = []
        if let world = bundle.url(forResource: "world.basemap", withExtension: "pmtiles") {
            basemaps.append(Basemap(id: "world", url: world, minzoom: 0, detailMaxzoom: online ? 7 : nil))
        }
        if let alps = bundle.url(forResource: "alps.basemap", withExtension: "pmtiles") {
            basemaps.append(Basemap(id: "alps", url: alps, minzoom: 5.5, detailMaxzoom: online ? 9 : nil))
        }
        // Das Skigebiets-Paket enthält auch grobe Kacheln (ganze Welt bei Zoom 0); die zeigen
        // schon die Karten darunter.
        basemaps.append(Basemap(id: "basemap", url: resortMap, minzoom: basemaps.isEmpty ? 0 : 8, detailMaxzoom: nil))
        let style = makeStyle(basemaps: basemaps, online: online ? URL(string: onlineTileJSON) : nil,
                              hillshade: hillshade(resortID: resortID, bundle: bundle), glyphs: glyphDir)
        let data = try JSONSerialization.data(withJSONObject: style, options: [.sortedKeys, .withoutEscapingSlashes])
        let styleURL = directory.appending(path: "\(resortID)\(online ? ".online" : "").style.json")
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: styleURL, options: .atomic)
        return styleURL
    }

    /// Graue Bergschattierung: EIN fertiges Bild mit weichem Rand, nur rund um das Skigebiet (`Tools/make_hillshade.py`).
    /// Als Höhenkacheln lud sie stückweise und sprang beim Zoomen.
    struct Hillshade {
        var url: URL
        /// Ecken [Länge, Breite]: oben links, oben rechts, unten rechts, unten links.
        var corners: [[Double]]
    }

    private static func hillshade(resortID: String, bundle: Bundle) -> Hillshade? {
        struct File: Decodable { var coordinates: [[Double]] }
        guard let url = bundle.url(forResource: "\(resortID).hillshade", withExtension: "webp"),
              let json = bundle.url(forResource: "\(resortID).hillshade", withExtension: "json"),
              let data = try? Data(contentsOf: json), let file = try? JSONDecoder().decode(File.self, from: data) else { return nil }
        return Hillshade(url: url, corners: file.coordinates)
    }

    static func makeStyle(basemaps: [Basemap], online: URL?, hillshade: Hillshade?, glyphs: URL) -> [String: Any] {
        var sources: [String: Any] = [:]
        var layers: [[String: Any]] = [
            ["id": "background", "type": "background", "paint": ["background-color": "#f3f4fa"]],
        ]
        for (i, b) in basemaps.enumerated() {
            var source: [String: Any] = ["type": "vector", "url": "pmtiles://" + b.url.absoluteString]
            if i == 0 { source["attribution"] = "© OpenStreetMap, Protomaps" }
            sources[b.id] = source
            if b.id == "basemap", let online {
                // Online-Karte zwischen den groben Offline-Karten und dem Skigebiet: dort bleibt
                // die (gleiche) Offline-Darstellung obenauf.
                sources["online"] = ["type": "vector", "url": online.absoluteString]
                layers += onlineLayers(source: "online")
            }
            layers += protomapsLayers(b, hillshade: b.id == "basemap" && hillshade != nil, isLowest: i == 0)
        }
        if let hillshade {
            sources["hillshade"] = ["type": "image", "url": hillshade.url.absoluteString, "coordinates": hillshade.corners]
        }
        return [
            "version": 8,
            "name": "Skitracker",
            "glyphs": glyphs.absoluteString + "/{fontstack}/{range}.pbf",
            "sources": sources,
            "layers": layers,
        ]
    }

    /// Ebenen für eine Protomaps-Basiskarte.
    private static func protomapsLayers(_ b: Basemap, hillshade: Bool, isLowest: Bool) -> [[String: Any]] {
        let src = b.id
        func scoped(_ layer: [String: Any], detail: Bool = false) -> [String: Any] {
            var l = layer
            l["id"] = "\(src)-\(layer["id"] as! String)"
            l["source"] = src
            let minzoom = max(b.minzoom, layer["minzoom"] as? Double ?? 0)
            l["minzoom"] = minzoom
            if detail, let max = b.detailMaxzoom { l["maxzoom"] = max }
            // Grobe Straßen und Grenzen lägen sonst sichtbar neben den genauen des Skigebiets.
            if detail, b.detailMaxzoom == nil, src != "basemap", layer["type"] as? String == "line" { l["maxzoom"] = 10.0 }
            return l
        }
        // Das Skigebiets-Paket hat keine Wälder: Eine eigene Grundfläche wäre ein weißes Rechteck in der Karte darunter.
        let ground: [[String: Any]] = src == "basemap" && !isLowest ? [] : [fill("earth", "earth", "#f6f7fb")]
        let fills: [[String: Any]] = [
            fill("landcover-forest", "landcover", "#c9dfc5", filter: ["==", ["get", "kind"], "forest"]),
            fill("landcover-scrub", "landcover", "#dde9d4", filter: ["in", ["get", "kind"], ["literal", ["scrub", "grassland"]]]),
            fill("landcover-glacier", "landcover", "#eef6fb", filter: ["==", ["get", "kind"], "glacier"]),
            fill("landcover-barren", "landcover", "#ebe8e3", filter: ["==", ["get", "kind"], "barren"]),
            fill("landuse", "landuse", "#ece9e4",
                 filter: ["in", ["get", "kind"], ["literal", ["residential", "commercial", "industrial", "school", "hospital"]]] as [Any], opacity: 0.6),
        ]
        var layers = (ground + fills).map { scoped($0) }
        if hillshade {
            // Auf der Weltkarte wäre das Bild nur ein grauer Fleck, deshalb blendet es beim Herauszoomen aus.
            layers.append(["id": "hillshade", "type": "raster", "source": "hillshade", "minzoom": 8,
                           "paint": ["raster-opacity": ["interpolate", ["linear"], ["zoom"], 8, 0, 9.5, 1] as [Any],
                                     "raster-fade-duration": 0] as [String: Any]])
        }
        // Flüsse sind Linien: als Fläche gefüllt ergäben sie breite blaue Keile.
        layers.append(scoped(fill("water", "water", "#a7cbe8", filter: ["==", ["geometry-type"], "Polygon"] as [Any])))
        layers.append(scoped(line("rivers", source: "water", filter: ["==", ["geometry-type"], "LineString"] as [Any], color: "#a7cbe8",
                                  width: ["interpolate", ["linear"], ["zoom"], 8, 0.5, 11, 1, 16, 4] as [Any]), detail: true))
        layers.append(scoped(fill("buildings", "buildings", "#d6d2cc", minzoom: 14)))
        let details: [[String: Any]] = [
            line("roads-minor", filter: ["in", ["get", "kind"], ["literal", ["minor_road", "other", "path"]]],
                 color: "#ffffff", width: ["interpolate", ["linear"], ["zoom"], 12, 0.5, 16, 3], minzoom: 12),
            line("roads-major", filter: ["in", ["get", "kind"], ["literal", ["highway", "major_road"]]],
                 color: "#f7e7b5", width: ["interpolate", ["linear"], ["zoom"], 5, 0.5, 9, 1, 16, 6]),
            line("boundaries", source: "boundaries", filter: ["<=", ["get", "kind_detail"], 2],
                 color: "#9a8fb3", width: 1.2, dash: [3, 2]),
            [
                "id": "peaks", "type": "symbol", "source-layer": "pois", "minzoom": 11,
                "filter": ["==", ["get", "kind"], "peak"],
                "layout": [
                    "text-field": ["case", ["has", "elevation"],
                                   ["concat", "▲ ", ["get", "name"], "\n", ["to-string", ["round", ["get", "elevation"]]], " m"],
                                   ["concat", "▲ ", ["get", "name"]]],
                    "text-font": ["literal", ["NotoSansItalic"]], "text-size": 11,
                ] as [String: Any],
                "paint": ["text-color": "#4b4f57", "text-halo-color": "#ffffff", "text-halo-width": 1.2],
            ],
            [
                "id": "places", "type": "symbol", "source-layer": "places",
                "filter": ["in", ["get", "kind"], ["literal", ["locality", "neighbourhood", "macrohood"]]],
                "layout": ["text-field": ["coalesce", ["get", "name:de"], ["get", "name"]],
                           "text-font": ["literal", ["NotoSansMedium"]], "text-size": 13] as [String: Any],
                "paint": ["text-color": "#30343b", "text-halo-color": "#ffffff", "text-halo-width": 1.5],
            ],
            [
                "id": "countries", "type": "symbol", "source-layer": "places", "maxzoom": 7,
                "filter": ["in", ["get", "kind"], ["literal", ["country", "region"]]],
                "layout": ["text-field": ["coalesce", ["get", "name:de"], ["get", "name"]],
                           "text-font": ["literal", ["NotoSansMedium"]],
                           "text-size": ["match", ["get", "kind"], "country", 13, 10]] as [String: Any],
                "paint": ["text-color": "#5f6470", "text-halo-color": "#ffffff", "text-halo-width": 1.5],
            ],
        ]
        layers += details.map { layer -> [String: Any] in
            var l = scoped(layer, detail: true)
            // Nur das eigene Zoomende zählt, wenn die Ebene selbst eines hat (Länder).
            if let own = layer["maxzoom"] as? Double { l["maxzoom"] = min(own, l["maxzoom"] as? Double ?? own) }
            return l
        }
        return layers
    }

    /// Ebenen für die Online-Karte (OpenMapTiles-Schema), Farben wie offline.
    private static func onlineLayers(source: String) -> [[String: Any]] {
        func layer(_ id: String, _ type: String, _ sourceLayer: String, minzoom: Double = 6,
                   filter: Any? = nil, paint: [String: Any], layout: [String: Any]? = nil) -> [String: Any] {
            var l: [String: Any] = ["id": "online-\(id)", "type": type, "source": source,
                                    "source-layer": sourceLayer, "minzoom": minzoom, "paint": paint]
            if let filter { l["filter"] = filter }
            if let layout { l["layout"] = layout }
            return l
        }
        let name: [Any] = ["coalesce", ["get", "name:de"], ["get", "name"]]
        return [
            layer("wood", "fill", "landcover", filter: ["==", ["get", "class"], "wood"], paint: ["fill-color": "#c9dfc5"]),
            layer("grass", "fill", "landcover", filter: ["in", ["get", "class"], ["literal", ["grass", "farmland"]]],
                  paint: ["fill-color": "#dde9d4", "fill-opacity": 0.6]),
            layer("ice", "fill", "landcover", filter: ["==", ["get", "class"], "ice"], paint: ["fill-color": "#eef6fb"]),
            layer("rock", "fill", "landcover", filter: ["in", ["get", "class"], ["literal", ["rock", "sand"]]],
                  paint: ["fill-color": "#ebe8e3"]),
            layer("landuse", "fill", "landuse", minzoom: 10, paint: ["fill-color": "#ece9e4", "fill-opacity": 0.6]),
            layer("water", "fill", "water", paint: ["fill-color": "#a7cbe8"]),
            layer("waterway", "line", "waterway", minzoom: 10,
                  paint: ["line-color": "#a7cbe8", "line-width": ["interpolate", ["linear"], ["zoom"], 10, 0.5, 16, 3]]),
            layer("buildings", "fill", "building", minzoom: 14, paint: ["fill-color": "#d6d2cc"]),
            layer("roads-minor", "line", "transportation", minzoom: 12,
                  filter: ["in", ["get", "class"], ["literal", ["minor", "service", "track", "path", "tertiary"]]],
                  paint: ["line-color": "#ffffff", "line-width": ["interpolate", ["linear"], ["zoom"], 12, 0.5, 16, 3]],
                  layout: ["line-cap": "round", "line-join": "round"]),
            layer("roads-major", "line", "transportation",
                  filter: ["in", ["get", "class"], ["literal", ["motorway", "trunk", "primary", "secondary"]]],
                  paint: ["line-color": "#f7e7b5", "line-width": ["interpolate", ["linear"], ["zoom"], 6, 0.5, 9, 1, 16, 6]],
                  layout: ["line-cap": "round", "line-join": "round"]),
            layer("rail", "line", "transportation", minzoom: 9, filter: ["==", ["get", "class"], "rail"],
                  paint: ["line-color": "#b9b4ad", "line-width": 1, "line-dasharray": [3, 2]]),
            layer("boundaries", "line", "boundary", filter: ["<=", ["get", "admin_level"], 2],
                  paint: ["line-color": "#9a8fb3", "line-width": 1.2, "line-dasharray": [3, 2]]),
            layer("peaks", "symbol", "mountain_peak", minzoom: 11,
                  paint: ["text-color": "#4b4f57", "text-halo-color": "#ffffff", "text-halo-width": 1.2],
                  layout: ["text-field": ["case", ["has", "ele"],
                                          ["concat", "▲ ", ["get", "name"], "\n", ["to-string", ["get", "ele"]], " m"],
                                          ["concat", "▲ ", ["get", "name"]]],
                           "text-font": ["literal", ["NotoSansItalic"]], "text-size": 11]),
            layer("streets", "symbol", "transportation_name", minzoom: 14,
                  paint: ["text-color": "#5f6470", "text-halo-color": "#ffffff", "text-halo-width": 1.2],
                  layout: ["text-field": name, "symbol-placement": "line",
                           "text-font": ["literal", ["NotoSansRegular"]], "text-size": 11]),
            layer("places", "symbol", "place",
                  filter: ["in", ["get", "class"], ["literal", ["city", "town", "village", "hamlet", "suburb"]]],
                  paint: ["text-color": "#30343b", "text-halo-color": "#ffffff", "text-halo-width": 1.5],
                  layout: ["text-field": name, "text-font": ["literal", ["NotoSansMedium"]],
                           "text-size": ["match", ["get", "class"], "city", 15, "town", 13, 12]]),
        ]
    }

    private static func fill(_ id: String, _ layer: String, _ color: String, filter: Any? = nil,
                             opacity: Double = 1, minzoom: Double = 0) -> [String: Any] {
        var l: [String: Any] = ["id": id, "type": "fill", "source": "basemap", "source-layer": layer,
                                "minzoom": minzoom, "paint": ["fill-color": color, "fill-opacity": opacity]]
        if let filter { l["filter"] = filter }
        return l
    }

    private static func line(_ id: String, source: String = "roads", filter: Any, color: String, width: Any,
                             dash: [Double]? = nil, minzoom: Double = 0) -> [String: Any] {
        var paint: [String: Any] = ["line-color": color, "line-width": width]
        if let dash { paint["line-dasharray"] = dash }
        return ["id": id, "type": "line", "source": "basemap", "source-layer": source, "minzoom": minzoom,
                "filter": filter, "paint": paint, "layout": ["line-cap": "round", "line-join": "round"]]
    }
}
