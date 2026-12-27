import SwiftUI

/// Berg → Übersicht → „Restaurants“: alle Hütten im Skigebiet mit Stimmung, Zeiten und Speisekarte. Im Skigebiet steht die nächste oben.
struct RestaurantsView: View {
    @Environment(AppEnvironment.self) private var environment
    /// Die Führung hat begonnen oder die Navi zeigt die Route: diese Seiten schließen.
    var onGuide: () -> Void = {}
    @State private var query = ""
    @State private var filter = RestaurantList.Filter.all
    @State private var sort = RestaurantList.Sort.nearest

    private static let dishesShown = 3

    var body: some View {
        let me = environment.ownLocation.flatMap { environment.defaultResort?.manifest.contains($0) == true ? $0 : nil }
        let shown = RestaurantList.entries(places: environment.places, restaurants: environment.restaurants, filter: filter, sort: sort, query: query, from: me)
        PageScroll(spacing: Spacing.m) {
            searchField
            GroupPicker(selection: $filter, options: [(.all, String(localized: "Alle")), (.menu, String(localized: "Mit Karte")),
                                                      (.party, String(localized: "Après-Ski")), (.calm, String(localized: "Gemütlich"))])
                .accessibilityIdentifier("restaurants.filter")
            GroupPicker(selection: $sort, options: [(.nearest, me == nil ? String(localized: "Nach Name") : String(localized: "Nächste zuerst")),
                                                    (.schnitzel, String(localized: "Schnitzelindex"))])
                .accessibilityIdentifier("restaurants.sort")
            if sort == .schnitzel {
                note("Günstigstes Schnitzel mit Pommes auf der Karte, ohne Kinderteller. Franken sind in Euro umgerechnet. Eine Jahreszahl heißt: von Fotos abgelesen, der Preis kann inzwischen höher sein.")
            }
            if shown.isEmpty {
                Text("Nichts gefunden. Nicht von jedem Restaurant kennen wir die ganze Speisekarte.")
                    .font(.subheadline).foregroundStyle(Theme.textSecondary)
            }
            let firstUnknown = sort == .schnitzel ? shown.first { $0.restaurant.schnitzelIndex == nil }?.id : nil
            ForEach(shown) { entry in
                if entry.id == firstUnknown { SectionTitle(title: "Schnitzelpreis unbekannt") }
                NavigationLink { RestaurantView(place: entry.place, restaurant: entry.restaurant, onGuide: onGuide) } label: { card(entry) }
                    .buttonStyle(.pressable)
                    .accessibilityIdentifier("restaurants.\(entry.id)")
            }
            Text("\(me == nil ? "" : String(localized: "Entfernung in Luftlinie. "))Angaben vor allem von den Seiten der Restaurants und Bergbahnen, Stand 26.12.2026. Speisekarten mit Jahreszahl sind von Fotos in Google Maps abgelesen.")
                .font(.caption2).foregroundStyle(Theme.textTertiary)
        }
        .scrollDismissesKeyboard(.immediately)
        .background { AppBackground() }
        .navigationTitle("Restaurants")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .onAppear { environment.compass.start() }
        .onDisappear { environment.compass.stop() }
        .accessibilityIdentifier("restaurants.screen")
    }

    private var searchField: some View {
        HStack(spacing: Spacing.s) {
            Image(systemName: "magnifyingglass").foregroundStyle(Theme.textTertiary)
            TextField("Restaurant oder Gericht", text: $query)
                .textFieldStyle(.plain)
                .submitLabel(.search)
                .autocorrectionDisabled()
                .accessibilityIdentifier("restaurants.search")
            if !query.isEmpty {
                Button { query = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.textTertiary).frame(width: 44, height: 28).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Suche löschen")
            }
        }
        .padding(Spacing.m)
        .background(Theme.surface, in: Capsule())
        .overlay(Capsule().strokeBorder(Theme.outline, lineWidth: 1.5))
    }

    private func note(_ text: LocalizedStringKey) -> some View {
        Text(text).font(.footnote).foregroundStyle(Theme.textSecondary)
    }

