import CoreImage.CIFilterBuiltins
import SwiftUI

/// Live-Crew oben auf der Crew-Seite: einladen, wer ist wo, unsichtbar, verlassen.
struct CrewLiveSection: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var inviting = false
    @State private var confirmLeave = false
    @State private var removing: CrewMember?
    @State private var message: String?

    var body: some View {
        let live = environment.crewLive
        VStack(alignment: .leading, spacing: Spacing.m) {
            FriendFallBanner()
            if live.isMember { memberList(live) } else { intro }
            // Mit Freunden sind Treffpunkt und Einladen gleich wichtig, ohne zählt nur das Einladen.
            if live.isMember, !live.friends.isEmpty, live.meetingPoint == nil {
                HStack(spacing: Spacing.m) {
                    MeetingPointCard()
                    invite("Einladen").buttonStyle(SecondaryButtonStyle())
                }
            } else {
                MeetingPointCard()
                if live.friends.isEmpty {
                    invite(live.isMember ? "Freund einladen" : "Freunde einladen").buttonStyle(PrimaryButtonStyle())
                } else {
                    invite("Freund einladen").buttonStyle(SecondaryButtonStyle())
                }
            }
            if !live.isMember {
                Button(action: paste) { Label("Einladung einfügen", systemImage: "doc.on.clipboard") }
                    .buttonStyle(SecondaryButtonStyle())
                    .accessibilityIdentifier("crewLive.paste")
            }
            if let text = message ?? live.notice {
                Banner(text: text, systemImage: "info.circle", tint: Theme.accentText)
            }
        }
        .onAppear { environment.compass.start() }
        .onDisappear { environment.compass.stop() }
        .sheet(isPresented: $inviting) { CrewInviteSheet() }
        .confirmationDialog("Crew verlassen?", isPresented: $confirmLeave, titleVisibility: .visible) {
            Button("Verlassen", role: .destructive) { run { try await live.leave() } }
        } message: {
            Text("Ihr seht euch dann nicht mehr auf der Karte. Zurück kommst du nur mit einer neuen Einladung.")
        }
        .confirmationDialog("\(removing?.name ?? "") entfernen?", isPresented: .init(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                            titleVisibility: .visible, presenting: removing) { member in
            Button("Entfernen", role: .destructive) { run { try await live.remove(member) } }
        }
    }

    private func invite(_ title: LocalizedStringKey) -> some View {
        Button { inviting = true } label: { Label(title, systemImage: "qrcode") }
            .accessibilityIdentifier("crewLive.invite")
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            Text("Wo sind die anderen?").appText(.title).foregroundStyle(Theme.textPrimary)
            Text("Lade deine Freunde ein, dann seht ihr euch gegenseitig live auf der Karte und im Pistenplan. Ohne Konto, mit iPhone und Android.")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(fill: Theme.cobaltSoft)
    }

    private func memberList(_ live: CrewLiveService) -> some View {
        VStack(spacing: 0) {
            HStack {
                Text(live.isOffline ? "Kein Netz, letzter Stand" : "Live").appText(.eyebrow).foregroundStyle(Theme.textSecondary)
                Spacer()
                Menu {
                    Button("Einladung einfügen", systemImage: "doc.on.clipboard", action: paste)
                    Button("Crew verlassen", systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) { confirmLeave = true }
                } label: {
                    Image(systemName: "ellipsis")
                }
                .buttonStyle(RoundIconButtonStyle(size: 40))
                .accessibilityLabel("Mehr")
                .accessibilityIdentifier("crewLive.menu")
            }
            if live.friends.isEmpty {
                Text("Noch bist du allein. Zeig den QR-Code oder schick den Link.")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, Spacing.s)
            }
            ForEach(live.friends) { friend in
                if friend.id != live.friends.first?.id { Divider().overlay(Theme.stroke) }
                row(friend, live)
            }
        }
        .card(padding: Spacing.m)
    }

    private func row(_ friend: CrewMember, _ live: CrewLiveService) -> some View {
        let shown = friend.shownPosition(at: live.clock) != nil
        return HStack(spacing: Spacing.m) {
            FriendLink(id: friend.id, name: friend.name, initial: friend.initial, color: friend.color, status: friend.statusText(at: live.clock))
            if shown || live.isOwner {
                Menu {
                    if shown {
                        Button("Auf der Karte zeigen", systemImage: "map") { environment.router.mapMode = .map; environment.router.tab = .today }
                        Button("Hinführen", systemImage: "location.north.line") { guide(to: friend) }
                    }
                    if live.isOwner {
                        Button("Aus der Crew entfernen", systemImage: "person.badge.minus", role: .destructive) { removing = friend }
                    }
                } label: { Image(systemName: "ellipsis") }
                    .buttonStyle(RoundIconButtonStyle(size: 40))
                    .accessibilityLabel("Mehr zu \(friend.name)")
            }
        }
        .padding(.vertical, Spacing.s)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("crewLive.friend.\(friend.name)")
    }

    private func guide(to friend: CrewMember) {
        message = nil
        guard let goal = friend.shownPosition(at: environment.crewLive.clock)?.point else { return }
        Task { message = await environment.guide(to: goal, name: friend.name) }
    }

    private func paste() {
        message = nil
        if !environment.crewLive.open(UIPasteboard.general.string ?? "") {
            message = String(localized: "In der Zwischenablage ist keine Einladung. Kopiere zuerst den ganzen Link.")
        }
    }

    private func run(_ action: @escaping () async throws -> Void) {
        message = nil
        Task {
            do { try await action() } catch { message = error.localizedDescription }
        }
    }
}

