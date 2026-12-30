import Foundation

struct Prediction {
    let speaker: String
    let accepted: Bool
    let score: Double

    init(_ speaker: String, _ accepted: Bool, _ score: Double) {
        precondition(score.isFinite)
        self.speaker = speaker
        self.accepted = accepted
        self.score = min(1, max(0, score))
    }
}

struct Scores {
    var matched = [Double]()
    var incorrect = [Double]()

    init(_ predictions: [Prediction]) {
        for p in predictions {
            if p.accepted { matched.append(p.score) } else { incorrect.append(p.score) }
        }
        precondition(!matched.isEmpty && !incorrect.isEmpty, "Both classes required")
    }

    var auc: Double {
        var credit = 0.0
        for match in matched {
            for error in incorrect {
                credit += match > error ? 1 : (match == error ? 0.5 : 0)
            }
        }
        return credit / Double(matched.count * incorrect.count)
    }

    func counts(_ threshold: Double) -> (fp: Int, fr: Int) {
        (incorrect.filter { $0 >= threshold }.count, matched.filter { $0 < threshold }.count)
    }

    func summary(_ threshold: Double) -> String {
        let (fp, fr) = counts(threshold)
        let balanced = 1 - (Double(fp) / Double(incorrect.count) + Double(fr) / Double(matched.count)) / 2
        return String(format: "threshold %.2f | false passes %d/%d | false rejects %d/%d | balanced %.2f%% | AUC %.3f",
                      threshold, fp, incorrect.count, fr, matched.count, balanced * 100, auc)
    }
}

/// Pick a threshold solely from predictions on training speakers excluded from their fold's fit.
/// Minimize the worst of the two human-label error rates and a stress test of alternative prompts.
/// The stress test protects against relying on the small set of observed error types alone.
func calibrate(_ real: Scores, contrasts: [Double]) -> Double {
    precondition(!contrasts.isEmpty)
    var bestCost = Double.infinity, threshold = 0.5
    for step in 1...99 {
        let t = Double(step) / 100
        let counts = real.counts(t)
        let falsePass = Double(counts.fp) / Double(real.incorrect.count)
        let falseReject = Double(counts.fr) / Double(real.matched.count)
        let contrastPass = Double(contrasts.filter { $0 >= t }.count) / Double(contrasts.count)
        let cost = max(falseReject, falsePass, contrastPass)
        if cost <= bestCost { bestCost = cost; threshold = t }
    }
    return threshold
}


/// Paired cluster bootstrap. A resampled speaker contributes all of their samples to both
/// systems. A positive delta means higher balanced accuracy for the new model.
func pairedInterval(_ previous: [Prediction], _ updated: [Prediction], threshold: Double) -> String {
    precondition(previous.count == updated.count)
    struct Counts {
        var positives = 0, negatives = 0, deltaPositive = 0, deltaNegative = 0
    }
    var bySpeaker = [String: Counts]()
    for (a,b) in zip(previous, updated) {
        precondition(a.speaker == b.speaker && a.accepted == b.accepted)
        let delta = ((b.score >= threshold) == b.accepted ? 1 : 0) - ((a.score >= 0.5) == a.accepted ? 1 : 0)
        if a.accepted {
            bySpeaker[a.speaker, default: Counts()].positives += 1
            bySpeaker[a.speaker]!.deltaPositive += delta
        } else {
            bySpeaker[a.speaker, default: Counts()].negatives += 1
            bySpeaker[a.speaker]!.deltaNegative += delta
        }
    }
    let blocks = bySpeaker.keys.sorted().map { bySpeaker[$0]! }
    var seed: UInt64 = 2026
    var estimates = [Double]()
    for _ in 0..<10_000 {
        var sample = Counts()
        for _ in blocks {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            let c = blocks[Int((seed >> 32) % UInt64(blocks.count))]
            sample.positives += c.positives
            sample.negatives += c.negatives
            sample.deltaPositive += c.deltaPositive
            sample.deltaNegative += c.deltaNegative
        }
        guard sample.positives > 0 && sample.negatives > 0 else { continue }
        estimates.append(50 * (Double(sample.deltaPositive) / Double(sample.positives)
                         + Double(sample.deltaNegative) / Double(sample.negatives)))
    }
    estimates.sort()
    guard !estimates.isEmpty else { return "No two-class bootstrap replicates" }
    let low = estimates.count * 25 / 1000
    return String(format: "Paired 95%% interval vs v2 in percentage points [%.2f, %.2f] (%d replicates)",
                  estimates[low], estimates[estimates.count - 1 - low], estimates.count)
}
