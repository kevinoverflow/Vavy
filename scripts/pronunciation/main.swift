import CreateML
import CoreML
import Foundation
import TabularData

// Run from the repository root. Additional human labels are isolated words rated
// against the prompted tone. Hold out entire speakers, including all their retries.
struct Rating: Decodable {
    let file: String
    let speaker: String
    let expected: String
    let dialect: Dialect
    let accepted: Bool
    let holdout: Bool
}

let dir = URL(fileURLWithPath: "Vavy/Resources/Pronunciation", isDirectory: true)
let refs = try JSONDecoder().decode([SpeechReference].self, from: Data(contentsOf: dir.appending(path: "SpeechReferences.json")))
var rows = [[String: Double]]()
typealias Row = [String: Double]
var speakers = Set(refs.map(\.speaker))
var held = Set<String>()
var count = 0

func pair(_ sample: ToneSample, _ actual: Tone, _ dialect: Dialect, into rows: inout [Row]) {
    for tone in Tone.allCases where tone.spoken(in: dialect) == tone {
        var row = sample.features(for: tone, dialect: dialect)
        let match = actual.spoken(in: dialect) == tone
        row["fit"] = match ? 1 : 0
        rows += Array(repeating: row, count: match ? 4 : 1)
    }
}

for ref in refs {
    let url = dir.appending(path: ref.resource + ".wav")
    guard let sample = try ToneSample.read(url) else {
        print("Insufficient pitch in \(ref.resource)")
        continue
    }
    print(ref.word, ref.dialect, sample.contour.map { $0.map { String(format: "%.1f", $0) } ?? "-" })
    pair(sample, Tone.of(ref.word), ref.dialect, into: &rows)
    count += 1
}
precondition(count > 0)

// Fill gaps in dialect coverage with explicit teaching templates, varying excursion
// and duration. These are synthetic anchors, not learner judgments or test data.
for dialect in Dialect.allCases {
    for tone in Tone.allCases where tone.spoken(in: dialect) == tone {
        for scale in [0.7, 1.0, 1.3] {
            for length in [0.22, 0.39] {
                let values = tone.guide(in: dialect).map { $0.map { $0 * scale } }
                pair(ToneSample(contour: values, duration: length, coverage: values.contains(nil) ? 0.8 : 1),
                     tone, dialect, into: &rows)
            }
        }
    }
}

struct Sample {
    let clip: ToneSample
    let rating: Rating
    var tone: Tone { Tone.of(rating.expected) }
    var features: Row { clip.features(for: tone, dialect: rating.dialect) }
}

struct Metrics {
    var matched = 0, mismatched = 0, falsePass = 0, falseReject = 0
    private var acceptedScores = [Double]()
    private var rejectedScores = [Double]()
    var auc: Double {
        // Mann–Whitney statistic with half credit for tied scores.
        var credit = 0.0
        for match in acceptedScores {
            for error in rejectedScores {
                credit += match > error ? 1 : (match == error ? 0.5 : 0)
            }
        }
        return credit / (Double(matched) * Double(mismatched))
    }
    var balanced: Double {
        1 - (Double(falsePass) / Double(mismatched) + Double(falseReject) / Double(matched)) / 2
    }
    var summary: String {
        String(format: "false pass %d/%d, false reject %d/%d, balanced accuracy %.2f%%, AUC %.3f",
               falsePass, mismatched, falseReject, matched, 100 * balanced, auc)
    }
    mutating func evaluate(_ model: MLModel, _ samples: [Sample]) throws {
        for s in samples {
            let prediction = try model.prediction(from: MLDictionaryFeatureProvider(dictionary: s.features))
            let fit = prediction.featureValue(for: "fit")!.doubleValue
            precondition(fit.isFinite)
            if s.rating.accepted {
                acceptedScores.append(min(1, max(0, fit)))
                matched += 1
                if fit < 0.5 { falseReject += 1 }
            } else {
                rejectedScores.append(min(1, max(0, fit)))
                mismatched += 1
                if fit >= 0.5 { falsePass += 1 }
            }
        }
    }
}

struct Recipe {
    let depth: Int
    let iterations: Int
    let errorWeight: Int
    var summary: String { "depth \(depth), iterations \(iterations), error weight \(errorWeight)" }
}

func train(_ ratings: [Sample], _ recipe: Recipe, anchors: [Row]) throws -> MLBoostedTreeRegressor {
    var training = anchors
    for s in ratings {
        if s.rating.accepted {
            // Contrast an accepted production with the other tones of the same dialect.
            // These counterfactual prompts are never used for validation or testing.
            pair(s.clip, s.tone, s.rating.dialect, into: &training)
        } else {
            var row = s.features
            row["fit"] = 0
            training += Array(repeating: row, count: recipe.errorWeight)
        }
    }
    var frame = DataFrame()
    for key in training[0].keys.sorted() {
        frame.append(column: Column<Double>(name: key, contents: training.map { $0[key]! }))
    }
    return try MLBoostedTreeRegressor(trainingData: frame, targetColumn: "fit",
        parameters: .init(validation: .none, maxDepth: recipe.depth, maxIterations: recipe.iterations,
                          randomSeed: 42, stepSize: 0.2))
}