/// Was die Crew von dir sieht, zugeklappt, weil man es selten ändert. Ist etwas aus, steht es schon in der Zeile.
struct CrewSharingCard: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let live = environment.crewLive
        if live.isMember {
            FoldCard("Was die Crew sieht", summary: summary, identifier: "crewLive.sharing") {
                toggle("Meine Position", live.isHidden ? "Du bist unsichtbar" : "Bei laufendem Skitag oder offener Karte",
                       isOn: .init(get: { !live.isHidden }, set: { live.setHidden(!$0) }))
                    .accessibilityIdentifier("crewLive.share")
                toggle("Meine Werte", "Skitage, Abfahrten, Tempo und Pisten", isOn: Bindable(environment.crew).sharesStats)
                    .accessibilityIdentifier("crewLive.shareStats")
                toggle("Meine Bewertungen", "Sterne, Kommentare und Zustand der Pisten", isOn: Bindable(environment.ratings).isShared)
                    .accessibilityIdentifier("crewLive.shareRatings")
                Divider().overlay(Theme.stroke)
                demo
            }
        } else {
            demo.card(padding: Spacing.m)
        }
    }

    private var demo: some View {
        toggle("Beispielfreund Alex", "Fährt zum Ausprobieren mit", isOn: Bindable(environment.crew).showDemoFriend)
            .accessibilityIdentifier("crew.demoToggle")
    }

    private var summary: String {
        if environment.crewLive.isHidden { return String(localized: "Unsichtbar") }
        return environment.crew.sharesStats && environment.ratings.isShared ? String(localized: "Alles") : String(localized: "Teilweise")
    }

    private func toggle(_ title: LocalizedStringKey, _ detail: LocalizedStringKey, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.bold)).foregroundStyle(Theme.textPrimary)
                Text(detail).font(.caption.weight(.semibold)).foregroundStyle(Theme.textSecondary)
            }
        }
        .tint(Theme.cobalt)
    }
}

/// Zeile eines Freunds: Antippen öffnet sein Profil.
struct FriendLink: View {
    let id: String
    let name: String
    let initial: String
    let color: String
    let status: String

    var body: some View {
        NavigationLink { FriendProfileView(friendID: id) } label: {
            HStack(spacing: Spacing.m) {
                AvatarSticker(initial: initial, color: color, size: 36)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: Spacing.xs) {
                        Text(name).font(.subheadline.weight(.bold)).foregroundStyle(Theme.textPrimary).lineLimit(1)
                        Image(systemName: "chevron.right").font(.caption2.weight(.bold)).foregroundStyle(Theme.textTertiary)
                    }
                    Text(status).font(.caption.weight(.semibold)).monospacedDigit().foregroundStyle(Theme.textSecondary).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Öffnet das Profil")
        .accessibilityIdentifier("crew.profile.\(name)")
    }
}

/// QR-Code und Link für genau eine Person. Ist sie beigetreten, kommt gleich der nächste Code.
struct CrewInviteSheet: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    @State private var link: URL?
    @State private var qr: UIImage?
    @State private var problem: String?
    @State private var joined: String?
    @State private var attempt = 0
    @State private var name = ""

