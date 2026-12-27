import SwiftUI

/// Berg → Übersicht → „Snowboard lernen“: Snowboard für Leute, die noch nie gefahren sind. Übungen der Reihe nach, dazu Wissen zum Nachlesen.
struct LearnView: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let learn = environment.learn
        PageScroll {
            progressCard(learn.mastered)
            SectionTitle(title: "Vor dem ersten Tag")
            VStack(alignment: .leading, spacing: Spacing.m) {
                Text("Welcher Fuß ist vorne?").appText(.headline).foregroundStyle(Theme.textPrimary)
                GroupPicker(selection: Bindable(learn).isGoofy, options: [(false, String(localized: "Links (Regular)")), (true, String(localized: "Rechts (Goofy)"))])
                    .accessibilityIdentifier("learn.stance")
                Text("Du weißt es nicht? Rutsch mit Socken über einen glatten Boden: Der Fuß, der von selbst vorne ist, kommt auch auf dem Board nach vorne. Beides ist gleich gut. Die Animationen richten sich danach.")
                    .font(.footnote).foregroundStyle(Theme.textSecondary)
            }
            .card()
            ForEach(SnowboardCourse.chapters, id: \.title) { chapter in
                FoldCard(LocalizedStringKey(chapter.title), identifier: "learn.chapter.\(chapter.title)") {
                    ForEach(chapter.points, id: \.title) { point in
                        VStack(alignment: .leading, spacing: Spacing.xxs) {
                            Text(point.title).font(.subheadline.weight(.bold)).foregroundStyle(Theme.textPrimary)
                            Text(point.text).font(.subheadline).foregroundStyle(Theme.textSecondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            ForEach(SnowboardCourse.stages, id: \.title) { stageCard($0, mastered: learn.mastered) }
        }
        .background { AppBackground() }
        .navigationTitle("Snowboard lernen")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .accessibilityIdentifier("learn.screen")
    }

    private func progressCard(_ mastered: Set<String>) -> some View {
        let drills = SnowboardCourse.drills, done = drills.count { mastered.contains($0.id) }, next = SnowboardCourse.next(after: mastered)
        return VStack(alignment: .leading, spacing: Spacing.m) {
            HStack(spacing: Spacing.m) {
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    Text(next == nil ? "Geschafft!" : "Dein Fortschritt").appText(.title).foregroundStyle(Theme.textPrimary)
                    Text(next == nil ? "Alle \(drills.count) Übungen sitzen. Jetzt wird es mit jedem Tag auf dem Board besser." : "\(done) von \(drills.count) Übungen sitzen")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.textSecondary)
                }
                Spacer(minLength: 0)
                PercentRing(progress: Double(done) / Double(drills.count), size: 72, lineWidth: 9)
            }
            if let next {
                NavigationLink { DrillView(drill: next) } label: {
                    Label(done == 0 ? "Start: \(next.title)" : "Weiter: \(next.title)", systemImage: "play.fill")
                }
                .buttonStyle(PrimaryButtonStyle())
                .accessibilityIdentifier("learn.next")
            }
        }
        .card(fill: Theme.cobaltSoft)
    }

    @ViewBuilder
    private func stageCard(_ stage: Stage, mastered: Set<String>) -> some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            HStack(alignment: .firstTextBaseline) {
                Text(stage.title).appText(.headline).foregroundStyle(Theme.textPrimary).accessibilityAddTraits(.isHeader)
                Spacer()
                Text(stage.place).font(.footnote.weight(.semibold)).foregroundStyle(Theme.textSecondary)
            }
            if let intro = stage.intro { Text(intro).font(.subheadline).foregroundStyle(Theme.textSecondary) }
            VStack(spacing: 0) {
                ForEach(stage.drills) { drill in
                    if drill.id != stage.drills.first?.id { Divider().overlay(Theme.stroke) }
                    NavigationLink { DrillView(drill: drill) } label: { row(drill, done: mastered.contains(drill.id)) }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("learn.drill.\(drill.id)")
                }
            }
            .padding(.horizontal, Spacing.m)
            .background { StickerShape(raised: false) }
        }
    }

    private func row(_ drill: Drill, done: Bool) -> some View {
        let number = (SnowboardCourse.drills.firstIndex { $0.id == drill.id } ?? 0) + 1
        return HStack(spacing: Spacing.m) {
            Group {
                if done { Image(systemName: "checkmark").font(.footnote.weight(.heavy)) } else { Text("\(number)").font(.subheadline.weight(.heavy)).monospacedDigit() }
            }
            .foregroundStyle(Theme.ink)
            .frame(width: 36, height: 36)
            .background(Theme.gradient(done ? Theme.marker : Theme.surface), in: Circle())
            .overlay(Circle().strokeBorder(Theme.outline, lineWidth: Sticker.border))
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text(drill.title).font(.callout.weight(.bold)).foregroundStyle(Theme.textPrimary)
                Text(drill.goal).font(.footnote).foregroundStyle(Theme.textSecondary)
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.footnote.weight(.bold)).foregroundStyle(Theme.textTertiary)
        }
        .padding(.vertical, Spacing.s + 2)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityValue(done ? "sitzt" : "")
    }
}

#Preview {
    NavigationStack { LearnView() }.environment(AppEnvironment.preview)
}
