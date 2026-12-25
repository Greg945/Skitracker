import SwiftUI

// MARK: - Bausteine

/// Sterne zum Ansehen, auch halb gefüllt. Mint mit Tinte-Rand, denn Gelb gibt es in der App nicht.
struct StarsView: View {
    let value: Double
    var size: CGFloat = 16

    var body: some View {
        HStack(spacing: size * 0.12) {
            ForEach(1...5, id: \.self) { StarShapeView(fill: value - Double($0 - 1), size: size) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(RatingText.stars(value))
    }
}

private struct StarShapeView: View {
    /// 0…1, wie viel des Sterns gefüllt ist.
    let fill: Double
    let size: CGFloat

    var body: some View {
        Image(systemName: "star")
            .font(.system(size: size, weight: .bold))
            .foregroundStyle(fill > 0 ? Theme.ink : Theme.quiet)
            .background {
                Image(systemName: "star.fill")
                    .font(.system(size: size, weight: .bold))
                    .foregroundStyle(Theme.marker)
                    .mask(alignment: .leading) {
                        GeometryReader { geo in Rectangle().frame(width: geo.size.width * min(max(fill, 0), 1)) }
                    }
            }
    }
}

/// Sterne zum Vergeben, groß genug für Handschuhe.
struct StarPicker: View {
    /// nil = noch nicht bewertet.
    let stars: Int?
    var size: CGFloat = 26
    var identifier = "rating"
    let onRate: (Int) -> Void

    var body: some View {
        HStack(spacing: 0) {
            ForEach(1...5, id: \.self) { n in
                Button { withAnimation(Motion.bouncy) { onRate(n) } } label: {
                    StarShapeView(fill: n <= stars ?? 0 ? 1 : 0, size: size)
                        .scaleEffect(n <= stars ?? 0 ? 1 : 0.9)
                        .frame(width: 44, height: 48)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(RatingText.stars(Double(n)))
                .accessibilityAddTraits(n == stars ? .isSelected : [])
                .accessibilityIdentifier("\(identifier).star.\(n)")
            }
        }
        .sensoryFeedback(.selection, trigger: stars)
    }
}

enum RatingText {
    static func stars(_ value: Double) -> String {
        value == 1 ? String(localized: "1 Stern") : value == value.rounded() ? String(localized: "\(Int(value)) Sterne")
            : String(localized: "\(average(value)) Sterne")
    }

    /// „4,3“
    static func average(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(1))) }

    static func count(_ n: Int) -> String { n == 1 ? String(localized: "1 Bewertung") : String(localized: "\(n) Bewertungen") }

    static func tags(_ tags: [PisteRating.Tag]) -> String { tags.map(\.title).joined(separator: " · ") }

    static func day(_ date: Date) -> String {
        Calendar.current.isDateInToday(date) ? String(localized: "heute")
            : date.formatted(.dateTime.day().month(.abbreviated).year().locale(Locale(identifier: "de_AT")))
    }
}

extension PisteRating.Tag {
    var title: String {
        switch self {
        case .view: String(localized: "Traumblick")
        case .carving: String(localized: "Gut zum Carven")
        case .wide: String(localized: "Schön breit")
        case .varied: String(localized: "Abwechslungsreich")
        case .easygoing: String(localized: "Gemütlich")
        case .crowded: String(localized: "Oft voll")
        case .narrow: String(localized: "Eng")
        case .flat: String(localized: "Zieht sich")
        case .bumpy: String(localized: "Oft buckelig")
        }
    }
}

extension PisteReport.Condition {
    var title: String {
        switch self {
        case .groomed: String(localized: "Top präpariert")
        case .powder: String(localized: "Pulver")
        case .icy: String(localized: "Eisig")
        case .slushy: String(localized: "Sulzig")
        case .moguls: String(localized: "Buckel")
        case .stones: String(localized: "Steine")
        case .crowded: String(localized: "Sehr voll")
        }
    }

    var systemImage: String {
        switch self {
        case .groomed: "checkmark.seal.fill"
        case .powder: "snowflake"
        case .icy: "thermometer.snowflake"
        case .slushy: "drop.fill"
        case .moguls: "water.waves"
        case .stones: "exclamationmark.triangle.fill"
        case .crowded: "person.3.fill"
        }
    }

