# Pronunciation in Vavy

Open **Thanh điệu → Luyện nói** to choose a syllable, record, compare takes and practice a contrast.
**Settings → Voice calibration** saves an optional pitch midpoint and range. Say the prompt twice at a
comfortable volume. Calibration uses the microphone locally and does not request transcription.
Clear it from the same screen when changing speakers.

## What counts

- Apple Speech transcribes graded attempts without the answer as a recognition hint. On-device recognition is
  preferred by default when supported. Other configurations can use Apple's speech service.
- A match requires every expected syllable, with its tone. Southern practice accepts hỏi and ngã on the same
  base syllable. A scripted scene can specify its own dialect. Tone marks in writing stay unchanged.
- Insufficient voiced audio, clipping, recognition timeouts, missing transcripts and low confidence produce
  a retry. These takes do not count as tone slips, lapses, or pronunciation attempts. A learner may still
  choose to skip an item.
- The seven-day breakdown counts recognized matches and same-base tone substitutions. Wrong words, missing
  words and uncertain takes are excluded. Targeted practice prioritizes missed tones and uses past confusions
  for contrasts. Resetting progress clears these statistics.
- The replay buffer holds at most 45 seconds in memory. Compare plays the example followed by the take.
  Moving on, recording again or leaving the session clears the take. The app does not add voice recordings
  to the training set.

## Acoustic feedback

YIN estimates pitch at 10 ms intervals from 40 ms windows. Analysis trims silence, rejects isolated and
extreme pitch estimates and maps the voiced span to five time buckets. Pitch is relative to the first voiced
bucket. Optional calibration scales excursions and supplies relative register for coaching.

The chart uses the recorded example when it has a usable pitch track, otherwise a schematic guide.
Connected speech uses separately timed syllables for pitch and reliable gaps for pause hints.
The app skips pitch coaching for guessed syllable boundaries. Spelling comparisons suggest which vowel,
opening or ending to listen for. They do not measure consonant articulation or diagnose a phoneme error.

Shape, duration and model match are experimental. Recognition confidence describes the transcript.
No acoustic score gates a card, XP, or lesson completion. The current model cannot reliably assess voice
quality, glottalization or naturalness. Its output is a similarity estimate, not a calibrated probability.

## Reference recordings

The ten unmodified WAV files in [the reference manifest](Vavy/Resources/Pronunciation/SpeechReferences.json)
are Lingua Libre recordings from Wikimedia Commons by Jessica Nguyen (Pamputt) and Penn Zero MSSJ.
Each source page is linked in the manifest and identifies the recording as
[CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/). The dialect labels follow the Vietnamese
audio entries on English Wiktionary. These recordings take priority for reference playback.
For other prompts, [VieNeu](scripts/speech/README.md) follows the selected dialect by default.
An explicit voice choice or Apple fallback may use a different accent. View the human recordings
under **Recorded examples** in Speak mode.

## Rebuilding the experimental model

Run `bash scripts/pronunciation/train.sh` from the repository root on macOS with Xcode.
Create ML trains a boosted tree regressor and writes
`Vavy/Resources/Pronunciation/VietnameseToneFit.mlmodel`. Xcode compiles it into the app.
The trainer and app share the same pitch extractor and feature definitions.

The starter model uses eight usable recordings and 66 synthetic variations of the teaching curves.
The trainer pairs each with matching and contrasting target tones and weights matches four times.
The two tracks with unreliable pitch remain available for listening. A [VietMDD experiment](experiments/vietmdd/README.md)
compared the starter to a newly trained candidate using human-annotated child speech.
The candidate rejected fewer correct tones but passed more errors. Keep the starter advisory.
The [follow-up acoustic experiment](experiments/vietmdd/rich/README.md) includes two more
Core ML candidates with training-only threshold calibration. A [combined detector](experiments/vietmdd/detection/README.md)
adds a frozen speech encoder and a six-tone classifier to the isolated pitch model. On the
reused benchmark it detected 22 of 41 errors and rejected 75 of 455 correct tones, including
8 of 10 correct ngã clips. It remains research-only. No independent second-language learner
evaluation is available.

For consented, isolated learner clips, pass a JSON array with one record per take and a separate output path. Each record uses a
relative audio path, stable anonymous speaker identifier, target word, dialect, human judgment of tone
acceptability, and split assignment. For example, a single record looks like this.

```json
{"file":"sample.wav","speaker":"s017","expected":"má","dialect":"north","accepted":true,"holdout":false}
```

```bash
bash scripts/pronunciation/train.sh /path/to/ratings.json /tmp/Candidate.mlmodel
```

Use a separate candidate path until evaluation is complete. Keep the same speaker in one split only.
The script checks speaker overlap, skips clips without reliable pitch, and requires both accepted and
rejected examples in the usable holdout. With at least five training speaker groups and both labels,
it chooses a recipe by grouped cross-validation before comparing both compiled models.
It reports false passes and false rejections separately at an experimental 0.5 threshold. Include both
dialects, all tones, different voices and microphones, and deliberately incorrect takes. Compare with
independent Vietnamese listener judgments before using any threshold for progression.

For device QA, try a quiet take, clipped audio, a wrong tone, a different vowel and a normal sentence.
Check playback order, cancellation during recognition, the Southern merger, no history change after an
unclear take, and recovery after microphone permission is denied.
