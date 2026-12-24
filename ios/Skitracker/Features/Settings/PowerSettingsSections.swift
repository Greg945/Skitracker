import SwiftUI

/// Genauigkeit & Akku (FUSION_PLAN 3.4): vier Vorlagen mit gemessenem Verbrauch und „Maximal für heute“.
/// Alles Weitere (eigener Plan, Drosselung, Rohdaten) steht unter „Erweitert“.
struct PowerSettingsSection: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let store = environment.power
        let active = store.power.activeProfile()
        Section {
            ForEach(PowerProfile.templates) { row($0) }
            // Wer den eigenen Plan gewählt hat, sieht ihn auch hier.
            if store.power.profile == .custom { row(.custom) }
        } footer: {
            Text(active.explanation + " " + rawHint(store.power.plan()))
        }

        Section {
            Toggle(isOn: Binding(get: { store.power.isMaximumForToday() },
                                 set: { store.power.maximumForDay = $0 ? .now : nil })) {
                SettingsToggleLabel(title: "Maximal für heute", systemImage: "scope", tint: Theme.accent)
            }
            .accessibilityIdentifier("settings.maximumToday")
        } footer: {
            Text("Stellt nur für heute auf „Maximal“ und fällt nach dem Skitag auf „\(store.power.profile.title)“ zurück.")
        }

        Section {
            NavigationLink("Erweitert") { SettingsPage(title: "Erweitert") { PowerAdvancedSection() } }
                .accessibilityIdentifier("settings.powerAdvanced")
        }
        .onChange(of: store.power) { environment.tracking.settingsChanged() }
    }

    private func row(_ profile: PowerProfile) -> some View {
        let store = environment.power
        return ProfileRow(profile: profile, selected: store.power.profile == profile,
                          perHour: store.battery.perHour(profile, plan: store.power.plan(for: profile))) {
            store.power.profile = profile
        }
    }

    private func rawHint(_ plan: SensorPlan) -> String {
        guard plan.motion.storesRaw else { return "" }
        let mb = plan.rawMegabytesPerHour.formatted(.number.precision(.fractionLength(0)))
        return String(localized: "Speichert etwa \(mb) MB Rohdaten pro Stunde Fahrt (im Lift pausiert).")
    }
}

/// Für alle, die es genau wissen wollen: eigener Plan, Technik-Analyse, Rohdaten.
struct PowerAdvancedSection: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var showsDetails = false
    @State private var usage = RawDataStore.Usage()
    @State private var confirmDelete = false

    var body: some View {
        @Bindable var store = environment.power
        Section("Eigenes Profil") {
            ProfileRow(profile: .custom, selected: store.power.profile == .custom,
                       perHour: store.battery.perHour(.custom, plan: store.power.plan(for: .custom))) {
                if store.power.customPlan == nil { store.power.customPlan = store.power.plan(for: store.power.profile) }
                store.power.profile = .custom
            }
        }

        MotionAnalysisSection()

        Section {
            if store.power.profile == .custom {
                CustomPlanEditor(plan: Binding(get: { store.power.plan(for: .custom) },
                                               set: { store.power.customPlan = $0 }))
            } else {
                Toggle("GPS im Lift drosseln", isOn: $store.power.throttleInLift)
                Toggle("Auto-Pause", isOn: $store.power.autoPause)
                    .accessibilityIdentifier("settings.autoPause")
                DisclosureGroup("Details", isExpanded: $showsDetails) {
                    PlanSummary(plan: store.power.plan(for: store.power.profile))
                    Button("Anpassen …") {
                        store.power.customPlan = store.power.plan(for: store.power.profile)
                        store.power.profile = .custom
                    }
                    .accessibilityIdentifier("settings.customize")
                }
                .accessibilityIdentifier("settings.details")
            }
        } header: {
            Text(store.power.profile == .custom ? "Eigener Plan" : "Plan „\(store.power.profile.title)“")
        } footer: {
            Text("Auto-Pause: steht man länger als 2 Minuten (Hütte, Anstehen), misst GPS nur noch grob; Barometer und Bewegungssensor wecken es sofort wieder. Fusion: GPS, Beschleunigung, Gyroskop und Barometer werden je Abfahrt zusammengerechnet und geglättet; die Bahn zeigt dann die Schwungform.")
        }

        AutoSaveSection()

        Section {
            LabeledContent("Bewegungs-Rohdaten", value: usage.imuBytes.formatted(.byteCount(style: .file)))
                .accessibilityIdentifier("settings.rawUsage")
            LabeledContent("Replays (GPS, Barometer)", value: usage.replayBytes.formatted(.byteCount(style: .file)))
            if let seconds = store.battery.averageFusionSeconds {
                LabeledContent("Fusion je Abfahrt", value: "≈ " + seconds.formatted(.number.precision(.fractionLength(1))) + " s Rechenzeit")
            }
            Button("Bewegungs-Rohdaten löschen", role: .destructive) { confirmDelete = true }
                .disabled(usage.imuFiles == 0)
        } header: {
            Text("Speicher")
        } footer: {
            Text("Ohne Rohdaten lässt sich eine Abfahrt nicht neu berechnen; fertige Ergebnisse bleiben erhalten.")
        }
        .task { usage = environment.rawData.usage() }
        .confirmationDialog("Alle Bewegungs-Rohdaten löschen?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Löschen", role: .destructive) {
                environment.rawData.removeAllIMU(keeping: environment.tracking.currentRawFiles)
                usage = environment.rawData.usage()
            }
        }
        .onChange(of: store.power) { environment.tracking.settingsChanged() }
    }
}

