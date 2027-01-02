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
            LinkRow(title: "Ferienwohnung", detail: home.point == nil ? "Nicht eingetragen" : home.address.isEmpty ? "Über den Standort gesetzt" : "\(home.address)",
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
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if busy { ProgressView() } else { Button("Speichern", action: search).disabled(trimmed.isEmpty) }
                }
            }
        }
        .presentationDetents([.medium, .large])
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

#Preview { HomeSheet().environment(AppEnvironment.preview) }
