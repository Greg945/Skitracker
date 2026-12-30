import SwiftUI

/// Texte zur Sonne auf einer Piste, Uhrzeiten am Skigebiet.
enum SunText {
    private static let timeFormat: Date.FormatStyle = {
        var f = Date.FormatStyle.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)
            .locale(Locale(identifier: "de_AT"))
        f.timeZone = SunService.timeZone
        return f
    }()

    static func time(_ date: Date) -> String { date.formatted(timeFormat) }

    /// Uhrzeit, für den nächsten Tag mit „morgen“ davor.
    static func dayTime(_ date: Date) -> String {
        SunService.calendar.isDateInToday(date) ? time(date) : String(localized: "morgen \(time(date))")
    }

    /// „Sonnig 09:40–14:20 Uhr“, bei Unterbrechungen mehrere Zeiten.
    static func windows(_ day: SunDay) -> String {
        guard !day.windows.isEmpty else {
            return day.maxShare > 0 ? String(localized: "Heute nur teilweise sonnig") : String(localized: "Heute den ganzen Tag im Schatten")
        }
        let times = day.windows.map { "\(time($0.start))–\(time($0.end))" }.joined(separator: String(localized: " und "))
        return String(localized: "Sonnig \(times) Uhr")
    }

    /// Was gerade gilt: „Jetzt sonnig, noch bis 14:20 Uhr“. `preview`: am Zeitregler gewählte Uhrzeit,
    /// dann „Um 13:00 Uhr sonnig, noch bis 14:20 Uhr“.
    static func status(_ day: SunDay, now: Date, preview: Date? = nil) -> String {
        let date = preview ?? now
        let when = preview.map { String(localized: "Um \(time($0)) Uhr") } ?? String(localized: "Jetzt")
        if let current = day.windows.first(where: { $0.start <= date && date < $0.end }) {
            return String(localized: "\(when) sonnig, noch bis \(time(current.end)) Uhr")
        }
        if let next = day.next(after: date) { return String(localized: "\(when) schattig, Sonne ab \(time(next.start)) Uhr") }
        if day.windows.isEmpty { return windows(day) }
        return preview == nil ? String(localized: "Heute keine Sonne mehr") : String(localized: "\(when) keine Sonne mehr")
    }

    /// „Gerade verdecken Wolken die Sonne“, am Zeitregler „Um 13:00 Uhr verdecken Wolken die Sonne“.
    static func covered(_ cover: SunCover, preview: Date? = nil) -> String {
        let when = preview.map { String(localized: "Um \(time($0)) Uhr") } ?? String(localized: "Gerade")
        return switch cover {
        case .clouds: String(localized: "\(when) verdecken Wolken die Sonne")
        case .fog: String(localized: "\(when) verdeckt Nebel die Sonne")
        }
    }
}

extension View {
    /// Hält Sonnenstand und Wetter aktuell, solange die Ansicht sichtbar, die Ebene an und die App im Vordergrund ist.
    func sunUpdates() -> some View { modifier(SunUpdates()) }
}

private struct SunUpdates: ViewModifier {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        let active = environment.sun.isOn && scenePhase == .active
        let needsWeather = active && environment.sun.usesWeather
        content
            .task(id: active) {
                if active { await environment.sun.run() }
            }
            .task(id: needsWeather) {
                // Lädt höchstens stündlich; ohne Netz bleibt der letzte Stand.
                while needsWeather, !Task.isCancelled {
                    await environment.weather.refresh()
                    try? await Task.sleep(for: .seconds(SunService.refreshInterval))
                }
            }
    }
}

/// Knopf auf Karte und Pistenplan: Sonne auf den Pisten an oder aus.
struct SunButton: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        MapLayerToggle(title: "Sonne auf den Pisten", systemImage: "sun.max.fill", isOn: Bindable(environment.sun!).isOn)
            .accessibilityIdentifier("map.sun")
    }
}

