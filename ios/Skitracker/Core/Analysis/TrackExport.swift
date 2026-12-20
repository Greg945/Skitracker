import Foundation

/// Export einer Bahn als Datei (PLAN 6.3 „Export-Format“: neuer `TrackExporter`).
/// Zuerst für die fusionierte Abfahrt, damit sie sich am PC mit der Python-Pipeline vergleichen lässt.
nonisolated protocol TrackExporter: Sendable {
    var fileExtension: String { get }
    var title: String { get }
    func export(_ run: FusedRun, name: String) -> Data
}

/// CSV mit allen Werten je Messung (25 Hz), Spalten wie `trajectory.csv` der Python-Pipeline.
nonisolated struct FusedRunCSVExporter: TrackExporter {
    var fileExtension: String { "csv" }
    var title: String { "CSV" }

    func export(_ run: FusedRun, name: String) -> Data {
        var lines = ["t,time,E,N,U,lat,lon,alt,vE,vN,vU,speed_kmh,speed_body_kmh,roll_deg,pitch_deg,yaw_deg,qx,qy,qz,qw,sig_E,sig_N,sig_U,f_lat,f_up"]
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        for s in run.samples {
            let c = run.coordinate(of: s)
            let e = SO3.euler(SO3.matrix(s.attitude))
            let speed = (s.vEast * s.vEast + s.vNorth * s.vNorth + s.vUp * s.vUp).squareRoot() * 3.6
            let values: [String] = [
                f(s.t, 3), iso.string(from: run.date(of: s)), f(s.east, 3), f(s.north, 3), f(s.up, 3),
                f(c.latitude, 8), f(c.longitude, 8), f(c.altitude, 2),
                f(s.vEast, 3), f(s.vNorth, 3), f(s.vUp, 3), f(speed, 2), f(s.bodySpeed * 3.6, 2),
                f(e.roll * 180 / .pi, 2), f(e.pitch * 180 / .pi, 2), f(e.yaw * 180 / .pi, 2),
                f(s.attitude.x, 5), f(s.attitude.y, 5), f(s.attitude.z, 5), f(s.attitude.w, 5),
                f(s.sigmaEast, 2), f(s.sigmaNorth, 2), f(s.sigmaUp, 2),
                s.imuForceLateral.map { f($0, 3) } ?? "", s.imuForceUp.map { f($0, 3) } ?? "",
            ]
            lines.append(values.joined(separator: ","))
        }
        return Data((lines.joined(separator: "\n") + "\n").utf8)
    }

    private func f(_ v: Double, _ digits: Int) -> String {
        String(format: "%.\(digits)f", locale: Locale(identifier: "en_US_POSIX"), v)
    }
}

/// GPX 1.1 mit allen Punkten der fusionierten Bahn (Höhe, Zeit, Tempo als Erweiterung).
nonisolated struct FusedRunGPXExporter: TrackExporter {
    var fileExtension: String { "gpx" }
    var title: String { "GPX" }

    func export(_ run: FusedRun, name: String) -> Data {
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        var out = """
        <?xml version="1.0" encoding="UTF-8"?>
        <gpx version="1.1" creator="Skitracker" xmlns="http://www.topografix.com/GPX/1/1">
        <trk><name>\(escape(name))</name><trkseg>

        """
        for s in run.samples {
            let c = run.coordinate(of: s)
            out += String(format: "<trkpt lat=\"%.8f\" lon=\"%.8f\"><ele>%.2f</ele>", locale: Locale(identifier: "en_US_POSIX"),
                          c.latitude, c.longitude, c.altitude)
            out += "<time>\(iso.string(from: run.date(of: s)))</time>"
            out += String(format: "<extensions><speed>%.3f</speed></extensions></trkpt>\n",
                          locale: Locale(identifier: "en_US_POSIX"), s.horizontalSpeed)
        }
        out += "</trkseg></trk>\n</gpx>\n"
        return Data(out.utf8)
    }

    private func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }
}
