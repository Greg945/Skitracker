import Charts
import SwiftUI

/// Ein Sensor im Labor, wie bei phyphox: aktuelle Werte, Live-Kurven je Kanal, Statistik,
/// Start/Pause, Zurücksetzen und Export als CSV.
struct SensorLabDetailView: View {
    let sensor: LabSensor
    @State private var model: SensorLabModel

    init(sensor: LabSensor) {
        self.sensor = sensor
        _model = State(initialValue: SensorLabModel(sensor: sensor))
    }

    var body: some View {
        let frame = model.frame
        ScrollView {
            VStack(spacing: Spacing.l) {
                infoCard
                controls
                if sensor.combinedChart {
                    CombinedChannelCard(channels: sensor.channels, frame: frame)
                } else {
                    ForEach(Array(sensor.channels.enumerated()), id: \.offset) { index, channel in
                        if channel.charted {
                            ChannelCard(channel: channel, index: index, frame: frame)
                        }
                    }
                }
                textChannels(frame)
                summary(frame)
            }
            .padding(Spacing.l)
        }
        .appScreen()
        .navigationTitle(sensor.title)
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("lab.detail")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if !model.isRunning, model.hasData {
                    ShareLink(item: model.export, preview: SharePreview(model.export.fileName)) {
                        Label("CSV teilen", systemImage: "square.and.arrow.up")
                    }
                    .accessibilityIdentifier("lab.export")
                }
            }
        }
        .onAppear { model.start() }
        .onDisappear { model.pause() }
    }

    private var infoCard: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            HStack(spacing: Spacing.m) {
                IconBadge(systemImage: sensor.systemImage, tint: Theme.accent, size: 36)
                Text(sensor.summary).font(.subheadline).foregroundStyle(Theme.textPrimary)
            }
            Text(sensor.usage).font(.footnote).foregroundStyle(Theme.textSecondary)
            if model.isSimulated {
                Label("Simulator: künstliche Werte", systemImage: "wand.and.rays")
                    .font(.footnote.weight(.semibold)).foregroundStyle(Theme.warning)
            }
            if let error = model.errorMessage {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote.weight(.semibold)).foregroundStyle(Theme.danger)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private var controls: some View {
        @Bindable var model = model
        return VStack(spacing: Spacing.m) {
            HStack(spacing: Spacing.m) {
                Button {
                    model.toggle()
                } label: {
                    Label(model.isRunning ? "Pause" : "Start", systemImage: model.isRunning ? "pause.fill" : "play.fill")
                }
                .buttonStyle(GlowButtonStyle())
                .accessibilityIdentifier("lab.toggle")
                Button(role: .destructive) {
                    model.reset()
                } label: {
                    Label("Leeren", systemImage: "trash")
                }
                .buttonStyle(GhostButtonStyle(tint: Theme.danger))
                .accessibilityIdentifier("lab.reset")
            }
            if sensor.supportsRate {
                Picker("Rate", selection: $model.rate) {
                    ForEach(LabSensor.rates, id: \.self) { Text("\(Int($0)) Hz").tag($0) }
                }
                .pickerStyle(.segmented)
            }
            Picker("Zeitraum", selection: $model.window) {
                ForEach(SensorLabModel.windows, id: \.self) { Text("\(Int($0)) s").tag($0) }
            }
            .pickerStyle(.segmented)
        }
    }

    @ViewBuilder
    private func textChannels(_ frame: SensorLabModel.Frame) -> some View {
        let plain = sensor.channels.enumerated().filter { !$0.element.charted }
        if !plain.isEmpty {
            StatGrid {
                ForEach(plain, id: \.offset) { index, channel in
                    StatCell(title: LocalizedStringKey(channel.name),
                             value: LabFormat.value(frame.latest[safe: index], channel))
                }
            }
            .card(padding: Spacing.m)
        }
    }

    private func summary(_ frame: SensorLabModel.Frame) -> some View {
        StatGrid(columns: 3) {
            StatCell(title: "Messungen", value: "\(frame.count)")
                .accessibilityIdentifier("lab.count")
            StatCell(title: "Dauer", value: Format.duration(frame.duration))
            StatCell(title: "Rate", value: frame.rate.map { $0.formatted(.number.precision(.fractionLength(1))) + " Hz" } ?? "–")
        }
        .card(padding: Spacing.m)
    }
}

/// Karte eines Kanals: aktueller Wert, Kurve, Min/Ø/Max.
private struct ChannelCard: View {
    let channel: LabChannel
    let index: Int
    let frame: SensorLabModel.Frame

