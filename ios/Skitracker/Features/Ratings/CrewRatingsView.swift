import SwiftUI

/// Berg → Pisten & Lifte → Bewertungen: die Bestenliste, Tipps der Crew und deine eigenen.
struct CrewRatingsView: View {
    private enum Page: Hashable { case best, tips, mine }

    @Environment(AppEnvironment.self) private var environment
    let resort: Resort
    /// Pisten mit Nummer, die dir noch fehlen.
    let undriven: Set<String>
    @State private var page = Page.best
    @State private var selection: MapSelection?

    var body: some View {
        let rows = rows
        PageScroll(spacing: Spacing.m) {
            GroupPicker(selection: $page, options: [(.best, String(localized: "Beste")), (.tips, String(localized: "Tipps für dich")),
                                                    (.mine, String(localized: "Von dir"))])
                .accessibilityIdentifier("ratings.page")
            if rows.isEmpty { empty } else {
                Text(environment.crew.showDemoFriend && page != .mine ? note + " " + String(localized: "Alex ist nur ein Beispiel.") : note).font(.footnote).foregroundStyle(Theme.textSecondary)
                LazyVStack(spacing: Spacing.s) {
                    ForEach(rows) { row in
                        if let piste = resort.piste(forGroup: row.key) {
                            Button { selection = .piste(piste) } label: { RatedPisteRow(piste: piste, summary: row, showsCount: page != .mine) }
                                .buttonStyle(.pressable)
                                .accessibilityIdentifier("ratings.row")
                        }
                    }
                }
            }
        }
        .background { AppBackground() }
        .navigationTitle("Bewertungen")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .sheet(item: $selection) { item in
            ElementDetailSheet(resort: resort, selection: item).presentationDetents([.medium, .large])
        }
        .task { await environment.crewLive.refreshRatings() }
    }

    private var rows: [CrewRatings.Summary] {
        let all = environment.crewRatings
        return switch page {
        case .best: all.ranking()
        case .tips: all.tips(undriven: undriven)
        case .mine: CrewRatings(books: all.books.filter { $0.rater.isMe }).ranking()
        }
    }

    private var note: String {
        switch page {
        case .best: environment.crewLive.isMember ? String(localized: "Schnitt aus deinen Sternen und denen deiner Crew.")
            : String(localized: "In einer Crew zählen hier auch die Sterne deiner Freunde.")
        case .tips: String(localized: "Deine Freunde geben ihnen mindestens 4 Sterne, und du bist sie noch nicht gefahren.")
        case .mine: String(localized: "Antippen, um etwas zu ändern.")
        }
    }

    @ViewBuilder
    private var empty: some View {
        switch page {
        case .best, .mine:
            DoodleEmptyState(doodle: .star, title: "Noch keine Bewertungen",
                             message: "Tippe eine Piste auf der Karte an und vergib Sterne.", blob: Theme.violetSoft)
        case .tips:
            if environment.crewLive.isMember {
                DoodleEmptyState(doodle: .peakFlag, title: "Gerade keine Tipps",
                                 message: "Hier stehen Pisten, die deine Freunde mögen und die dir noch fehlen.", blob: Theme.violetSoft)
            } else {
                DoodleEmptyState(doodle: .peakFlag, title: "Tipps kommen von Freunden",
                                 message: "In einer Crew siehst du hier Pisten, die deine Freunde mögen und die dir noch fehlen.", blob: Theme.violetSoft) {
                    Button("Zur Crew") {
                        environment.router.profilePage = .crew
                        environment.router.tab = .profile
                    }
                    .buttonStyle(SecondaryButtonStyle())
                    .accessibilityIdentifier("ratings.crew")
                }
            }
        }
    }
}

/// Piste mit Sternen, Zahl der Stimmen und häufigsten Eigenschaften.
struct RatedPisteRow: View {
    @Environment(AppEnvironment.self) private var environment
    let piste: Piste
    let summary: CrewRatings.Summary
    /// Bei den Pisten einer einzelnen Person ist die Zahl der Stimmen immer 1.
    var showsCount = true

    private var detail: String {
        ((showsCount ? [RatingText.count(summary.count)] : []) + summary.tags.map(\.title)).joined(separator: " · ")
    }

    var body: some View {
        HStack(spacing: Spacing.m) {
            PisteNumber(ref: piste.ref ?? "–", difficulty: piste.difficulty).frame(minWidth: 46)
            VStack(alignment: .leading, spacing: Spacing.xs) {
                HStack(spacing: Spacing.s) {
                    StarsView(value: summary.average)
                    Text(RatingText.average(summary.average)).font(.subheadline.weight(.heavy)).foregroundStyle(Theme.textPrimary)
                }
                if !detail.isEmpty {
                    Text(detail)
                        .font(.caption.weight(.semibold)).foregroundStyle(Theme.textSecondary).lineLimit(2).multilineTextAlignment(.leading)
                }
            }
            Spacer(minLength: 0)
            if environment.status.fresh?.state(forGroup: summary.key) == .closed {
                Text("zu").font(.caption.weight(.bold)).foregroundStyle(Theme.danger)
            }
            Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(Theme.textTertiary)
        }
        .monospacedDigit()
        .card(padding: Spacing.m, radius: Radius.m)
        .accessibilityElement(children: .combine)
    }
}

/// Lieblingspisten im Profil eines Freunds.
struct FavouritePistesSection: View {
    @Environment(AppEnvironment.self) private var environment
    let friendID: String
    @State private var selection: MapSelection?

    private static let limit = 5

    var body: some View {
        let favourites = favourites
        if let resort = environment.defaultResort, !favourites.isEmpty {
            VStack(alignment: .leading, spacing: Spacing.s) {
                SectionTitle(title: "Lieblingspisten", systemImage: "star.fill")
                ForEach(favourites) { row in
                    if let piste = resort.piste(forGroup: row.key) {
                        Button { selection = .piste(piste) } label: { RatedPisteRow(piste: piste, summary: row, showsCount: false) }
                            .buttonStyle(.pressable)
                    }
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("friend.favourites")
            .sheet(item: $selection) { item in
                ElementDetailSheet(resort: resort, selection: item).presentationDetents([.medium, .large])
            }
        }
    }

    private var favourites: [CrewRatings.Summary] {
        let own = CrewRatings(books: environment.crewRatings.books.filter { $0.rater.id == friendID })
        return Array(own.ranking().filter { $0.average >= CrewRatings.tipAverage }.prefix(Self.limit))
    }
}

#Preview {
    if let resort = AppEnvironment.preview.defaultResort {
        NavigationStack { CrewRatingsView(resort: resort, undriven: []) }.environment(AppEnvironment.preview)
    }
}
