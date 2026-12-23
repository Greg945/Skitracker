import SwiftUI

/// Tafel zum Aufklappen: Titel und das Ergebnis in einem Wort, Einzelheiten erst beim Antippen.
/// Für alles, was nicht jeder braucht (Technik, genaue Zahlen, Bahn).
struct FoldCard<Content: View, Footer: View>: View {
    let title: LocalizedStringKey
    var summary: String?
    var identifier = ""
    @ViewBuilder let content: Content
    @ViewBuilder let footer: Footer
    @State private var isOpen: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(_ title: LocalizedStringKey, summary: String? = nil, identifier: String = "", isOpen: Bool = false,
         @ViewBuilder content: () -> Content, @ViewBuilder footer: () -> Footer = { EmptyView() }) {
        self.title = title
        self.summary = summary
        self.identifier = identifier
        self.content = content()
        self.footer = footer()
        _isOpen = State(initialValue: isOpen)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            Button {
                withAnimation(reduceMotion ? nil : Motion.enter) { isOpen.toggle() }
            } label: {
                HStack(spacing: Spacing.s) {
                    Text(title).font(.headline.weight(.bold)).foregroundStyle(Theme.textPrimary)
                    Spacer(minLength: Spacing.s)
                    if let summary, !isOpen {
                        Text(summary).font(.subheadline.weight(.semibold)).monospacedDigit()
                            .foregroundStyle(Theme.textSecondary).lineLimit(1).minimumScaleFactor(0.8)
                    }
                    Image(systemName: "chevron.down")
                        .font(.footnote.weight(.bold)).foregroundStyle(Theme.accentText)
                        .rotationEffect(.degrees(isOpen ? 180 : 0))
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(isOpen ? "aufgeklappt" : summary ?? "zugeklappt")
            .accessibilityIdentifier(identifier)
            if isOpen {
                VStack(alignment: .leading, spacing: Spacing.m) {
                    content
                    footer.font(.footnote).foregroundStyle(Theme.textSecondary)
                }
                .transition(.opacity)
            }
        }
        .padding(.horizontal, Spacing.l)
        .padding(.vertical, Spacing.xs)
        .padding(.bottom, isOpen ? Spacing.m : 0)
        .background { StickerShape(raised: false) }
    }
}

#Preview {
    ScrollView {
        VStack {
            FoldCard("Technik", summary: "42 Schwünge") { Text("Inhalt") } footer: { Text("Fußnote") }
            FoldCard("Alle Zahlen", isOpen: true) { StatGrid { StatCell(title: "Start", value: "10:12") } }
        }
        .padding()
    }
    .appScreen()
}
