import SwiftUI

struct RootView: View {
    @Environment(AppEnvironment.self) private var environment

    @State private var keyboard = false

    init() {
        let ink = UIColor(Theme.ink), bar = UINavigationBar.appearance()
        bar.tintColor = ink
        bar.titleTextAttributes = [.font: PosterFont.uiFont(18, .bold, .headline), .foregroundColor: ink]
        for state in [UIControl.State.normal, .highlighted, .disabled] {
            UIBarButtonItem.appearance().setTitleTextAttributes([.font: PosterFont.uiFont(18, .semibold, .headline)], for: state)
        }
        bar.largeTitleTextAttributes = [.font: PosterFont.uiFont(40, .heavy, .largeTitle), .foregroundColor: ink]
    }

    var body: some View {
        @Bindable var router = environment.router
        VStack(spacing: 0) {
            TabView(selection: $router.tab) {
                ForEach(AppTab.allCases) { tab in
                    Tab(tab.title, systemImage: tab.systemImage, value: tab) {
                        tab.content.toolbar(.hidden, for: .tabBar)
                    }
                }
            }
            if !router.hidesTabBar, !keyboard { PosterTabBar(tab: $router.tab) }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in keyboard = true }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in keyboard = false }
        .font(.body)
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
