import SwiftData
import SwiftUI
import UIKit

/// Berg: das Skigebiet und was du dort schon kennst. Gezeichnete Landschaft mit dem Wetter oben,
/// darunter Pistenplan, Pisten-Sammlung, Wartezeiten und welche Pisten und Lifte du wie oft gefahren bist.
struct MountainView: View {
    enum ElementList: Hashable { case pistes, lifts }

    @Environment(AppEnvironment.self) private var environment
    @Query(filter: #Predicate<SkiDayRecord> { !$0.isActive && $0.trackingMode == "ski" }, sort: \SkiDayRecord.startDate, order: .reverse)
    private var days: [SkiDayRecord]
    @State private var totals: SeasonTotals?
    @State private var elementList: ElementList = .pistes

    var body: some View {
        NavigationStack {
            Group {
                if let resort = environment.defaultResort {
                    content(resort)
                } else {
                    PlaceholderView(title: "Keine Kartendaten", systemImage: "map",
                                    message: LocalizedStringKey(environment.resortError ?? "Das Skigebiets-Paket fehlt."))
                }
            }
            .toolbar { ToolbarItem(placement: .topBarTrailing) { SettingsButton() } }
            .navigationBarTitleDisplayMode(.inline)
            .task(id: days.map(\.id)) { totals = SeasonTotals.compute(days: days, environment: environment) }
        }
    }

    private func content(_ resort: Resort) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                hero(resort)
                VStack(alignment: .leading, spacing: Spacing.xl) {
                    PlanCard(resortID: resort.id)
                    if let totals { progressTiles(totals, resort) }
                    if environment.weather.isAvailable { WeatherCard() }
                    if let totals { elementLists(totals, resort) }
                }
                .padding(.horizontal, Spacing.l)
                .padding(.top, -Spacing.xxl)
                .padding(.bottom, Spacing.xxl)
            }
        }
        .ignoresSafeArea(edges: .top)
        .background(Theme.page)
        .accessibilityIdentifier("mountain.screen")
    }

    // MARK: Kopf

    private func hero(_ resort: Resort) -> some View {
        AlpineScene(showRun: true, peaksTrailing: true)
            .frame(height: 400)
            .overlay(alignment: .topLeading) {
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    Text(resort.manifest.name)
                        .appText(.title)
                        .foregroundStyle(Theme.textPrimary)
                        .frame(maxWidth: 220, alignment: .leading)
                    Text(subtitle(resort))
                        .font(.subheadline)
                        .foregroundStyle(Theme.textSecondary)
                        .frame(maxWidth: 200, alignment: .leading)
                    if let w = environment.weather.weather {
                        VStack(alignment: .leading, spacing: Spacing.s) {
                            FrostChip(text: "\(Int(w.valley.current.temperature.rounded()))° im Tal",
                                      systemImage: "thermometer.medium")
                            FrostChip(text: "\(Int(w.summit.current.temperature.rounded()))° am Berg",
                                      systemImage: "thermometer.snowflake")
                        }
                        .padding(.top, Spacing.s)
                    }
                }
                .padding(.horizontal, Spacing.l)
                .padding(.top, 104)
            }
    }

    private func subtitle(_ resort: Resort) -> String {
        let pistes = Set(resort.pistes.filter { !$0.isArea }.map(\.groupKey)).count
        let lifts = Set(resort.lifts.map(\.groupKey)).count
        return String(localized: "\(pistes) Pisten · \(lifts) Lifte · offline an Bord")
    }

    // MARK: Fortschritt

    private func progressTiles(_ t: SeasonTotals, _ resort: Resort) -> some View {
        HStack(alignment: .top, spacing: Spacing.m) {
            if let collection = t.collection {
                NavigationLink {
                    PisteCollectionView(collection: collection, records: t.records)
                } label: {
                    VStack(alignment: .leading, spacing: Spacing.m) {
                        ZStack {
                            ProgressRing(progress: collection.progress, lineWidth: 6)
                            Text("\(Int((collection.progress * 100).rounded())) %")
                                .font(.footnote.weight(.medium))
                                .monospacedDigit()
                                .foregroundStyle(Theme.textPrimary)
                        }
                        .frame(width: 56, height: 56)
                        VStack(alignment: .leading, spacing: Spacing.xxs) {
                            Text("Pisten-Sammlung").font(.subheadline.weight(.medium)).foregroundStyle(Theme.textPrimary)
                            Text("\(collection.drivenCount) von \(collection.items.count) Pisten")
                                .font(.caption).foregroundStyle(Theme.textSecondary)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 140, alignment: .topLeading)
                    .card(radius: Radius.l)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("stats.collection")
            }
            if t.waits.liftRides > 0 {
                NavigationLink {
                    WaitTimesView(waits: t.waits, resort: resort)
                } label: {
                    VStack(alignment: .leading, spacing: Spacing.m) {
                        Text(Format.duration(t.waits.total))
                            .appText(.metric)
                            .monospacedDigit()
                            .foregroundStyle(Theme.textPrimary)
                            .frame(height: 56, alignment: .bottomLeading)
                        VStack(alignment: .leading, spacing: Spacing.xxs) {
                            Text("Wartezeiten").font(.subheadline.weight(.medium)).foregroundStyle(Theme.textPrimary)
                            Text("an \(t.waits.liftRides) Liftfahrten angestanden")
                                .font(.caption).foregroundStyle(Theme.textSecondary)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 140, alignment: .topLeading)
                    .card(radius: Radius.l)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("stats.waits")
            }
        }
    }

    // MARK: Pisten und Lifte

    @ViewBuilder
    private func elementLists(_ t: SeasonTotals, _ resort: Resort) -> some View {
        if !t.records.pistes.isEmpty || !t.records.lifts.isEmpty {
            VStack(alignment: .leading, spacing: Spacing.m) {
                SectionTitle(title: "Deine Pisten und Lifte")
                GroupPicker(selection: $elementList,
                            options: [(.pistes, String(localized: "Pisten (\(t.records.pistes.count))")),
                                      (.lifts, String(localized: "Lifte (\(t.records.lifts.count))"))])
                VStack(spacing: 0) {
                    switch elementList {
                    case .pistes:
                        let rows = t.records.pistes.sorted { ($1.value.count, $0.key) < ($0.value.count, $1.key) }
                        ForEach(Array(rows.enumerated()), id: \.element.key) { i, row in
                            if i > 0 { Divider().overlay(Theme.stroke) }
                            ElementCountRow(title: resort.title(forGroup: row.key),
                                            color: resort.piste(forGroup: row.key)?.difficulty.mapColor ?? .gray,
                                            count: row.value.count)
                                .padding(.vertical, Spacing.s + 2)
                        }
                    case .lifts:
                        let rows = t.records.lifts.sorted { ($1.value, $0.key) < ($0.value, $1.key) }
                        ForEach(Array(rows.enumerated()), id: \.element.key) { i, row in
                            if i > 0 { Divider().overlay(Theme.stroke) }
                            ElementCountRow(title: resort.title(forGroup: row.key), color: Theme.lift,
                                            count: row.value, icon: "cablecar")
                                .padding(.vertical, Spacing.s + 2)
                        }
                    }
                }
                .padding(.horizontal, Spacing.l)
                .padding(.vertical, Spacing.xs)
                .background(Theme.surfaceRaised, in: RoundedRectangle(cornerRadius: Radius.l, style: .continuous))
            }
        }
    }
}

/// Vorschau des Pistenplans; führt zum zoombaren Plan mit Standort.
private struct PlanCard: View {
    let resortID: String
    @State private var thumbnail: UIImage?

    var body: some View {
        NavigationLink {
            PistePlanView(resortID: resortID)
                .navigationTitle("Pistenplan")
                .navigationBarTitleDisplayMode(.inline)
        } label: {
            VStack(alignment: .leading, spacing: Spacing.m) {
                Group {
                    if let thumbnail {
                        Image(uiImage: thumbnail)
                            .resizable()
                            .scaledToFill()
                    } else {
                        Theme.field
                    }
                }
                .frame(height: 176)
                .frame(maxWidth: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: Radius.l - Spacing.s, style: .continuous))
                HStack {
                    VStack(alignment: .leading, spacing: Spacing.xxs) {
                        Text("Pistenplan").font(.headline).foregroundStyle(Theme.textPrimary)
                        Text("Zoombar, mit deinem Standort und Blickrichtung")
                            .font(.caption).foregroundStyle(Theme.textSecondary)
                    }
                    Spacer()
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(Theme.onInk)
                        .frame(width: 40, height: 40)
                        .background(Circle().fill(Theme.ink))
                }
                .padding(.horizontal, Spacing.xs)
            }
            .card(padding: Spacing.s, radius: Radius.l)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("mountain.plan")
        .task(id: resortID) {
            guard thumbnail == nil,
                  let url = Bundle.main.url(forResource: "\(resortID).pistenplan", withExtension: "jpg"),
                  let image = UIImage(contentsOfFile: url.path) else { return }
            let width: CGFloat = 900
            let size = CGSize(width: width, height: width * image.size.height / max(image.size.width, 1))
            thumbnail = await image.byPreparingThumbnail(ofSize: size)
        }
    }
}

#Preview {
    MountainView()
        .environment(AppEnvironment.preview)
        .modelContainer(AppEnvironment.preview.modelContainer)
}
