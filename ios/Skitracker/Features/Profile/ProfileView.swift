import PhotosUI
import SwiftData
import SwiftUI

/// Profil: du selbst (Name, Farbe, dein Winter) und deine Freunde (mit Profil und Rangliste).
struct ProfileView: View {
    typealias Page = AppRouter.ProfilePage

    @Environment(AppEnvironment.self) private var environment
    @Query(filter: #Predicate<SkiDayRecord> { !$0.isActive && $0.trackingMode == "ski" }, sort: \SkiDayRecord.startDate, order: .reverse)
    private var allDays: [SkiDayRecord]
    @State private var totals: SeasonTotals?

    private var page: Page { environment.router.profilePage }
    private var seasons: [SkiSeason] { SkiSeason.all(in: allDays.map(\.startDate)) }
    private var season: SkiSeason? { environment.router.season.resolve(in: seasons) }
    private var days: [SkiDayRecord] {
        let seasons = seasons, filter = environment.router.season
        return allDays.filter { filter.includes($0.startDate, seasons: seasons) }
    }

    var body: some View {
        @Bindable var router = environment.router
        NavigationStack {
            VStack(spacing: 0) {
                TabHeader(title: String(localized: "Profil"), subtitle: environment.crew.needsName ? nil : environment.crew.myName,
                          page: $router.profilePage,
                          pages: [(.me, String(localized: "Ich"), "person.fill"),
                                  (.friends, String(localized: "Freunde"), "person.2.fill")],
                          identifier: "profile.tabs") {
                    SettingsButton(floating: true)
                }
                Group {
                    switch page {
                    case .me: MePage(totals: totals ?? SeasonTotals(), season: season)
                    case .friends: FriendsPage()
                    }
                }
                .transition(.page)
                .animation(Motion.enter, value: page)
            }
            .background { AppBackground() }
            .toolbar(.hidden, for: .navigationBar)
            .task(id: days.map(\.id)) {
                let new = await SeasonTotals.compute(days: days, environment: environment)
                if !Task.isCancelled { totals = new }
            }
            .task(id: allDays.map(\.id)) { await environment.refreshCrewStats() }
        }
    }
}

// MARK: - Avatar

/// Runder Sticker mit Anfangsbuchstabe in der Farbe des Fahrers, oder mit seinem Bild.
struct AvatarSticker: View {
    let initial: String
    let color: String
    var size: CGFloat = 44
    var photo: UIImage?

    var body: some View {
        Text(photo == nil ? initial : "")
            .font(.system(size: size * 0.42, weight: .heavy).width(.expanded))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background {
                ZStack {
                    Circle().fill(Theme.hardShadow).offset(x: 2.5, y: 2.5)
                    Circle().fill(Color(hexString: color))
                    if let photo {
                        Image(uiImage: photo).resizable().scaledToFill().frame(width: size, height: size).clipShape(Circle())
                    }
                    Circle().strokeBorder(Theme.outline, lineWidth: Sticker.border)
                }
            }
            .accessibilityHidden(true)
    }
}

/// Avatar eines Fahrers mit seinem Profilbild, sonst mit Anfangsbuchstabe. `id` = Freund oder `CrewRider.me`.
struct RiderAvatar: View {
    @Environment(AppEnvironment.self) private var environment
    let id: String
    let initial: String
    let color: String
    var size: CGFloat = 44

    init(id: String, initial: String, color: String, size: CGFloat = 44) {
        self.id = id
        self.initial = initial
        self.color = color
        self.size = size
    }

    init(rider: CrewRider, size: CGFloat = 44) {
        self.init(id: rider.id, initial: rider.initial, color: rider.color, size: size)
    }

    var body: some View {
        AvatarSticker(initial: initial, color: color, size: size, photo: photo)
    }

    private var photo: UIImage? {
        if id == CrewRider.me { return environment.profilePhoto.image }
        let live = environment.crewLive
        return environment.profilePhoto.friendImage(id, version: live.photoVersion(id), file: live.photoFile(id))
    }
}

/// Dein großer Avatar: Antippen wählt ein Bild aus der Mediathek (System-Auswahl, ohne Berechtigung).
private struct MyPhotoAvatar: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var picked: PhotosPickerItem?
    @State private var failed = false

    var body: some View {
        let photo = environment.profilePhoto.image
        PhotosPicker(selection: $picked, matching: .images) {
            AvatarSticker(initial: environment.crewMe.initial, color: environment.crew.myColor, size: 72, photo: photo)
                .overlay(Circle().strokeBorder(Theme.onAccent, lineWidth: 3))   // die Farbe ist wählbar, auch Gletscherblau
                .overlay(alignment: .bottomTrailing) {
                    Image(systemName: "camera.fill")
                        .font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.ink)
                        .frame(width: 26, height: 26)
                        .background(Circle().fill(Theme.surface).overlay(Circle().strokeBorder(Theme.outline, lineWidth: Sticker.border)))
                }
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(photo == nil ? "Profilbild wählen" : "Profilbild ändern")
        .accessibilityIdentifier("profile.photo")
        .onChange(of: picked) { load() }
        .alert("Das Bild lässt sich nicht öffnen.", isPresented: $failed) { Button("OK") {} }
    }

