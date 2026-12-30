import Foundation

func runChecks() throws {
    func chirp(_ rising: Bool) -> Recording {
        var phase = 0.0
        let samples: [Float] = (0..<8000).map { i in
            let x = Double(i) / 8000
            let frequency = rising ? 160 + 80*x : 240 - 80*x
            phase += 2 * .pi * frequency / 16000
            return Float((0.2 + 0.2*x) * sin(phase))
        }
        return Recording(samples)
    }

    precondition(Recording(Array(repeating: 0, count: 8000)).measure(contextHz: nil) == nil)
    let up = chirp(true), down = chirp(false)
    let rising = up.measure(contextHz: 160)!, falling = down.measure(contextHz: 240)!
    precondition(rising.values["rise"]! > 3 && falling.values["rise"]! < -3)
    precondition(rising.values["powerRise"]! > 2 && rising.values["periodicity"]! > 0.95)
    precondition(rising.values["register"]! > 0 && falling.values["register"]! < 0)
    let isolated = rising.features(.sac, context: false)
    precondition(isolated == up.measure(contextHz: nil)!.features(.sac, context: false))
    precondition(isolated.count == 37 && rising.features(.sac, context: true).count == 40)

    let labels = [Prediction("a", true, 0.73), Prediction("b", false, 0.28)]
    let scores = Scores(labels)
    let threshold = calibrate(scores, contrasts: [0.35])
    precondition(threshold == 0.73 && scores.counts(threshold) == (0,0))
    precondition(scores.auc == 1 && scores.counts(0.28).fp == 1)
    let tied = Scores([Prediction("a", true, 0.3), Prediction("b", false, 0.3)])
    precondition(tied.auc == 0.5)
    precondition(pairedInterval(labels, labels, threshold: 0.5).contains("[0.00, 0.00]"))
    print("Passed signal, isolation, calibration, AUC and clustered interval checks")
}