    private func card(_ entry: RestaurantList.Entry) -> some View {
        let r = entry.restaurant, hits = r.dishes(matching: query)
        return VStack(alignment: .leading, spacing: Spacing.s) {
            HStack(spacing: Spacing.m) {
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    Text(entry.place.title).appText(.headline).foregroundStyle(Theme.textPrimary)
                    let facts = [entry.distance.map { Format.distance($0) }, r.hours].compactMap { $0 }
                    if !facts.isEmpty {
                        Text(facts.joined(separator: " · ")).font(.footnote.weight(.semibold)).foregroundStyle(Theme.textSecondary)
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.footnote.weight(.bold)).foregroundStyle(Theme.textTertiary)
            }
            if r.mood != nil || r.menu != nil {
                FlowLayout {
                    if let mood = r.mood { MoodChip(mood: mood) }
                    if let menu = r.menu {
                        StickerChip(text: menu.photos.map { String(localized: "Speisekarte \(String($0))") } ?? String(localized: "Speisekarte"), systemImage: "book.fill", fill: Theme.surface)
                    }
                    if let price = r.schnitzelIndexText { StickerChip(text: String(localized: "Schnitzel \(price)")) }
                }
            }
            if hits.isEmpty {
                if let specialties = r.specialties, !specialties.isEmpty {
                    Text(specialties.joined(separator: ", ")).font(.footnote).foregroundStyle(Theme.textSecondary)
                }
            } else {
                ForEach(Array(hits.prefix(Self.dishesShown).enumerated()), id: \.offset) { DishRow(dish: $1, currency: r.menu?.currency ?? "EUR") }
                if hits.count > Self.dishesShown { note("und \(hits.count - Self.dishesShown) weitere") }
            }
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: Spacing.m)
        .accessibilityElement(children: .combine)
    }
}

/// Ein Restaurant: was es ist, wie laut es wird, Zeiten, hinführen, anrufen und die Speisekarte.
struct RestaurantView: View {
    @Environment(\.openURL) private var openURL
    let place: ResortPlace
    let restaurant: ResortRestaurant
    var onGuide: () -> Void = {}

