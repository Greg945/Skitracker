import CoreTransferable
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// Berg → Übersicht → KI-Technikanalyse: Einer filmt, einer fährt, Gemini vergleicht Video und Messwerte.
struct CoachView: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var checksClock = false
    @State private var film: FilmTarget?
    @State private var picksFile = false
    @State private var editsKey = false
    @State private var opened: String?
    @State private var problem: String?
    @State private var picked: PhotosPickerItem?
    @State private var imports = false

    private struct FilmTarget: Identifiable {
        var friend: CrewMember?
        var id: String { friend?.id ?? "" }
    }

    var body: some View {
        let coach = environment.coach
        PageScroll(spacing: Spacing.m) {
            CoachNote("Zum Ausprobieren: Einer filmt, der andere fährt mit laufendem Skitag. Gemini vergleicht das Video mit den Messwerten und sagt, was schon gut ist und was du verbessern kannst.")
            whom
            if let part = coach.exchange.receiving { CoachNote("Ein Clip kommt gerade an, \(Int((part * 100).rounded())) % …") }
            Button { picksFile = true } label: { Label("Clip von mir öffnen", systemImage: "folder") }
                .buttonStyle(SecondaryButtonStyle())
                .accessibilityIdentifier("coach.open")
            PhotosPicker(selection: $picked, matching: .videos, preferredItemEncoding: .current) {
                Label(imports ? "Video wird geladen …" : "Normales Video auswählen", systemImage: "photo.on.rectangle")
            }
            .buttonStyle(SecondaryButtonStyle())
            .disabled(imports)
            .accessibilityIdentifier("coach.video")
            CoachNote("Ein normales Video wird ohne Messwerte ausgewertet, nur nach dem Bild. Bist du darauf mit laufendem Skitag gefahren, kannst du die Messwerte danach dazuschalten. Von längeren Videos zählt die erste Minute.")
            clockCard
            keyCard
            SectionTitle(title: "Clips", systemImage: "film")
            if coach.entries.isEmpty {
                CoachNote("Noch kein Clip.")
            } else {
                VStack(spacing: Spacing.m) { ForEach(coach.entries) { row($0) } }.card()
            }
            steps
        }
        .appScreen()
        .navigationTitle("KI-Technikanalyse")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .accessibilityIdentifier("coach.screen")
        .task {
            coach.exchangeClips(force: true)
            await checkClock(olderThan: 300)
        }
        .navigationDestination(item: $opened) { CoachClipView(id: $0) }
        .fullScreenCover(item: $film) { target in CoachFilmView(friend: target.friend) { opened = $0 } }
        .sheet(isPresented: $editsKey) { CoachKeySheet() }
        .fileImporter(isPresented: $picksFile, allowedContentTypes: [.item]) { result in
            guard case .success(let url) = result else { return }
            Task {
                do { opened = try await coach.open(url).id } catch { problem = AppEnvironment.clipProblem(error) }
            }
        }
        .onChange(of: picked) { importPicked() }
        .alert("Das hat nicht geklappt", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("OK") {}
        } message: { Text(problem ?? "") }
    }

    /// Freund antippen und filmen. Ohne Freunde bleibt der Knopf wie bisher.
    @ViewBuilder private var whom: some View {
        let friends = environment.crewLive.friends
        if friends.isEmpty {
            Button { film = FilmTarget() } label: { Label("Jemanden filmen", systemImage: "video.fill") }
                .buttonStyle(PrimaryButtonStyle())
                .accessibilityIdentifier("coach.film")
            CoachNote("Füge deine Freunde hinzu (Profil → Freunde), dann geht der Clip nach dem Filmen von selbst an deinen Freund.")
        } else {
            SectionTitle(title: "Wen filmst du?", systemImage: "video.fill")
            VStack(spacing: Spacing.m) {
                ForEach(friends) { friend in FriendChoice(friend: friend, systemImage: "video.fill") { film = FilmTarget(friend: friend) } }
            }
            .card()
            CoachNote("Der Clip geht nach dem Filmen von selbst an deinen Freund, verschlüsselt über euren Server.")
            Button { film = FilmTarget() } label: { Label("Jemand anderen filmen", systemImage: "video") }
                .buttonStyle(SecondaryButtonStyle())
                .accessibilityIdentifier("coach.film")
        }
    }

    private func importPicked() {
        guard let item = picked else { return }
        picked = nil
        imports = true
        Task {
            defer { imports = false }
            do {
                guard let movie = try await item.loadTransferable(type: PickedVideo.self) else { throw HeliumError(String(localized: "Das Video lässt sich nicht öffnen.")) }
                defer { try? FileManager.default.removeItem(at: movie.url) }
                opened = try await environment.coach.addVideo(movie.url).id
            } catch {
                problem = (error as? HeliumError)?.message ?? String(localized: "Das Video lässt sich nicht öffnen.")
            }
        }
    }

    private func checkClock(olderThan seconds: Double) async {
        checksClock = true
        await environment.coach.syncClock(olderThan: seconds)
        checksClock = false
    }

    private var clockCard: some View {
        let clock = environment.coach.clock.flatMap { Date.now.timeIntervalSince1970 - $0.measuredAt < 86_400 ? $0 : nil }
        return HStack(spacing: Spacing.s) {
            Image(systemName: clock == nil ? "clock.badge.exclamationmark" : "checkmark.circle.fill")
                .foregroundStyle(clock == nil ? Theme.warning : Theme.success)
            VStack(alignment: .leading, spacing: 2) {
                Text(checksClock ? "Uhr wird verglichen …" : clock == nil ? "Uhr noch nicht abgeglichen" : "Uhr ist abgeglichen").fontWeight(.semibold)
                if let clock {
                    CoachNote("Auf etwa \(max(1, Int((clock.uncertainty * 1000).rounded()))) ms genau, geprüft um \(Date(timeIntervalSince1970: clock.measuredAt).formatted(date: .omitted, time: .shortened))")
                } else {
                    CoachNote("Braucht kurz Internet. Ohne Abgleich können Video und Messwerte verrutschen.")
                }
            }
            Spacer(minLength: 0)
            if !checksClock { Button("Prüfen") { Task { await checkClock(olderThan: 0) } }.foregroundStyle(Theme.accentText) }
        }
        .foregroundStyle(Theme.textPrimary)
        .card()
    }

    private var keyCard: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Gemini-Schlüssel").fontWeight(.semibold)
                CoachNote(environment.coach.hasKey ? "Eingetragen, liegt nur auf diesem iPhone" : "Fehlt noch. Den braucht nur, wer die Auswertung macht.")
            }
            Spacer(minLength: 0)
            Button(environment.coach.hasKey ? "Ändern" : "Eintragen") { editsKey = true }
                .foregroundStyle(Theme.accentText)
                .accessibilityIdentifier("coach.key")
        }
        .foregroundStyle(Theme.textPrimary)
        .card()
    }

    private func row(_ entry: CoachEntry) -> some View {
        Button { opened = entry.id } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.title).fontWeight(.semibold).foregroundStyle(Theme.textPrimary)
                    CoachNote("\(Int(entry.header.duration.rounded())) s · \(entry.isPlainVideo ? (entry.wantsRide ? "normales Video mit Messwerten" : "normales Video") : entry.received ? "von \(entry.header.filmer ?? "jemand anderem")" : "selbst gefilmt")\(entry.report == nil ? "" : " · ausgewertet")\(entry.deliveryText(environment.coach.exchange).map { " · " + $0 } ?? "")")
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").foregroundStyle(Theme.textTertiary)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    private var steps: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            SectionTitle(title: "So geht’s", systemImage: "list.number")
            step(1, "Wer fährt: im Akku-Profil „Technik“ oder „Maximal“ wählen und den Skitag starten. Sonst fehlen die Schwungdaten.")
            step(2, "Wer filmt: hier den Freund antippen und filmen. Am besten von unten oder von der Seite, 10 bis 30 Sekunden, den Fahrer groß im Bild.")
            step(3, "Der Clip geht von selbst an den Freund, sobald beide Netz haben. Er bekommt eine Mitteilung.")
            step(4, "Wer gefahren ist: Clip öffnen und „Auswerten“ antippen.")
            CoachNote("Seid ihr in der App nicht befreundet: den Clip mit „Clip schicken“ teilen, in WhatsApp als Dokument. Als normales Video ginge die Uhrzeit verloren.")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private func step(_ number: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.s) {
            Text("\(number).").fontWeight(.bold).foregroundStyle(Theme.accentText)
            Text(text).font(.subheadline).foregroundStyle(Theme.textPrimary)
        }
    }
}

