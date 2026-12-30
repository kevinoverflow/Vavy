import SwiftUI

struct SpeakingTrainer: View {
    let words: [ToneExplorerActivity.ToneWord]
    @Environment(AppSettings.self) private var settings
    @Environment(Speaker.self) private var speaker
    @Environment(PronunciationRecorder.self) private var recorder
    @Environment(ProgressStore.self) private var progress
    @State private var selected = 0
    @State private var result: PronunciationResult?
    @State private var drill: [Int] = []
    @State private var round = 0

    private var dialect: Dialect { settings.dialect }
    private var word: ToneExplorerActivity.ToneWord { words[selected] }

    var body: some View {
        VStack(spacing: 16) {
            if !drill.isEmpty {
                HStack {
                    Text("Targeted practice · \(round + 1)/\(drill.count)").font(.vavy(14, .bold))
                    Spacer()
                    Button("End") { drill = []; round = 0; choose(selected) }
                }.disabled(recorder.busy)
            }
            VStack(spacing: 8) {
                Text(dialect.shortLabel).font(.vavy(13, .bold)).foregroundStyle(Palette.greenText)
                Text(word.word).font(.vavy(56, .heavy))
                Text(word.meaning).font(.vavy(15, .medium))
                ContourView(values: word.tone.guide(in: dialect)).frame(width: 100, height: 45)
                Text(word.tone.spoken(in: dialect).fixTip).font(.vavy(14)).multilineTextAlignment(.center)
                if recorder.isListening || recorder.phase == .processing {
                    ListeningPanel(text: nil, partial: recorder.partialText, trace: recorder.liveTrace) {
                        Task { await check() }
                    }
                } else if recorder.phase == .preparing {
                    ProgressView()
                } else if result == nil {
                    HStack(spacing: 28) {
                        Button { speaker.reference(word.word, dialect: dialect) } label: {
                            Image(systemName: "speaker.wave.2.fill").frame(width: 52, height: 52)
                                .background(Palette.mint, in: .circle)
                        }.accessibilityLabel("Listen")
                        RecordButton(isRecording: false) { Task { await start() } }
                    }
                    Text(SpeechReference.find(word.word, dialect) == nil ? speaker.synthesizedLabel(word.word, dialect: dialect) : "Recorded example")
                        .font(.vavy(12)).foregroundStyle(Palette.muted)
                    if case .failed(let reason) = recorder.phase { Text(reason).foregroundStyle(Palette.clayText) }
                }
            }
            .frame(maxWidth: .infinity).padding(18).card(radius: 22)

            if let result, !recorder.busy {
                SpeechReview(result: result, expected: word.word)
                HStack {
                    Button("Thử lại · Retry") { Task { await start() } }.buttonStyle(.secondary)
                    Button(drill.isEmpty || round < drill.count - 1 ? "Tiếp · Next" : "Xong · Done") {
                        if drill.isEmpty { choose((selected + 1) % words.count) }
                        else if round + 1 < drill.count { round += 1; choose(drill[round]) }
                        else { drill = []; round = 0; choose(selected) }
                    }.buttonStyle(.primary)
                }
            }
            if drill.isEmpty {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3)) {
                    ForEach(words.indices, id: \.self) { i in
                        Button { choose(i) } label: {
                            VStack {
                                Text(words[i].word).font(.vavy(24, .heavy))
                                Text(words[i].tone.name).font(.vavy(12, .bold))
                            }.frame(maxWidth: .infinity, minHeight: 72)
                                .foregroundStyle(i == selected ? .white : Palette.greenText)
                                .background(i == selected ? Palette.green : Palette.surface, in: .rect(cornerRadius: 16))
                        }
                    }
                }.disabled(recorder.busy)
                recordedExamples.disabled(recorder.busy)
                weekly.disabled(recorder.busy)
                NavigationLink {
                    CalibrationPanel()
                } label: {
                    Label(settings.voiceProfile == nil ? "Calibrate your voice" : "Update voice calibration",
                          systemImage: "waveform")
                }.disabled(recorder.busy)
            }
        }
        .onDisappear { speaker.stop(); recorder.cancel(); result = nil }
    }

    private var recordedExamples: some View {
        DisclosureGroup("Recorded examples · \(dialect.shortLabel)") {
            ForEach(SpeechReference.all.filter { $0.dialect == dialect }, id: \.resource) { ref in
                Button { speaker.reference(ref.word, dialect: dialect) } label: {
                    HStack {
                        Image(systemName: "speaker.wave.2.fill")
                        Text(ref.word).font(.vavy(18, .bold))
                        Spacer()
                        Text(Tone.of(ref.word).name).foregroundStyle(Palette.mutedStrong)
                    }.frame(minHeight: 44)
                }
            }
            Text("Lingua Libre · CC0").foregroundStyle(Palette.muted).font(.vavy(12))
        }
        .font(.vavy(14, .bold)).tint(Palette.greenText)
        .padding(16).card(radius: 18)
    }

    private var weekly: some View {
        let counts = progress.weeklyTones(dialect)
        let recent = progress.recentSlips(limit: 30)
        let focus = Self.practiceOrder(words: words, counts: counts, slips: recent, dialect: dialect)
        return VStack(alignment: .leading, spacing: 10) {
            Text("Last 7 days · \(dialect.shortLabel)").font(.vavy(16, .bold))
            Text("Tone matches when the base syllable was recognized. Unclear takes are excluded.")
                .font(.vavy(13)).foregroundStyle(Palette.muted)
            ForEach(Tone.allCases) { tone in
                let score = counts[tone] ?? ProgressStore.ToneCount()
                HStack {
                    Text(tone.name).frame(width: 60, alignment: .leading)
                    ProgressBar(value: Double(score.matches) / Double(max(1, score.total)),
                                fill: Palette.green, track: Palette.line, height: 7)
                    Text(score.total == 0 ? "—" : "\(score.matches)/\(score.total)")
                        .frame(minWidth: 48, alignment: .trailing)
                }.font(.vavy(14, .semibold)).accessibilityElement(children: .combine)
            }
            if let first = focus.first {
                Button("Practice \(words[first].tone.name) & contrasts") {
                    drill = focus
                    round = 0
                    choose(first)
                }.buttonStyle(.primary)
            }
        }.padding(16).card(radius: 20)
    }

    static func practiceOrder(words: [ToneExplorerActivity.ToneWord], counts: [Tone: ProgressStore.ToneCount],
                              slips: [ToneSlip], dialect: Dialect) -> [Int] {
        let ranked = words.indices.sorted { (counts[words[$0].tone]?.misses ?? 0) > (counts[words[$1].tone]?.misses ?? 0) }
        guard !ranked.isEmpty else { return [] }
        let recent = slips.first { slip in
            guard let a = Tone(rawValue: slip.expectedTone), let b = Tone(rawValue: slip.heardTone) else { return false }
            return a.spoken(in: dialect) != b.spoken(in: dialect) &&
                words.contains { $0.tone == a } && words.contains { $0.tone == b }
        }
        let first = ranked[0]
        let weak = (counts[words[first].tone]?.misses ?? 0) > 0 ? first :
            ranked.first { words[$0].tone.rawValue == recent?.expectedTone } ?? first
        let contrast = slips.lazy.filter { $0.expectedTone == words[weak].tone.name }.compactMap { slip in
            ranked.first { words[$0].tone.name == slip.heardTone &&
                words[$0].tone.spoken(in: dialect) != words[weak].tone.spoken(in: dialect) }
        }.first ?? ranked.first { words[$0].tone.spoken(in: dialect) != words[weak].tone.spoken(in: dialect) }
        guard let contrast else { return [weak] }
        return [weak, contrast, weak, contrast, contrast, weak]
    }

    private func choose(_ index: Int) {
        guard !recorder.busy else { return }
        recorder.reset()
        selected = index
        result = nil
        speaker.reference(words[index].word, dialect: dialect)
    }

    private func start() async {
        guard !recorder.busy else { return }
        speaker.stop()
        result = nil
        await recorder.start()
    }

    private func check() async {
        guard recorder.phase != .processing else { return }
        await recorder.stop()
        guard recorder.phase != .idle else { return }
        let score = recorder.assess(word.word, dialect: dialect)
        result = score
        progress.recordSpeech(score)
    }
}