    var body: some View {
        let r = restaurant
        PageScroll {
            VStack(alignment: .leading, spacing: Spacing.m) {
                HStack(spacing: Spacing.m) {
                    IconBadge(systemImage: place.systemImage, tint: place.kind.color, size: 44)
                    FlowLayout {
                        if let mood = r.mood { MoodChip(mood: mood) }
                        if r.service?.contains(.table) == true { StickerChip(text: String(localized: "Bedienung"), fill: Theme.surface) }
                        if r.service?.contains(.`self`) == true { StickerChip(text: String(localized: "Selbstbedienung"), fill: Theme.surface) }
                    }
                }
                Text(r.summary).font(.subheadline).foregroundStyle(Theme.textPrimary)
                Text(r.moodNote ?? String(localized: "Wie laut es dort ist, wissen wir nicht.")).font(.subheadline).foregroundStyle(Theme.textSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .card()
            GuideButton(title: "Hierhin navigieren", goal: .point(place.point, title: place.title), name: place.title, plansAhead: true, onStart: onGuide)
            if r.hours != nil || r.kitchen != nil || r.season != nil {
                VStack(spacing: Spacing.s) {
                    if let hours = r.hours { row("Offen", hours) }
                    if let kitchen = r.kitchen { row("Warme Küche", kitchen) }
                    if let season = r.season { row("Saison", season) }
                }
                .card(padding: Spacing.m)
            }
            if let menu = r.menu { menuSection(menu) } else { noMenu }
            if let phone = r.phone { link(phone, systemImage: "phone.fill", url: "tel:" + phone.filter { !$0.isWhitespace }) }
            link(String(localized: "Webseite"), systemImage: "arrow.up.right.square", url: r.web ?? r.source)
        }
        .background { AppBackground() }
        .navigationTitle(place.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .accessibilityIdentifier("restaurant.screen")
    }

    @ViewBuilder
    private func menuSection(_ menu: ResortRestaurant.Menu) -> some View {
        SectionTitle(title: "Speisekarte")
        Text(menu.note).font(.footnote).foregroundStyle(Theme.textSecondary)
        if let price = restaurant.schnitzelIndexText { row("Schnitzelindex", price).card(padding: Spacing.m) }
        ForEach(Array(menu.sections.enumerated()), id: \.offset) { i, section in
            FoldCard(LocalizedStringKey(section.title), summary: "\(section.items.count)", identifier: "restaurant.section.\(i)", isOpen: i == 0) {
                VStack(spacing: Spacing.s) {
                    ForEach(Array(section.items.enumerated()), id: \.offset) { k, dish in
                        if k > 0 { Divider().overlay(Theme.stroke) }
                        DishRow(dish: dish, currency: menu.currency)
                    }
                }
            }
        }
        link(menu.photos == nil ? String(localized: "Original öffnen (PDF)") : String(localized: "In Google Maps öffnen"), systemImage: "book.fill", url: menu.url)
    }

    @ViewBuilder
    private var noMenu: some View {
        if let specialties = restaurant.specialties, !specialties.isEmpty {
            VStack(alignment: .leading, spacing: Spacing.s) {
                Text("Bekannt für").appText(.headline)
                ForEach(specialties, id: \.self) { Text("• \($0)").font(.subheadline) }
            }
            .foregroundStyle(Theme.textPrimary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .card()
        }
        Text("Eine Speisekarte mit Preisen haben wir nicht gefunden, weder auf den offiziellen Seiten noch auf Fotos.")
            .font(.footnote).foregroundStyle(Theme.textSecondary)
    }

    private func row(_ title: LocalizedStringKey, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.m) {
            Text(title).foregroundStyle(Theme.textSecondary)
            Spacer(minLength: 0)
            Text(value).fontWeight(.bold).foregroundStyle(Theme.textPrimary).multilineTextAlignment(.trailing)
        }
        .font(.subheadline)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func link(_ title: String, systemImage: String, url: String) -> some View {
        if let url = URL(string: url) {
            Button { openURL(url) } label: { Label(title, systemImage: systemImage) }
                .buttonStyle(SecondaryButtonStyle())
        }
    }
}

private struct DishRow: View {
    let dish: ResortRestaurant.Dish
    let currency: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.m) {
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text(dish.name).font(.subheadline).foregroundStyle(Theme.textPrimary)
                if let note = dish.note { Text(note).font(.caption).foregroundStyle(Theme.textSecondary) }
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            if let price = dish.price {
                Text(ResortRestaurant.price(price, currency)).font(.subheadline.weight(.bold)).monospacedDigit().foregroundStyle(Theme.textPrimary).fixedSize()
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// „Gemütlich“, „Lebhaft“ oder „Laut, Après-Ski“.
private struct MoodChip: View {
    let mood: ResortRestaurant.Mood

    var body: some View {
        switch mood {
        case .calm: StickerChip(text: String(localized: "Gemütlich"), fill: Theme.markerSoft)
        case .lively: StickerChip(text: String(localized: "Lebhaft"), fill: Theme.cobalt)
        case .party: StickerChip(text: String(localized: "Laut, Après-Ski"), fill: Theme.violet)
        }
    }
}

/// Etiketten nebeneinander; was nicht mehr passt, kommt in die nächste Zeile.
struct FlowLayout: Layout {
    var spacing: CGFloat = Spacing.xs + 2

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(subviews, width: proposal.width ?? .infinity)
        return CGSize(width: proposal.width.map { min($0, rows.width) } ?? rows.width, height: rows.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, origin) in zip(subviews, arrange(subviews, width: bounds.width).origins) {
            subview.place(at: CGPoint(x: bounds.minX + origin.x, y: bounds.minY + origin.y), proposal: ProposedViewSize(width: bounds.width, height: nil))
        }
    }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> (origins: [CGPoint], width: CGFloat, height: CGFloat) {
        var origins: [CGPoint] = [], x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, widest: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(ProposedViewSize(width: width.isFinite ? width : nil, height: nil))
            if x > 0, x + size.width > width + 0.5 { x = 0; y += rowHeight + spacing; rowHeight = 0 }
            origins.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            widest = max(widest, x - spacing)
            rowHeight = max(rowHeight, size.height)
        }
        return (origins, widest, y + rowHeight)
    }
}

#Preview {
    NavigationStack { RestaurantsView() }.environment(AppEnvironment.preview)
}
