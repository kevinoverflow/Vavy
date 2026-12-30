# Vietnamese tone matching with VietMDD

**Recommendation — keep this candidate out of the app.** It reduced false rejections but accepted
over half the labeled tone substitutions at the fixed 0.5 diagnostic threshold. Neither model is
validated for grading second-language learners. Vavy uses the existing model for optional feedback only.

See the [richer acoustic models and calibrated thresholds](rich/README.md) and the
[combined pitch and speech detector](detection/README.md).

## Evaluation on speakers held out from training

| Core ML model | Wrong tone accepted | Correct tone rejected | Balanced accuracy | ROC AUC |
|---|---:|---:|---:|---:|
| Bundled | 3/41 (7.3%) | 297/455 (65.3%) | 63.70% | 0.565 |
| [Candidate](ToneFit-VietMDD.mlmodel) | 21/41 (51.2%) | 128/455 (28.1%) | 60.32% | 0.664 |

The candidate ranked correct tones above errors more often, but lost 3.38 percentage points of
balanced accuracy at the fixed threshold. These rates are for the isolated acoustic estimate.
They do not measure Vavy’s speech recognition, lesson outcomes or production pass rate.

Only eight test speaker groups contributed errors. One accounted for 23 of the 41 usable errors.
In a sensitivity check excluding that group, balanced accuracy was 66.87% for the bundled model
and 65.72% for the candidate. See the [run log](evaluation.txt). This comparison is descriptive.
Threshold tuning or model selection on this test split would require a new independent test set.

## What was measured

[Huu et al., Interspeech 2023](https://www.isca-archive.org/interspeech_2023/huu23_interspeech.pdf)
describe 84 native Vietnamese children and 20 trained annotators. The [VietMDD release](https://github.com/VietMDDDataset/VietMDD)
provides intended and human-transcribed phonemes and links to the recordings. The judgments here
are derived from those annotations. They are not holistic quality ratings. These are syllables cut
from continuous child speech, so results may not transfer to isolated adult learner pronunciations.

1. Preserve the published train and corrected test split. Select all accessible equal-length utterances
   with a same-base tone substitution plus up to five other eligible utterances per speaker group
   using seed 2026. This enriches errors and does not estimate their natural prevalence.
2. Exclude changes to the base phonemes and compare the tone digits, collapsing checked variants
   5a/5b and 6a/6b. Use the six written categories without assuming the speaker's dialect.
   The experiment does not validate Southern merger handling.
3. Align the human transcript with the local [Vietnamese wav2vec 2.0 checkpoint](https://huggingface.co/nguyenvulebinh/wav2vec2-base-vietnamese-250h).
   Pool letter scores across tones before CTC alignment. Recognition supplies timing only. Timing
   boundaries are estimates and were not manually reviewed. Equal syllable counts can still mask
   paired insertions and deletions.
4. Check for speaker group and file overlap between splits and identical audio. Derive groups from
   primary-school filename prefixes and kindergarten folder plus reader suffix. These are proxies
   within the authors' speaker-disjoint split. Verify usable audio with Vavy's Swift pitch extractor.
5. Include the starter anchors and recordings, generate alternative target tones for matched training
   samples, and weight the true matching examples and observed tone errors. Use no generated pairs
   in validation or testing. Compare three boosted-tree settings with five grouped folds on the training
   set. Choose highest pooled balanced accuracy. The winning settings were 50 iterations, depth 5,
   human error weight 4. Training cross-validation reached 83.14%, well above the independent result.
6. Compile the exported model and the bundled baseline and score the same holdout clips once per
   model at 0.5. Balanced accuracy averages correct-tone acceptance and incorrect-tone rejection.
   ROC AUC uses scores bounded to 0–1 with half credit for ties.

| Split | Recordings | Comparable syllables | Usable pitch | Usable errors | Speaker groups with usable data |
|---|---:|---:|---:|---:|---:|
| Training | 263 | 1,830 | 1,583 | 32 of 39 | 50 |
| Test | 110 | 554 | 496 | 41 of 42 | 24 |

The 373 recordings were distinct. Of the 2,580 aligned syllables, 196 had changed base sounds.
The detector abstained on 305 of 2,384 comparable syllables. Metrics exclude those abstentions.
Sparse errors and repeated speakers make the estimates uncertain.

## Reproduction

Use macOS with Xcode and Python 3.11. Keep raw research audio outside the app and source tree.
The aligner uses the local model snapshot at revision `69e9000591623e5a4fc2f502407860bcdc0de0b2`.
The checkpoint's model card lists noncommercial terms. The VietMDD repository does not specify
app redistribution terms. Review permissions before considering product use.

Run from the repository root with the checkpoint already present in the Hugging Face cache.

```bash
work=$(mktemp -d)
python3.11 -m venv "$work/env"
"$work/env/bin/python" -m pip install numpy==2.3.5 torch==2.9.1 transformers==4.53.3
checkpoint="$HOME/.cache/huggingface/hub/models--nguyenvulebinh--wav2vec2-base-vietnamese-250h/snapshots/69e9000591623e5a4fc2f502407860bcdc0de0b2"
"$work/env/bin/python" -B scripts/pronunciation/test_vietmdd.py
"$work/env/bin/python" scripts/pronunciation/vietmdd.py "$work"
"$work/env/bin/python" scripts/pronunciation/align_vietmdd.py "$work" "$checkpoint"
bash scripts/pronunciation/train.sh "$work/ratings.json" "$work/Candidate.mlmodel"
```

[Checksums](checksums.txt) identify the input annotations, selected manifest and both model files.
The candidate reproduced byte for byte in two local runs. Source files and public audio availability
can change. No recordings, reader identifiers or alignment weights are included in this experiment folder.