var training = [Sample](), test = [Sample]()
var selected = Recipe(depth: 4, iterations: 20, errorWeight: 4)
let bundled = dir.appending(path: "VietnameseToneFit.mlmodel")
let rated = CommandLine.arguments.count > 1
if rated {
    precondition(CommandLine.arguments.count == 3, "Specify ratings.json and a separate candidate.mlmodel path")
    let manifest = URL(fileURLWithPath: CommandLine.arguments[1])
    let ratings = try JSONDecoder().decode([Rating].self, from: Data(contentsOf: manifest))
    var used = Set<URL>()
    for r in ratings {
        precondition(Syllables.split(r.expected).count == 1 && !r.speaker.isEmpty)
        let url = manifest.deletingLastPathComponent().appending(path: r.file).resolvingSymlinksInPath()
        precondition(used.insert(url).inserted, "Repeated audio file")
        if r.holdout { held.insert(r.speaker) } else { speakers.insert(r.speaker) }
        guard let clip = try ToneSample.read(url) else { continue }
        let sample = Sample(clip: clip, rating: r)
        if r.holdout { test.append(sample) } else { training.append(sample) }
    }
    precondition(held.isDisjoint(with: speakers), "Speaker overlap across train and test splits")
    precondition(!training.isEmpty && Set(test.map(\.rating.accepted)).count == 2,
                 "Need usable training samples and both classes in the holdout")
    for (holdout, samples) in [(false, training), (true, test)] {
        let total = ratings.filter { $0.holdout == holdout }
        let errors = total.filter { !$0.accepted }
        print("\(holdout ? "Test" : "Train") usable \(samples.count)/\(total.count), errors \(samples.filter { !$0.rating.accepted }.count)/\(errors.count), speaker groups \(Set(samples.map(\.rating.speaker)).count)")
    }

    // Only use the training split to choose a model. Pool out-of-fold predictions because
    // individual speakers can have no errors. Threshold is fixed before scoring.
    let groups = Set(training.map(\.rating.speaker)).sorted()
    if groups.count >= 5 && Set(training.map(\.rating.accepted)).count == 2 {
        let fold = Dictionary(uniqueKeysWithValues: groups.enumerated().map { ($1, $0 % 5) })
        var best = -Double.infinity
        for recipe in [selected, Recipe(depth: 3, iterations: 50, errorWeight: 8),
                       Recipe(depth: 5, iterations: 50, errorWeight: 4)] {
            var validation = Metrics()
            for i in 0..<5 {
                let estimator = try train(training.filter { fold[$0.rating.speaker] != i }, recipe, anchors: rows)
                try validation.evaluate(estimator.model, training.filter { fold[$0.rating.speaker] == i })
            }
            print("Train CV \(recipe.summary) — \(validation.summary)")
            if validation.balanced > best { best = validation.balanced; selected = recipe }
        }
    }
}
let output = rated ? URL(fileURLWithPath: CommandLine.arguments[2]) : bundled
precondition(!rated || output.resolvingSymlinksInPath() != bundled.resolvingSymlinksInPath())
let regressor = try train(training, selected, anchors: rows)
print("Training used \(count) recorded references, 66 synthetic anchors, \(training.count) rated clips, \(selected.summary)")
let description = rated ? "Research candidate for Vietnamese tone matching. Not for grading." :
    "Experimental isolated Vietnamese tone match. Never use as a pass threshold."
try regressor.write(to: output, metadata: MLModelMetadata(author: "Vavy", shortDescription: description, version: rated ? "2" : "1"))
if rated {
    let errorsBySpeaker = Dictionary(grouping: test.filter { !$0.rating.accepted }, by: \.rating.speaker)
    let largest = errorsBySpeaker.keys.sorted().max { errorsBySpeaker[$0]!.count < errorsBySpeaker[$1]!.count }
    print("Errors from \(errorsBySpeaker.count) groups, largest contributes \(errorsBySpeaker[largest!]!.count)")
    for (name, file) in [("Bundled", bundled), ("Candidate", output)] {
        let compiled = try MLModel.compileModel(at: file)
        defer { try? FileManager.default.removeItem(at: compiled) }
        let model = try MLModel(contentsOf: compiled)
        var metrics = Metrics()
        try metrics.evaluate(model, test)
        print("\(name) holdout — \(metrics.summary)")
        if errorsBySpeaker.count > 1 {
            var sensitivity = Metrics()
            try sensitivity.evaluate(model, test.filter { $0.rating.speaker != largest })
            if sensitivity.matched > 0 {
                print("\(name) without the group contributing most errors — \(sensitivity.summary)")
            }
        }
    }
} else {
    print("No human-rated holdout. This model is for experimental feedback only.")
}
