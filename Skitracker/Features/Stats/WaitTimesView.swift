import Charts
import SwiftUI

/// Wartezeiten aus den eigenen Skitagen: je Uhrzeit und je Lift.
struct WaitTimesView: View {
    let waits: WaitTimes
    let resort: Resort

    var body: some View {
        List {
            Group {
                Section {
                    LabeledContent("Insgesamt angestanden", value: Format.duration(waits.total))
                    LabeledContent("Liftfahrten", value: "\(waits.liftRides)")
                    LabeledContent("Im Schnitt pro Fahrt", value: Format.duration(waits.total / Double(max(waits.liftRides, 1))))
                    if waits.byHour.count >= 2 {
                        let quiet = waits.quietestHours()
                        Label("Am ruhigsten: \(quiet.map { "\($0)–\($0 + 1) Uhr" }.joined(separator: ", "))",
                              systemImage: "lightbulb")
                            .font(.subheadline)
                    }
                }
                if !waits.byHour.isEmpty {
                    Section("Nach Uhrzeit (alle Lifte)") {
                        HourChart(byHour: waits.byHour)
                            .frame(height: 180)
                            .padding(.vertical, 6)
                            .accessibilityIdentifier("waits.chart")
                    }
                }
                Section {
                    ForEach(waits.lifts) { lift in
                        NavigationLink {
                            LiftWaitDetail(stats: lift, title: resort.title(forGroup: lift.key))
                        } label: {
                            HStack {
                                IconBadge(systemImage: "cablecar", tint: Theme.lift, size: 30)
                                VStack(alignment: .leading) {
                                    Text(resort.title(forGroup: lift.key)).lineLimit(1)
                                    Text("\(lift.count)× · längste \(Format.duration(lift.longest))")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text(Format.duration(lift.average)).monospacedDigit()
                                    .foregroundStyle(lift.average >= WaitTimes.busyThreshold ? Theme.lift : Theme.textPrimary)
                            }
                        }
                    }
                } header: {
                    Text("Je Lift (Durchschnitt)")
                } footer: {
                    Text("Aus deinen eigenen Skitagen: Anstehen vor dem Lift, erkannt am Stillstand an der Talstation. Live-Wartezeiten gibt es für Ischgl nicht öffentlich.")
                }
            }
            .themedRow()
        }
        .appScreen()
        .navigationTitle("Wartezeiten")
    }
}

private struct LiftWaitDetail: View {
    let stats: WaitTimes.LiftStats
    let title: String

    var body: some View {
        List {
            Group {
                Section {
                    LabeledContent("Durchschnitt", value: Format.duration(stats.average))
                    LabeledContent("Median", value: Format.duration(stats.median))
                    LabeledContent("Längste", value: Format.duration(stats.longest))
                    LabeledContent("Fahrten", value: "\(stats.count)")
                }
                if stats.byHour.count >= 2 {
                    Section("Nach Uhrzeit") {
                        HourChart(byHour: stats.byHour).frame(height: 160).padding(.vertical, 6)
                    }
                }
                Section("Alle Fahrten") {
                    ForEach(stats.samples.reversed(), id: \.date) { s in
                        LabeledContent(s.date.formatted(date: .abbreviated, time: .shortened),
                                       value: s.wait > 0 ? Format.duration(s.wait) : "direkt")
                    }
                }
            }
            .themedRow()
        }
        .appScreen()
        .navigationTitle(title)
    }
}

private struct HourChart: View {
    let byHour: [Int: TimeInterval]

    var body: some View {
        Chart(byHour.sorted { $0.key < $1.key }, id: \.key) { hour, wait in
            BarMark(x: .value("Uhrzeit", "\(hour)"), y: .value("Minuten", wait / 60))
                .foregroundStyle(wait >= WaitTimes.busyThreshold ? Theme.hotGradient : Theme.accentGradient)
                .cornerRadius(6)
        }
        .chartYAxisLabel("min")
        .chartXAxisLabel("Uhr")
    }
}