    private func load() {
        guard let item = picked else { return }
        picked = nil
        Task {
            do {
                guard let data = try await item.loadTransferable(type: Data.self) else { throw CocoaError(.fileReadCorruptFile) }
                try await environment.profilePhoto.set(data)
            } catch { failed = true }
        }
    }
}

// MARK: - Ich

private struct MePage: View {
    @Environment(AppEnvironment.self) private var environment
    let totals: SeasonTotals
    let season: SkiSeason?
    @State private var editing = false

    var body: some View {
        @Bindable var crew = environment.crew
        PageScroll {
            VStack(alignment: .leading, spacing: Spacing.m) {
                HStack(spacing: Spacing.m) {
                    MyPhotoAvatar()
                    VStack(alignment: .leading, spacing: Spacing.xxs) {
                        if editing {
                            TextField("Dein Name", text: $crew.myName)
                                .font(.system(.title2, weight: .heavy).width(.expanded))
                                .textFieldStyle(.plain)
                                .foregroundStyle(Theme.onAccent).tint(Theme.onAccent)
                                .submitLabel(.done)
                                .onSubmit { withAnimation(Motion.enter) { editing = false } }
                                .accessibilityIdentifier("profile.name")
                        } else {
                            Text(crew.myName).appText(.title).foregroundStyle(Theme.onAccent)
                        }
                        Text(totals.days == 1 ? "1 Skitag" : "\(totals.days) Skitage")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.onAccent)
                    }
                    Spacer(minLength: 0)
                    Button { withAnimation(Motion.enter) { editing.toggle() } } label: { Image(systemName: editing ? "checkmark" : "pencil") }
                        .buttonStyle(RoundIconButtonStyle())
                        .accessibilityLabel(editing ? "Fertig" : "Name und Farbe ändern")
                        .accessibilityIdentifier("profile.editName")
                }
                // Farbe und Name ändert man selten: erst nach dem Stift
                if editing { HStack(spacing: Spacing.s) {
                    ForEach(CrewStore.palette, id: \.self) { hex in
                        Button { withAnimation(Motion.bouncy) { crew.myColor = hex } } label: {
                            Circle().fill(Color(hexString: hex))
                                .frame(width: 32, height: 32)
                                .overlay(Circle().strokeBorder(Theme.outline, lineWidth: hex == crew.myColor ? 3 : 1))
                                .scaleEffect(hex == crew.myColor ? 1.15 : 1)
                        }
                        .frame(minWidth: 44, minHeight: 44)
                        .buttonStyle(.pressable)
                        .accessibilityLabel("Farbe")
                        .accessibilityAddTraits(hex == crew.myColor ? .isSelected : [])
                    }
                }
                .transition(.opacity) }
                if editing && environment.profilePhoto.image != nil {
                    Button { withAnimation(Motion.enter) { environment.profilePhoto.remove() } } label: { Label("Profilbild entfernen", systemImage: "trash") }
                        .buttonStyle(SecondaryButtonStyle())
                        .accessibilityIdentifier("profile.removePhoto")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .card(fill: Theme.cobalt)

            HomeRow()

            Text(season.map { "Winter \($0.name)" } ?? "Alle Winter").appText(.title).foregroundStyle(Theme.textPrimary)
            TileGrid(columns: 2) {
                StatTile(title: "Bergab", value: Format.altitude(totals.descent), systemImage: "arrow.down.right", fill: Theme.violetSoft)
                StatTile(title: "Strecke", value: Format.distance(totals.distance), systemImage: "ruler")
                StatTile(title: "Abfahrten", value: "\(totals.runs)", systemImage: "figure.skiing.downhill", fill: Theme.violetSoft)
                StatTile(title: "Spitze", value: Format.speed(totals.records.entry(.topSpeed)?.value ?? 0), systemImage: "gauge.with.dots.needle.67percent")
            }
            Button {
                environment.router.historyPage = .best
                environment.router.tab = .history
            } label: { Label("Bestwerte und Abzeichen", systemImage: "trophy.fill") }
                .buttonStyle(SecondaryButtonStyle())
                .accessibilityIdentifier("profile.best")
        }
    }
}

// MARK: - Freunde

private struct FriendsPage: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var metric: HeadToHead.Metric = .completion

