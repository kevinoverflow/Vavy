import SwiftUI

struct HomeView: View {
    @Environment(ContentStore.self) private var content
    @Environment(ProgressStore.self) private var progress
    @Environment(AppSettings.self) private var settings
    @Environment(AppRouter.self) private var router
    @State private var showAllUnits = false

    private var path: LearningPath { LearningPath(content: content, progress: progress) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                dailyGoal
                pathSection
                practiceGrid
                challenges
                wordOfTheDay
                if !content.failures.isEmpty { loadWarnings }
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 24)
        }
        .pageBackground()
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(for: String.self) { packID in
            if let pack = content.pack(packID) { LessonDetailView(pack: pack) }
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Xin chào!").font(.vavy(30, .heavy)).tracking(-0.5)
                Text("Hôm nay học gì? · What shall we learn today?")
                    .font(.vavy(14)).foregroundStyle(Palette.muted)
            }
            Spacer(minLength: 0)
            HStack(spacing: 6) {
                Image(systemName: "flame.fill").foregroundStyle(Color(hex: 0xD9531E))
                Text("\(progress.streak)").font(.vavy(15, .bold)).monospacedDigit()
            }
            .padding(.horizontal, 12).frame(minHeight: 36)
            .card(radius: 999)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(progress.streak) day streak")
            Button { router.showSettings = true } label: {
                Image(systemName: "gearshape.fill").font(.system(size: 17)).foregroundStyle(Palette.mutedStrong)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel("Settings")
        }
    }

    // MARK: Daily goal

    private var dailyGoal: some View {
        let xp = progress.xp()
        let goal = max(settings.dailyGoal, 1)
        let next = path.nextActivity()
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Eyebrow("Mục tiêu hôm nay", color: Palette.onGreenMuted)
                Spacer()
                Text(xp >= goal ? "Goal reached!" : "Daily goal").font(.vavy(13)).foregroundStyle(Palette.onGreenMuted)
            }
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(xp)").font(.vavy(40, .heavy)).monospacedDigit()
                Text("/ \(goal) XP").font(.vavy(17, .medium)).foregroundStyle(Palette.onGreenMuted)
            }
            ProgressBar(value: Double(xp) / Double(goal), fill: Palette.gold, track: Palette.greenDeep, height: 10)
            Button {
                if let (pack, activity) = next { router.start(activity, in: pack) } else { router.tab = .vocab }
            } label: {
                HStack(spacing: 8) {
                    Text(next == nil ? "Ôn từ vựng" : "Tiếp tục bài học")
                    Image(systemName: "arrow.right")
                }
            }
            .buttonStyle(PrimaryButtonStyle(fill: .white, foreground: Palette.green, height: 48))
            if let (pack, activity) = next {
                Text("Next: \(pack.title.vi) · \(activity.title.en)")
                    .font(.vavy(12)).foregroundStyle(Palette.onGreenMuted)
            }
        }
        .foregroundStyle(.white)
        .padding(20)
        .background(Palette.green, in: .rect(cornerRadius: 22))
    }

    // MARK: Path

    /// Finished units fold into one row and only the next locked unit is shown, so the path stays short.
    private var pathSection: some View {
        let rows = content.packs.map { (pack: $0, status: path.status($0)) }
        let completed = rows.filter { $0.status == .complete }
        let locked = rows.filter { $0.status.isLocked }
        let open = rows.filter { $0.status != .complete && !$0.status.isLocked }
        let visible = showAllUnits ? rows : open + locked.prefix(1)
        let hiddenLocked = locked.count - 1
        return VStack(alignment: .leading, spacing: 10) {
            SectionTitle(vi: "Lộ trình", en: "Your path")
            if !showAllUnits && !completed.isEmpty {
                foldRow(symbol: "checkmark", text: "\(completed.count) \(completed.count == 1 ? "unit" : "units") hoàn thành · completed")
            }
            ForEach(visible, id: \.pack.id) { row in
                if case .locked = row.status {
                    PackRow(pack: row.pack, status: row.status)
                } else {
                    NavigationLink(value: row.pack.id) { PackRow(pack: row.pack, status: row.status) }
                        .buttonStyle(.plain)
                }
            }
            if showAllUnits {
                foldRow(symbol: "chevron.up", text: "Thu gọn · Show less")
            } else if hiddenLocked > 0 {
                foldRow(symbol: "ellipsis", text: "\(hiddenLocked) more \(hiddenLocked == 1 ? "unit" : "units") · Xem tất cả")
            }
        }
    }

    private func foldRow(symbol: String, text: String) -> some View {
        Button { withAnimation(.snappy) { showAllUnits.toggle() } } label: {
            HStack(spacing: 10) {
                Image(systemName: symbol).font(.system(size: 13, weight: .bold)).foregroundStyle(Palette.greenText)
                    .frame(width: 28, height: 28).background(Palette.mint, in: .circle)
                Text(text).font(.vavy(14, .semibold)).foregroundStyle(Palette.mutedStrong)
                Spacer()
                Image(systemName: showAllUnits ? "chevron.up" : "chevron.down").font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Palette.muted)
            }
            .padding(.horizontal, 14).frame(minHeight: 48)
            .card(radius: 14)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    // MARK: Practice

    private var practiceGrid: some View {
        let due = path.dueCards().count
        return LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
            Button { router.tab = .conversation } label: {
                PracticeTile(symbol: "bubble.left.and.bubble.right", symbolColor: Palette.aqua, title: "Hội thoại",
                             subtitle: "Speak a scene, tones checked per syllable", fill: Palette.night, foreground: .white,
                             subtitleColor: Palette.nightMuted)
            }
            Button { router.tab = .vocab } label: {
                PracticeTile(symbol: "rectangle.on.rectangle", symbolColor: Palette.clay, title: "Từ vựng",
                             subtitle: due == 0 ? "All caught up · nothing due" : "\(due) words due · say them to pass",
                             fill: Palette.surface, border: Palette.line)
            }
        }
        .buttonStyle(.plain)
    }

    private var challenges: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(vi: "Thử thách", en: "Think it through")
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                Button {
                    if let (pack, activity) = path.mixedSpotError() { router.start(activity, in: pack, recordsProgress: false) }
                } label: {
                    PracticeTile(symbol: "magnifyingglass", symbolColor: Palette.clayDeep, title: "Tìm lỗi",
                                 subtitle: "Find the word with the wrong tone, then fix it", fill: Palette.blush,
                                 subtitleColor: Palette.blushInkDeep)
                }
                .disabled(path.mixedSpotError() == nil)
                Button {
                    if let (pack, activity) = path.mixedBuild() { router.start(activity, in: pack, recordsProgress: false) }
                } label: {
                    PracticeTile(symbol: "square.grid.2x2", symbolColor: Palette.greenDeep, title: "Xếp câu",
                                 subtitle: "Build sentences, avoid the tone twins", fill: Palette.mint, subtitleColor: Palette.greenInk)
                }
                .disabled(path.mixedBuild() == nil)
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: Word of the day

    @ViewBuilder private var wordOfTheDay: some View {
        if let word = path.wordOfTheDay() {
            HStack(spacing: 14) {
                Button { router.lookUp(word.card.vi, context: word.card.example, gloss: word.card.en) } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Eyebrow("Từ của ngày · Word of the day")
                        Text(word.card.vi).font(.vavy(26, .heavy)).foregroundStyle(Palette.ink)
                        Group {
                            if let example = word.card.example {
                                Text("\(word.card.en) — \(Text(example).italic())\(word.card.exampleEn.map { " \($0)" } ?? "")")
                            } else {
                                Text(word.card.en)
                            }
                        }
                        .font(.vavy(14)).foregroundStyle(Palette.muted)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
                .accessibilityHint("Opens the dictionary")
                SpeakButton(text: word.card.example ?? word.card.vi, size: 48, label: "Play pronunciation of \(word.card.vi)")
            }
            .padding(16)
            .background(Palette.surface, in: .rect(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(Palette.dashed, style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
        }
    }

    private var loadWarnings: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Some lesson files could not be loaded", systemImage: "exclamationmark.triangle.fill")
                .font(.vavy(14, .bold)).foregroundStyle(Palette.goldInk)
            ForEach(content.failures) { failure in
                Text("\(failure.file): \(failure.message)").font(.vavy(12)).foregroundStyle(Palette.mutedStrong)
            }
        }
        .padding(14)
        .background(Palette.goldSoft, in: .rect(cornerRadius: 14))
    }
}