/// „Automatisch sparen“ (FUSION_PLAN 3.5): bei wenig Akku oder im Stromsparmodus auf ein
/// sparsameres Profil wechseln. Standard aus.
private struct AutoSaveSection: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        @Bindable var store = environment.power
        let auto = store.power.autoSave
        Section {
            Toggle("Bei wenig Akku", isOn: Binding(
                get: { auto.belowBatteryPercent != nil },
                set: { store.power.autoSave.belowBatteryPercent = $0 ? 20 : nil }))
                .accessibilityIdentifier("settings.autoSave.battery")
            if let limit = auto.belowBatteryPercent {
                Stepper(value: Binding(get: { limit }, set: { store.power.autoSave.belowBatteryPercent = $0 }),
                        in: 10...50, step: 5) {
                    LabeledContent("Unter", value: "\(limit) %")
                }
            }
            Toggle("Im Stromsparmodus", isOn: $store.power.autoSave.inLowPowerMode)
            if auto.isEnabled {
                Picker("Dann", selection: $store.power.autoSave.fallbackProfile) {
                    Text(PowerProfile.batterySaver.title).tag(PowerProfile.batterySaver)
                    Text(PowerProfile.balanced.title).tag(PowerProfile.balanced)
                }
            }
        } header: {
            Text("Automatisch sparen")
        } footer: {
            Text("Wechselt während der Aufnahme auf das gewählte Profil, wenn der Akku unter die Grenze fällt (bis zum Ende des Skitags) oder solange der Stromsparmodus von iOS an ist. Auf „Heute“ steht dann der Grund.")
        }
    }
}

/// Eine Vorlage in der Liste: Name, ein Satz, gemessener Verbrauch, Häkchen.
private struct ProfileRow: View {
    let profile: PowerProfile
    let selected: Bool
    let perHour: Double?
    let select: () -> Void

