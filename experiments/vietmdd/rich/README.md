# VietMDD acoustic models and threshold calibration

**Keep the isolated model as a research candidate.** On the same held-out recordings used for
the [earlier experiment](../README.md), it rejected 44 fewer correct tones than the previous
candidate and passed the same number of errors. Passing 21 of 41 errors is still too frequent for
lesson grading. The bundled model and progression logic are unchanged.

## Comparison

| Model | Features | Cutoff | False passes | False rejections | Balanced accuracy | ROC AUC |
|---|---:|---:|---:|---:|---:|---:|
| Bundled | 20 | 0.50 | 3/41 | 297/455 | 63.70% | 0.565 |
| Prior VietMDD candidate | 20 | 0.50 | 21/41 | 128/455 | 60.32% | 0.664 |
| Isolated, fixed | 37 | 0.50 | 20/41 | 106/455 | 63.96% | 0.680 |
| [Isolated, calibrated](ToneFit-Isolated.mlmodel) | 37 | 0.44 | 21/41 | 84/455 | 65.16% | 0.680 |
| With sentence, fixed | 40 | 0.50 | 21/41 | 100/455 | 63.40% | 0.667 |
| [With sentence, calibrated](ToneFit-Context.mlmodel) | 40 | 0.43 | 23/41 | 80/455 | 63.16% | 0.667 |

At 0.50 the isolated revision gained 3.64 percentage points over the prior model. Changing
its threshold to 0.44 added 1.20 points. This last change spared 22 correct tones while passing
one additional error. The training recipe also changed, so the first gain cannot be attributed
solely to new acoustic features. The sentence model performed slightly better at its fixed cutoff.

## Protocol

- Reuse the original VietMDD alignment and split. Human phoneme transcripts supply same-base
  tone judgments. Training used 1,583 of 1,830 clips from 50 speaker groups, including 32 errors.
  Test scoring covered 496 of 554 clips from 24 groups, including 41 errors. Vavy's existing
  pitch filter excluded the remaining clips. Both models cover the six written tones.
- The [extractor](../../../scripts/pronunciation/rich/Acoustics.swift) adds 17 features to the
  original 20. They describe early and late pitch changes, curvature, span, trough timing, pitch
  variation, voicing gaps, power, periodicity and high-frequency energy. The sentence version
  also measures midpoint, entry and exit pitch relative to median voiced pitch of the same
  recording. It uses no other sentences or speaker history. The isolated model receives only
  the clip. Here, isolated means cut from a sentence, not elicited as a standalone word.
- Both models use Create ML boosted trees with depth 5, 70 iterations, step size 0.15 and seed
  42. Every correct training clip supplies five copies of the correct prompt and one copy for
  each of the five alternative prompts. A real error supplies five negatives for the actual
  prompt. No starter anchors or synthetic recordings are used in this revision.
- Train five folds by sorting the training speaker groups and assigning indices modulo five.
  Collect out-of-fold predictions on actual prompts and on five alternative prompts per correct
  training clip. Choose the cutoff from 0.01 to 0.99 in 0.01 steps that minimizes the worst of
  the observed false pass rate, observed false rejection rate and alternative-prompt acceptance
  rate. Ties favor the higher cutoff. Alternative prompts are a stress test and never enter the
  held-out metrics. The training-fold scores in the [log](evaluation.txt) are used for tuning.
- Refit on all training speakers, save the cutoff and context flag in Core ML metadata, reload
  the compiled models, then evaluate on the same held-out clips as both earlier models. Accept
  a score at or above the cutoff. The score is a fit estimate, not a probability.
- Repeat training produced identical cutoffs, tree payloads and evaluation logs. Core ML can vary
  metadata field order between exports. [Checksums](checksums.txt) identify the saved files.

## Uncertainty and scope

The observed isolated gain was 4.84 points. A paired bootstrap resampling whole speaker groups
10,000 times gave a descriptive 95% percentile interval of +1.65 to +21.55 points. Two resamples
lacked errors and were omitted. The interval is unstable because only eight groups contributed
errors and one contributed 23 of 41. Removing that group gave 73.52% balanced accuracy for the
isolated model versus 65.72% for the prior candidate. The interval does not account for model
development or reuse of the same benchmark across versions.

These results describe a selected sample of native Vietnamese children's speech. They cannot
establish accuracy for adult learners, Southern dialect grading, or live phone audio. The same
[dataset and research-use considerations](../README.md) apply. Do not ship either candidate
without an independent learner evaluation and review of usage terms.

## Reproduction

Use macOS and Xcode. From the repository root, prepare the corpus as in the
[original instructions](../README.md#reproduction), through the alignment step.
The corpus folder must contain `ratings.json`, `subset.json`, `clips/` and `audio/`.

```bash
bash scripts/pronunciation/rich.sh test
bash scripts/pronunciation/rich.sh train "$work" "$work/models"
bash scripts/pronunciation/rich.sh evaluate "$work" "$work/models"
bash scripts/pronunciation/rich.sh score "$work/models/ToneFit-Isolated.mlmodel" má /path/to/clip.wav
bash scripts/pronunciation/rich.sh score "$work/models/ToneFit-Context.mlmodel" má /path/to/clip.wav /path/to/sentence.wav
```

The scorer accepts mono 16 kHz audio and uses only the target's written tone. It cannot verify
the base word. Supply the original utterance as the final argument for the context model.
