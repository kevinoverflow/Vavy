import CoreML
import CreateML
import Foundation
import TabularData

struct Label: Decodable {
    let file, speaker, expected: String
    let dialect: Dialect
    let holdout, accepted: Bool

    var index: Int {
        let name = URL(fileURLWithPath: file).deletingPathExtension().lastPathComponent
        return Int(name.split(separator: "-")[0])!
    }
}

struct Source: Decodable {
    let id, speaker: String
    let holdout: Bool
}

struct Example {
    let data: Measurement
    let label: Label
    var target: Tone { Tone.of(label.expected) }
}

struct Corpus {
    let folder: URL
    let labels: [Label]
    let sources: [Source]

    init(_ folder: URL) throws {
        self.folder = folder
        labels = try JSONDecoder().decode([Label].self, from: Data(contentsOf: folder.appending(path: "ratings.json")))
        sources = try JSONDecoder().decode([Source].self, from: Data(contentsOf: folder.appending(path: "subset.json")))
        precondition(Set(labels.map(\.file)).count == labels.count)
        precondition(Set(sources.map(\.id)).count == sources.count)
        let training = Set(labels.filter { !$0.holdout }.map(\.speaker))
        precondition(training.isDisjoint(with: labels.filter(\.holdout).map(\.speaker)))
        for r in labels {
            let source = sources[r.index]
            precondition(source.holdout == r.holdout && source.speaker == r.speaker)
            precondition(r.dialect == .north && Syllables.split(r.expected).count == 1)
        }
    }

    func read(holdout: Bool) throws -> [Example] {
        let input = labels.filter { $0.holdout == holdout }
        var references = [Int: Double]()
        var result = [Example]()
        for label in input {
            if references[label.index] == nil {
                let name = sources[label.index].id
                let full = try Recording(file: folder.appending(path: "audio/\(name).wav"))
                references[label.index] = full.referenceHz
            }
            let clip = try Recording(file: folder.appending(path: label.file))
            if let data = clip.measure(contextHz: references[label.index]) {
                precondition(data.values["register"] != nil, "Missing sentence reference")
                result.append(Example(data: data, label: label))
            }
        }
        let errors = result.filter { !$0.label.accepted }
        print("\(holdout ? "Test" : "Train") usable \(result.count)/\(input.count), errors \(errors.count)/\(input.filter { !$0.accepted }.count), groups \(Set(result.map(\.label.speaker)).count)")
        return result
    }
}

func fit(_ samples: [Example], context: Bool) throws -> MLBoostedTreeRegressor {
    let keys = samples[0].data.features(.ngang, context: context).keys.sorted()
    var cols = Array(repeating: [Double](), count: keys.count + 1)
    for sample in samples {
        // Observed mismatches only provide evidence against the prompt. For correct
        // samples the other five written tones form contrastive negative pairs.
        let tones = sample.label.accepted ? Tone.allCases : [sample.target]
        for target in tones {
            let row = sample.data.features(target, context: context)
            let positive = sample.label.accepted && target == sample.target
            let repeats = positive ? 5 : (sample.label.accepted ? 1 : 5)
            for (i,key) in keys.enumerated() {
                cols[i].append(contentsOf: repeatElement(row[key]!, count: repeats))
            }
            cols[keys.count].append(contentsOf: repeatElement(positive ? 1.0 : 0.0, count: repeats))
        }
    }
    var frame = DataFrame()
    for (i,key) in (keys + ["fit"]).enumerated() {
        frame.append(column: Column<Double>(name: key, contents: cols[i]))
    }
    return try MLBoostedTreeRegressor(trainingData: frame, targetColumn: "fit",
        parameters: .init(validation: .none, maxDepth: 5, maxIterations: 70, randomSeed: 42, stepSize: 0.15))
}

func score(_ model: MLModel, _ row: Features) throws -> Double {
    let output = try model.prediction(from: MLDictionaryFeatureProvider(dictionary: row))
    guard let value = output.featureValue(for: "fit")?.doubleValue, value.isFinite else {
        throw CocoaError(.coderValueNotFound)
    }
    return min(1, max(0, value))
}