    var body: some View {
        let me = environment.crewMe, friends = environment.crewRiders
        let ranked = CrewRanking.ranked(friends + [me], by: metric)
        PageScroll {
            FriendsSection()

            if let ahead = CrewRanking.ahead(of: me, in: friends).first {
                HStack(spacing: Spacing.m) {
                    RiderAvatar(rider: ahead, size: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(ahead.name) hat dich überholt").font(.subheadline.weight(.bold)).foregroundStyle(Theme.ink)
                        Text("\(percent(ahead)) gegen deine \(percent(me)) der Pisten")
                            .font(.caption.weight(.semibold)).foregroundStyle(Theme.ink.opacity(0.7))
                    }
                    Spacer()
                    Button("Aufholen") {
                        environment.router.tab = .mountain
                        environment.router.mountainPage = .pistes
                    }
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(Theme.ink)
                    .padding(.horizontal, Spacing.m).frame(height: 44)
                    .background { CapsuleSticker(fill: .white, offset: 2) }
                    .buttonStyle(.pressable)
                }
                .card(padding: Spacing.m, fill: Theme.markerSoft)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("crew.overtaken")
            }

            if ranked.contains(where: { $0.id != me.id }) {
                SectionTitle(title: "Rangliste", systemImage: "list.number")
                GroupPicker(selection: $metric, options: [(.completion, String(localized: "Pisten")), (.descent, String(localized: "Bergab")),
                                                          (.topSpeed, String(localized: "Tempo")), (.runs, String(localized: "Fahrten"))])
                    .accessibilityIdentifier("crew.metric")
                LeaderboardCard(riders: ranked, metric: metric)
                if !ranked.contains(where: { $0.id == me.id }) {
                    Text("Nur dieser Winter zählt. Nach deinem ersten Skitag stehst du auch hier.")
                        .font(.footnote).foregroundStyle(Theme.textSecondary)
                }
            }

            FriendSharingCard()
        }
        .onAppear { environment.crew.startLive() }
        .onDisappear { environment.crew.stopLive() }
    }

    private func percent(_ rider: CrewRider) -> String { HeadToHead.Metric.completion.format(rider.stats?.completion ?? 0) }
}

/// Rangliste mit Podest-Farben; du bist hervorgehoben, Freunde öffnen ihr Profil.
private struct LeaderboardCard: View {
    let riders: [CrewRider]
    let metric: HeadToHead.Metric

    var body: some View {
        VStack(spacing: Spacing.xs) {
            ForEach(Array(riders.enumerated()), id: \.element.id) { i, rider in
                if rider.id == CrewRider.me {
                    row(i, rider)
                } else {
                    NavigationLink { FriendProfileView(friendID: rider.id) } label: { row(i, rider) }
                        .buttonStyle(.plain)
                        .accessibilityHint("Öffnet das Profil")
                        .accessibilityIdentifier("crew.rank.\(rider.name)")
                }
            }
        }
        .card(padding: Spacing.m)
        .animation(Motion.bouncy, value: metric)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("crew.leaderboard")
    }

    private func row(_ i: Int, _ rider: CrewRider) -> some View {
        let isMe = rider.id == CrewRider.me
        return HStack(spacing: Spacing.m) {
            Text("\(i + 1)")
                .font(.system(.headline, weight: .heavy).width(.expanded))
                .foregroundStyle(i == 1 ? Theme.onAccent : Theme.ink)
                .frame(width: 32, height: 32)
                .background(Circle().fill(i == 0 ? Theme.marker : i == 1 ? Theme.cobalt : Theme.field)
                    .overlay(Circle().strokeBorder(Theme.outline, lineWidth: 1.5)))
            RiderAvatar(rider: rider, size: 30)
            Text(isMe ? String(localized: "Du") : rider.name)
                .font(.subheadline.weight(.bold)).foregroundStyle(Theme.textPrimary).lineLimit(1)
            if rider.isDemo { StickerChip(text: "Beispiel", fill: Theme.cobaltSoft).scaleEffect(0.85) }
            Spacer(minLength: 0)
            Text(rider.stats.map { metric.format(CrewRanking.value($0, metric)) } ?? "")
                .font(.subheadline.weight(.heavy)).monospacedDigit().foregroundStyle(Theme.textPrimary)
            Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(Theme.textTertiary).opacity(isMe ? 0 : 1)
        }
        .padding(.horizontal, Spacing.s)
        .frame(minHeight: 48)
        .background(RoundedRectangle(cornerRadius: Radius.s, style: .continuous).fill(isMe ? Theme.cobaltSoft : .clear))
        .contentShape(Rectangle())
    }
}

#Preview {
    ProfileView()
        .environment(AppEnvironment.preview)
        .modelContainer(AppEnvironment.preview.modelContainer)
}
