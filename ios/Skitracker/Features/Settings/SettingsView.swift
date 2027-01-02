import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    @State private var replays: [ReplayCatalog.Item] = []
    @State private var exportDocument: BackupDocument?
    @State private var showExporter = false
    @State private var showImporter = false
    @State private var isImporting = false
    @State private var backupMessage: String?

    private static let speeds: [(String, Double)] = [("1×", 1), ("60×", 60), ("300×", 300), ("Sofort", 0)]
    @State private var query: String

    init(query: String = "") { _query = State(initialValue: query) }

    var body: some View {
        NavigationStack {
            form
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Fertig") { dismiss() }
                            .accessibilityIdentifier("settings.done")
                    }
                }
        }
    }

    private var form: some View {
        Form {
                Group {
                    if query.trimmingCharacters(in: .whitespaces).isEmpty { allSections } else { searchResults }
                }
                .themedRow()
            }
            .appScreen()
            .navigationTitle("Einstellungen")
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Einstellung suchen")
            .task { replays = environment.replayCatalog.items() }
            .task {
                guard !environment.tracking.isRecording else { return }
                await environment.updates.checkIfDue(after: UpdateService.settingsInterval)
            }
    }

    private var backupPage: some View {
        SettingsPage(title: "Skitage sichern") {
            BackupSection(message: $backupMessage, isImporting: isImporting, onExport: exportBackup) { showImporter = true }
        }
        .fileExporter(isPresented: $showExporter, document: exportDocument,
                      contentType: .json, defaultFilename: BackupService.suggestedFileName()) { result in
            if case .failure(let error) = result { backupMessage = error.localizedDescription }
            else { backupMessage = "Backup gespeichert."; environment.autoBackup.noteExport() }
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.json]) { importBackup($0) }
    }

    /// Fünf Gruppen nach Frage: Was misst sie? Was meldet sie? Wo ist Zuhause? Meine Daten. Die App selbst.
    @ViewBuilder
    private var allSections: some View {
        // Oben nur, wenn es wirklich etwas Neues gibt
        if environment.updates.available != nil { UpdateSection() }

        Section("Skitag") {
            row(.readiness)
            row(.power)
            row(.automation)
        }

        Section("Nach der Abfahrt") {
            row(.ratingReminder)
            row(.runVoice)
            row(.lockScreen)
        }

        Section {
            row(.homeBase)
            row(.homeReminder)
            row(.navigationVoice)
        } header: {
            Text("Unterwegs")
        } footer: {
            Text("Die Erinnerung kommt eine halbe Stunde, bevor der letzte Weg nach Hause schließt.")
        }

        Section("Freunde") { row(.demoFriend) }

        Section("Daten und Karte") {
            row(.backup)
            row(.sunWeather)
            row(.mapOnline)
        }

        Section("App") {
            if environment.updates.available == nil { UpdateRow() }
            row(.whatsNew)
            row(.signature)
            row(.sources)
            NavigationLink { developerPage } label: {
                SettingsRow(title: "Entwickler", systemImage: "hammer.fill", tint: Theme.lift,
                            value: environment.settings.replayFileName != nil || environment.settings.walkingTest ? String(localized: "Testmodus an") : nil)
            }
            .accessibilityIdentifier("settings.developer")
        }
    }

    private var developerPage: some View {
        SettingsPage(title: "Entwickler") {
            Section("Sensoren") {
                row(.sensorLab)
                row(.sensorsLive)
                row(.barometer)
            }
            Section("Erkennung") {
                row(.replayCheck)
                row(.detectionLab)
                row(.fusionCompare)
            }
            Section("Testen und Fehler suchen") {
                row(.testMode)
                row(.replayDiagnostics)
                row(.recordingLog)
            }
        }
    }

    /// Treffer der Suche: Zeilen der Hauptseite direkt bedienbar, der Rest als Link zur Unterseite.
    @ViewBuilder
    private var searchResults: some View {
        let hits = SettingsItem.matching(query)
        let rows = hits.filter { $0 != .update }   // bringt seinen eigenen Abschnitt mit
        if hits.isEmpty {
            ContentUnavailableView.search(text: query)
                .accessibilityIdentifier("settings.search.empty")
        }
        if !rows.isEmpty {
            Section { ForEach(rows) { row($0) } }
        }
        if hits.contains(.update) { UpdateSection() }
    }

    /// `AnyView`, weil der Typ aller Zeilen zusammen so groß würde, dass die App beim Öffnen abstürzt (Stapelüberlauf beim
    /// Auflösen, am iPhone gemessen).
    private func row(_ item: SettingsItem) -> AnyView { AnyView(content(of: item)) }

    @ViewBuilder
    private func content(of item: SettingsItem) -> some View {
        @Bindable var settings = environment.settings
        switch item {
        case .update: EmptyView()   // `UpdateSection`
        case .readiness:
            NavigationLink { ReadinessView() } label: {
                SettingsRow(title: "Startklar?", systemImage: "checklist", tint: Theme.success)
            }
            .accessibilityIdentifier("settings.readiness")
        case .power:
            NavigationLink { page(.power) } label: {
                SettingsRow(title: "Genauigkeit & Akku", systemImage: "battery.75percent", tint: Theme.success,
                            value: environment.power.power.activeProfile().title)
            }
            .accessibilityIdentifier("settings.power")
        case .automation:
            NavigationLink { page(.automation) } label: {
                SettingsRow(title: "Automatik & Sicherheit", systemImage: "wand.and.stars", tint: Theme.accent,
                            value: automationSummary)
            }
            .accessibilityIdentifier("settings.automation")
        case .lockScreen:
            Toggle(isOn: Bindable(environment.mapSettings).lockScreen) {
                SettingsToggleLabel(title: "Tempo am Sperrbildschirm", systemImage: "lock.iphone", tint: Theme.accent)
            }
            .accessibilityIdentifier("settings.lockScreen")
        case .barometer:
            Toggle(isOn: $settings.usesBarometer) {
                SettingsToggleLabel(title: "Barometer benutzen", systemImage: "barometer", tint: Theme.accent)
            }
            .accessibilityIdentifier("settings.usesBarometer")
            .onChange(of: settings.usesBarometer) { environment.tracking.settingsChanged() }
        case .homeBase:
            Picker(selection: Bindable(environment.wayHome).base) {
                ForEach(WayHome.Base.allCases) { Text($0.title).tag($0) }
            } label: {
                SettingsToggleLabel(title: "Zuhause ist", systemImage: "house.fill", tint: Theme.accent)
            }
            .accessibilityIdentifier("settings.homeBase")
        case .homeReminder:
            Toggle(isOn: Bindable(environment.wayHome).remind) {
                SettingsToggleLabel(title: "An den Heimweg erinnern", systemImage: "bell.fill", tint: Theme.accent)
            }
            .accessibilityIdentifier("settings.homeReminder")
        case .navigationVoice:
            Toggle(isOn: Bindable(environment.navigation).speaks) {
                SettingsToggleLabel(title: "Navi spricht", systemImage: "speaker.wave.2.fill", tint: Theme.accent)
            }
        case .runVoice:
            Toggle(isOn: Bindable(environment.navigation).announcesRuns) {
                SettingsToggleLabel(title: "Abfahrt im Lift ansagen", systemImage: "headphones", tint: Theme.accent)
            }
            .accessibilityIdentifier("settings.runVoice")
        case .ratingReminder:
            Toggle(isOn: Bindable(environment.ratingPrompt).reminds) {
                SettingsToggleLabel(title: "Nach Sternen fragen", systemImage: "star.fill", tint: Theme.accent)
            }
            .accessibilityIdentifier("settings.ratingReminder")
        case .demoFriend:
            Toggle(isOn: Bindable(environment.crew).showDemoFriend) {
                SettingsToggleLabel(title: "Beispielfreund Alex", systemImage: "person.fill", tint: Theme.accent)
            }
            .accessibilityIdentifier("crew.demoToggle")
        case .backup:
            NavigationLink { backupPage } label: {
                SettingsRow(title: "Skitage sichern", systemImage: "externaldrive.fill.badge.checkmark", tint: Theme.success)
            }
            .accessibilityIdentifier("settings.backup")
        case .sunWeather:
            Toggle(isOn: Bindable(environment.sun!).usesWeather) {
                SettingsToggleLabel(title: "Sonnige Pisten mit Wetter", systemImage: "cloud.sun.fill", tint: Theme.accent)
            }
            .accessibilityIdentifier("settings.sunWeather")
        case .mapOnline:
            Toggle(isOn: Bindable(environment.mapSettings).onlineDetail) {
                SettingsToggleLabel(title: "Weltkarte online", systemImage: "globe.europe.africa", tint: Theme.accent)
            }
            .accessibilityIdentifier("settings.mapOnline")
        case .coach:
            NavigationLink { CoachView() } label: {
                SettingsRow(title: "KI-Technikanalyse", systemImage: "sparkles", tint: Theme.accent)
            }
            .accessibilityIdentifier("settings.coach")
        case .sensorLab:
            NavigationLink { SensorLabView() } label: {
                SettingsRow(title: "Sensor-Labor", systemImage: "chart.xyaxis.line", tint: Theme.accent)
            }
            .accessibilityIdentifier("settings.lab")
        case .sensorsLive:
            NavigationLink { SensorInspectorView() } label: {
                SettingsRow(title: "Sensoren live", systemImage: "waveform.path.ecg", tint: Theme.accent)
            }
            .accessibilityIdentifier("settings.sensors")
        case .recordingLog:
            NavigationLink { RecordingLogList() } label: {
                SettingsRow(title: "Protokoll", systemImage: "text.alignleft", tint: Theme.accent)
            }
            .accessibilityIdentifier("settings.log")
        case .replayCheck:
            NavigationLink { ReplayCheckView() } label: {
                SettingsRow(title: "Auswertung prüfen", systemImage: "checkmark.seal", tint: Theme.accent)
            }
            .accessibilityIdentifier("settings.replayCheck")
        case .detectionLab:
            NavigationLink { DetectionLabView() } label: {
                SettingsRow(title: "Erkennung ausprobieren", systemImage: "slider.horizontal.3", tint: Theme.accent)
            }
            .accessibilityIdentifier("settings.detectionLab")
        case .replayDiagnostics:
            NavigationLink { SensorDebugView() } label: {
                SettingsRow(title: "Replay-Diagnose", systemImage: "play.rectangle", tint: Theme.lift)
            }
            .accessibilityIdentifier("settings.diagnostics")
        case .fusionCompare:
            NavigationLink { FusionCompareView() } label: {
                SettingsRow(title: "Fusion A/B", systemImage: "point.3.filled.connected.trianglepath.dotted", tint: Theme.accent)
            }
            .accessibilityIdentifier("settings.fusionCompare")
        case .testMode:
            NavigationLink { page(.testMode) } label: {
                SettingsRow(title: "Testmodus", systemImage: "testtube.2", tint: Theme.warning,
                            value: settings.replayFileName != nil ? "Replay" : settings.walkingTest ? "Gehen" : "Aus")
            }
            .accessibilityIdentifier("settings.testMode")
        case .signature:
            SettingsRow(title: "Signatur gültig bis", systemImage: "signature", tint: Theme.accent,
                        value: environment.signature.profile?.expirationDate.formatted(date: .abbreviated, time: .omitted) ?? "unbekannt")
                .accessibilityIdentifier("settings.signature")
        case .version:
            SettingsRow(title: "Version", systemImage: "info.circle", tint: Theme.accent, value: AppVersion.display)
                .accessibilityIdentifier("settings.version")
        case .whatsNew:
            NavigationLink {
                SettingsPage(title: "Was ist neu") {
                    ForEach(AppVersion.releases, id: \.version) { release in
                        Section(release.version == AppVersion.number ? "\(AppVersion.display), \(AppVersion.date)" : release.version) {
                            ForEach(release.changes, id: \.self) { Text($0).font(.subheadline) }
                        }
                    }
                }
            } label: {
                SettingsRow(title: "Was ist neu", systemImage: "sparkles", tint: Theme.accent, value: AppVersion.display)
            }
            .accessibilityIdentifier("settings.whatsNew")
        case .sources:
            NavigationLink { SourcesView() } label: {
                SettingsRow(title: "Quellen und Lizenzen", systemImage: "doc.text", tint: Theme.accent)
            }
        default:
            if let target = item.page {
                NavigationLink { page(target) } label: {
                    VStack(alignment: .leading, spacing: Spacing.xxs) {
                        Text(item.title).foregroundStyle(Theme.textPrimary)
                        Text(path(target)).font(.footnote).foregroundStyle(Theme.textSecondary)
                    }
                }
                .accessibilityIdentifier("settings.search.\(item.rawValue)")
            }
        }
    }

    @ViewBuilder
    private func page(_ page: SettingsItem.Page) -> some View {
        switch page {
        case .power: SettingsPage(title: "Genauigkeit & Akku") { PowerSettingsSection() }
        case .powerAdvanced: SettingsPage(title: "Erweitert") { PowerAdvancedSection() }
        case .automation: SettingsPage(title: "Automatik & Sicherheit") { AutomationSettingsSection() }
        case .testMode: SettingsPage(title: "Testmodus") { testModeSection }
        }
    }

    private func path(_ page: SettingsItem.Page) -> String {
        switch page {
        case .power: "Genauigkeit & Akku"
        case .powerAdvanced: "Genauigkeit & Akku → Erweitert"
        case .automation: "Automatik & Sicherheit"
        case .testMode: "Entwickler → Testmodus"
        }
    }

    /// Replay statt echter Sensoren für „Heute“, Rohdaten mitschreiben.
    @ViewBuilder
    private var testModeSection: some View {
        @Bindable var settings = environment.settings
        Section {
            Toggle("Test beim Gehen", isOn: $settings.walkingTest)
                .disabled(environment.tracking.state != .idle)
                .accessibilityIdentifier("settings.walkingTest")
        } footer: {
            Text("Zum Ausprobieren ohne Piste: Die Aufzeichnung nutzt Schwellwerte für Gehtempo. Gehen in der Ebene oder bergab zählt als „Abfahrt“, bergauf (ab etwa 5 % Steigung) als „Liftfahrt“, Stehen als Pause. Sturz-Hinweis und „Skigebiet verlassen“ sind aus. Solche Tage sind im Verlauf markiert und zählen nicht in Statistik und Rekorden.")
        }
        Section {
            Picker("Datenquelle", selection: $settings.replayFileName) {
                Text("Echte Sensoren").tag(String?.none)
                ForEach(replays) { item in
                    Text("Replay: \(item.displayName)").tag(Optional(item.url.lastPathComponent))
                }
            }
            .disabled(environment.tracking.state != .idle)
            if settings.replayFileName != nil {
                Picker("Tempo", selection: $settings.replaySpeed) {
                    ForEach(Self.speeds, id: \.1) { Text($0.0).tag($0.1) }
                }
                .pickerStyle(.segmented)
            }
        } footer: {
            Text("Mit einem Replay zeichnet „Heute“ einen gespeicherten Skitag auf statt der echten Sensoren. Praktisch zum Ausprobieren ohne Piste.")
        }
        Section {
            Toggle("Rohdaten mitschreiben", isOn: $settings.recordRawData)
                .accessibilityIdentifier("settings.recordRaw")
        } footer: {
            Text("Speichert bei echten Aufzeichnungen alle Sensorwerte als Replay (etwa 10 MB pro Skitag) in „Dateien → Skitracker → Replays“. Damit lässt sich ein echter Tag später nachspielen und die Erkennung verbessern. Die Dateien erscheinen auch hier als Datenquelle.")
        }
    }

    private var automationSummary: String {
        let a = environment.power.automation
        let on = [a.autoStart ? "Auto-Start" : nil, a.autoStop ? "Auto-Stopp" : nil, a.fallHint ? "Sturz-Hinweis" : nil]
            .compactMap { $0 }
        return on.isEmpty ? "Aus" : on.count == 1 ? on[0] : "\(on.count) an"
    }

    private func exportBackup() {
        do {
            exportDocument = BackupDocument(data: try environment.backup.exportData())
            showExporter = true
        } catch {
            backupMessage = error.localizedDescription
        }
    }

    private func importBackup(_ result: Result<URL, any Error>) {
        guard !isImporting else { return }
        isImporting = true
        backupMessage = String(localized: "Backup wird eingespielt …")
        Task {
            defer { isImporting = false }
            do {
                let count = try await environment.backup.importFile(at: result.get())
                let unreadable = environment.backup.unreadableDays
                var message = count == 0 && unreadable.isEmpty ? String(localized: "Alle Skitage aus dieser Datei sind schon da.")
                    : count == 1 ? String(localized: "1 Skitag eingespielt.") : String(localized: "\(count) Skitage eingespielt.")
                let ratings = environment.backup.importedRatings
                if ratings > 0 { message += " " + (ratings == 1 ? String(localized: "1 Pisten-Bewertung übernommen.") : String(localized: "\(ratings) Pisten-Bewertungen übernommen.")) }
                if !unreadable.isEmpty {
                    message += " " + String(localized: "Nicht lesbar: \(unreadable.map { $0.formatted(date: .numeric, time: .omitted) }.formatted()). Aktualisiere die App oder nimm ein älteres Backup.")
                }
                backupMessage = message
            } catch {
                backupMessage = "Import fehlgeschlagen: \(error.localizedDescription)"
            }
        }
    }
}