    var body: some View {
        let color = Theme.channel(index)
        let stats = frame.stats[safe: index] ?? ChannelStats()
        VStack(alignment: .leading, spacing: Spacing.s) {
            HStack(alignment: .firstTextBaseline) {
                Circle().fill(color).frame(width: 8, height: 8)
                Text(channel.name).appText(.eyebrow).foregroundStyle(Theme.textSecondary)
                Spacer()
                Text(LabFormat.value(frame.latest[safe: index], channel))
                    .appText(.metric)
                    .monospacedDigit()
                    .foregroundStyle(Theme.textPrimary)
                    .accessibilityIdentifier("lab.value.\(index)")
            }
            LabChart(series: [(channel.name, color, frame.curves[safe: index] ?? [])], xRange: frame.xRange)
                .frame(height: 110)
            HStack {
                LabStat(title: "Min", value: LabFormat.value(stats.range?.0, channel))
                LabStat(title: "Ø", value: LabFormat.value(stats.mean, channel))
                LabStat(title: "Max", value: LabFormat.value(stats.range?.1, channel))
            }
        }
        .card(padding: Spacing.m)
    }
}

/// Alle Kanäle in einem Diagramm (z. B. Höhen-Vergleich).
private struct CombinedChannelCard: View {
    let channels: [LabChannel]
    let frame: SensorLabModel.Frame

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            StatGrid(columns: channels.count) {
                ForEach(Array(channels.enumerated()), id: \.offset) { index, channel in
                    StatCell(title: LocalizedStringKey(channel.name),
                             value: LabFormat.value(frame.latest[safe: index], channel),
                             systemImage: "circle.fill", tint: Theme.channel(index))
                        .accessibilityIdentifier("lab.value.\(index)")
                }
            }
            LabChart(series: channels.indices.map { (channels[$0].name, Theme.channel($0), frame.curves[safe: $0] ?? []) },
                     xRange: frame.xRange)
                .frame(height: 220)
            Text("Spanne je Quelle: " + channels.indices.map { i in
                let s = frame.stats[safe: i]
                guard let r = s?.range else { return "\(channels[i].name) –" }
                return "\(channels[i].name) \(LabFormat.number(r.1 - r.0, digits: 1)) m"
            }.joined(separator: " · "))
            .font(.footnote).foregroundStyle(Theme.textSecondary)
        }
        .card(padding: Spacing.m)
    }
}

/// Liniendiagramm ohne Animation (wird bis zu 10× pro Sekunde neu gezeichnet).
private struct LabChart: View {
    let series: [(name: String, color: Color, points: [ChartPoint])]
    let xRange: ClosedRange<Double>

    var body: some View {
        Chart {
            ForEach(series, id: \.name) { s in
                ForEach(s.points, id: \.t) { p in
                    LineMark(x: .value("Zeit", p.t), y: .value(s.name, p.v), series: .value("Kanal", s.name))
                        .foregroundStyle(s.color)
                        .lineStyle(StrokeStyle(lineWidth: 1.5))
                        .interpolationMethod(.linear)
                }
            }
        }
        .chartXScale(domain: xRange)
        .chartYScale(domain: .automatic(includesZero: false))
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { value in
                AxisGridLine().foregroundStyle(Theme.stroke)
                AxisValueLabel {
                    if let t = value.as(Double.self) { Text("\(Int(t.rounded())) s") }
                }
                .foregroundStyle(Theme.textTertiary)
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) {
                AxisGridLine().foregroundStyle(Theme.stroke)
                AxisValueLabel().foregroundStyle(Theme.textTertiary)
            }
        }
        .chartLegend(.hidden)
        .transaction { $0.animation = nil }
        .accessibilityHidden(true)
    }
}

private struct LabStat: View {
    let title: LocalizedStringKey
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xxs) {
            Text(title).appText(.eyebrow).foregroundStyle(Theme.textTertiary)
            Text(value).font(.footnote.weight(.semibold)).monospacedDigit().foregroundStyle(Theme.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

enum LabFormat {
    static func value(_ v: Double?, _ channel: LabChannel) -> String {
        guard let v, v.isFinite else { return "–" }
        return number(v, digits: channel.digits) + " " + channel.unit
    }

    static func number(_ v: Double, digits: Int) -> String {
        v.formatted(.number.precision(.fractionLength(digits)).grouping(.never))
    }
}

extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}

#Preview {
    NavigationStack { SensorLabDetailView(sensor: .acceleration) }
        .environment(AppEnvironment.preview)
        .preferredColorScheme(.dark)
}