/// Video aus der Mediathek, als eigene Kopie: Das Original gehört iOS und verschwindet nach dem Übergeben.
nonisolated private struct PickedVideo: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .movie) { received in
            let copy = FileManager.default.temporaryDirectory.appending(path: "picked-\(UUID().uuidString).\(received.file.pathExtension)")
            try FileManager.default.copyItem(at: received.file, to: copy)
            return PickedVideo(url: copy)
        }
    }
}

/// Eigener Schlüssel für Gemini, liegt nur im Schlüsselbund.
struct CoachKeySheet: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    @State private var key = ""

    var body: some View {
        let empty = key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        NavigationStack {
            Form {
                Section {
                    SecureField("Schlüssel", text: $key)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .accessibilityIdentifier("coach.key.field")
                    if let page = URL(string: "https://aistudio.google.com/apikey") { Link("Google AI Studio öffnen", destination: page) }
                } footer: {
                    Text("Den Schlüssel erstellst du in Google AI Studio mit deinem Google-Konto. Google erlaubt das erst ab 18. Er bleibt im Schlüsselbund dieses iPhones.")
                }
                if environment.coach.hasKey {
                    Button("Schlüssel löschen", role: .destructive) {
                        environment.coach.setKey(nil)
                        dismiss()
                    }
                }
            }
            .appScreen()
            .navigationTitle("Gemini-Schlüssel")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Sichern") {
                        environment.coach.setKey(key)
                        dismiss()
                    }
                    .disabled(empty)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

/// Freund zum Antippen: Kreis, Name, Symbol.
struct FriendChoice: View {
    let friend: CrewMember
    let systemImage: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Spacing.m) {
                RiderAvatar(id: friend.id, initial: friend.initial, color: friend.color, size: 36)
                Text(friend.name).fontWeight(.semibold).foregroundStyle(Theme.textPrimary).lineLimit(1)
                Spacer(minLength: 0)
                Image(systemName: systemImage).foregroundStyle(Theme.accentText)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("coach.friend.\(friend.name)")
    }
}

