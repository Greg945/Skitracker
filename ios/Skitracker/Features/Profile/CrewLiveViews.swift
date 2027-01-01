import CoreImage.CIFilterBuiltins
import SwiftUI

/// Oben auf der Freunde-Seite: wer ist wo, einladen, Einladung einfügen, Treffpunkt.
struct FriendsSection: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var inviting = false
    @State private var message: String?

    var body: some View {
        let live = environment.crewLive
        VStack(alignment: .leading, spacing: Spacing.m) {
            FriendFallBanner()
            if live.hasFriends { friendList(live) } else { intro }
            // Mit Freunden sind Treffpunkt und Hinzufügen gleich wichtig, ohne zählt nur das Hinzufügen.
            if live.hasFriends, live.meetingPoint == nil {
                HStack(spacing: Spacing.m) {
                    MeetingPointCard()
                    invite("Hinzufügen").buttonStyle(SecondaryButtonStyle())
                }
            } else {
                MeetingPointCard()
                if live.hasFriends {
                    invite("Freund hinzufügen").buttonStyle(SecondaryButtonStyle())
                } else {
                    invite("Freund hinzufügen").buttonStyle(PrimaryButtonStyle())
                }
            }
            if !live.hasFriends {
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
        .sheet(isPresented: $inviting) { FriendInviteSheet() }
    }

    private func invite(_ title: LocalizedStringKey) -> some View {
        Button { inviting = true } label: { Label(title, systemImage: "person.badge.plus") }
            .accessibilityIdentifier("crewLive.invite")
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            Text("Wo sind die anderen?").appText(.title).foregroundStyle(Theme.textPrimary)
            Text("Füge deine Freunde hinzu, dann seht ihr euch gegenseitig live auf der Karte und im Pistenplan. Ohne Konto, mit iPhone und Android.")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(fill: Theme.cobaltSoft)
    }

    private func friendList(_ live: CrewLiveService) -> some View {
        VStack(spacing: 0) {
            HStack {
                Text(live.isOffline ? "Kein Netz, letzter Stand" : "Live").appText(.eyebrow).foregroundStyle(Theme.textSecondary)
                Spacer()
                Button(action: paste) { Image(systemName: "doc.on.clipboard") }
                    .buttonStyle(RoundIconButtonStyle(size: 40))
                    .accessibilityLabel("Einladung einfügen")
                    .accessibilityIdentifier("crewLive.paste")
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
            if shown {
                Menu {
                    Button("Auf der Karte zeigen", systemImage: "map") { environment.router.mapMode = .map; environment.router.tab = .today }
                    Button("Hinführen", systemImage: "location.north.line") { guide(to: friend) }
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
}

/// Unten im Profil eines Freunds.
struct RemoveFriendButton: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    let friend: CrewMember
    @State private var asking = false
    @State private var removing = false
    @State private var problem: String?

    var body: some View {
        VStack(spacing: Spacing.m) {
            if let problem { Banner(text: problem, systemImage: "info.circle", tint: Theme.accentText) }
            Button(role: .destructive) { asking = true } label: { Label(removing ? "Einen Moment …" : "Freund entfernen", systemImage: "person.badge.minus") }
                .buttonStyle(SecondaryButtonStyle(tint: Theme.danger))
                .disabled(removing)
                .accessibilityIdentifier("friend.remove")
        }
        .confirmationDialog("\(friend.name) entfernen?", isPresented: $asking, titleVisibility: .visible) {
            Button("Entfernen", role: .destructive, action: remove)
        } message: {
            Text("Ihr seht euch dann beide nicht mehr. Für einen Neuanfang braucht ihr eine neue Einladung.")
        }
    }

    private func remove() {
        removing = true
        problem = nil
        Task {
            defer { removing = false }
            do {
                try await environment.crewLive.remove(friend)
                dismiss()
            } catch { problem = error.localizedDescription }
        }
    }
}

/// Was Freunde von dir sehen, zugeklappt, weil man es selten ändert. Ist etwas aus, steht es schon in der Zeile.
struct FriendSharingCard: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let live = environment.crewLive
        if live.hasFriends {
            FoldCard("Was Freunde sehen", summary: summary, identifier: "crewLive.sharing") {
                toggle("Meine Position", live.isHidden ? "Du bist unsichtbar" : "Bei laufendem Skitag oder offener Karte",
                       isOn: .init(get: { !live.isHidden }, set: { live.setHidden(!$0) }))
                    .accessibilityIdentifier("crewLive.share")
                toggle("Mein Profilbild", "Verschlüsselt, sonst sehen alle den Buchstaben", isOn: Bindable(environment.crew).sharesPhoto)
                    .accessibilityIdentifier("crewLive.sharePhoto")
                toggle("Meine Werte", "Skitage, Abfahrten, Tempo, Pisten und Bestzeiten", isOn: Bindable(environment.crew).sharesStats)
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
        return environment.crew.sharesStats && environment.crew.sharesPhoto && environment.ratings.isShared ? String(localized: "Alles") : String(localized: "Teilweise")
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
                RiderAvatar(id: id, initial: initial, color: color, size: 36)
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

/// QR-Code und Link für genau eine Person. Hat sie angenommen, kommt gleich der nächste Code.
struct FriendInviteSheet: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    @State private var invite: CrewInvite?
    @State private var qr: UIImage?
    @State private var problem: String?
    @State private var joined: String?
    @State private var attempt = 0
    @State private var friendsAtLoad = 0
    @State private var name = ""

    private var link: URL? { invite?.link() }
    /// Der Code ist verbraucht: von einem neuen Freund oder von jemandem, der schon einer ist.
    private var used: Bool { invite.map { !environment.crewLive.openCodes.contains($0.code) } ?? false }

    var body: some View {
        let live = environment.crewLive
        ScrollView {
            VStack(spacing: Spacing.l) {
                Text("Freund hinzufügen").appText(.title).foregroundStyle(Theme.textPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let joined {
                    Banner(text: joined, systemImage: "checkmark.circle.fill", tint: Theme.accentText)
                        .accessibilityIdentifier("crewLive.joined")
                }
                if environment.crew.needsName {
                    OwnNameField(name: $name)
                    Button("Weiter") {
                        environment.crew.myName = name.trimmingCharacters(in: .whitespaces)
                        attempt += 1
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                    .accessibilityIdentifier("crewLive.nameDone")
                } else {
                    code.card()
                    Text("Dein Freund scannt den Code mit der Kamera, oder du schickst den Link. Gilt 24 Stunden und für eine Person.")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if let link {
                    ShareLink(item: link, message: Text("Werde mein Freund in Skitracker, dann sehen wir uns live auf der Piste.")) {
                        Label("Link schicken", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .accessibilityIdentifier("crewLive.shareLink")
                    // ShareLink meldet nicht, ob wirklich geschickt wurde: Nach dem Antippen gibt es beim nächsten Mal einen neuen Code
                    .simultaneousGesture(TapGesture().onEnded { if let invite { live.inviteShared(invite.code) } })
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
            joined = String(localized: "\(friend.name) ist jetzt dein Freund! Hier ist der Code für den Nächsten.")
        }
        .onChange(of: used) {
            guard used else { return }
            if live.friends.count == friendsAtLoad { joined = String(localized: "Ihr seid schon befreundet. Hier ist ein neuer Code.") }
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
        (invite, qr, problem) = (nil, nil, nil)
        friendsAtLoad = environment.crewLive.friends.count
        do {
            let new = try await environment.crewLive.makeInvite()
            invite = new
            qr = Self.qrCode(new.link().absoluteString)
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
private struct OwnNameField: View {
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

/// Nachfrage nach dem Öffnen eines Einladungslinks: Erst mit „Freund hinzufügen“ wird etwas geteilt.
struct FriendJoinSheet: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    let invite: CrewInvite
    @State private var joining = false
    @State private var problem: String?
    @State private var name = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.l) {
                Text("Freundschaftseinladung").appText(.title).foregroundStyle(Theme.textPrimary)
                Text("Dein Freund sieht dann deinen Namen, dein Profilbild, deine Werte vom Winter und deine Position, solange dein Skitag läuft oder du die Karte offen hast. Du siehst dasselbe von ihm. Ausschalten geht jederzeit.")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.textSecondary)
                OwnNameField(name: $name)
                if let problem { Banner(text: problem, systemImage: "info.circle", tint: Theme.accentText) }
                Button { join() } label: {
                    if joining { ProgressView().tint(.white) } else { Label("Freund hinzufügen", systemImage: "person.badge.plus") }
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

#Preview("Freunde") {
    PageScroll { FriendsSection() }.environment(AppEnvironment.preview)
}

#Preview("Einladung") {
    FriendJoinSheet(invite: CrewInvite(crewID: "", key: "", code: "")).environment(AppEnvironment.preview)
}