    var tint: Color {
        switch self {
        case .groomed, .powder: Theme.success
        case .icy, .stones: Theme.danger
        case .slushy, .moguls, .crowded: Theme.warning
        }
    }
}

extension AppEnvironment {
    /// Deine Bewertungen und die deiner Crew, dazu die von Alex, solange der Beispielfreund mitfährt.
    var crewRatings: CrewRatings {
        let me = CrewRatings.Rater(id: CrewRider.me, name: crew.myName, color: crew.myColor)
        let demo = CrewRatings.Rater(id: DemoFriend.id, name: DemoFriend.name, color: DemoFriend.color, isDemo: true)
        return CrewRatings(books: [(me, ratings.book)] + crewLive.friends.compactMap { f in
            crewLive.friendRatings[f.id].map { (CrewRatings.Rater(id: f.id, name: f.name, color: f.color), $0) }
        } + (crew.showDemoFriend ? [(demo, DemoFriend.ratings())] : []))
    }
}

// MARK: - Im Pistenblatt

/// Bewertungen einer Piste (der Schnitt steht im Kopf des Blatts): deine Sterne, was die Crew sagt, und wie sie heute ist.
struct PisteRatingSection: View {
    @Environment(AppEnvironment.self) private var environment
    let piste: Piste
    @State private var editing = false

    private var key: String { piste.groupKey }

    var body: some View {
        let all = environment.crewRatings
        let friends = all.entries(for: key).filter { !$0.rater.isMe }
        Section {
            mine
            ForEach(friends) { FriendRatingRow(entry: $0) }
        } footer: {
            if !environment.crewLive.isMember {
                Text(friends.isEmpty ? "In einer Crew siehst du hier auch, was deine Freunde sagen."
                     : "Alex ist nur ein Beispiel. In einer Crew siehst du hier, was deine Freunde sagen.")
            } else if friends.isEmpty {
                Text("Von deinen Freunden hat hier noch niemand bewertet.")
            }
        }
        .sheet(isPresented: $editing) { RatingEditor(key: key, title: piste.title) }
        .task { await environment.crewLive.refreshRatings() }
        Section("Zustand heute") { condition(all.reports(for: key, at: .now)) }
    }