/// „91 Pisten sonnig“, bei Wolken und nach Sonnenuntergang ein ehrlicher Hinweis. Antippen öffnet und
/// schließt den Zeitregler; dann steht die gewählte Uhrzeit davor.
struct SunChip: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let sun = environment.sun!
        if sun.isOn, let s = sun.snapshot {
            let label = label(s, preview: sun.preview)
            Button {
                if sun.preview == nil { sun.openPreview() } else { sun.closePreview() }
            } label: {
                FrostChip(text: label.text, systemImage: label.image,
                          trailingImage: sun.preview == nil ? "slider.horizontal.3" : "xmark")
            }
            .buttonStyle(.plain)
            .accessibilityLabel(label.text)
            .accessibilityHint(sun.preview == nil ? "Öffnet den Zeitregler" : "Zeigt wieder die Sonne von jetzt")
            .accessibilityIdentifier("map.sunChip")
        }
    }

    /// Die Sonne selbst steht schon auf dem Knopf daneben.
    private func label(_ s: SunSnapshot, preview: Date?) -> (text: String, image: String?) {
        let count = s.sunnyGroups.count
        if let preview {
            let time = SunText.time(preview)
            return switch environment.sunCover(at: preview) {
            case .clouds: (String(localized: "\(time) Uhr: bewölkt"), "cloud.fill")
            case .fog: (String(localized: "\(time) Uhr: Nebel"), "cloud.fog.fill")
            case nil: (String(localized: "\(time) Uhr: \(count) sonnig"), nil)
            }
        }
        if s.sun.elevation <= 0 { return (String(localized: "Sonne ist weg"), "moon.stars.fill") }
        switch environment.sunCover(at: environment.sun.now) {
        case .clouds: return (String(localized: "Bewölkt"), "cloud.fill")
        case .fog: return (String(localized: "Nebel"), "cloud.fog.fill")
        case nil: break
        }
        return (count == 1 ? String(localized: "1 Piste sonnig") : String(localized: "\(count) Pisten sonnig"), nil)
    }
}

/// Zeitregler: Uhrzeit von Sonnenaufgang bis -untergang schieben, Karte und Pistenplan zeigen die Sonne dazu.
/// Nur sichtbar, wenn eine Uhrzeit gewählt ist.
struct SunTimePanel: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let sun = environment.sun!
        if sun.isOn, let preview = sun.preview, let day = sun.daylight {
            VStack(spacing: Spacing.s) {
                HStack(alignment: .firstTextBaseline) {
                    BigNumber(value: SunText.time(preview), unit: String(localized: "Uhr"), style: .metric)
                        .accessibilityIdentifier("sun.time")
                    Spacer()
                    Button("Jetzt") { sun.closePreview() }
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(Theme.accentText)
                        .frame(minWidth: 44, minHeight: 44)
                        .accessibilityHint("Schließt den Zeitregler")
                        .accessibilityIdentifier("sun.now")
                }
                Slider(value: Binding(get: { min(max(preview.timeIntervalSince(day.start), 0), day.duration) },
                                      set: { sun.select(day.start.addingTimeInterval($0)) }),
                       in: 0...day.duration) {
                    Text("Uhrzeit für die Sonne")
                }
                .tint(Theme.accent)
                .accessibilityValue("\(SunText.time(preview)) Uhr")
                .accessibilityIdentifier("sun.slider")
                HStack {
                    Label(SunText.time(day.start), systemImage: "sunrise.fill")
                    Spacer()
                    Label(SunText.time(day.end), systemImage: "sunset.fill")
                }
                .labelStyle(CompactLabelStyle())
                .font(.caption.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(Theme.textSecondary)
            }
            .card(padding: Spacing.m)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("sun.panel")
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }
}

/// Abschnitt „Sonne heute“ im Pistenblatt: was gerade gilt, der Tag als Balken und die Sonnenzeiten.
struct SunSection: View {
    @Environment(AppEnvironment.self) private var environment
    let day: SunDay

