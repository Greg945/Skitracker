import SwiftUI

/// Alle Protokolle (Einstellungen → Entwickler).
struct RecordingLogList: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let log = environment.recordingLog
        let _ = log.revision
        let files = log.files()
        SettingsPage(title: "Protokoll") {
            Section {
                if files.isEmpty { Text("Noch keine Einträge.").foregroundStyle(Theme.textSecondary) }
                ForEach(files) { file in
                    NavigationLink { RecordingLogView(file: file) } label: {
                        LabeledContent(file.name, value: Int64(file.size).formatted(.byteCount(style: .file))).monospacedDigit()
                    }
                }
            } footer: {
                Text("Was die Aufzeichnung wann entschieden hat: GPS-Raten, Höhenquelle, Lücken, verworfene Werte, Neustarts, Akku. Ohne Positionen, nur auf diesem iPhone, \(RecordingLog.keepDays) Tage lang. Auch in „Dateien → Skitracker → Protokolle“, dort liegen zusätzlich die Berichte von iOS (JSON).")
            }
        }
        .accessibilityIdentifier("log.list")
    }
}

/// Ein Protokoll: filtern, suchen, teilen.
struct RecordingLogView: View {
    @Environment(AppEnvironment.self) private var environment
    let file: RecordingLog.File
    @State private var lines: [RecordingLog.Line] = []
    @State private var tag: String?
    @State private var query = ""

    private var shown: [RecordingLog.Line] {
        lines.filter { (tag == nil || $0.tag == tag) && (query.isEmpty || $0.text.localizedCaseInsensitiveContains(query)) }
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Spacing.s) {
                ForEach(shown) { line in
                    VStack(alignment: .leading, spacing: 0) {
                        Text("\(line.time)  \(line.tag)").foregroundStyle(Theme.accentText).fontWeight(.semibold)
                        Text(line.text).foregroundStyle(Theme.textPrimary).textSelection(.enabled)
                    }
                    .accessibilityElement(children: .combine)
                }
                if shown.isEmpty { Text("Keine Einträge.").foregroundStyle(Theme.textSecondary) }
            }
            .font(.caption.monospaced())
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Spacing.l)
        }
        .defaultScrollAnchor(.bottom)
        .background(Theme.page)
        .navigationTitle(file.name)
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query, prompt: "Im Protokoll suchen")
        .toolbar {
            ToolbarItem(placement: .primaryAction) { ShareLink(item: file.url) }
            ToolbarItem(placement: .secondaryAction) {
                Picker("Bereich", selection: $tag) {
                    Text("Alles").tag(String?.none)
                    ForEach(RecordingLog.Tag.allCases) { Text($0.rawValue).tag(Optional($0.rawValue)) }
                }
            }
        }
        .task(id: environment.recordingLog.revision) {
            let url = file.url
            lines = await Task.detached(priority: .userInitiated) { RecordingLog.lines(of: url) }.value
        }
        .accessibilityIdentifier("log.screen")
    }
}
