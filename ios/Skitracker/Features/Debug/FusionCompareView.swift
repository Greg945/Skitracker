import SwiftUI

/// Entwickler: Variante A (Apple-Lage) gegen B (Gyroskop) an echten Abfahrten vergleichen
/// (FUSION_PLAN 10, Nacharbeit 3). Beide werden neu gerechnet und nicht gespeichert.
struct FusionCompareView: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var days: [SkiDayRecord] = []

    var body: some View {
        List {
            Group {
                if days.isEmpty {
                    Text("Noch keine Abfahrt mit Bewegungs-Rohdaten. Dafür mit dem Profil „Technik“ oder „Maximal“ aufzeichnen.")
                        .foregroundStyle(Theme.textSecondary)
                        .accessibilityIdentifier("fusionCompare.empty")
                }
                ForEach(days) { day in
                    Section(day.startDate.formatted(date: .abbreviated, time: .shortened)) {
                        let runs = environment.repository.segments(of: day).filter { $0.kind == .run }
                        ForEach(Array(runs.enumerated()), id: \.element.start) { index, segment in
                            NavigationLink {
                                FusionCompareDetail(day: day, segment: segment)
                            } label: {
                                LabeledContent(segment.start.formatted(date: .omitted, time: .shortened),
                                               value: Format.duration(segment.end.timeIntervalSince(segment.start)))
                            }
                            .accessibilityIdentifier("fusionCompare.run.\(index)")
                        }
                    }
                }
            }
            .themedRow()
        }
        .appScreen()
        .navigationTitle("Fusion A/B")
        .task {
            let all = (try? environment.repository.allDays()) ?? []
            days = Array(all.filter { !$0.isActive && environment.fusion.hasRawData(for: $0) }.prefix(20))
        }
    }
}

/// Eine Abfahrt mit beiden Varianten: Unterschied in Metern und Grad, beide als CSV.
struct FusionCompareDetail: View {
    @Environment(AppEnvironment.self) private var environment
    let day: SkiDayRecord
    let segment: Segment
    @State private var result: (apple: FusedRun, gyro: FusedRun)?
    @State private var comparison: FusionComparison?
    @State private var exports: [URL] = []
    @State private var finished = false

    var body: some View {
        List {
            Group {
                if let comparison, let result {
                    Section {
                        StatGroup(title: "Bahn", systemImage: "point.topleft.down.to.point.bottomright.curvepath") {
                            StatCell(title: "Abstand Median", value: meters(comparison.horizontalMedian))
                            StatCell(title: "Abstand max.", value: meters(comparison.horizontalMax))
                            StatCell(title: "Höhe max.", value: meters(comparison.verticalMax))
                            StatCell(title: "Tempo RMS", value: comparison.speedRMS.formatted(.number.precision(.fractionLength(2))) + " m/s")
                        }
                        .accessibilityElement(children: .contain)
                        .accessibilityIdentifier("fusionCompare.result")
                        StatGroup(title: "Lage", systemImage: "angle") {
                            StatCell(title: "Neigung Median", value: degrees(comparison.tiltMedian))
                            StatCell(title: "Neigung max.", value: degrees(comparison.tiltMax))
                            StatCell(title: "Gier Median", value: degrees(comparison.yawMedian))
                            StatCell(title: "Gier max.", value: degrees(comparison.yawMax))
                        }
                        StatGroup(title: "Qualität A | B", systemImage: "checkmark.seal") {
                            StatCell(title: "GPS abgelehnt", value: "\(result.apple.quality.gpsRejected) | \(result.gyro.quality.gpsRejected)")
                            StatCell(title: "Notausgänge", value: "\(result.apple.quality.gateEscapes ?? 0) | \(result.gyro.quality.gateEscapes ?? 0)")
                            StatCell(title: "Genauigkeit",
                                     value: meters(result.apple.quality.medianHorizontalSigma) + " | " + meters(result.gyro.quality.medianHorizontalSigma),
                                     detail: "Median, 1 σ")
                        }
                    } header: {
                        Text("Unterschied A − B")
                    } footer: {
                        Text("\(comparison.count) Messungen zur selben Zeit verglichen. A nimmt die Drehung aus Apples Lage, B integriert das Gyroskop selbst. Welche näher an der Wirklichkeit liegt, zeigt erst ein Vergleich mit einer bekannten Strecke oder einem Video.")
                    }
                    Section("Export") {
                        ForEach(exports, id: \.self) { url in
                            ShareLink(item: url) {
                                Label(url.lastPathComponent, systemImage: "square.and.arrow.up")
                            }
                        }
                    }
                } else if finished {
                    Text(environment.fusion.lastMessage ?? String(localized: "Fusion nicht möglich"))
                        .foregroundStyle(Theme.warning)
                } else {
                    HStack {
                        Text("Rechnet A und B …")
                        Spacer()
                        ProgressView()
                    }
                }
            }
            .themedRow()
        }
        .appScreen()
        .navigationTitle(segment.start.formatted(date: .omitted, time: .shortened))
        .task {
            result = await environment.fusion.compareVariants(segment: segment, in: day)
            if let result {
                comparison = FusionComparison(result.apple, result.gyro)
                exports = makeExports(result)
            }
            finished = true
        }
    }

    private func meters(_ v: Double) -> String { v.formatted(.number.precision(.fractionLength(1))) + " m" }
    private func degrees(_ v: Double) -> String { v.formatted(.number.precision(.fractionLength(1))) + "°" }

    private func makeExports(_ r: (apple: FusedRun, gyro: FusedRun)) -> [URL] {
        let name = "Abfahrt_" + segment.start.formatted(.iso8601.year().month().day().time(includingFractionalSeconds: false))
            .replacingOccurrences(of: ":", with: "-")
        return [("A_Apple", r.apple), ("B_Gyro", r.gyro)].compactMap { suffix, run in
            let url = FileManager.default.temporaryDirectory.appending(path: "\(name)_\(suffix).csv")
            return (try? FusedRunCSVExporter().export(run, name: name).write(to: url)) != nil ? url : nil
        }
    }
}

#Preview {
    NavigationStack { FusionCompareView() }
        .environment(AppEnvironment.preview)
}