/// Woher Karte, Wetter, Lawinenstufe und Betriebsstatus kommen.
struct SourcesView: View {
    var body: some View {
        SettingsPage(title: "Quellen und Lizenzen") {
            Section("Karte") {
                Text("Kartendaten © OpenStreetMap-Mitwirkende, aufbereitet von OpenSkiMap (ODbL).")
                Text("Basiskarte: Protomaps, Gelände: Mapterhorn, Online-Karte: OpenFreeMap © OpenMapTiles.")
                Text(PistePlanView.attribution())
            }
            Section("Aktuelles") {
                Text(OpenMeteo.attribution)
                Link("Lawinenstufe: \(AvalancheBulletin.attribution)", destination: AvalancheBulletin.page)
                Link("Offene Lifte und Pisten: ischgl.com, ohne Gewähr", destination: ResortStatus.page)
                Text("Busplan: Paznauntaler Verkehrsunternehmen, ohne Gewähr. Haltestellen: OpenStreetMap-Mitwirkende")
            }
        }
        .font(.subheadline)
    }
}

/// Eigener Schalter für die Technik-Analyse (Gyroskop + Beschleunigung), weil sie Akku kostet.
struct MotionAnalysisSection: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        @Bindable var store = environment.power
        let profile = store.power.profile
        Section {
            Toggle(isOn: $store.power.motionAnalysis) {
                SettingsToggleLabel(title: "Technik-Analyse", systemImage: "figure.skiing.crosscountry",
                                    tint: Theme.accent)
            }
            .disabled(profile != .balanced)
            .accessibilityIdentifier("settings.motionAnalysis")
        } header: {
            Text("Aufkantwinkel & Sprünge")
        } footer: {
            Text(footer(profile))
        }
        .onChange(of: store.power.motionAnalysis) { environment.tracking.settingsChanged() }
    }

    private func footer(_ profile: PowerProfile) -> String {
        let base = String(localized: "Misst während der Abfahrten mit Gyroskop und Beschleunigungssensor Aufkantwinkel, Kurven, G-Kraft und Sprünge. Im Lift und in Pausen aus. Kostet etwas Akku (geschätzt 1–3 % pro Skitag); ausschalten spart ihn. Gilt ab der nächsten Aufzeichnung.")
        switch profile {
        case .batterySaver: return base + " " + String(localized: "Im Akku-Sparer immer aus.")
        case .technique, .precise: return base + " " + String(localized: "In „Technik“ und „Maximal“ immer an.")
        case .custom: return base + " " + String(localized: "Bei „Benutzerdefiniert“ im eigenen Plan einstellbar.")
        case .balanced: return base
        }
    }
}