struct SectionTitle: View {
    var vi: String
    var en: String
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(vi).font(.vavy(19, .bold)).accessibilityAddTraits(.isHeader)
            Spacer()
            Text(en).font(.vavy(13)).foregroundStyle(Palette.muted)
        }
    }
}

struct PracticeTile: View {
    var symbol: String
    var symbolColor: Color
    var title: String
    var subtitle: String
    var fill: Color
    var foreground: Color = Palette.ink
    var subtitleColor: Color = Palette.muted
    var border: Color = .clear

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: symbol).font(.system(size: 22, weight: .semibold)).foregroundStyle(symbolColor)
            Text(title).font(.vavy(16, .bold))
            Text(subtitle).font(.vavy(12)).foregroundStyle(subtitleColor).multilineTextAlignment(.leading)
            Spacer(minLength: 0)
        }
        .foregroundStyle(foreground)
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 116, alignment: .topLeading)
        .background(fill, in: .rect(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(border))
        .contentShape(.rect)
    }
}

struct PackRow: View {
    var pack: LessonPack
    var status: LearningPath.Status

    var body: some View {
        let accent = Palette.accent(pack.accent)
        HStack(spacing: 14) {
            icon(accent)
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("\(pack.order) · \(pack.title.vi)").font(.vavy(16, .bold))
                        .foregroundStyle(isLocked ? Palette.mutedStrong : Palette.ink)
                    Spacer()
                    trailing
                }
                if case .inProgress(let done, let total) = status {
                    ProgressBar(value: Double(done) / Double(total), height: 6)
                }
                Text(subtitle).font(.vavy(13)).foregroundStyle(Palette.muted)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .background(isLocked ? Palette.locked : Palette.surface, in: .rect(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(isLocked ? .clear : (isActive ? Palette.green : Palette.line), lineWidth: isActive ? 2 : 1))
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    private var isLocked: Bool { if case .locked = status { true } else { false } }
    private var isActive: Bool { if case .inProgress = status { true } else { false } }

    private var subtitle: String {
        switch status {
        case .complete: "\(pack.title.en) · hoàn thành"
        case .inProgress: pack.title.en
        case .new: "\(pack.title.en)\(pack.summary.map { " · \($0)" } ?? "")"
        case .locked(let after): "\(pack.title.en) · finish unit \(after) first"
        }
    }

    @ViewBuilder private var trailing: some View {
        switch status {
        case .inProgress(let done, let total):
            Text("\(done)/\(total)").font(.vavy(13, .semibold)).foregroundStyle(Palette.greenText)
        case .new:
            Badge(text: "MỚI")
        default:
            EmptyView()
        }
    }

    @ViewBuilder private func icon(_ accent: (fill: Color, soft: Color, text: Color)) -> some View {
        Group {
            switch status {
            case .complete:
                Image(systemName: "checkmark").font(.system(size: 20, weight: .bold)).foregroundStyle(Palette.greenText)
                    .frame(width: 44, height: 44).background(Palette.mint, in: .rect(cornerRadius: 12))
            case .locked:
                Image(systemName: "lock.fill").font(.system(size: 18)).foregroundStyle(Palette.muted)
                    .frame(width: 44, height: 44).background(Palette.lockedIcon, in: .rect(cornerRadius: 12))
            case .inProgress:
                Image(systemName: pack.icon ?? "book").font(.system(size: 20, weight: .bold)).foregroundStyle(.white)
                    .frame(width: 44, height: 44).background(accent.fill, in: .rect(cornerRadius: 12))
            case .new:
                Image(systemName: pack.icon ?? "book").font(.system(size: 20, weight: .semibold)).foregroundStyle(accent.text)
                    .frame(width: 44, height: 44).background(accent.soft, in: .rect(cornerRadius: 12))
            }
        }
        .accessibilityHidden(true)
    }
}
