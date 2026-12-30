# Catching more tone substitutions on VietMDD

The combined research detector caught **22 of 41** tone errors and rejected **75 of 455**
correct tones. The [previous isolated model](../rich/README.md) caught 20 and rejected 84.
Both additional detections were for prompts with huyền. Keep this experiment outside lesson
grading. It still missed 19 errors and rejected 8 of 10 correct ngã clips.

| Detector on the same 496 clips | Errors caught | Correct tones rejected | Balanced accuracy |
|---|---:|---:|---:|
| Isolated v3 | 20/41 (48.78%) | 84/455 (18.46%) | 65.16% |
| Speech encoder with trained classifier | 17/41 (41.46%) | 57/455 (12.53%) | 64.47% |
| Combined v4 | 22/41 (53.66%) | 75/455 (16.48%) | 68.59% |

- The combined detector kept all 20 previous detections. It rescued 18 correct clips and
  newly rejected nine. The reduction in false rejections is aggregate. For hỏi, rejections
  increased from 11 to 12 of 28. No ngang errors were available for evaluation.
- One speaker group contributed 23 of the 41 errors. Removing it changes the comparison to
  12 vs 13 detections out of 18 and 82 vs 75 false rejections out of 418.
- Resampling the 24 groups together across both models 10,000 times gave descriptive 95%
  percentile intervals of 0 to +8.70 percentage points for detection and −3.84 to 0 points
  for false rejection. Both include zero. Eight groups contributed errors. One resample
  contained no errors and was omitted from the detection interval.
- The [evaluation log](evaluation.txt) includes all six tones. The 58 clips excluded by
  the existing pitch filter remain abstentions, including one error.

## How to interpret these numbers

The comparison uses the [same selected VietMDD sample](../README.md) of native Vietnamese
children speaking in sentences. Human phoneme transcriptions supply the tone labels for
syllables with matching base sounds. These results do not establish accuracy on adult
learners, Southern tone mergers, live microphones or an unselected population.

Speakers and audio stayed separate between training and testing. Model fits and numeric
cutoffs used only training data. **This benchmark has been reused during development.**
After the encoder alone, an earlier combination caught 20 errors and rejected 80 correct clips.
It gained three detections and lost three. That result motivated the stricter rule below.
These comparisons are exploratory. Confirm the rule on new learner recordings before
considering deployment. The checkpoint has noncommercial terms and the corpus permissions
also need review. The app and its bundled model are unchanged.

See the [public adult learner dataset review](adult-data.md) for available materials,
missing annotations and the proposed independent comparison.

## Training and decision rule

1. Reuse the Swift pitch filter and isolated v3 scores. Generate training scores by refitting
   the tree on four of five speaker folds and scoring the omitted speakers. Use the saved v3
   model for test clips. The training sample contains 1,583 usable clips from 50 groups with
   32 human-labeled errors. Both estimators split sorted speaker groups by index modulo five.
2. Run the frozen [Vietnamese wav2vec 2.0 encoder](https://huggingface.co/nguyenvulebinh/wav2vec2-base-vietnamese-250h)
   on each isolated clip. It receives no target text or surrounding sentence. Concatenate
   mean hidden states from layers 4, 8 and 11 with six vowel-tone scores pooled across frames.
   Fit a six-class logistic classifier to the tone actually transcribed, including corrections.
   Train the standardizer within each fold. The final Core ML layer folds the scaling into its
   weights and intercept.
3. For the encoder alone, compare feature sets, regularization and global vs per-tone cutoffs
   on out-of-fold predictions. Limit false rejections to 14% of correct calibration clips.
   Maximize detections, breaking ties by rejection of alternative written tones on correct
   training clips and then fewer false rejections. Alternative prompts never enter test metrics.
4. For the combination, require every v3 calibration detection to survive and allow at most
   90% of v3's calibration false rejections. Search six low encoder cutoffs and four pitch
   floors. Set the high encoder cutoff by ranking correct clips within the remaining budget.
   Prefer more detections, then fewer newly rejected correct clips and fewer total rejections.
   Calibration yielded 27/32 detections and 286/1,551 false rejections, versus 26 and 318
   for v3. See the [training log](training.txt).
5. Refit on all training speakers. Save the classifier and cutoffs in [HeardTone.mlmodel](HeardTone.mlmodel).
   Its 2,310 inputs require the separate encoder. The full detector also requires the
   [pitch model](../rich/ToneFit-Isolated.mlmodel) and [decision code](../../../scripts/pronunciation/detection/detector.py).
   Scores are evidence for the requested tone, not calibrated probabilities of pronunciation quality.

Reject if the encoder score is below 0.025 or the pitch score is below 0.20. For pitch scores
from 0.20 up to but excluding 0.44, accept only when the encoder score is at least 0.82183945
(rounded here). Otherwise accept. Use the full precision stored in the model. The encoder-only
cutoff of 0.1524 is for the comparison row only.

## Reproduction on macOS

Follow the [original preparation steps](../README.md#reproduction) through alignment. Use the
same Python 3.11 environment, local checkpoint and private corpus folder. Run from the project root.
The Swift exporter requires Xcode. Keep intermediate files outside the source tree.

```bash
py="$work/env/bin/python"
"$py" -m pip install scikit-learn==1.7.2 coremltools==9.0
export VECLIB_MAXIMUM_THREADS=1 OMP_NUM_THREADS=1 OPENBLAS_NUM_THREADS=1
dir=scripts/pronunciation/detection
out="$work/detector"
bash scripts/pronunciation/rich.sh test
"$py" -B "$dir/test_detector.py"
for split in train test
do
  bash scripts/pronunciation/rich.sh "export-$split" "$work" "$work/eligible-$split.json"
  "$py" -B "$dir/encode.py" "$work" "$split"
done
"$py" -B "$dir/detector.py" train "$work" "$out"
"$py" -B "$dir/detector.py" evaluate "$work" "$out"
"$py" -B "$dir/detector.py" score "$out" má /path/to/clip.wav
```

The scorer expects a single syllable and mono 16 kHz PCM16 WAV. It abstains for insufficient
pitch and cannot check the base word. Evaluation checks for cross-split duplicate audio,
speaker overlap and decision parity between the compiled head and a fresh Python refit.
Core ML Tools warns about the installed scikit-learn and Torch versions. Export uses the
neural network builder directly and does not invoke either framework converter. The maximum
absolute score difference was 3.47 × 10⁻⁷. Repeating training produced a byte-identical
classifier and identical training and evaluation logs. See [model checksums](checksums.txt).

