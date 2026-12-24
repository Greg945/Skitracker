import Foundation

/// Export eines ganzen Skitags für die eigene Auswertung (Excel, Python, GPX-Programme).
nonisolated enum DayExport: String, CaseIterable, Identifiable, Sendable {
    case points, segments, gpx

    var id: String { rawValue }
    var title: String {
        switch self {
        case .points: "Trackpunkte (CSV)"
        case .segments: "Abschnitte (CSV)"
        case .gpx: "Track (GPX)"
        }
    }

    func fileName(for date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        let day = f.string(from: date)
        return switch self {
        case .points: "Skitag_\(day)_Punkte.csv"
        case .segments: "Skitag_\(day)_Abschnitte.csv"
        case .gpx: "Skitag_\(day).gpx"
        }
    }

    func data(points: [TrackPoint], segments: [Segment]) -> Data {
        switch self {
        case .points: Self.pointsCSV(points, segments)
        case .segments: Self.segmentsCSV(segments)
        case .gpx: Self.gpxFile(points, segments)
        }
    }

    private static func pointsCSV(_ points: [TrackPoint], _ segments: [Segment]) -> Data {
        var kinds = [(segment: Int, kind: String, key: String)](repeating: (0, "", ""), count: points.count)
        for (n, s) in segments.enumerated() where s.endIndex < points.count {
            for i in s.startIndex...s.endIndex { kinds[i] = (n + 1, s.kind.rawValue, "") }
            for m in s.matches ?? [] {
                for i in max(m.startIndex, s.startIndex)...max(min(m.endIndex, s.endIndex), max(m.startIndex, s.startIndex)) { kinds[i].key = m.key ?? "" }
            }
        }
        let time = isoFormatter
        var out = "time,lat,lon,alt_m,speed_kmh,h_acc_m,alt_source,gps_alt_m,v_acc_m,lean_deg,radius_m,max_g,airtime_s,yaw_rate_rad_s,segment,kind,element\n"
        for (i, p) in points.enumerated() {
            let m = p.motion
            let fields: [String] = [
                time.string(from: p.timestamp), f(p.coordinate.latitude, 7), f(p.coordinate.longitude, 7), f(p.altitude, 1),
                f(p.speed * 3.6, 2), f(p.horizontalAccuracy, 1), p.altitudeSource?.rawText ?? "", f(p.gpsAltitude, 1), f(p.gpsVerticalAccuracy, 1),
                f(m?.lean, 1), f(m?.radius, 1), f(m?.maxG, 2), f(m?.airtime, 2), f(m?.yawRate, 3),
                kinds[i].segment > 0 ? "\(kinds[i].segment)" : "", kinds[i].kind, kinds[i].key,
            ]
            out += fields.joined(separator: ",") + "\n"
        }
        return Data(out.utf8)
    }

    private static func segmentsCSV(_ segments: [Segment]) -> Data {
        let time = isoFormatter
        var out = "segment,kind,start,end,duration_s,distance_m,ascent_m,descent_m,max_speed_kmh,avg_speed_kmh,start_alt_m,end_alt_m,points,elements\n"
        for (n, s) in segments.enumerated() {
            let fields: [String] = [
                "\(n + 1)", s.kind.rawValue, time.string(from: s.start), time.string(from: s.end), f(s.duration, 0), f(s.distance, 0),
                f(s.ascent, 1), f(s.descent, 1), f(s.maxSpeed * 3.6, 1), f(s.averageSpeed * 3.6, 1), f(s.startAltitude, 1), f(s.endAltitude, 1),
                "\(s.pointCount)", (s.matches ?? []).map { $0.key ?? "-" }.joined(separator: ";"),
            ]
            out += fields.joined(separator: ",") + "\n"
        }
        return Data(out.utf8)
    }

    /// Eine Spur je Abfahrt bzw. Liftfahrt, damit andere Programme sie einzeln zeigen.
    private static func gpxFile(_ points: [TrackPoint], _ segments: [Segment]) -> Data {
        let time = isoFormatter
        var out = """
        <?xml version="1.0" encoding="UTF-8"?>
        <gpx version="1.1" creator="Skitracker" xmlns="http://www.topografix.com/GPX/1/1">

        """
        for (n, s) in segments.enumerated() where s.endIndex < points.count {
            out += "<trk><name>\(n + 1) \(s.kind.rawValue)</name><type>\(s.kind.rawValue)</type><trkseg>\n"
            for p in points[s.startIndex...s.endIndex] {
                out += "<trkpt lat=\"\(f(p.coordinate.latitude, 7))\" lon=\"\(f(p.coordinate.longitude, 7))\"><ele>\(f(p.altitude, 1))</ele>"
                    + "<time>\(time.string(from: p.timestamp))</time></trkpt>\n"
            }
            out += "</trkseg></trk>\n"
        }
        return Data((out + "</gpx>\n").utf8)
    }

    private static var isoFormatter: ISO8601DateFormatter {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }

    private static func f(_ value: Double?, _ digits: Int) -> String {
        guard let value, value.isFinite else { return "" }
        return String(format: "%.\(digits)f", locale: Locale(identifier: "en_US_POSIX"), value)
    }
}

private extension AltitudeSource {
    nonisolated var rawText: String {
        switch self {
        case .barometer: "barometer"
        case .gps: "gps"
        }
    }
}