func train(_ samples: [Example], context: Bool, output: URL) throws {
    let groups = Set(samples.map(\.label.speaker)).sorted()
    precondition(groups.count >= 5)
    let fold = Dictionary(uniqueKeysWithValues: groups.enumerated().map { ($1, $0 % 5) })
    var outOfFold = [Prediction](), contrasts = [Double]()
    for i in 0..<5 {
        let estimator = try fit(samples.filter { fold[$0.label.speaker] != i }, context: context)
        let model = estimator.model
        for s in samples where fold[s.label.speaker] == i {
            let row = s.data.features(s.target, context: context)
            outOfFold.append(Prediction(s.label.speaker, s.label.accepted, try score(model, row)))
            if s.label.accepted {
                for t in Tone.allCases where t != s.target {
                    contrasts.append(try score(model, s.data.features(t, context: context)))
                }
            }
        }
    }
    precondition(outOfFold.count == samples.count)
    let cv = Scores(outOfFold)
    let threshold = calibrate(cv, contrasts: contrasts)
    print(output.lastPathComponent, "OOF calibration", cv.summary(threshold))
    print("Alternative prompts accepted \(contrasts.filter { $0 >= threshold }.count)/\(contrasts.count)")
    let model = try fit(samples, context: context)
    let metadata = MLModelMetadata(author: "Vavy", shortDescription: "Research tone match on VietMDD. Not for grading.",
        version: "3", additional: ["threshold": String(threshold), "sentenceContext": String(context),
                                  "features": "Vavy.Acoustics.v3", "split": "VietMDD train"])
    try model.write(to: output, metadata: metadata)
}

struct Predictor {
    let model: MLModel
    let threshold: Double
    let context: Bool
    let legacy: Bool

    init(_ url: URL, legacy: Bool = false) throws {
        self.legacy = legacy
        let compiled = try MLModel.compileModel(at: url)
        defer { try? FileManager.default.removeItem(at: compiled) }
        model = try MLModel(contentsOf: compiled)
        if legacy {
            threshold = 0.5
            context = false
        } else {
            guard let meta = model.modelDescription.metadata[.creatorDefinedKey] as? [String: String],
                  meta["features"] == "Vavy.Acoustics.v3",
                  let cutoff = Double(meta["threshold"] ?? ""), (0...1).contains(cutoff),
                  let useContext = Bool(meta["sentenceContext"] ?? "") else {
                throw CocoaError(.coderInvalidValue)
            }
            threshold = cutoff
            context = useContext
        }
    }

    func predict(_ data: Measurement, _ target: Tone) throws -> Double {
        let input = legacy ? data.clip.features(for: target, dialect: .north) :
            data.features(target, context: context)
        guard Set(input.keys) == Set(model.modelDescription.inputDescriptionsByName.keys) else {
            throw CocoaError(.coderValueNotFound)
        }
        return try score(model, input)
    }
}

func evaluate(_ file: URL, on examples: [Example], legacy: Bool, baseline: [Prediction] = []) throws -> [Prediction] {
    let predictor = try Predictor(file, legacy: legacy)
    let threshold = predictor.threshold
    var predictions = [Prediction]()
    for s in examples {
        let value = try predictor.predict(s.data, s.target)
        predictions.append(Prediction(s.label.speaker, s.label.accepted, value))
    }
    print(file.lastPathComponent, predictor.model.modelDescription.inputDescriptionsByName.count, "features")
    let results = Scores(predictions)
    if threshold != 0.5 { print("  Fixed", results.summary(0.5)) }
    print("  Test", results.summary(threshold))
    let groups = Dictionary(grouping: predictions.filter { !$0.accepted }, by: \.speaker)
    if groups.count > 1, let largest = groups.keys.sorted().max(by: { groups[$0]!.count < groups[$1]!.count }) {
        let sensitivity = Scores(predictions.filter { $0.speaker != largest })
        print("  Excluding largest error group (\(groups[largest]!.count) errors)", sensitivity.summary(threshold))
    }
    if !baseline.isEmpty { print(" ", pairedInterval(baseline, predictions, threshold: threshold)) }
    return predictions
}

