import SwiftData
import SwiftUI

/// Verlauf: alle gespeicherten Skitage.
struct HistoryView: View {
    @Environment(AppEnvironment.self) private var environment
    @Query(filter: #Predicate<SkiDayRecord> { !$0.isActive },
           sort: \SkiDayRecord.startDate, order: .reverse)
    private var days: [SkiDayRecord]

    var body: some View {
        NavigationStack {
            Group {
                if days.isEmpty {
                    PlaceholderView(title: "Noch keine Skitage", systemImage: "calendar",
                                    message: "Starte unter „Heute“ deinen ersten Skitag.")
                } else {
                    List {
                        ForEach(days) { day in
                            NavigationLink(value: day.id) { DayRow(day: day) }
                        }
                        .onDelete(perform: delete)
                    }
                    .accessibilityIdentifier("history.list")
                }
            }
            .navigationTitle("Verlauf")
            .navigationDestination(for: UUID.self) { id in
                if let day = days.first(where: { $0.id == id }) { DayDetailView(day: day) }
            }
        }
    }

    private func delete(at offsets: IndexSet) {
        for index in offsets { try? environment.repository.delete(days[index]) }
    }
}

private struct DayRow: View {
    let day: SkiDayRecord

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(day.startDate.formatted(date: .complete, time: .omitted))
                .font(.headline)
            HStack(spacing: 12) {
                Label(Format.distance(day.distance), systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                Label(Format.altitude(day.descent), systemImage: "arrow.down.right")
                Label(Format.speed(day.maxSpeed), systemImage: "bolt")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }
}

/// Details eines Skitags. Karte, Abfahrten und Höhenprofil kommen in Phase 2–4.
struct DayDetailView: View {
    let day: SkiDayRecord

    var body: some View {
        List {
            Section("Überblick") {
                LabeledContent("Start", value: day.startDate.formatted(date: .omitted, time: .shortened))
                if let end = day.endDate {
                    LabeledContent("Ende", value: end.formatted(date: .omitted, time: .shortened))
                    LabeledContent("Dauer", value: Format.duration(end.timeIntervalSince(day.startDate)))
                }
                LabeledContent("In Bewegung", value: Format.duration(day.movingTime))
            }
            Section("Strecke & Tempo") {
                LabeledContent("Strecke", value: Format.distance(day.distance))
                LabeledContent("Höchstgeschwindigkeit", value: Format.speed(day.maxSpeed))
                LabeledContent("Ø in Bewegung", value: Format.speed(day.movingTime > 0 ? day.distance / day.movingTime : nil))
            }
            Section("Höhe") {
                LabeledContent("Höhenmeter bergab", value: Format.altitude(day.descent))
                LabeledContent("Höhenmeter bergauf", value: Format.altitude(day.ascent))
                LabeledContent("Höchster Punkt", value: Format.altitude(day.maxAltitude))
                LabeledContent("Tiefster Punkt", value: Format.altitude(day.minAltitude))
            }
            Section {
                LabeledContent("GPS-Punkte", value: "\(day.pointCount)")
            } footer: {
                Text("Abfahrten, Liftfahrten und Karte folgen in den nächsten Phasen.")
            }
        }
        .navigationTitle(day.startDate.formatted(date: .abbreviated, time: .omitted))
    }
}

#Preview {
    HistoryView()
        .environment(AppEnvironment.preview)
        .modelContainer(AppEnvironment.preview.modelContainer)
}