    var body: some View {
        let live = environment.crewLive
        ScrollView {
            VStack(spacing: Spacing.l) {
                Text("Freund einladen").appText(.title).foregroundStyle(Theme.textPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let joined {
                    Banner(text: joined, systemImage: "checkmark.circle.fill", tint: Theme.accentText)
                        .accessibilityIdentifier("crewLive.joined")
                }
                if environment.crew.needsName {
                    CrewNameField(name: $name)
                    Button("Weiter") {
                        environment.crew.myName = name.trimmingCharacters(in: .whitespaces)
                        attempt += 1
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                    .accessibilityIdentifier("crewLive.nameDone")
                } else {
                    code.card()
                    Text("Mit der Kamera scannen oder den Link schicken. Gilt 24 Stunden und für eine Person.")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if let link {
                    ShareLink(item: link, message: Text("Komm in meine Skitracker-Crew, dann sehen wir uns live auf der Piste.")) {
                        Label("Link schicken", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .accessibilityIdentifier("crewLive.shareLink")
                }
                Button("Fertig") { dismiss() }.buttonStyle(SecondaryButtonStyle())
            }
            .padding(Spacing.l)
        }
        .background { AppBackground() }
        .presentationDragIndicator(.visible)
        .task(id: attempt) { await load() }
        .onAppear { live.isInviting = true }
        .onDisappear { live.isInviting = false }
        .onChange(of: live.friends) { old, new in
            guard let friend = new.first(where: { f in !old.contains { $0.id == f.id } }) else { return }
            joined = String(localized: "\(friend.name) ist dabei! Hier ist der Code für den Nächsten.")
            attempt += 1
        }
        .sensoryFeedback(.success, trigger: joined)
    }

    @ViewBuilder
    private var code: some View {
        if let qr {
            Image(uiImage: qr)
                .interpolation(.none)
                .resizable()
                .scaledToFit()
                .frame(maxWidth: 280)
                .frame(maxWidth: .infinity)
                .accessibilityLabel("QR-Code der Einladung")
                .accessibilityIdentifier("crewLive.qr")
        } else if let problem {
            VStack(spacing: Spacing.m) {
                Text(problem).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.textPrimary).multilineTextAlignment(.center)
                Button("Nochmal versuchen") { attempt += 1 }.buttonStyle(SecondaryButtonStyle())
            }
            .frame(maxWidth: .infinity, minHeight: 240)
        } else {
            ProgressView().frame(maxWidth: .infinity, minHeight: 280)
        }
    }

    private func load() async {
        guard !environment.crew.needsName else { return }
        (link, qr, problem) = (nil, nil, nil)
        do {
            let url = try await environment.crewLive.makeInvite().link()
            link = url
            qr = Self.qrCode(url.absoluteString)
        } catch {
            problem = error.localizedDescription
        }
    }

    static func qrCode(_ text: String) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let image = filter.outputImage, let cg = CIContext().createCGImage(image, from: image.extent) else { return nil }
        return UIImage(cgImage: cg)
    }
}

/// So heißt du auf der Karte der anderen.
private struct CrewNameField: View {
    @Binding var name: String

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Text("Dein Name").appText(.eyebrow).foregroundStyle(Theme.textSecondary)
            TextField("So sehen dich die anderen", text: $name)
                .font(.system(.title3, weight: .bold))
                .textContentType(.givenName)
                .submitLabel(.done)
                .accessibilityIdentifier("crewLive.name")
        }
        .card()
    }
}

/// Nachfrage nach dem Öffnen eines Einladungslinks: Erst mit „Beitreten“ wird etwas geteilt.
struct CrewJoinSheet: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    let invite: CrewInvite
    @State private var joining = false
    @State private var problem: String?
    @State private var name = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.l) {
                Text("Komm in die Crew").appText(.title).foregroundStyle(Theme.textPrimary)
                Text("Alle in der Crew sehen dann deinen Namen, deine Werte vom Winter und deine Position, solange dein Skitag läuft oder du die Karte offen hast. Du siehst ihre. Ausschalten geht jederzeit.")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.textSecondary)
                CrewNameField(name: $name)
                if environment.crewLive.isMember {
                    Banner(text: String(localized: "Du verlässt dafür deine jetzige Crew."), systemImage: "info.circle", tint: Theme.accentText)
                }
                if let problem { Banner(text: problem, systemImage: "info.circle", tint: Theme.accentText) }
                Button { join() } label: {
                    if joining { ProgressView().tint(.white) } else { Label("Beitreten", systemImage: "person.badge.plus") }
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(joining || name.trimmingCharacters(in: .whitespaces).isEmpty)
                .accessibilityIdentifier("crewLive.join")
                Button("Nicht jetzt") { dismiss() }.buttonStyle(SecondaryButtonStyle())
            }
            .padding(Spacing.l)
        }
        .background { AppBackground() }
        .presentationDragIndicator(.visible)
        .interactiveDismissDisabled(joining)
        .onAppear { if !environment.crew.needsName { name = environment.crew.myName } }
    }

    private func join() {
        joining = true
        problem = nil
        environment.crew.myName = name.trimmingCharacters(in: .whitespaces)
        Task {
            defer { joining = false }
            do {
                try await environment.crewLive.join(invite)
                dismiss()
            } catch {
                problem = error.localizedDescription
            }
        }
    }
}

#Preview("Crew") {
    PageScroll { CrewLiveSection() }.environment(AppEnvironment.preview)
}

#Preview("Beitreten") {
    CrewJoinSheet(invite: CrewInvite(crewID: "", key: "", code: "")).environment(AppEnvironment.preview)
}
