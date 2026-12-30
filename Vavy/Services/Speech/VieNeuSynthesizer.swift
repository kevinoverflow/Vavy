import Foundation

/// SEA-G2P phonemes already encoded with the Turbo BPE tokenizer. Each entry
/// has two variants because the tokenizer merges a preceding space into some phones.
nonisolated struct VieNeuTokenizer {
    enum Failure: Error { case missingModel, unsupportedText, tooLong }
    private let lexicon: [String: [[Int]]]

    init(bundle: Bundle = .main) throws {
        guard let url = bundle.url(forResource: "VieNeuLexicon", withExtension: "json") else {
            throw Failure.missingModel
        }
        lexicon = try JSONDecoder().decode([String: [[Int]]].self, from: Data(contentsOf: url))
    }

    struct Prompt {
        let ids: [Int]
        let words: Int
        var maxFrames: Int {
            // VieNeu's short-word guard prevents extra speech after a missed stop token.
            words <= 4 ? 13 + 5 * (words - 1) : min(300, 24 + 2 * ids.count)
        }
    }

    static func sentences(_ text: String) -> [String] {
        var result: [String] = []
        var sentence = ""
        for word in text.split(whereSeparator: \.isWhitespace) {
            if !sentence.isEmpty { sentence += " " }
            sentence += word
            if sentence.count >= 140 || word.last.map({ ".!?…".contains($0) }) == true {
                result.append(sentence)
                sentence = ""
            }
        }
        if !sentence.isEmpty { result.append(sentence) }
        return result.isEmpty ? [text] : result
    }

    func prompts(_ text: String) throws -> [Prompt] {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "vi_VN")
        formatter.numberStyle = .spellOut
        var output: [Prompt] = []
        var ids: [Int] = []
        var count = 0

        func finish(_ punctuation: String = ".") throws {
            guard count > 0 else { return }
            let ending = count < 5 ? "." : punctuation
            guard let stop = lexicon[ending]?.first else { throw Failure.missingModel }
            output.append(Prompt(ids: ids + stop, words: count))
            ids = []
            count = 0
        }

        func add(_ word: String) throws {
            guard let entry = lexicon[word], entry.count == 2, !entry[0].isEmpty else {
                throw Failure.unsupportedText
            }
            if ids.count + entry[1].count > 176 { try finish() }
            ids += entry[count == 0 ? 0 : 1]
            count += 1
        }

        func spell(_ number: String) throws {
            let parts = number.first == "0" || number.count > 12 ? number.map(String.init) : [number]
            for part in parts {
                guard let value = Int64(part), let name = formatter.string(from: NSNumber(value: value)) else {
                    throw Failure.unsupportedText
                }
                for word in name.split(whereSeparator: { !$0.isLetter }) { try add(String(word)) }
            }
        }

        let normalized = text.lowercased().precomposedStringWithCanonicalMapping
            .replacingOccurrences(of: "%", with: " phần trăm ")
            .replacingOccurrences(of: "₫", with: " đồng ")
        for match in normalized.matches(of: /[\p{L}\p{M}]+|[0-9]+|[.!?…\n,;:]/) {
            let token = String(match.output)
            if let first = token.first, first.isLetter {
                if lexicon[token] != nil {
                    try add(token)
                } else {
                    // Unknown names and acronyms use the local letter pronunciations.
                    for letter in token { try add(String(letter)) }
                }
            } else if token.first?.isNumber == true {
                try spell(token)
            } else if [",", ";", ":"].contains(token) {
                if count > 0, let pause = lexicon[token]?.first, ids.last != pause.last {
                    ids += pause
                    if ids.count >= 176 { try finish() }
                }
            } else {
                try finish(["!", "?"].contains(token) ? token : ".")
            }
        }
        try finish()
        guard !output.isEmpty else { throw Failure.unsupportedText }
        return output
    }
}

/// Isolate the native sessions from the main actor and serialize access to them.
/// No session is created for human recordings, lesson clips, or Apple voices.
actor VieNeuSynthesizer {
    static let shared = VieNeuSynthesizer()
    private var engine: VieNeuEngine?
    private var tokenizer: VieNeuTokenizer?
    private var idle: Task<Void, Never>?
    private let cache = NSCache<NSString, NSData>()

    init() {
        cache.totalCostLimit = 12 * 1024 * 1024
        cache.countLimit = 32
    }

    func unload() {
        guard !Task.isCancelled else { return }
        idle?.cancel()
        idle = nil
        engine = nil
        tokenizer = nil
    }

    func synthesize(_ text: String, voice: VieNeuVoice, useCache: Bool = true) throws -> Data {
        try Task.checkCancellation()
        guard text.utf8.count <= 8192 else { throw VieNeuTokenizer.Failure.tooLong }
        let key = "\(voice.id)\n\(text)" as NSString
        if useCache, let cached = cache.object(forKey: key) { return cached as Data }
        idle?.cancel()
        defer {
            idle = Task { [weak self] in
                try? await Task.sleep(for: .seconds(60))
                guard !Task.isCancelled else { return }
                await self?.unload()
            }
        }
        if tokenizer == nil { tokenizer = try VieNeuTokenizer() }
        guard let tokenizer, let directory = Bundle.main.resourcePath else { throw VieNeuTokenizer.Failure.missingModel }
        let prompts = try tokenizer.prompts(text)
        guard prompts.count <= 16 else { throw VieNeuTokenizer.Failure.tooLong }
        try Task.checkCancellation()
        if engine == nil { engine = try VieNeuEngine(directory: directory) }
        guard let engine else { throw VieNeuTokenizer.Failure.missingModel }
        let preset = voice == .myDuyen ? "MyDuyen.bin" : "DoanTrang.bin"
        var pcm = Data()
        for prompt in prompts {
            try Task.checkCancellation()
            let audio: Data
            do {
                audio = try autoreleasepool {
                    try engine.render(prompt.ids.map { NSNumber(value: $0) }, preset: preset,
                                      maxFrames: prompt.maxFrames, cancelled: { Task.isCancelled })
                }
            } catch {
                try Task.checkCancellation()
                throw error
            }
            try Task.checkCancellation()
            if !pcm.isEmpty { pcm.append(Data(count: 48_000 * 2 / 5)) }
            pcm.append(audio)
        }
        let wav = Self.wave(pcm)
        if useCache { cache.setObject(wav as NSData, forKey: key, cost: wav.count) }
        return wav
    }

    private static func wave(_ pcm: Data) -> Data {
        var data = Data("RIFF".utf8)
        func write<T: FixedWidthInteger>(_ number: T) {
            withUnsafeBytes(of: number.littleEndian) { data.append(contentsOf: $0) }
        }
        write(UInt32(36 + pcm.count))
        data.append(contentsOf: "WAVEfmt ".utf8)
        write(UInt32(16))
        write(UInt16(1)) // linear PCM
        write(UInt16(1)) // mono
        write(UInt32(48_000))
        write(UInt32(96_000))
        write(UInt16(2))
        write(UInt16(16))
        data.append(contentsOf: "data".utf8)
        write(UInt32(pcm.count))
        data.append(pcm)
        return data
    }
}
