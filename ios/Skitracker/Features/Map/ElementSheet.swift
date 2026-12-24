import SwiftUI

/// Die angetippte Piste (alle ihre Stränge) oder der Lift, auf der Karte hervorgehoben.
struct MapHighlight: Equatable {
    /// Gruppe, z. B. „piste:12“.
    var id: String
    var lines: [[GeoPoint]]
    /// nil = Lift.
    var difficulty: PisteDifficulty?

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
    func elementSheet(_ selection: Binding<MapSelection?>, resort: Resort?, marker: Binding<GeoPoint?>) -> some View {
        modifier(ElementSheet(selection: selection, resort: resort, marker: marker))
    }
}

private struct ElementSheet: ViewModifier {
    @Binding var selection: MapSelection?
    let resort: Resort?
    @Binding var marker: GeoPoint?
    /// Bleibt beim Schließen stehen, sonst wäre das Blatt während der Bewegung leer.
    @State private var last: MapSelection?
    @State private var detent = ElementSheet.half

    private static let half = PresentationDetent.fraction(MapHighlight.sheetFraction)

    func body(content: Content) -> some View {
        content
            // Nicht `sheet(item:)`: Das schließt und öffnet sich bei jeder neuen Piste.
            .sheet(isPresented: Binding(get: { selection != nil }, set: { if !$0 { selection = nil } })) {
                if let resort, let item = selection ?? last {
                    ElementDetailSheet(resort: resort, selection: item, marker: $marker, isOverMap: true)
                        .id(item.id)
                        .presentationDetents([Self.half, .large], selection: $detent)
                        .presentationBackgroundInteraction(.enabled(upThrough: Self.half))
                        .presentationContentInteraction(.scrolls)   // blättern, ohne dass das Blatt die Karte zudeckt
                        .presentationDragIndicator(.visible)
                }
            }
            .onChange(of: selection) { old, new in
                marker = nil
                if let new { last = new }
                if old == nil { detent = Self.half }
            }
    }
}
