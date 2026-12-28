import SwiftData
import SwiftUI

/// Skitag zu Strava bringen: legt eine FIT-Datei in „Dateien → Skitracker → Strava“ ab und öffnet Stravas Seite zum Hochladen.
/// Ohne Anmeldung in der App, denn Stravas Schnittstelle gibt es nur mit bezahltem Abo.
struct StravaExportView: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.openURL) private var openURL
    let day: SkiDayRecord
    @AppStorage("strava.sport") private var sport = FITActivity.Sport.ski
    @State private var file: URL?
    @State private var failed = false

    static let uploadPage = URL(string: "https://www.strava.com/upload/select")!

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.l) {
                GroupPicker(selection: $sport, options: [(.ski, String(localized: "Ski")), (.snowboard, String(localized: "Snowboard"))])
                    .accessibilityIdentifier("strava.sport")
                VStack(alignment: .leading, spacing: Spacing.m) {
                    step(1, "Tippe auf „Strava öffnen“ und melde dich im Browser an.")
                    step(2, "Tippe dort auf „Datei auswählen“.")
                    if let file {
                        step(3, "Wähle Skitracker → Strava → \(file.lastPathComponent).")
                    } else {
                        step(3, "Wähle Skitracker → Strava und die Datei dieses Tages.")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .card()
                if failed {
                    Banner(text: "Die Datei ließ sich nicht erstellen. Hat der Tag Trackpunkte, und ist noch Speicher frei?",
                           systemImage: "exclamationmark.triangle", tint: Theme.accentText)
                } else if let file {
                    Button { openURL(Self.uploadPage) } label: { Label("Strava öffnen", systemImage: "arrow.up.right.square") }
                        .buttonStyle(PrimaryButtonStyle())
                        .accessibilityIdentifier("strava.open")
                    ShareLink(item: file) { Label("Datei teilen", systemImage: "square.and.arrow.up") }
                        .buttonStyle(SecondaryButtonStyle())
                        .accessibilityIdentifier("strava.share")
                } else {
                    ProgressView("Datei wird erstellt …").frame(maxWidth: .infinity, minHeight: 56)
                }
                Text("Zeigt Strava nach dem Anmelden die Startseite, tippe hier noch einmal auf „Strava öffnen“. Die Datei enthält deinen genauen Weg mit Uhrzeit. Wer ihn sieht, stellst du bei Strava ein.")
                    .font(.footnote).foregroundStyle(Theme.textSecondary)
            }
            .padding(Spacing.l)
        }
        .appScreen()
        .navigationTitle("Zu Strava")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: sport) { await create() }
    }

    private func step(_ number: Int, _ text: LocalizedStringKey) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.m) {
            Text("\(number)").font(.headline.weight(.heavy)).monospacedDigit().foregroundStyle(Theme.accentText)
            Text(text).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.textPrimary)
        }
        .accessibilityElement(children: .combine)
    }

    private func create() async {
        file = nil
        failed = false
        let name = FITActivity.fileName(for: day.startDate), sport = sport
        let distance = day.distance, ascent = day.ascent, descent = day.descent, maxSpeed = day.maxSpeed
        let points = await environment.repository.track(of: day).points
        guard !Task.isCancelled else { return }
        let url = await Task.detached(priority: .userInitiated) { () -> URL? in
            let activity = FITActivity(points: points, sport: sport, distance: distance, ascent: ascent, descent: descent, maxSpeed: maxSpeed)
            let folder = URL.documentsDirectory.appending(path: "Strava")
            guard let data = activity.data() else { return nil }
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let url = folder.appending(path: name)
                try data.write(to: url, options: .atomic)
                return url
            } catch { return nil }
        }.value
        guard !Task.isCancelled else { return }
        file = url
        failed = url == nil
    }
}

#Preview {
    let environment = AppEnvironment.preview
    NavigationStack { StravaExportView(day: SkiDayRecord(startDate: .now, isActive: false)) }
        .environment(environment)
        .modelContainer(environment.modelContainer)
}
