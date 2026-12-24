import SwiftUI

/// Der Pisten-Fortschritt als Karte: die gefahrenen oder die fehlenden Pisten in ihrer Farbe, alle anderen blass.
struct CollectionMapView: View {
    let resort: Resort
    let collection: PisteCollection
    @State private var showsMissing = false
    @State private var selection: MapSelection?
    @State private var highlight: MapHighlight?
    @State private var marker: GeoPoint?
    /// Einmal je Umschalten gebaut, nicht bei jedem Zeichnen.
    @State private var faded: [[GeoPoint]] = []

    var body: some View {
        let missing = collection.items.count - collection.drivenCount
        ZStack(alignment: .bottom) {
            ResortMap(resort: resort, coveredBottom: 0.2, marker: marker, overlays: MapOverlays(faded: faded, highlight: highlight)) { selection = $0 }
            VStack(spacing: Spacing.s) {
                GroupPicker(selection: $showsMissing, options: [(false, String(localized: "Gefahren (\(collection.drivenCount))")),
                                                                 (true, String(localized: "Fehlen noch (\(missing))"))])
                    .accessibilityIdentifier("collectionMap.mode")
                if (showsMissing ? missing : collection.drivenCount) == 0 {
                    Text(showsMissing ? "Du bist alle Pisten mit Nummer gefahren!" : "Hier leuchten deine Pisten nach der ersten Abfahrt.")
                        .font(.footnote.weight(.semibold)).foregroundStyle(Theme.textPrimary)
                }
                MapAttribution(text: resort.manifest.attribution)
            }
            .card(padding: Spacing.m, raised: true)
            .padding(.horizontal, Spacing.m)
            .padding(.bottom, Spacing.s)
            .opacity(selection == nil ? 1 : 0)   // darunter liegt dann das Pistenblatt
            .accessibilityHidden(selection != nil)
        }
        .navigationTitle(showsMissing ? "Fehlende Pisten" : "Gefahrene Pisten")
        .navigationBarTitleDisplayMode(.inline)
        .elementSheet($selection, resort: resort, marker: $marker)
        .onChange(of: selection) { _, new in highlight = new.map { MapHighlight($0, resort: resort) } }
        .task(id: showsMissing) {
            let shown = Set(collection.items.filter { $0.driven != showsMissing }.map(\.key))
            faded = resort.pistes.filter { !$0.isArea && !shown.contains($0.groupKey) }.map(\.line)
        }
    }
}

#Preview {
    if let resort = AppEnvironment.preview.defaultResort {
        NavigationStack { CollectionMapView(resort: resort, collection: PisteCollection(resort: resort, records: RecordBook(days: []))) }
            .environment(AppEnvironment.preview)
    }
}
