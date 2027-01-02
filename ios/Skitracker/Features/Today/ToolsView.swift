import SwiftUI

/// Neben „Skitag starten“ bzw. „Skitag beenden“: öffnet `ToolsView`.
struct ToolsButton: View {
    var body: some View {
        NavigationLink { ToolsView() } label: {
            VStack(spacing: 1) {
                Image(systemName: "wrench.and.screwdriver.fill").font(.system(size: 17, weight: .bold))
                Text("Tools").font(.system(size: 11, weight: .bold))
            }
            .foregroundStyle(Theme.textPrimary)
            .frame(width: 56, height: 56)
            .background { CapsuleSticker(fill: Theme.surface) }
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Tools")
        .accessibilityIdentifier("today.tools")
    }
}

/// Heute → „Tools“: was man rund ums Fahren benutzt, aber nichts mit dem Skigebiet zu tun hat.
struct ToolsView: View {
    var body: some View {
        PageScroll {
            VStack(spacing: 0) {
                NavigationLink { LearnView() } label: { LinkRow(title: "Snowboard lernen", systemImage: "figure.snowboarding") }
                    .accessibilityIdentifier("tools.learn")
                Divider().overlay(Theme.stroke)
                NavigationLink { CoachView() } label: { LinkRow(title: "KI-Technikanalyse", systemImage: "video.fill") }
                    .accessibilityIdentifier("tools.coach")
            }
            .buttonStyle(.plain)
            .padding(.horizontal, Spacing.m)
            .background { StickerShape(raised: false) }
        }
        .background { AppBackground() }
        .navigationTitle("Tools")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .accessibilityIdentifier("tools.screen")
    }
}

#Preview {
    NavigationStack { ToolsView() }.environment(AppEnvironment.preview)
}