/// Kleiner grauer Hinweis.
struct CoachNote: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).font(.subheadline).foregroundStyle(Theme.textSecondary).fixedSize(horizontal: false, vertical: true)
    }
}

extension CoachEntry {
    /// Wo der Clip gerade steckt; nil = geht an niemanden.
    func deliveryText(_ exchange: ClipExchange) -> String? {
        guard let d = delivery else { return nil }
        if d.sent { return "an \(d.name) geschickt" }
        if d.problem != nil { return "nicht verschickt" }
        guard let part = exchange.sending[id] else { return "wartet, für \(d.name)" }
        return part > 0 ? "geht an \(d.name), \(Int((part * 100).rounded())) %" : "geht an \(d.name) …"
    }

    /// Aufnahmezeit eines normalen Videos, „29. Dezember um 10:42:07“
    var recordedText: String? {
        recordedAt.map { t in
            let format = DateFormatter()
            format.locale = Locale(identifier: "de_AT")
            format.dateFormat = "d. MMMM 'um' HH:mm:ss"
            return format.string(from: Date(timeIntervalSince1970: t))
        }
    }

    /// „29. Dezember, 10:42 Uhr“
    var title: String {
        let date = Date(timeIntervalSince1970: header.start), german = Locale(identifier: "de_AT")
        return date.formatted(.dateTime.day().month(.wide).locale(german)) + ", " + date.formatted(.dateTime.hour().minute().locale(german)) + " Uhr"
    }
}

#Preview {
    NavigationStack { CoachView() }
        .environment(AppEnvironment.preview)
}
