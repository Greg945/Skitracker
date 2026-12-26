import SwiftUI

/// Die angetippte Piste (alle ihre Stränge), der Lift, die Hütte oder das WC, auf der Karte hervorgehoben.
struct MapHighlight: Equatable {
    /// Gruppe, z. B. „piste:12“.
    var id: String
    var lines: [[GeoPoint]]
    /// nil = Lift.
    var difficulty: PisteDifficulty?
    /// Nur bei Hütte und WC: ihr Ort, dann ohne `lines`.
    var point: GeoPoint?

    init(_ place: ResortPlace) {
        id = place.id
        lines = []
        point = place.point
    }

    init(_ selection: MapSelection, resort: Resort) {
        switch selection {
        case .piste(let p):
            id = p.groupKey
            lines = resort.pistes.filter { $0.groupKey == p.groupKey && !$0.isArea }.map(\.line)
            difficulty = p.difficulty
        case .lift(let l):
            id = l.groupKey
            lines = resort.lifts.filter { $0.groupKey == l.groupKey }.map(\.line)
        }
    }

    var color: Color { difficulty?.mapColor ?? Theme.ink }

    /// Anteil der Bildschirmhöhe, den das Blatt unten verdeckt, solange die Karte bedienbar bleibt.
    static let sheetFraction = 0.42
}

extension View {
    /// Pistenblatt über einer Karte: Halb offen bleibt die Karte dahinter beweglich, und Antippen einer anderen Piste tauscht den Inhalt.
    /// `marker` = Stelle, die im Höhenprofil gewählt ist.
    /// `place` = angetippte Hütte oder WC, im selben Blatt; höchstens eines von beiden ist gesetzt.
    func elementSheet(_ selection: Binding<MapSelection?>, place: Binding<ResortPlace?> = .constant(nil), resort: Resort?, marker: Binding<GeoPoint?>) -> some View {
        modifier(ElementSheet(selection: selection, place: place, resort: resort, marker: marker))
    }
}

private struct ElementSheet: ViewModifier {
    @Binding var selection: MapSelection?
    @Binding var place: ResortPlace?
    let resort: Resort?
    @Binding var marker: GeoPoint?
    /// Bleibt beim Schließen stehen, sonst wäre das Blatt während der Bewegung leer.
    @State private var last: Item?
    @State private var detent = ElementSheet.half

    private enum Item: Equatable {
        case element(MapSelection), place(ResortPlace)
        var id: String {
            switch self { case .element(let s): s.id; case .place(let p): p.id }
        }
    }

    private var item: Item? { place.map(Item.place) ?? selection.map(Item.element) }

    private static let half = PresentationDetent.fraction(MapHighlight.sheetFraction)

    func body(content: Content) -> some View {
        content
            // Nicht `sheet(item:)`: Das schließt und öffnet sich bei jeder neuen Piste.
            .sheet(isPresented: Binding(get: { item != nil }, set: { if !$0 { selection = nil; place = nil } })) {
                if let resort, let item = item ?? last {
                    Group {
                        switch item {
                        case .element(let selection): ElementDetailSheet(resort: resort, selection: selection, marker: $marker, isOverMap: true)
                        case .place(let place): PlaceSheet(resort: resort, place: place)
                        }
                    }
                        .id(item.id)
                        .presentationDetents([Self.half, .large], selection: $detent)
                        .presentationBackgroundInteraction(.enabled(upThrough: Self.half))
                        .presentationContentInteraction(.scrolls)   // blättern, ohne dass das Blatt die Karte zudeckt
                        .presentationDragIndicator(.visible)
                }
            }
            .onChange(of: item) { old, new in
                marker = nil
                if let new { last = new }
                if old == nil { detent = Self.half }
            }
    }
}
