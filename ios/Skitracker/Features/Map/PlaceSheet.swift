import SwiftUI

/// Blatt für eine angetippte Hütte oder ein WC: was es ist, hinführen und was daneben liegt.
struct PlaceSheet: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    let resort: Resort
    let place: ResortPlace
    @State private var around: PlaceSurroundings?

    var body: some View {
        NavigationStack {
            PageScroll(spacing: Spacing.l) {
                HStack(spacing: Spacing.m) {
                    IconBadge(systemImage: place.systemImage, tint: place.kind.color, size: 52)
                    VStack(alignment: .leading, spacing: Spacing.xxs) {
                        Text(place.title)
                            .appText(.title)
                            .foregroundStyle(Theme.textPrimary)
                            .lineLimit(2)
                            .minimumScaleFactor(0.7)
                        if let kind { Text(kind).font(.subheadline).foregroundStyle(Theme.textSecondary) }
                    }
                    Spacer(minLength: 0)
                }
                .accessibilityElement(children: .combine)
                GuideButton(title: "Hierhin navigieren", goal: .point(place.point, title: place.title), name: place.title, plansAhead: true) { dismiss() }
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let restaurant = environment.restaurants[place.id] {
                    NavigationLink { RestaurantView(place: place, restaurant: restaurant) { dismiss() } } label: {
                        Label("Speisekarte und Infos", systemImage: "fork.knife")
                    }
                    .buttonStyle(SecondaryButtonStyle())
                    .accessibilityIdentifier("place.restaurant")
                }
                if let around, around.piste != nil || around.lift != nil {
                    VStack(spacing: 0) {
                        if let piste = around.piste, let ref = piste.ref {
                            row("Nächste Piste") { PisteNumber(ref: ref, difficulty: piste.difficulty) }
                        }
                        if around.piste != nil, around.lift != nil { Divider().overlay(Theme.stroke) }
                        if let lift = around.lift {
                            row("Nächster Lift") { Text(resort.title(forGroup: lift.groupKey)).fontWeight(.bold).foregroundStyle(Theme.textPrimary).lineLimit(1) }
                        }
                    }
                    .padding(.horizontal, Spacing.m)
                    .background { StickerShape(raised: false) }
                }
            }
            .background { AppBackground() }
            .navigationTitle(place.kind == .toilet ? "WC" : "Restaurant")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Fertig") { dismiss() } }
            }
            .task(id: place.id) { around = PlaceSurroundings(of: place, resort: resort) }
        }
        .accessibilityIdentifier("map.place")
    }

    /// Beim WC sagt es schon der Titel.
    private var kind: LocalizedStringKey? { place.kind == .hut ? "Hütte / Restaurant" : nil }

    private func row(_ title: LocalizedStringKey, @ViewBuilder value: () -> some View) -> some View {
        HStack(spacing: Spacing.m) {
            Text(title).foregroundStyle(Theme.textSecondary)
            Spacer(minLength: 0)
            value()
        }
        .font(.subheadline)
        .frame(minHeight: 48)
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    if let resort = AppEnvironment.preview.defaultResort, let place = AppEnvironment.preview.places.first {
        PlaceSheet(resort: resort, place: place).environment(AppEnvironment.preview)
    }
}