    var body: some View {
        Button(action: select) {
            HStack(alignment: .firstTextBaseline, spacing: Spacing.m) {
                VStack(alignment: .leading, spacing: Spacing.xxs) {
                    Text(profile.title).foregroundStyle(Theme.textPrimary)
                    Text(profile.summary).font(.footnote).foregroundStyle(Theme.textSecondary)
                    Text(perHour.map { "≈ \($0.formatted(.number.precision(.fractionLength(1)))) % pro Stunde gemessen" }
                         ?? String(localized: "Verbrauch: noch keine Daten"))
                        .font(.caption).foregroundStyle(Theme.textTertiary)
                }
                Spacer(minLength: 0)
                if selected {
                    Image(systemName: "checkmark").foregroundStyle(Theme.accent).fontWeight(.semibold)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("settings.profile.\(profile.rawValue)")
    }
}

/// Der aufgelöste Plan einer Vorlage, schreibgeschützt.
private struct PlanSummary: View {
    let plan: SensorPlan

    var body: some View {
        LabeledContent("GPS Fahrt", value: plan.runGPS.title)
        LabeledContent("GPS Lift", value: plan.throttleInLift ? plan.liftGPS.title : String(localized: "wie Fahrt"))
        LabeledContent("GPS Pause", value: plan.autoPause ? plan.pauseGPS.title : String(localized: "aus (keine Auto-Pause)"))
        LabeledContent("Bewegungssensoren", value: plan.motion.title)
        LabeledContent("Sensoren im Lift", value: plan.motion == .off ? "–" : (plan.motionInLift ? "an" : "pausiert"))
        LabeledContent("Fusion", value: plan.fusionEnabled ? plan.fusion.title : String(localized: "aus"))
        LabeledContent("Rohdaten behalten", value: plan.motion.storesRaw ? keepTitle(plan.keepRawDays) : "–")
    }
}

/// Alle Felder des eigenen Plans.
private struct CustomPlanEditor: View {
    @Binding var plan: SensorPlan

    var body: some View {
        Picker("GPS Fahrt", selection: $plan.runGPS.accuracy) {
            ForEach(LocationConfiguration.Accuracy.allCases, id: \.self) { Text($0.title).tag($0) }
        }
        .accessibilityIdentifier("settings.custom.runAccuracy")
        Stepper(value: $plan.runGPS.distanceFilter, in: 0...50, step: 1) {
            LabeledContent("Punkt alle", value: plan.runGPS.distanceFilter == 0
                           ? String(localized: "jede Messung") : "\(Int(plan.runGPS.distanceFilter)) m")
            if plan.runGPS.distanceFilter > 0 {
                Text("Wer stillsteht, liefert so keine Punkte. Der Sturz-Hinweis braucht „jede Messung“.")
                    .font(.footnote).foregroundStyle(Theme.textSecondary)
            }
        }
        Toggle("GPS im Lift drosseln", isOn: $plan.throttleInLift)
        if plan.throttleInLift {
            Picker("GPS im Lift", selection: $plan.liftGPS.accuracy) {
                ForEach(LocationConfiguration.Accuracy.allCases, id: \.self) { Text($0.title).tag($0) }
            }
        }
        Toggle("Auto-Pause", isOn: $plan.autoPause)
            .accessibilityIdentifier("settings.autoPause")
        Picker("Bewegungssensoren", selection: $plan.motion) {
            ForEach(SensorPlan.MotionLevel.allCases) { Text($0.title).tag($0) }
        }
        .accessibilityIdentifier("settings.custom.motion")
        Toggle("Sensoren auch im Lift", isOn: $plan.motionInLift)
            .disabled(plan.motion == .off)
        Picker("Fusion", selection: $plan.fusion) {
            ForEach(SensorPlan.FusionTiming.allCases) { Text($0.title).tag($0) }
        }
        .disabled(!plan.motion.storesRaw)
        Picker("Rohdaten behalten", selection: $plan.keepRawDays) {
            ForEach([3, 7, 14, 30] as [Int?] + [nil], id: \.self) { Text(keepTitle($0)).tag($0) }
        }
        .disabled(!plan.motion.storesRaw)
    }
}

private func keepTitle(_ days: Int?) -> String {
    days.map { String(localized: "\($0) Tage") } ?? String(localized: "immer")
}

/// Auto-Start beim Betreten des Skigebiets und Auto-Stopp.
struct AutomationSettingsSection: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.openURL) private var openURL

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
            if permissions.location == .always {
                LabeledContent("Nach Abbruch weiter aufzeichnen", value: String(localized: "an"))
                    .accessibilityIdentifier("settings.resume")
            } else {
                Button {
                    if permissions.location == .whenInUse, !permissions.askedAlways { permissions.requestAlways() }
                    else { openURL(URL(string: UIApplication.openSettingsURLString)!) }
                } label: {
                    LabeledContent("Nach Abbruch weiter aufzeichnen") {
                        Text("Einschalten").foregroundStyle(Theme.accentText)
                    }
                }
                .foregroundStyle(Theme.textPrimary)
                .accessibilityIdentifier("settings.resume")
            }
        } header: {
            Text("Automatik")
        } footer: {
            Text("Standard ist der Start von Hand. Auto-Start löst einmal am Tag zwischen 7 und 15 Uhr aus: an den Talstationen in Ischgl und Samnaun oder spätestens auf Idalp und Alp Trida. Auto-Stopp beendet den Tag, wenn du das Skigebiet 20 Minuten verlassen hast oder ab 15 Uhr im Tal 45 Minuten keine Bewegung war (am Berg erst ab 19 Uhr). Der Sturz-Hinweis fragt nach einem abrupten Halt aus schneller Fahrt, ob alles in Ordnung ist; er ruft nie selbst Hilfe. Beendet iOS die App während des Skitags, kann sie nur mit dem Standort „Immer“ von selbst weitermachen. Sonst kommt nach 20 Minuten eine Mitteilung.")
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
        case .technique: "Technik"
        case .precise: "Maximal"
        case .custom: "Benutzerdefiniert"
        }
    }

    /// Ein Satz für die Liste.
    var summary: String {
        switch self {
        case .batterySaver: "GPS grob, keine Bewegungssensoren. Für lange, kalte Tage."
        case .balanced: "Genaues GPS, Kurven und Sprünge je Sekunde. Für normale Skitage."
        case .technique: "Jede GPS-Messung, Sensoren mit 50 Hz, Fusion und Schwunganalyse."
        case .precise: "Alles auf Höchststufe: Navigations-GPS, 100 Hz, auch im Lift."
        case .custom: "Jeden Wert selbst einstellen."
        }
    }

    var explanation: String {
        switch self {
        case .batterySaver: "Akku-Sparer: GPS auf etwa 10 m genau, im Lift und in Pausen stark gedrosselt, keine Bewegungssensoren."
        case .balanced: "Ausgewogen: beste Genauigkeit, im Lift und in Pausen gedrosselt; Gyroskop und Beschleunigung mit 25 Hz für Aufkantwinkel, Kurven und Sprünge."
        case .technique: "Technik: jede GPS-Messung, Bewegungssensoren mit 50 Hz als Rohdaten; nach jeder Abfahrt rechnet die Fusion die Bahn und die Schwünge (Radius, Kurvenlage, Dauer). Braucht mehr Akku."
        case .precise: "Maximal: jede GPS-Messung im Navigationsmodus, Bewegungssensoren mit 100 Hz, auch im Lift (Sturz-Hinweis), Rohdaten bleiben, bis du sie löschst. Höchste Genauigkeit, braucht am meisten Akku."
        case .custom: "Benutzerdefiniert: jeden Teil des Plans selbst wählen."
        }
    }
}

extension SensorPlan.MotionLevel {
    var title: String {
        switch self {
        case .off: "Aus"
        case .basic: "Basis 25 Hz"
        case .technique: "Technik 50 Hz"
        case .maximum: "Maximal 100 Hz"
        }
    }
}

extension SensorPlan.FusionTiming {
    var title: String {
        switch self {
        case .off: "Aus"
        case .afterRun: "Nach jeder Abfahrt"
        case .dayEnd: "Am Tagesende"
        case .whileCharging: "Nur beim Laden"
        case .manual: "Nur von Hand"
        }
    }
}

extension LocationConfiguration {
    var title: String {
        distanceFilter == 0 ? "\(accuracy.title), jede Messung" : "\(accuracy.title), alle \(Int(distanceFilter)) m"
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

#Preview {
    NavigationStack {
        List { PowerSettingsSection() }
    }
    .environment(AppEnvironment.preview)
}
