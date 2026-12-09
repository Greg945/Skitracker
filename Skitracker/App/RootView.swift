import SwiftUI

struct RootView: View {
    @State private var selection: AppTab = .today

    var body: some View {
        TabView(selection: $selection) {
            ForEach(AppTab.allCases) { tab in
                Tab(tab.title, systemImage: tab.systemImage, value: tab) {
                    tab.content
                }
            }
        }
        .tint(Theme.accent)
        .preferredColorScheme(.light)
    }
}

#Preview {
    RootView()
        .environment(AppEnvironment.preview)
}