    var body: some View {
        let preview = environment.sun.preview
        let now = environment.sun.now
        let shown = preview ?? now
        // Nur wenn die Piste dann sonst in der Sonne läge (nachts oder im Schatten verdecken Wolken nichts)
        let cover = day.isSunny(at: shown) ? environment.sunCover(at: shown) : nil
        Section {
            VStack(alignment: .leading, spacing: Spacing.m) {
                Label(cover.map { SunText.covered($0, preview: preview) } ?? SunText.status(day, now: now, preview: preview),
                      systemImage: cover != nil ? "cloud.fill" : day.isSunny(at: shown) ? "sun.max.fill" : "cloud.sun")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(Theme.textPrimary)
                    .accessibilityIdentifier("map.detail.sunStatus")
                if !day.shares.isEmpty { SunDayBar(day: day, now: shown) }
            }
            .padding(.vertical, Spacing.xs)
        } header: {
            Text("Sonne heute")
        }
    }
}

/// Der Tag von Sonnenaufgang bis -untergang: Höhe = Anteil der Piste in der Sonne, Strich = jetzt bzw. gewählte Uhrzeit.
struct SunDayBar: View {
    let day: SunDay
    let now: Date

    var body: some View {
        Canvas { ctx, size in
            let plot = CGRect(x: 0, y: 0, width: size.width, height: size.height - 18)
            let length = day.end.timeIntervalSince(day.start)
            func x(_ date: Date) -> CGFloat { plot.width * date.timeIntervalSince(day.start) / length }
            let frame = Path(roundedRect: plot.insetBy(dx: 1, dy: 1), cornerRadius: Radius.s)
            ctx.fill(frame, with: .color(Theme.field))
            var clipped = ctx
            clipped.clip(to: frame)
            var area = Path()
            let w = plot.width / CGFloat(day.shares.count)
            for (i, share) in day.shares.enumerated() where share > 0 {
                let h = plot.height * share
                area.addRect(CGRect(x: CGFloat(i) * w, y: plot.maxY - h, width: w + 0.5, height: h))
            }
            clipped.fill(area, with: .color(Theme.sunMark))
            ctx.stroke(frame, with: .color(Theme.outline), lineWidth: Sticker.border)
            if now >= day.start, now < day.end {
                ctx.fill(Path(roundedRect: CGRect(x: x(now) - 1.5, y: 0, width: 3, height: plot.height), cornerRadius: 1.5),
                         with: .color(Theme.ink))
            }
            // Beschriftung alle 2 bzw. 3 Stunden zur vollen Stunde
            let every = length > 10 * 3600 ? 3 : 2
            let calendar = SunService.calendar
            for hour in stride(from: 0, to: 24, by: every) {
                guard let date = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day.start) else { continue }
                let position = x(date)
                guard position > 14, position < plot.width - 14 else { continue }
                ctx.draw(Text(verbatim: "\(hour)").font(.caption2.weight(.semibold)).foregroundStyle(Theme.textSecondary),
                         at: CGPoint(x: position, y: size.height - 7))
            }
        }
        .frame(height: 66)
        .accessibilityElement()
        .accessibilityLabel(SunText.windows(day))
        .accessibilityIdentifier("map.detail.sunBar")
    }
}

#Preview {
    let start = SunService.calendar.date(bySettingHour: 8, minute: 5, second: 0, of: .now)!
    let shares = (0..<100).map { (i: Int) -> Double in i < 25 ? Double(i) / 50 : i < 75 ? 1 : max(0, Double(90 - i) / 15) }
    let day = SunDay(windows: [DateInterval(start: start.addingTimeInterval(25 * 300), end: start.addingTimeInterval(83 * 300))],
                     shares: shares, start: start, step: 300)
    List { SunSection(day: day).themedRow() }
        .appScreen()
        .environment(AppEnvironment.preview)
}
