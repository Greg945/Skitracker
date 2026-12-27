import SwiftUI

/// Karte „Video der Piste“ im Detailblatt. Lädt erst beim Antippen etwas aus dem Netz und
/// hält am Ende der Piste an.
struct PisteVideoCard: View {
    let video: PisteVideo
    var heading: LocalizedStringKey = "Video der Piste"
    /// Titel auf dem Startbild; nil = Nummer der Piste.
    var label: String?
    /// Zusatz neben dem Kanal, z. B. die Sprache.
    var note: String?
    @Environment(\.openURL) private var openURL
    @State private var isOpen = false
    @State private var phase = YouTubeClipPlayer.Phase.loading
    /// Hochzählen = noch einmal von vorn.
    @State private var replays = 0

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            HStack(spacing: Spacing.s) {
                SectionTitle(title: heading, systemImage: "play.rectangle.fill")
                if video.coverage == .partial { StickerLabel(text: "Teilstück") }
            }
            screen
                .aspectRatio(16 / 9, contentMode: .fit)
                .frame(maxWidth: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: Radius.m, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: Radius.m, style: .continuous)
                    .strokeBorder(Theme.outline, lineWidth: Sticker.border))
            Text([video.channel, "YouTube", note].compactMap { $0 }.joined(separator: " · "))
                .font(.footnote)
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(1)
                .accessibilityIdentifier("map.detail.video.channel")
            HStack {
                if isOpen, phase == .playing || phase == .finished {
                    Button("Nochmal", systemImage: "arrow.counterclockwise") { replays += 1 }
                        .accessibilityIdentifier("map.detail.video.replay")
                }
                Spacer()
                if let url = video.watchURL {
                    Button("In YouTube öffnen", systemImage: "arrow.up.right.square") { openURL(url) }
                        .accessibilityIdentifier("map.detail.video.youtube")
                }
            }
            .buttonStyle(.borderless)
            .font(.subheadline.weight(.bold))
            .foregroundStyle(Theme.accentText)
        }
        .card()
        .accessibilityElement(children: .contain)
        // Weggescrollt oder Blatt zu: Player abbauen, damit nichts weiterläuft.
        .onDisappear { isOpen = false }
    }

    @ViewBuilder
    private var screen: some View {
        if isOpen {
            switch phase {
            case .offline: problem("Video braucht Internet", systemImage: "wifi.slash")
            case .unavailable: problem("Video lässt sich hier nicht abspielen", systemImage: "play.slash.fill")
            case .loading, .playing, .finished:
                YouTubeClipPlayer(video: video, replays: replays) { phase = $0 }
                    .overlay { if phase == .loading { ProgressView().tint(Theme.onInk).allowsHitTesting(false) } }
                    .accessibilityIdentifier("map.detail.video.player")
            }
        } else {
            Button(action: open) {
                ZStack {
                    Theme.cobalt
                    VStack(spacing: Spacing.m) {
                        Image(systemName: "play.fill")
                            .font(.title.weight(.bold))
                            .foregroundStyle(Theme.ink)
                            .frame(width: 68, height: 68)
                            .background {
                                ZStack {
                                    Circle().fill(Theme.hardShadow).offset(x: Sticker.offset, y: Sticker.offset)
                                    Circle().fill(Theme.marker)
                                        .overlay(Circle().strokeBorder(Theme.outline, lineWidth: Sticker.border))
                                }
                            }
                        Text([label ?? "Piste \(video.ref)", video.duration.map(Format.duration)].compactMap { $0 }.joined(separator: " · "))
                            .appText(.headline)
                            .multilineTextAlignment(.center)
                            .lineLimit(2)
                            .padding(.horizontal, Spacing.m)
                            .foregroundStyle(Theme.onAccent)
                    }
                }
            }
            .buttonStyle(.pressable)
            .accessibilityLabel(label.map { "Video \($0) abspielen" } ?? "Video von Piste \(video.ref) abspielen")
            .accessibilityIdentifier("map.detail.video.play")
        }
    }

    private func open() {
        phase = .loading
        isOpen = true
    }

    private func problem(_ text: LocalizedStringKey, systemImage: String) -> some View {
        ZStack {
            Theme.violetSoft
            VStack(spacing: Spacing.s) {
                Image(systemName: systemImage).font(.title2.weight(.bold))
                Text(text).appText(.headline).multilineTextAlignment(.center)
                    .accessibilityIdentifier("map.detail.video.problem")
                Button("Erneut versuchen", action: open)
                    .buttonStyle(.borderless)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(Theme.accentText)
            }
            .foregroundStyle(Theme.textPrimary)
            .padding(Spacing.m)
        }
    }
}

/// Kleines Etikett in Mint.
private struct StickerLabel: View {
    let text: LocalizedStringKey

    var body: some View {
        Text(text)
            .font(.caption.weight(.bold))
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, Spacing.s)
            .padding(.vertical, Spacing.xs)
            .background(Theme.marker, in: Capsule())
            .overlay(Capsule().strokeBorder(Theme.outline, lineWidth: Sticker.border))
            .fixedSize()
    }
}

#Preview {
    PisteVideoCard(video: PisteVideo(ref: "14a", video: "KEMhC2udgIg", start: 0, end: 128, coverage: .partial,
                                     title: "Skipiste 14a", channel: "Ischgl"))
        .padding()
        .background(Theme.page)
        .environment(AppEnvironment.preview)
}
