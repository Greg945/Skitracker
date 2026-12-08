import SwiftUI

/// Akku-Profil, GPS im Lift, Auto-Pause und gemessener Verbrauch.
struct PowerSettingsSection: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        @Bindable var store = environment.power
        Section {
            Picker("Akku-Profil", selection: $store.power.profile) {
                ForEach(PowerProfile.allCases) { Text($0.title).tag($0) }
            }
            .accessibilityIdentifier("settings.profile")
            if store.power.profile == .custom {
                Picker("GPS-Genauigkeit", selection: $store.power.customAccuracy) {
                    ForEach(LocationConfiguration.Accuracy.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                Stepper(value: $store.power.customDistanceFilter, in: 0...50, step: 1) {
                    LabeledContent("Punkt alle", value: store.power.customDistanceFilter == 0
                                   ? "jede Messung" : "\(Int(store.power.customDistanceFilter)) m")
                }
            }
            Toggle("GPS im Lift drosseln", isOn: $store.power.throttleInLift)
            Toggle("Auto-Pause", isOn: $store.power.autoPause)
                .accessibilityIdentifier("settings.autoPause")
            LabeledContent("Verbrauch gemessen", value: store.battery.perHour(store.power.profile)
                .map { "≈ \($0.formatted(.number.precision(.fractionLength(1)))) % pro Stunde" } ?? "noch keine Daten")
        } header: {
            Text("Akku")
        } footer: {
            Text(store.power.profile.explanation
                 + " Auto-Pause: steht man länger als 2 Minuten (Hütte, Anstehen), misst GPS nur noch grob; Barometer und Bewegungssensor wecken es sofort wieder.")
        }
        Section {
            Toggle("Technik-Analyse", isOn: $store.power.motionAnalysis)
                .disabled(store.power.profile == .batterySaver || store.power.profile == .precise)
                .accessibilityIdentifier("settings.motionAnalysis")
        } header: {
            Text("Bewegungssensoren")
        } footer: {
            Text("Misst während der Abfahrten mit Gyroskop und Beschleunigungssensor Aufkantwinkel, Kurven, G-Kraft und Sprünge (Flugzeit). Im Lift und in Pausen aus. Kostet etwas Akku; im Akku-Sparer immer aus, in „Präzise“ immer an. Gilt ab der nächsten Aufzeichnung.")
        }
        .onChange(of: store.power) { environment.tracking.settingsChanged() }
    }
}

/// Auto-Start beim Betreten des Skigebiets und Auto-Stopp.
struct AutomationSettingsSection: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        @Bindable var store = environment.power
        let permissions = environment.permissions
        Section {
            Toggle("Auto-Start im Skigebiet", isOn: $store.automation.autoStart)
                .accessibilityIdentifier("settings.autoStart")
            if store.automation.autoStart {
                Picker("Beim Betreten", selection: $store.automation.startMode) {
                    Text("Nachfragen").tag(AutomationSettings.StartMode.ask)
                    Text("Direkt starten").tag(AutomationSettings.StartMode.automatic)
                }
                LabeledContent("Standort", value: permissions.location.title)
                if permissions.location != .always {
                    Text("Für den Auto-Start braucht Skitracker den Standort „Immer“. Falls die Abfrage nicht erscheint: Einstellungen → Skitracker → Standort → Immer.")
                        .font(.footnote).foregroundStyle(Theme.warning)
                }
                LabeledContent("Überwachung", value: environment.autoStart.isMonitoring ? "aktiv" : "aus")
                if let event = environment.autoStart.lastEvent {
                    Text(event).font(.footnote).foregroundStyle(.secondary)
                }
            }
            Toggle("Auto-Stopp", isOn: $store.automation.autoStop)
                .accessibilityIdentifier("settings.autoStop")
            Toggle("Sturz-Hinweis", isOn: $store.automation.fallHint)
                .accessibilityIdentifier("settings.fallHint")
        } header: {
            Text("Automatik")
        } footer: {
            Text("Standard ist der Start von Hand. Auto-Stopp beendet den Tag, wenn du das Skigebiet 20 Minuten verlassen hast oder ab 15 Uhr 45 Minuten keine Bewegung war. Der Sturz-Hinweis fragt nach einem abrupten Halt aus schneller Fahrt, ob alles in Ordnung ist; er ruft nie selbst Hilfe.")
        }
        .onChange(of: store.automation.autoStart) { _, on in
            Task {
                if on { await environment.autoStart.requestPermissions(permissions) }
                await environment.autoStart.refresh()
            }
        }
    }
}

extension PowerProfile {
    var title: String {
        switch self {
        case .batterySaver: "Akku-Sparer"
        case .balanced: "Ausgewogen"
        case .precise: "Präzise"
        case .custom: "Benutzerdefiniert"
        }
    }

    var explanation: String {
        switch self {
        case .batterySaver: "Akku-Sparer: GPS auf etwa 10 m genau, ein Punkt alle 12 m, im Lift und in Pausen stark gedrosselt. Für lange, kalte Tage."
        case .balanced: "Ausgewogen: beste Genauigkeit, ein Punkt alle 5 m, im Lift und in Pausen gedrosselt. Für normale Skitage."
        case .precise: "Präzise: jede GPS-Messung im Navigationsmodus (GPS plus Bewegungssensoren), dazu Beschleunigung und Gyroskop für den Sturz-Hinweis, auch im Lift genauer. Für detaillierte Heatmaps, braucht am meisten Akku."
        case .custom: "Benutzerdefiniert: Genauigkeit und Abstand während der Fahrt selbst wählen."
        }
    }
}

extension LocationConfiguration.Accuracy {
    var title: String {
        switch self {
        case .navigation: "Navigation"
        case .best: "Beste"
        case .tenMeters: "≈ 10 m"
        case .hundredMeters: "≈ 100 m"
        }
    }
}

extension PowerPolicy.State {
    var title: String {
        switch self {
        case .moving: "GPS genau"
        case .lift: "GPS gedrosselt (Lift)"
        case .stationary: "Auto-Pause"
        }
    }

    var systemImage: String {
        switch self {
        case .moving: "location.fill"
        case .lift: "location"
        case .stationary: "pause.circle"
        }
    }
}