struct SettingsRow: View {
    let title: LocalizedStringKey
    let systemImage: String
    var tint: Color = Theme.accent
    var value: String?

    var body: some View {
        LabeledContent {
            if let value { Text(value).foregroundStyle(Theme.textSecondary) }
        } label: {
            Label {
                Text(title)
            } icon: {
                IconBadge(systemImage: systemImage, tint: tint, size: 28)
            }
        }
    }
}

/// Beschriftung für Schalter: Symbol und Titel in einer Zeile (`LabeledContent` bricht in einem
/// `Toggle` den Titel unter das Symbol um).
struct SettingsToggleLabel: View {
    let title: LocalizedStringKey
    let systemImage: String
    var tint: Color = Theme.accent

    var body: some View {
        HStack(spacing: Spacing.m) {
            IconBadge(systemImage: systemImage, tint: tint, size: 28)
            Text(title).foregroundStyle(Theme.textPrimary)
        }
    }
}

/// Unterseite der Einstellungen mit dem App-Hintergrund.
struct SettingsPage<Content: View>: View {
    let title: LocalizedStringKey
    @ViewBuilder let content: Content

    var body: some View {
        Form {
            Group { content }.themedRow()
        }
        .appScreen()
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Hülle für den Datei-Export.
struct BackupDocument: FileDocument {
    static let readableContentTypes: [UTType] = [.json]
    var data: Data

    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

extension Bundle {
    var versionString: String {
        let version = infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let build = infoDictionary?["CFBundleVersion"] as? String ?? "?"
        return "\(version) (\(build))"
    }
}

/// Sichern: automatisch nach jedem Skitag, dazu eine Kopie nach draußen.
private struct BackupSection: View {
    @Environment(AppEnvironment.self) private var environment
    @Binding var message: String?
    let isImporting: Bool
    let onExport: () -> Void
    let onImport: () -> Void
    @State private var dayCount = 0
    @State private var choosingGPX = false
    @State private var importingGPX = false
    @State private var gpxMessage: String?

    var body: some View {
        let auto = environment.autoBackup
        Section {
            Toggle(isOn: Bindable(auto).isEnabled) {
                SettingsToggleLabel(title: "Nach jedem Skitag", systemImage: "externaldrive.fill.badge.checkmark", tint: Theme.success)
            }
            .accessibilityIdentifier("settings.autoBackup")
            if let date = auto.lastBackup {
                LabeledContent("Zuletzt gesichert", value: date.formatted(date: .abbreviated, time: .shortened))
            }
            if auto.needsExport(dayCount: dayCount) {
                Banner(text: String(localized: "Seit über zwei Wochen keine Kopie außerhalb des iPhones. Geht es verloren, sind die Skitage weg."),
                       systemImage: "exclamationmark.triangle")
            }
            Button("Kopie sichern oder verschicken", systemImage: "square.and.arrow.up", action: onExport)
            Button("Backup einspielen", systemImage: "square.and.arrow.down", action: onImport)
                .disabled(isImporting)
            if let text = message ?? auto.errorMessage {
                Text(text).font(.footnote).foregroundStyle(Theme.textSecondary)
            }
            Button { choosingGPX = true } label: {
                HStack {
                    Label("Skitage aus anderer App (GPX)", systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                    if importingGPX { Spacer(); ProgressView() }
                }
            }
            .disabled(importingGPX || environment.tracking.isRecording)
            .accessibilityIdentifier("settings.gpxImport")
            .fileImporter(isPresented: $choosingGPX, allowedContentTypes: [UTType(filenameExtension: "gpx"), .xml].compactMap { $0 },
                          allowsMultipleSelection: true) { importGPX($0) }
            if let gpxMessage {
                Text(gpxMessage).font(.footnote).foregroundStyle(Theme.textSecondary).accessibilityIdentifier("settings.gpxResult")
            }
        } header: {
            Text("Automatisch und von Hand")
        } footer: {
            Text("Automatische Backups liegen in „Dateien → Auf meinem iPhone → Skitracker → Backups“ (die letzten \(AutoBackupService.keep)). Sie verschwinden, wenn du die App löschst.")
        }
        .task { dayCount = ((try? environment.repository.allDays()) ?? []).count }
    }

    private func importGPX(_ result: Result<[URL], any Error>) {
        switch result {
        case .failure(let error): gpxMessage = error.localizedDescription
        case .success(let urls):
            guard !urls.isEmpty, !importingGPX else { return }
            importingGPX = true
            gpxMessage = nil
            Task {
                gpxMessage = await GPXImportService(repository: environment.repository).importFiles(at: urls).text
                importingGPX = false
            }
        }
    }
}

/// Neue Version auf GitHub: nachsehen, was neu ist, und installieren.
struct UpdateSection: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.openURL) private var openURL

    var body: some View {
        let service = environment.updates
        Section {
            switch service.state {
            case .available(let release):
                VStack(alignment: .leading, spacing: Spacing.m) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("Version \(release.number) ist da").appText(.headline).foregroundStyle(Theme.textPrimary)
                        Spacer()
                        if let size = release.size {
                            Text(size.formatted(.byteCount(style: .file))).font(.footnote).foregroundStyle(Theme.textSecondary)
                        }
                    }
                    ForEach(release.notes.prefix(6), id: \.self) { note in
                        Label(note, systemImage: "plus").font(.footnote).foregroundStyle(Theme.textSecondary)
                    }
                    if canUseSideStore, let url = release.sideStoreURL {
                        Button { openURL(url) } label: { Label("Installieren", systemImage: "arrow.down.app.fill") }
                            .buttonStyle(PrimaryButtonStyle())
                            .accessibilityIdentifier("update.install")
                    } else {
                        Button { openURL(release.download) } label: { Label("Neue Version laden", systemImage: "arrow.down.circle.fill") }
                            .buttonStyle(PrimaryButtonStyle())
                            .accessibilityIdentifier("update.download")
                    }
                }
                .padding(.vertical, Spacing.xs)
            default: UpdateRow()
            }
        } header: {
            Text("Update")
        } footer: {
            if case .available = service.state, !canUseSideStore {
                Text("iOS lässt eine App sich nicht selbst installieren. Lade die Datei und installiere sie am Computer mit Sideloadly, ohne die alte App zu löschen. Mit der App SideStore geht es direkt am iPhone, dann steht hier „Installieren“.")
            }
        }
    }

    private var canUseSideStore: Bool {
        URL(string: "sidestore://").map { UIApplication.shared.canOpenURL($0) } ?? false
    }
}

/// Eine Zeile zum Nachsehen, solange es nichts Neues gibt.
private struct UpdateRow: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let service = environment.updates
        if case .checking = service.state {
            HStack(spacing: Spacing.m) { ProgressView().frame(width: 28); Text("Suche nach einer neuen Version …") }
        } else {
            Button { Task { await service.check() } } label: {
                SettingsRow(title: "Nach Update suchen", systemImage: "arrow.triangle.2.circlepath", tint: Theme.accent, value: result(service.state))
            }
            .foregroundStyle(Theme.textPrimary)
            .accessibilityIdentifier("update.check")
        }
    }

    private func result(_ state: UpdateService.State) -> String? {
        switch state {
        case .upToDate: String(localized: "Aktuell")
        case .failed: String(localized: "Nicht erreichbar")
        default: AppVersion.number
        }
    }
}

#Preview {
    SettingsView()
        .environment(AppEnvironment.preview)
}
