import SwiftUI

/// Wo die Route beginnt: eigener Standort, ein Punkt auf der Karte, eine Station, eine Piste oder eine Hütte.
struct StartPicker: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    let resort: Resort
    /// Der eigene Standort liegt im Skigebiet.
    let isHereUsable: Bool
    @State private var query = ""
    @State private var list = ListKind.lifts

    private enum ListKind: Hashable { case lifts, pistes, huts }

    private var searching: Bool { !query.isEmpty }
    private func matches(_ title: String) -> Bool { query.isEmpty || title.localizedCaseInsensitiveContains(query) }

    private var lifts: [(key: String, title: String)] {
        var seen = Set<String>()
        return resort.lifts.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
            .filter { seen.insert($0.groupKey).inserted }
            .map { ($0.groupKey, resort.title(forGroup: $0.groupKey)) }
            .filter { matches($0.1) }
    }

    private var pistes: [Piste] {
        var seen = Set<String>()
        return resort.pistes.filter { !$0.isArea && $0.ref?.isEmpty == false }
            .sorted { ($0.ref ?? "").localizedStandardCompare($1.ref ?? "") == .orderedAscending }
            .filter { seen.insert($0.groupKey).inserted && matches($0.title) }
    }

    private var huts: [ResortPlace] { environment.places.filter { $0.kind == .hut && matches($0.title) } }

    var body: some View {
        NavigationStack {
            List {
                Group {
                    if !searching {
                        Section {
                            hereRow
                            NavigationLink {
                                StartMapPicker(resort: resort) { choose($0.point, $0.title) }
                            } label: {
                                Label("Auf der Karte wählen", systemImage: "hand.tap.fill").foregroundStyle(Theme.textPrimary)
                            }
                            .accessibilityIdentifier("start.map")
                        }
                        Section {
                            GroupPicker(selection: $list, options: [(.lifts, String(localized: "Lifte")), (.pistes, String(localized: "Pisten")),
                                                                    (.huts, String(localized: "Hütten"))])
                                .accessibilityIdentifier("start.list")
                        }
                    }
                    if searching || list == .lifts { liftRows }
                    if searching || list == .pistes { pisteRows }
                    if searching || list == .huts { hutRows }
                }
                .themedRow()
            }
            .appScreen()
            .searchable(text: $query, prompt: "Lift, Piste oder Hütte suchen")
            .navigationTitle("Startort")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } } }
        }
    }

    private var hereRow: some View {
        Button {
            environment.navigation.origin = nil
            dismiss()
        } label: {
            HStack(spacing: Spacing.m) {
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Mein Standort").foregroundStyle(Theme.textPrimary)
                        if !isHereUsable {
                            Text("Du bist gerade nicht im Skigebiet. Bis dahin beginnt die Route an der Idalp.")
                                .font(.caption).foregroundStyle(Theme.textSecondary)
                        }
                    }
                } icon: {
                    Image(systemName: "location.fill")
                }
                Spacer(minLength: 0)
                if environment.navigation.origin == nil {
                    Image(systemName: "checkmark").font(.footnote.weight(.bold)).foregroundStyle(Theme.accentText)
                        .accessibilityLabel("gewählt")
                }
            }
        }
        .accessibilityIdentifier("start.here")
    }

    @ViewBuilder
    private var liftRows: some View {
        if !lifts.isEmpty {
            Section("Station eines Lifts") {
                ForEach(lifts, id: \.key) { lift in
                    HStack(spacing: Spacing.s) {
                        Label { Text(lift.title).lineLimit(2) } icon: { Image(systemName: "cablecar.fill").foregroundStyle(Theme.accentText) }
                            .foregroundStyle(Theme.textPrimary)
                        Spacer(minLength: Spacing.xs)
                        station(.bottom, lift.key, "Tal", String(localized: "Talstation \(lift.title)"))
                        station(.top, lift.key, "Berg", String(localized: "Bergstation \(lift.title)"))
                    }
                }
            }
        }
    }

    private func station(_ end: Resort.StationEnd, _ key: String, _ label: LocalizedStringKey, _ title: String) -> some View {
        Button {
            if let p = resort.station(end, ofLift: key) { choose(p, title) }
        } label: {
            Text(label)
                .font(.footnote.weight(.bold))
                .foregroundStyle(Theme.accentText)
                .frame(minWidth: 52, minHeight: 44)
                .background(Theme.cobaltSoft, in: Capsule())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(title)
        .accessibilityIdentifier("start.\(key).\(end == .top ? "top" : "bottom")")
    }

    @ViewBuilder
    private var pisteRows: some View {
        if !pistes.isEmpty {
            Section("Oben an einer Piste") {
                ForEach(pistes, id: \.groupKey) { piste in
                    Button {
                        if let p = resort.top(ofPiste: piste.groupKey) { choose(p, String(localized: "Oben an \(piste.title)")) }
                    } label: {
                        Label { Text(piste.title) } icon: { PisteDot(color: piste.difficulty.mapColor, size: 16) }
                            .foregroundStyle(Theme.textPrimary)
                            .frame(minHeight: 32)
                    }
                    .accessibilityIdentifier("start.\(piste.groupKey)")
                }
            }
        }
    }

    @ViewBuilder
    private var hutRows: some View {
        if !huts.isEmpty {
            Section("Hütte") {
                ForEach(huts) { hut in
                    Button { choose(hut.point, hut.title) } label: {
                        Label { Text(hut.title) } icon: { Image(systemName: hut.systemImage).foregroundStyle(Theme.accentText) }
                            .foregroundStyle(Theme.textPrimary)
                            .frame(minHeight: 32)
                    }
                }
            }
        }
    }

    private func choose(_ point: GeoPoint, _ title: String) {
        environment.navigation.origin = NavigationOrigin(point: point, title: title)
        dismiss()
    }
}

