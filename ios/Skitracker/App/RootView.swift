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
        .sheet(item: Bindable(environment.crewLive).pendingInvite) { CrewJoinSheet(invite: $0) }
    }
}

#Preview {
    RootView()
        .environment(AppEnvironment.preview)
}
