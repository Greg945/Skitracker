import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    @State private var replays: [ReplayCatalog.Item] = []
    @State private var exportDocument: BackupDocument?
    @State private var showExporter = false
    @State private var showImporter = false
    @State private var backupMessage: String?

    private static let speeds: [(String, Double)] = [("1×", 1), ("60×", 60), ("300×", 300), ("Sofort", 0)]
    /// Im Profil-Tab eingebettet: ohne eigenen Navigationsstapel und ohne „Fertig“.
    var embedded = false

    var body: some View {
        if embedded {
            form
        } else {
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
    }

    private var form: some View {
        @Bindable var settings = environment.settings
        return Form {
                Group {
                    Section("Aufzeichnung") {
                        NavigationLink {
                            SettingsPage(title: "Akku & GPS") { PowerSettingsSection() }
                        } label: {
                            SettingsRow(title: "Akku & GPS", systemImage: "battery.75percent", tint: Theme.success,
                                        value: environment.power.power.profile.title)
                        }
                        .accessibilityIdentifier("settings.power")
                        NavigationLink {
                            SettingsPage(title: "Automatik") { AutomationSettingsSection() }
                        } label: {
                            SettingsRow(title: "Automatik", systemImage: "wand.and.stars", tint: Theme.accent,
                                        value: automationSummary)
                        }
                        .accessibilityIdentifier("settings.automation")
                    }

                    MotionAnalysisSection()

                    Section {
                        Toggle(isOn: Bindable(environment.mapSettings).onlineDetail) {
                            SettingsToggleLabel(title: "Weltkarte online", systemImage: "globe.europe.africa", tint: Theme.accent)
                        }
                        .accessibilityIdentifier("settings.mapOnline")
                    } header: {
                        Text("Karte")
                    } footer: {
                        Text("Offline an Bord: Ischgl im Detail, Alpenraum und die ganze Welt grob. Mit „Weltkarte online“ lädt die Karte außerhalb davon Straßen und Orte aus dem Netz (OpenFreeMap); angesehene Gebiete bleiben im Zwischenspeicher. Die Aufzeichnung braucht nie Netz.")
                    }

                    Section {
                        Button("Backup exportieren", systemImage: "square.and.arrow.up", action: exportBackup)
                        Button("Backup importieren", systemImage: "square.and.arrow.down") { showImporter = true }
                        if let backupMessage {
                            Text(backupMessage).font(.footnote).foregroundStyle(.secondary)
                        }
                    } header: {
                        Text("Daten")
                    } footer: {
                        Text("Sichere deine Skitage vor dem Neu-Signieren der App. Die Datei landet z. B. in der Dateien-App.")
                    }

                    Section {
                        NavigationLink { SensorLabView() } label: {
                            SettingsRow(title: "Sensor-Labor", systemImage: "chart.xyaxis.line", tint: Theme.accent)
                        }
                        .accessibilityIdentifier("settings.lab")
                        NavigationLink { SensorInspectorView() } label: {
                            SettingsRow(title: "Sensoren live", systemImage: "waveform.path.ecg", tint: Theme.accent)
                        }
                        .accessibilityIdentifier("settings.sensors")
                        NavigationLink { SensorDebugView() } label: {
                            SettingsRow(title: "Replay-Diagnose", systemImage: "play.rectangle", tint: Theme.lift)
                        }
                        .accessibilityIdentifier("settings.diagnostics")
                        NavigationLink { FusionCompareView() } label: {
                            SettingsRow(title: "Fusion A/B", systemImage: "point.3.filled.connected.trianglepath.dotted", tint: Theme.accent)
                        }
                        .accessibilityIdentifier("settings.fusionCompare")
                        NavigationLink {
                            SettingsPage(title: "Testmodus") { testModeSection }
                        } label: {
                            SettingsRow(title: "Testmodus", systemImage: "testtube.2", tint: Theme.warning,
                                        value: settings.replayFileName != nil ? "Replay"
                                            : settings.walkingTest ? "Gehen" : "Aus")
                        }
                        .accessibilityIdentifier("settings.testMode")
                    } header: {
                        Text("Entwickler")
                    } footer: {
                        Text("Sensor-Labor: jeder Sensor einzeln mit Live-Kurven und CSV-Export (wie phyphox). Sensoren live: was die Aufzeichnung bekommt. Fusion A/B: echte Abfahrten mit Apple-Lage und mit Gyroskop rechnen und vergleichen. Dazu Replays und Testdaten.")
                    }

                    Section("Info") {
                        LabeledContent("Signatur gültig bis",
                                       value: environment.signature.profile?.expirationDate
                                           .formatted(date: .abbreviated, time: .shortened) ?? "unbekannt")
                            .accessibilityIdentifier("settings.signature")
                        Text("Kartendaten © OpenStreetMap-Mitwirkende, aufbereitet von OpenSkiMap (ODbL).")
                            .font(.footnote).foregroundStyle(.secondary)
                    }

                    Section {
                        VStack(alignment: .leading, spacing: Spacing.s) {
                            HStack {
                                Text("Version \(AppVersion.display)").appText(.headline).foregroundStyle(Theme.textPrimary)
                                Spacer()
                                Text(AppVersion.date).font(.footnote).foregroundStyle(Theme.textSecondary)
                            }
                            .accessibilityElement(children: .combine)
                            .accessibilityIdentifier("settings.version")
                            ForEach(AppVersion.changes, id: \.self) { change in
                                Label(change, systemImage: "checkmark")
                                    .font(.footnote)
                                    .foregroundStyle(Theme.textSecondary)
                            }
                        }
                        .padding(.vertical, Spacing.xs)
                    } header: {
                        Text("Diese Version")
                    }
                }
                .themedRow()
            }
            .appScreen()
            .navigationTitle("Einstellungen")
            .task { replays = environment.replayCatalog.items() }
            .fileExporter(isPresented: $showExporter, document: exportDocument,
                          contentType: .json, defaultFilename: BackupService.suggestedFileName()) { result in
                if case .failure(let error) = result { backupMessage = error.localizedDescription }
                else { backupMessage = "Backup gespeichert." }
            }
            .fileImporter(isPresented: $showImporter, allowedContentTypes: [.json]) { result in
                importBackup(result)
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
        do {
            let url = try result.get()
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            let count = try environment.backup.importData(Data(contentsOf: url))
            backupMessage = "\(count) Skitag(e) importiert."
        } catch {
            backupMessage = "Import fehlgeschlagen: \(error.localizedDescription)"
        }
    }
}

/// Zeile der Einstellungen: Symbol, Titel und aktueller Wert rechts.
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

#Preview {
    SettingsView()
        .environment(AppEnvironment.preview)
}
