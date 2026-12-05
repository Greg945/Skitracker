import Foundation

/// Baut den Offline-Kartenstil eines Skigebiets: Basiskarte und Gelände als PMTiles aus dem
/// App-Paket, Schriften aus „Application Support/MapAssets“. Kein Netzzugriff.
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

    /// Schreibt Glyphen und `style.json` (falls nötig) und gibt die Stil-URL zurück.
    static func prepare(resortID: String, bundle: Bundle = .main,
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
        guard let basemap = bundle.url(forResource: "\(resortID).basemap", withExtension: "pmtiles") else {
            throw StyleError.missing("\(resortID).basemap.pmtiles")
        }
        let terrain = bundle.url(forResource: "\(resortID).terrain", withExtension: "pmtiles")
        let style = makeStyle(basemap: basemap, terrain: terrain, glyphs: glyphDir)
        let data = try JSONSerialization.data(withJSONObject: style, options: [.sortedKeys, .withoutEscapingSlashes])
        let styleURL = directory.appending(path: "\(resortID).style.json")
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: styleURL, options: .atomic)
        return styleURL
    }

    static func makeStyle(basemap: URL, terrain: URL?, glyphs: URL) -> [String: Any] {
        var sources: [String: Any] = [
            "basemap": ["type": "vector", "url": "pmtiles://" + basemap.absoluteString,
                        "attribution": "© OpenStreetMap, Protomaps"],
        ]
        if let terrain {
            sources["terrain"] = ["type": "raster-dem", "url": "pmtiles://" + terrain.absoluteString,
                                  "encoding": "terrarium", "tileSize": 512, "attribution": "© Mapterhorn"]
        }
        var layers: [[String: Any]] = [
            ["id": "background", "type": "background", "paint": ["background-color": "#f2f4f3"]],
            fill("earth", "earth", "#f5f6f4"),
            fill("landcover-forest", "landcover", "#c9dfc5", filter: ["==", ["get", "kind"], "forest"]),
            fill("landcover-scrub", "landcover", "#dde9d4", filter: ["in", ["get", "kind"], ["literal", ["scrub", "grassland"]]]),
            fill("landcover-glacier", "landcover", "#eef6fb", filter: ["==", ["get", "kind"], "glacier"]),
            fill("landcover-barren", "landcover", "#ebe8e3", filter: ["==", ["get", "kind"], "barren"]),
            fill("landuse", "landuse", "#ece9e4", opacity: 0.6),
            fill("water", "water", "#a7cbe8"),
        ]
        if terrain != nil {
            layers.append(["id": "hillshade", "type": "hillshade", "source": "terrain",
                           "paint": ["hillshade-exaggeration": 0.55, "hillshade-shadow-color": "#5b6573",
                                     "hillshade-highlight-color": "#ffffff", "hillshade-accent-color": "#8a96a3"]])
        }
        layers += [
            fill("buildings", "buildings", "#d6d2cc", minzoom: 14),
            line("roads-minor", filter: ["in", ["get", "kind"], ["literal", ["minor_road", "other", "path"]]],
                 color: "#ffffff", width: ["interpolate", ["linear"], ["zoom"], 12, 0.5, 16, 3], minzoom: 12),
            line("roads-major", filter: ["in", ["get", "kind"], ["literal", ["highway", "major_road"]]],
                 color: "#f7e7b5", width: ["interpolate", ["linear"], ["zoom"], 9, 1, 16, 6]),
            line("boundaries", source: "boundaries", filter: ["<=", ["get", "kind_detail"], 2],
                 color: "#9a8fb3", width: 1.2, dash: [3, 2]),
            [
                "id": "peaks", "type": "symbol", "source": "basemap", "source-layer": "pois", "minzoom": 11,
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
                "id": "places", "type": "symbol", "source": "basemap", "source-layer": "places",
                "filter": ["in", ["get", "kind"], ["literal", ["locality", "neighbourhood", "macrohood"]]],
                "layout": ["text-field": ["coalesce", ["get", "name:de"], ["get", "name"]],
                           "text-font": ["literal", ["NotoSansMedium"]], "text-size": 13] as [String: Any],
                "paint": ["text-color": "#30343b", "text-halo-color": "#ffffff", "text-halo-width": 1.5],
            ],
        ]
        return [
            "version": 8,
            "name": "Skitracker offline",
            "glyphs": glyphs.absoluteString + "/{fontstack}/{range}.pbf",
            "sources": sources,
            "layers": layers,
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