    private var mine: some View {
        let rating = environment.ratings.book.ratings[key]
        return VStack(alignment: .leading, spacing: Spacing.xs) {
            HStack {
                Text(rating == nil ? "Wie findest du sie?" : "Deine Bewertung")
                    .font(.subheadline.weight(.bold)).foregroundStyle(Theme.textPrimary)
                Spacer()
                if rating != nil {
                    Button("Bearbeiten") { editing = true }
                        .font(.subheadline.weight(.bold)).foregroundStyle(Theme.accentText)
                        .frame(minHeight: 44).contentShape(Rectangle())
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("rating.edit")
                }
            }
            StarPicker(stars: rating?.stars) { environment.ratings.rate(key, stars: $0) }
                .padding(.leading, -Spacing.s)
            if let rating { RatingDetails(rating: rating) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("rating.mine")
    }

    @ViewBuilder
    private func condition(_ reports: [CrewRatings.Report]) -> some View {
        ForEach(reports) { r in
            HStack(spacing: Spacing.m) {
                IconBadge(systemImage: r.report.condition.systemImage, tint: r.report.condition.tint)
                VStack(alignment: .leading, spacing: 0) {
                    Text(r.report.condition.title).font(.subheadline.weight(.bold)).foregroundStyle(Theme.textPrimary)
                    Text("\(r.rater.isMe ? String(localized: "Du") : r.rater.name) um \(r.report.date.formatted(date: .omitted, time: .shortened))")
                        .font(.caption.weight(.semibold)).monospacedDigit().foregroundStyle(Theme.textSecondary)
                }
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine)
        }
        let own = reports.first { $0.rater.isMe }
        Menu {
            ForEach(PisteReport.Condition.allCases, id: \.self) { c in
                Button(c.title, systemImage: c.systemImage) { environment.ratings.report(key, c) }
            }
            if own != nil {
                Divider()
                Button("Zurücknehmen", systemImage: "arrow.uturn.backward", role: .destructive) { environment.ratings.report(key, nil) }
            }
        } label: {
            Label(own == nil ? "Zustand melden" : "Meldung ändern", systemImage: "plus.bubble.fill")
                .font(.subheadline.weight(.bold)).foregroundStyle(Theme.accentText)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
        }
        .accessibilityIdentifier("rating.report")
    }
}

/// Eigenschaften und Kommentar unter den Sternen.
private struct RatingDetails: View {
    let rating: PisteRating

    var body: some View {
        if !rating.tags.isEmpty {
            Text(RatingText.tags(rating.tags)).font(.caption.weight(.semibold)).foregroundStyle(Theme.textSecondary)
        }
        if let note = rating.note {
            Text("„\(note)“").font(.subheadline).foregroundStyle(Theme.textPrimary)
        }
    }
}

private struct FriendRatingRow: View {
    let entry: CrewRatings.Entry

    var body: some View {
        HStack(alignment: .top, spacing: Spacing.m) {
            AvatarSticker(initial: entry.rater.initial, color: entry.rater.color, size: 32)
            VStack(alignment: .leading, spacing: Spacing.xs) {
                HStack {
                    Text(entry.rater.name).font(.subheadline.weight(.bold)).foregroundStyle(Theme.textPrimary).lineLimit(1)
                    if entry.rater.isDemo { StickerChip(text: "Beispiel", fill: Theme.cobaltSoft).scaleEffect(0.85) }
                    Spacer(minLength: Spacing.s)
                    Text(RatingText.day(entry.rating.date)).font(.caption.weight(.semibold)).foregroundStyle(Theme.textSecondary)
                }
                StarsView(value: Double(entry.rating.stars), size: 14)
                RatingDetails(rating: entry.rating)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("rating.friend.\(entry.rater.name)")
    }
}

// MARK: - Bearbeiten

/// Sterne, Eigenschaften und Kommentar in Ruhe.
struct RatingEditor: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    let key: String
    let title: String
    @State private var stars: Int?
    @State private var tags: Set<PisteRating.Tag> = []
    @State private var note = ""

    var body: some View {
        NavigationStack {
            PageScroll {
                Text(title).appText(.title).foregroundStyle(Theme.textPrimary)
                StarPicker(stars: stars, size: 32, identifier: "editor") { stars = $0 }.frame(maxWidth: .infinity)
                Text("Wie ist sie?").appText(.eyebrow).foregroundStyle(Theme.textPrimary)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: Spacing.s)], spacing: Spacing.s) {
                    ForEach(PisteRating.Tag.allCases, id: \.self) { tag in chip(tag) }
                }
                Text("Kommentar").appText(.eyebrow).foregroundStyle(Theme.textPrimary)
                TextField("Zum Beispiel: früh am Morgen am besten", text: $note, axis: .vertical)
                    .textFieldStyle(.plain).lineLimit(1...4)
                    .insetPanel(padding: Spacing.m)
                    .onChange(of: note) { _, new in if new.count > PisteRating.maxNote { note = String(new.prefix(PisteRating.maxNote)) } }
                    .accessibilityIdentifier("editor.note")
                Text("\(note.count) von \(PisteRating.maxNote) Zeichen").font(.caption).monospacedDigit().foregroundStyle(Theme.textSecondary)
                if environment.ratings.book.ratings[key] != nil {
                    Button("Bewertung löschen", role: .destructive) { environment.ratings.removeRating(key); dismiss() }
                        .font(.subheadline.weight(.bold)).foregroundStyle(Theme.danger).frame(maxWidth: .infinity, minHeight: 44)
                        .accessibilityIdentifier("editor.delete")
                }
            }
            .background { AppBackground() }
            .navigationTitle("Piste bewerten")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Sichern") {
                        if let stars { environment.ratings.rate(key, stars: stars, tags: Array(tags), note: note) }
                        dismiss()
                    }
                    .disabled(stars == nil)
                    .accessibilityIdentifier("editor.save")
                }
            }
        }
        .onAppear {
            guard stars == nil, let old = environment.ratings.book.ratings[key] else { return }
            stars = old.stars
            tags = Set(old.tags)
            note = old.note ?? ""
        }
    }

    private func chip(_ tag: PisteRating.Tag) -> some View {
        let on = tags.contains(tag)
        return Button { withAnimation(Motion.press) { if on { tags.remove(tag) } else { tags.insert(tag) } } } label: {
            Text(tag.title)
                .font(.subheadline.weight(.bold)).lineLimit(1).minimumScaleFactor(0.8)
                .foregroundStyle(on ? Theme.onAccent : Theme.textPrimary)
                .padding(.horizontal, Spacing.s)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background { CapsuleSticker(fill: on ? Theme.cobalt : Theme.surface, offset: 2) }
        }
        .buttonStyle(.pressable)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("editor.tag.\(tag.rawValue)")
    }
}

