import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var replays: [ReplayCatalog.Item] = []
    @State private var exportDocument: BackupDocument?
    @State private var showExporter = false
    @State private var showImporter = false
    @State private var backupMessage: String?

    private static let speeds: [(String, Double)] = [("1×", 1), ("60×", 60), ("300×", 300), ("Sofort", 0)]

    var body: some View {
        @Bindable var settings = environment.settings
        NavigationStack {
            Form {
                Group {
                    PowerSettingsSection()
                    AutomationSettingsSection()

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
                    } header: {
                        Text("Testmodus")
                    } footer: {
                        Text("Mit einem Replay zeichnet „Heute“ einen gespeicherten Skitag auf statt der echten Sensoren. Praktisch zum Ausprobieren ohne Piste.")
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

                    Section("Berechtigungen") {
                        LabeledContent("Standort", value: environment.permissions.location.title)
                        LabeledContent("Bewegung & Fitness", value: environment.permissions.motionTitle)
                    }
                    Section("Diagnose") {
                        NavigationLink("Sensoren & Replay") { SensorDebugView() }
                            .accessibilityIdentifier("settings.diagnostics")
                    }
                    Section("Info") {
                        LabeledContent("Version", value: Bundle.main.versionString)
                        LabeledContent("Signatur gültig bis",
                                       value: environment.signature.profile?.expirationDate
                                           .formatted(date: .abbreviated, time: .shortened) ?? "unbekannt")
                            .accessibilityIdentifier("settings.signature")
                        Text("Kartendaten © OpenStreetMap-Mitwirkende, aufbereitet von OpenSkiMap (ODbL).")
                            .font(.footnote).foregroundStyle(.secondary)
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