/// Startpunkt frei auf der Karte antippen. Er springt auf die nächste Piste oder Station.
private struct StartMapPicker: View {
    @Environment(AppEnvironment.self) private var environment
    let resort: Resort
    let onChoose: (NavigationOrigin) -> Void
    @State private var picked: NavigationOrigin?
    @State private var missed = false

    var body: some View {
        ResortMap(resort: resort, marker: picked?.point, onTap: pick)
            .ignoresSafeArea(edges: .bottom)
            .overlay(alignment: .bottom) {
                VStack(spacing: Spacing.m) {
                    Text(picked?.title ?? (missed ? String(localized: "Hier ist keine Piste. Tipp näher an eine Piste oder einen Lift.")
                                                 : String(localized: "Tipp auf die Stelle, an der du losfährst.")))
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(Theme.textPrimary)
                        .multilineTextAlignment(.center)
                        .accessibilityIdentifier("start.picked")
                    if let picked {
                        Button { onChoose(picked) } label: { Label("Hier starten", systemImage: "mappin") }
                            .buttonStyle(PrimaryButtonStyle())
                            .accessibilityIdentifier("start.confirm")
                    }
                    Text(resort.manifest.attribution)
                        .font(.caption2).foregroundStyle(Theme.textTertiary).lineLimit(1).minimumScaleFactor(0.7)
                }
                .frame(maxWidth: .infinity)
                .card(padding: Spacing.m, radius: Radius.xl, raised: true)
                .padding(.horizontal, Spacing.m)
                .padding(.bottom, Spacing.s)
            }
            .navigationTitle("Auf der Karte wählen")
            .navigationBarTitleDisplayMode(.inline)
            .animation(Motion.enter, value: picked)
            .sensoryFeedback(.selection, trigger: picked)
            .task { await environment.navigation.prepare(resort: resort) }
    }

    private func pick(_ point: GeoPoint) {
        Task {
            let network = await environment.navigation.prepare(resort: resort)
            guard let entry = network.entry(near: point) else { picked = nil; missed = true; return }
            missed = false
            picked = NavigationOrigin(point: entry.point, title: entry.key.map { String(localized: "Punkt bei \(resort.title(forGroup: $0))") }
                                      ?? String(localized: "Punkt auf der Karte"))
        }
    }
}

#Preview {
    if let resort = AppEnvironment.preview.defaultResort {
        StartPicker(resort: resort, isHereUsable: false).environment(AppEnvironment.preview)
    }
}
