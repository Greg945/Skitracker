import SwiftUI

struct RootView: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        @Bindable var router = environment.router
        TabView(selection: $router.tab) {
            ForEach(AppTab.allCases) { tab in
                Tab(tab.title, systemImage: tab.systemImage, value: tab) {
                    tab.content
                }
            }
        }
        .tint(Theme.cobalt)
        .preferredColorScheme(.light)
        .sensoryFeedback(.selection, trigger: router.tab)
        .sheet(item: Bindable(environment.crewLive).pendingInvite) { FriendJoinSheet(invite: $0) }
        .sheet(item: Bindable(environment).openedClip) { clip in
            NavigationStack {
                CoachClipView(id: clip.id)
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fertig") { environment.openedClip = nil } } }
            }
        }
        .alert("Clip nicht geöffnet", isPresented: Binding(get: { environment.clipError != nil }, set: { if !$0 { environment.clipError = nil } })) {
            Button("OK") {}
        } message: { Text(environment.clipError ?? "") }
    }
}

#Preview {
    RootView()
        .environment(AppEnvironment.preview)
}
