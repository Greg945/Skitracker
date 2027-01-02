import SwiftUI

extension AppEnvironment {
    /// Marker der Ferienwohnung, leer solange keine eingetragen ist.
    var homePins: [FriendPin] {
        guard let point = home.home.point else { return [] }
        return [FriendPin(id: "home", initial: "W", name: String(localized: "Ferienwohnung"), point: point, color: "#B3261E", detail: "")]
    }
}

/// Profil → Ich: Zeile „Ferienwohnung“, öffnet die Eingabe.
struct HomeRow: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var editing = false

    var body: some View {
        let home = environment.home.home
        Button { editing = true } label: {
            LinkRow(title: "Ferienwohnung", detail: home.point == nil ? "Nicht eingetragen" : home.address.isEmpty ? "Punkt auf der Karte" : "\(home.address)",
                    systemImage: "house.fill")
        }
        .buttonStyle(.plain)
        .padding(.horizontal, Spacing.m)
        .background { StickerShape(raised: false) }
        .accessibilityIdentifier("profile.home")
        .sheet(isPresented: $editing) { HomeSheet() }
    }
}

/// Adresse eingeben und suchen, oder den eigenen Standort nehmen.
struct HomeSheet: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    @State private var address = ""
    @State private var busy = false
    @State private var problem: String?
    @State private var onMap = false

    private var trimmed: String { address.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            List {
                Group {
                    Section {
                        TextField("Adresse mit Ort", text: $address)
                            .textContentType(.fullStreetAddress)
                            .autocorrectionDisabled()
                            .submitLabel(.search)
                            .onSubmit(search)
                            .accessibilityIdentifier("home.address")
                    } footer: {
                        if let problem { Text(problem).foregroundStyle(Theme.danger) }
                    }
                    Section {
                        Button { onMap = true } label: { Label("Auf der Karte wählen", systemImage: "map.fill") }
                            .accessibilityIdentifier("home.map")
                        Button(action: useLocation) { Label("Ich bin gerade dort", systemImage: "location.fill") }
                        if environment.home.home.point != nil {
                            Button(role: .destructive) {
                                environment.home.remove()
                                dismiss()
                            } label: { Label("Entfernen", systemImage: "trash") }
                        }
                    }
                }
                .themedRow()
            }
            .disabled(busy)
            .appScreen()
            .navigationTitle("Ferienwohnung")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(isPresented: $onMap) {
                if let resort = environment.defaultResort {
                    HomeMapPicker(resort: resort) { point in
                        environment.home.set(point, address: "")
                        dismiss()
                    }
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if busy { ProgressView() } else { Button("Speichern", action: search).disabled(trimmed.isEmpty) }
                }
            }
        }
        .presentationDetents(onMap ? [.large] : [.medium, .large])
        .interactiveDismissDisabled(onMap)   // sonst schließt das Verschieben der Karte das Blatt
        .onAppear { address = environment.home.home.address }
    }

    private func search() {
        guard !busy, !trimmed.isEmpty else { return }
        run {
            let center = environment.defaultResort.map { GeoPoint(latitude: $0.manifest.center[1], longitude: $0.manifest.center[0]) }
            do {
                try await environment.home.search(trimmed, near: center)
                dismiss()
            } catch HomeStore.SearchError.notFound {
                problem = String(localized: "Adresse nicht gefunden. Schreib auch Postleitzahl und Ort dazu.")
            } catch HomeStore.SearchError.tooFar {
                problem = String(localized: "Dieser Ort liegt weit weg vom Skigebiet. Schreib auch Postleitzahl und Ort dazu.")
            } catch {
                problem = String(localized: "Die Suche braucht Internet und hat gerade nicht geklappt.")
            }
        }
    }

    private func useLocation() {
        run {
            if let point = await environment.currentLocation() {
                environment.home.set(point, address: "")
                dismiss()
            } else {
                problem = String(localized: "Kein Standort. Geh kurz ans Fenster oder nach draußen.")
            }
        }
    }

    private func run(_ work: @escaping () async -> Void) {
        problem = nil
        busy = true
        Task {
            await work()
            busy = false
        }
    }
}

/// Ferienwohnung frei auf der Karte antippen.
private struct HomeMapPicker: View {
    @Environment(AppEnvironment.self) private var environment
    let resort: Resort
    let onChoose: (GeoPoint) -> Void
    @State private var picked: GeoPoint?
    /// Erster Ausschnitt: um die bisherige Wohnung, sonst das Tal mit den Haltestellen. Bleibt fest, solange die Karte offen ist.
    @State private var area: [GeoPoint]?

    var body: some View {
        Group {
            if let area {
                ResortMap(resort: resort, marker: picked ?? environment.home.home.point, area: area, onTap: { picked = $0 })
            } else { Color.clear }
        }
        .ignoresSafeArea(edges: .bottom)
        .overlay(alignment: .bottom) {
            Group {
                if let picked {
                    Button { onChoose(picked) } label: { Label("Hier ist die Ferienwohnung", systemImage: "house.fill") }
                        .buttonStyle(PrimaryButtonStyle())
                        .accessibilityIdentifier("home.map.confirm")
                } else {
                    Text("Tipp auf die Stelle, an der deine Ferienwohnung steht.")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(Theme.textPrimary)
                        .multilineTextAlignment(.center)
                }
            }
            .frame(maxWidth: .infinity)
            .card(padding: Spacing.m, radius: Radius.xl, raised: true)
            .padding(.horizontal, Spacing.m)
            .padding(.bottom, Spacing.s)
        }
        .navigationTitle("Auf der Karte wählen")
        .navigationBarTitleDisplayMode(.inline)
        .sensoryFeedback(.selection, trigger: picked)
        .onAppear {
            guard area == nil else { return }
            let center = GeoPoint(latitude: resort.manifest.center[1], longitude: resort.manifest.center[0])
            area = environment.home.home.point.map {
                [GeoPoint(latitude: $0.latitude - 0.004, longitude: $0.longitude - 0.006), GeoPoint(latitude: $0.latitude + 0.004, longitude: $0.longitude + 0.006)]
            } ?? ResortLoader().bus(resort.id)?.stops.compactMap(\.point).filter { GeoMath.distance($0, center) < 12_000 } ?? []
        }
    }
}

#Preview { HomeSheet().environment(AppEnvironment.preview) }
