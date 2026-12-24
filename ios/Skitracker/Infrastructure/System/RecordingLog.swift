import Foundation
import MetricKit
import Observation

/// Ereignis-Protokoll in „Dokumente/Protokolle“, eine Textdatei pro Tag: was die Aufzeichnung wann entschieden hat
/// (GPS-Raten, Höhenquelle, Lücken, Neustarts, Akku). Nur lokal, ohne Positionen.
///
/// Eine Zeile pro Ereignis: `14:05:12.345 [GPS] …`. Alles Regelmäßige kommt höchstens alle paar Minuten, eine Datei bleibt
/// so auch an langen Tagen unter etwa 200 KB.
@Observable
final class RecordingLog {
    enum Tag: String, CaseIterable, Identifiable {
        case app = "APP", day = "TAG", gps = "GPS", power = "AKKU", altitude = "HOEHE", safety = "STURZ", system = "IOS"
        var id: String { rawValue }
    }

    struct File: Identifiable, Hashable {
        var url: URL
        var size: Int
        var id: URL { url }
        var name: String { url.deletingPathExtension().lastPathComponent }
    }

    struct Line: Identifiable, Hashable {
        var id: Int
        var time: String
        var tag: String
        var text: String
    }

    /// Zählt hoch, wenn etwas dazukam (für offene Ansichten).
    private(set) var revision = 0
    @ObservationIgnored let directory: URL?
    @ObservationIgnored private var handle: FileHandle?
    @ObservationIgnored private var openDay = ""
    /// So viele Tage bleiben die Dateien liegen.
    static let keepDays = 60

    @ObservationIgnored private let dayFormat: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"; return f
    }()
    @ObservationIgnored private let timeFormat: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "HH:mm:ss.SSS"; return f
    }()

    /// `directory` nil = nichts schreiben (Tests, Vorschau).
    init(directory: URL?) {
        self.directory = directory
        guard let directory else { return }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let limit = Date.now.addingTimeInterval(-Double(Self.keepDays) * 86_400)
        for file in files() where (dayFormat.date(from: file.name) ?? .now) < limit { try? FileManager.default.removeItem(at: file.url) }
        // Berichte von iOS (`SystemReports`) liegen daneben und würden sich sonst über die Winter ansammeln.
        let urls = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        for url in urls where Self.reportDate(url).map({ $0 < limit }) ?? false { try? FileManager.default.removeItem(at: url) }
    }

    /// Datum eines Berichts aus dem Dateinamen („Messwerte_<Sekunden seit 1970>_0.json“), nil bei allen anderen Dateien.
    nonisolated static func reportDate(_ url: URL) -> Date? {
        let parts = url.deletingPathExtension().lastPathComponent.split(separator: "_")
        guard url.pathExtension == "json", parts.count == 3, ["Messwerte", "Diagnose"].contains(parts[0]),
              let seconds = TimeInterval(parts[1]) else { return nil }
        return Date(timeIntervalSince1970: seconds)
    }

    func add(_ tag: Tag, _ text: String, at date: Date = .now) {
        guard let directory else { return }
        let day = dayFormat.string(from: date)
        if day != openDay || handle == nil {
            try? handle?.close()
            let url = directory.appending(path: day + ".log")
            // Lesbar auch bei gesperrtem iPhone: Die Aufzeichnung läuft in der Tasche weiter.
            if !FileManager.default.fileExists(atPath: url.path) {
                FileManager.default.createFile(atPath: url.path, contents: nil,
                                               attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
            }
            handle = try? FileHandle(forWritingTo: url)
            _ = try? handle?.seekToEnd()
            openDay = day
        }
        let line = "\(timeFormat.string(from: date)) [\(tag.rawValue)] \(text.replacingOccurrences(of: "\n", with: " "))\n"
        try? handle?.write(contentsOf: Data(line.utf8))
        revision += 1
    }

    func files() -> [File] {
        guard let directory else { return [] }
        let urls = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        return urls.filter { $0.pathExtension == "log" }
            .map { File(url: $0, size: (try? $0.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
            .sorted { $0.name > $1.name }
    }

    func file(for date: Date) -> File? { files().first { $0.name == dayFormat.string(from: date) } }

    nonisolated static func lines(of url: URL) -> [Line] {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return text.split(separator: "\n").enumerated().map { i, raw in
            let parts = raw.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true)
            guard parts.count == 3, parts[1].hasPrefix("["), parts[1].hasSuffix("]") else { return Line(id: i, time: "", tag: "", text: String(raw)) }
            return Line(id: i, time: String(parts[0]), tag: String(parts[1].dropFirst().dropLast()), text: String(parts[2]))
        }
    }
}

/// Holt die Berichte von iOS ab (MetricKit, etwa einmal am Tag): Abstürze, Hänger und warum die App im Hintergrund beendet
/// wurde. Die vollständigen Berichte liegen als JSON neben dem Protokoll.
/// DEVICE-VERIFY: Ob iOS sie auch bei selbst signierten Apps liefert.
final class SystemReports: NSObject, MXMetricManagerSubscriber {
    private let log: RecordingLog

    init(log: RecordingLog) {
        self.log = log
        super.init()
        MXMetricManager.shared.add(self)
    }

    nonisolated func didReceive(_ payloads: [MXMetricPayload]) {
        let reports = payloads.map { p -> (text: String, json: Data) in
            var parts = ["Bericht \(p.timeStampBegin.formatted(date: .numeric, time: .shortened)) bis \(p.timeStampEnd.formatted(date: .numeric, time: .shortened))"]
            if let b = p.applicationExitMetrics?.backgroundExitData {
                parts.append("im Hintergrund beendet: Speicherdruck \(b.cumulativeMemoryPressureExitCount), Speicherlimit \(b.cumulativeMemoryResourceLimitExitCount), CPU-Limit \(b.cumulativeCPUResourceLimitExitCount), Watchdog \(b.cumulativeAppWatchdogExitCount), Absturz \(b.cumulativeAbnormalExitCount + b.cumulativeBadAccessExitCount + b.cumulativeIllegalInstructionExitCount), normal \(b.cumulativeNormalAppExitCount)")
            }
            return (parts.joined(separator: "; "), p.jsonRepresentation())
        }
        Task { @MainActor in self.save(reports, prefix: "Messwerte") }
    }

    nonisolated func didReceive(_ payloads: [MXDiagnosticPayload]) {
        let reports = payloads.map { p in
            (text: "Diagnose: \(p.crashDiagnostics?.count ?? 0) Abstürze, \(p.hangDiagnostics?.count ?? 0) Hänger, \(p.cpuExceptionDiagnostics?.count ?? 0) CPU-Überlastungen",
             json: p.jsonRepresentation())
        }
        Task { @MainActor in self.save(reports, prefix: "Diagnose") }
    }

    private func save(_ reports: [(text: String, json: Data)], prefix: String) {
        for (i, r) in reports.enumerated() {
            log.add(.system, r.text)
            let name = "\(prefix)_\(Int(Date.now.timeIntervalSince1970))_\(i).json"
            if let url = log.directory?.appending(path: name) { try? r.json.write(to: url, options: .atomic) }
        }
    }
}