func run() throws {
    let args = CommandLine.arguments
    // Keep comparisons with later detectors paired on exactly the v3 pitch filter.
    if args.count == 4 && ["export-train", "export-test"].contains(args[1]) {
        let holdout = args[1] == "export-test"
        let corpus = try Corpus(URL(fileURLWithPath: args[2], isDirectory: true))
        let examples = try corpus.read(holdout: holdout)
        struct Entry: Encodable {
            let file: String
            let baselineScore: Double
            let baselineMatch: Bool
        }
        let baseline = try Predictor(URL(fileURLWithPath:
            "experiments/vietmdd/rich/ToneFit-Isolated.mlmodel"))
        let groups = Set(examples.map(\.label.speaker)).sorted()
        let fold = Dictionary(uniqueKeysWithValues: groups.enumerated().map { ($1, $0 % 5) })
        var entries = [Entry]()
        for i in 0..<(holdout ? 1 : 5) {
            let model = holdout ? baseline.model :
                try fit(examples.filter { fold[$0.label.speaker] != i }, context: false).model
            for sample in examples where holdout || fold[sample.label.speaker] == i {
                let value = try score(model, sample.data.features(sample.target, context: false))
                entries.append(Entry(file: sample.label.file, baselineScore: value,
                                     baselineMatch: value >= baseline.threshold))
            }
        }
        entries.sort { $0.file < $1.file }
        try JSONEncoder().encode(entries).write(to: URL(fileURLWithPath: args[3]), options: .atomic)
        return
    }
    if args.count == 2 && args[1] == "test" {
        try runChecks()
        return
    }
    if (args.count == 5 || args.count == 6) && ["score", "score-raw"].contains(args[1]) {
        let predictor = try Predictor(URL(fileURLWithPath: args[2]))
        precondition(Syllables.split(args[3]).count == 1, "Expected one Vietnamese syllable")
        let clip = try Recording(file: URL(fileURLWithPath: args[4]))
        let reference = args.count == 6 ? try Recording(file: URL(fileURLWithPath: args[5])).referenceHz : nil
        guard !predictor.context || reference != nil else {
            print("Abstain — supply a voiced sentence recording for this model.")
            return
        }
        guard let data = clip.measure(contextHz: reference) else {
            print("Abstain — insufficient pitch.")
            return
        }
        let value = try predictor.predict(data, Tone.of(args[3]))
        if args[1] == "score-raw" {
            print(value)
            return
        }
        print(String(format: "Fit %.4f, threshold %.2f", value, predictor.threshold),
              value >= predictor.threshold ? "match" : "mismatch")
        return
    }
    precondition(args.count == 4 && ["train", "evaluate"].contains(args[1]), "Expected train|evaluate corpusDir modelDir")
    let corpus = try Corpus(URL(fileURLWithPath: args[2], isDirectory: true))
    let output = URL(fileURLWithPath: args[3], isDirectory: true)
    let isolated = output.appending(path: "ToneFit-Isolated.mlmodel")
    let contextual = output.appending(path: "ToneFit-Context.mlmodel")
    if args[1] == "train" {
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let training = try corpus.read(holdout: false)
        try train(training, context: false, output: isolated)
        try train(training, context: true, output: contextual)
    } else {
        let test = try corpus.read(holdout: true)
        let bundled = URL(fileURLWithPath: "Vavy/Resources/Pronunciation/VietnameseToneFit.mlmodel")
        let v2 = URL(fileURLWithPath: "experiments/vietmdd/ToneFit-VietMDD.mlmodel")
        _ = try evaluate(bundled, on: test, legacy: true)
        let baseline = try evaluate(v2, on: test, legacy: true)
        _ = try evaluate(isolated, on: test, legacy: false, baseline: baseline)
        _ = try evaluate(contextual, on: test, legacy: false, baseline: baseline)
    }
}

try run()
