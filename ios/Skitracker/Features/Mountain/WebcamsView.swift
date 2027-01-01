import SwiftUI

/// Berg → Übersicht → „Webcams“: Liste der Kameras, höchste zuerst. Antippen öffnet den Browser, die App lädt selbst nichts.
struct WebcamsView: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var webcams: [ResortWebcam] = []

    var body: some View {
        PageScroll(spacing: Spacing.m) {
            Text("Antippen öffnet die Kamera im Browser. Dafür brauchst du Internet.")
                .font(.footnote).foregroundStyle(Theme.textSecondary)
            if !webcams.isEmpty {
                VStack(spacing: 0) {
                    ForEach(webcams) { cam in
                        if cam.id != webcams.first?.id { Divider().overlay(Theme.stroke) }
                        Link(destination: cam.url) { row(cam) }
                    }
                }
                .buttonStyle(.plain)
                .padding(.horizontal, Spacing.m)
                .background { StickerShape(raised: false) }
            }
            Text("Kameras von ischgl.com").font(.caption2).foregroundStyle(Theme.textTertiary)
        }
        .background { AppBackground() }
        .navigationTitle("Webcams")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .onAppear { webcams = environment.defaultResort.map { ResortLoader().webcams($0.id) } ?? [] }
        .accessibilityIdentifier("webcams.screen")
    }

    private func row(_ cam: ResortWebcam) -> some View {
        HStack(spacing: Spacing.m) {
            Image(systemName: cam.systemImage).foregroundStyle(Theme.accent).frame(width: 28)
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text(cam.name).font(.subheadline.weight(.bold)).foregroundStyle(Theme.textPrimary)
                Text([cam.elevation.map { Format.altitude($0) }, cam.kindTitle].compactMap { $0 }.joined(separator: " · "))
                    .font(.footnote).foregroundStyle(Theme.textSecondary)
            }
            Spacer(minLength: 0)
            Image(systemName: "arrow.up.right").font(.caption.weight(.bold)).foregroundStyle(Theme.textTertiary)
        }
        .frame(minHeight: 56)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

private extension ResortWebcam {
    var systemImage: String {
        switch kind {
        case .panorama: "pano.fill"
        case .live: "play.tv.fill"
        case .webcam: "camera.fill"
        }
    }

    var kindTitle: String {
        switch kind {
        case .panorama: String(localized: "360°-Rundblick")
        case .live: String(localized: "Live-Video")
        case .webcam: String(localized: "Standbild")
        }
    }
}

#Preview {
    NavigationStack { WebcamsView() }.environment(AppEnvironment.preview)
}
