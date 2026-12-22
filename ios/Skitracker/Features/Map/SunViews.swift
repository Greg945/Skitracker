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

    /// „Sonnig 09:40–14:20 Uhr“, bei Unterbrechungen mehrere Zeiten.
    static func windows(_ day: SunDay) -> String {
        guard !day.windows.isEmpty else {
            return day.maxShare > 0 ? String(localized: "Heute nur teilweise sonnig") : String(localized: "Heute den ganzen Tag im Schatten")
        }
        let times = day.windows.map { "\(time($0.start))–\(time($0.end))" }.joined(separator: String(localized: " und "))
        return String(localized: "Sonnig \(times) Uhr")
    }

    /// Was gerade gilt: „Jetzt sonnig, noch bis 14:20 Uhr“.
    static func status(_ day: SunDay, now: Date) -> String {
        if let current = day.windows.first(where: { $0.start <= now && now < $0.end }) {
            return String(localized: "Jetzt sonnig, noch bis \(time(current.end)) Uhr")
        }
        if let next = day.next(after: now) { return String(localized: "Jetzt schattig, Sonne ab \(time(next.start)) Uhr") }
        if day.windows.isEmpty { return windows(day) }
        return String(localized: "Heute keine Sonne mehr")
    }
}

extension View {
    /// Hält den Sonnenstand aktuell, solange die Ansicht sichtbar, die Ebene an und die App im Vordergrund ist.
    func sunUpdates() -> some View { modifier(SunUpdates()) }
}

private struct SunUpdates: ViewModifier {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        let active = environment.sun.isOn && scenePhase == .active
        content.task(id: active) {
            if active { await environment.sun.run() }
        }
    }
}

/// Knopf „Sonne auf den Pisten“ (Karte und Pistenplan).
struct SunButton: View {
    @Environment(AppEnvironment.self) private var environment
    var dark = false

    var body: some View {
        let sun = environment.sun!
        Button {
            sun.isOn.toggle()
        } label: {
            Image(systemName: sun.isOn ? "sun.max.fill" : "sun.max")
                .foregroundStyle(dark ? (sun.isOn ? Theme.marker : Theme.onInk) : (sun.isOn ? Theme.accent : Theme.textPrimary))
        }
        .buttonStyle(RoundIconButtonStyle(dark: dark))
        .sensoryFeedback(.selection, trigger: sun.isOn)
        .accessibilityLabel("Sonne auf den Pisten")
        .accessibilityValue(sun.isOn ? "an" : "aus")
        .accessibilityIdentifier("map.sun")
    }
}

/// „91 Pisten sonnig“, bei Wolken und nach Sonnenuntergang ein ehrlicher Hinweis.
struct SunChip: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        if environment.sun.isOn, let s = environment.sun.snapshot {
            let count = s.sunnyGroups.count
            Group {
                if s.sun.elevation <= 0 {
                    FrostChip(text: String(localized: "Sonne ist weg"), systemImage: "moon.stars.fill")
                } else if SunService.isOvercast(environment.weather.weather, now: environment.sun.now) {
                    FrostChip(text: String(localized: "Bewölkt, sonst \(count) sonnig"), systemImage: "cloud.fill")
                } else {
                    FrostChip(text: count == 1 ? String(localized: "1 Piste sonnig") : String(localized: "\(count) Pisten sonnig"),
                              systemImage: "sun.max.fill")
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("map.sunChip")
        }
    }
}

/// Abschnitt „Sonne heute“ im Pistenblatt: was gerade gilt, der Tag als Balken und die Sonnenzeiten.
struct SunSection: View {
    @Environment(AppEnvironment.self) private var environment
    let day: SunDay

    var body: some View {
        let now = environment.sun.now
        Section {
            VStack(alignment: .leading, spacing: Spacing.m) {
                Label(SunText.status(day, now: now), systemImage: day.isSunny(at: now) ? "sun.max.fill" : "cloud.sun")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(Theme.textPrimary)
                    .accessibilityIdentifier("map.detail.sunStatus")
                if !day.shares.isEmpty { SunDayBar(day: day, now: now) }
                if SunService.isOvercast(environment.weather.weather, now: now) {
                    Banner(text: String(localized: "Gerade verdecken Wolken die Sonne."), systemImage: "cloud.fill", tint: Theme.accent)
                }
                StatGrid {
                    StatCell(title: "Sonne heute", value: Format.duration(day.total))
                    StatCell(title: "Jetzt in der Sonne", value: "\(Int((day.share(at: now) * 100).rounded())) %", detail: "der Pistenlänge")
                }
            }
            .padding(.vertical, Spacing.xs)
        } header: {
            Text("Sonne heute")
        } footer: {
            Text("Berechnet aus Sonnenstand und Bergschatten, ohne Wolken. Sonnig heißt: mindestens die halbe Piste liegt in der Sonne.")
        }
    }
}

/// Der Tag von Sonnenaufgang bis -untergang: Höhe = Anteil der Piste in der Sonne, Strich = jetzt.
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
            clipped.fill(area, with: .color(Theme.sun))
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