// MARK: - Nach der Abfahrt und nach dem Skitag

/// Auf der Tafel gleich nach der Abfahrt: je Piste eine Zeile mit Sternen.
struct RateRunRow: View {
    @Environment(AppEnvironment.self) private var environment
    let keys: [String]

    var body: some View {
        ForEach(keys, id: \.self) { key in
            if let piste = environment.defaultResort?.piste(forGroup: key) {
                HStack(spacing: Spacing.s) {
                    PisteNumber(ref: piste.ref ?? "?", difficulty: piste.difficulty)
                    Text(environment.ratings.book.ratings[key] == nil ? "Wie war sie?" : "Danke!")
                        .font(.subheadline.weight(.bold)).foregroundStyle(Theme.textPrimary).lineLimit(1).minimumScaleFactor(0.7)
                    Spacer(minLength: 0)
                    StarPicker(stars: environment.ratings.book.ratings[key]?.stars, size: 24, identifier: "today.rate") {
                        environment.ratings.rate(key, stars: $0)
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel(piste.title)
                .accessibilityIdentifier("today.ratePiste")
            }
        }
    }
}

/// Die gefahrenen Pisten eines Tages, die noch keine Bewertung haben, zum schnellen Durchtippen.
struct RatePistesCard: View {
    @Environment(AppEnvironment.self) private var environment
    /// Beim Öffnen festgelegt, sonst verschwindet eine Zeile unter dem Finger.
    let keys: [String]
    @State private var showsAll = false

    private static let limit = 4

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            Text(keys.count == 1 ? "Wie war die Piste?" : "Wie waren die Pisten?").font(.headline.weight(.bold)).foregroundStyle(Theme.textPrimary)
            ForEach(showsAll ? keys : Array(keys.prefix(Self.limit)), id: \.self) { key in
                if let piste = environment.defaultResort?.piste(forGroup: key) {
                    HStack(spacing: Spacing.s) {
                        PisteNumber(ref: piste.ref ?? "?", difficulty: piste.difficulty)
                        Spacer(minLength: 0)
                        StarPicker(stars: environment.ratings.book.ratings[key]?.stars, size: 24, identifier: "rate.\(key)") {
                            environment.ratings.rate(key, stars: $0)
                        }
                    }
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel(piste.title)
                }
            }
            if keys.count > Self.limit, !showsAll {
                Button("Alle \(keys.count) zeigen") { withAnimation(Motion.enter) { showsAll = true } }
                    .font(.subheadline.weight(.bold)).foregroundStyle(Theme.accentText).frame(minHeight: 44)
                    .buttonStyle(.plain)
            }
            if environment.crewLive.isMember, environment.ratings.isShared {
                Text("Deine Crew sieht deine Sterne.").font(.caption.weight(.semibold)).foregroundStyle(Theme.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("rate.card")
    }

    /// Pisten mit Nummer, die an diesem Tag dabei waren und noch keine Sterne haben, die meistgefahrenen zuerst.
    static func unrated(_ segments: [Segment], environment: AppEnvironment) -> [String] {
        guard let resort = environment.defaultResort else { return [] }
        let numbered = PisteCollection.numberedPistes(of: resort), rated = environment.ratings.book.ratings
        return DaySummary(segments: segments).pisteCounts.filter { numbered[$0.key] != nil && rated[$0.key] == nil }
            .sorted { $0.value != $1.value ? $0.value > $1.value : $0.key.localizedStandardCompare($1.key) == .orderedAscending }
            .map(\.key)
    }
}

#Preview("Bearbeiten") {
    RatingEditor(key: "piste:1", title: "1 Idalpe").environment(AppEnvironment.preview)
}

#Preview("Nach dem Tag") {
    RatePistesCard(keys: ["piste:1", "piste:4", "piste:7", "piste:11", "piste:13"]).padding().environment(AppEnvironment.preview)
}
