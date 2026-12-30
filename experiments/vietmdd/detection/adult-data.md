# Public adult learner data for the tone detector

**Status — no qualifying public release verified.** No new weights or adult validation
metrics were produced. The [v4 results](README.md) still describe native child speech.

The previous sample contains 373 source recordings and 2,079 pitch-eligible syllables from
74 speaker groups across training and test. Compare source recordings, independent speakers,
usable syllables and human-confirmed errors separately. Many syllables from the same
speaker provide limited evidence about performance on new voices.

## What was checked

Searches covered Hugging Face, public GitHub repositories, DataCite, OpenAlex, university
archives and Vietnamese speech challenges. These were the most relevant leads.

| Source | Evidence and limitation |
|---|---|
| [Le et al., ICSSE 2023](https://doi.org/10.1109/ICSSE58758.2023.10227159) · [project](https://github.com/hoale0231/A-Deep-Learning-Based-Strategy-for-Vietnamese-Incorrect-Pronunciation-Detection) | The study describes about 70 minutes of non-native Vietnamese with binary word pronunciation scores. The project includes a results CSV but no audio. The linked data folder returned a Google sign-in page when accessed anonymously. Adult status, speaker separation and tone-specific judgments could not be verified. |
| [Kirby and Đinh Lư Giang, Edinburgh DataShare](https://doi.org/10.7488/ds/2635) · [archive README](https://datashare.ed.ac.uk/server/api/core/bitstreams/49dd57b1-aac4-401e-83ee-1a6cb815aaa3/content) | Inspected the ZIP. Production files contain pitch and formant measurements at 11 time bins. Its only five WAV files are synthetic listening stimuli. The perception responses concern those stimuli, so they cannot grade individual learner productions. |
| [American adult learners](https://experts.umn.edu/en/publications/a-comparison-of-native-speaker-and-american-adult-learner-vietnam/) · [Korean learners](https://www.benjamins.com/catalog/jslp.17011.dao) · [Japanese, Lao and Taiwanese learners](https://www.accesson.kr/svn/v.14/1/193/34961) | Relevant production studies. No public release pairing original recordings with per-take human tone annotations and speaker IDs was located. |
| [viet-tones](https://huggingface.co/datasets/StevenLe456/viet-tones) | The dataset card lists 1,080 training examples with audio and an integer label. It does not establish adult learner status, speaker IDs, target versus heard tone, or human rating provenance. |
| [VLSP 2023](https://vlsp.org.vn/vlsp2023/eval/vmd) | The adult portion uses native speakers with deliberate variations. The child portion does not supply an adult cohort. |
| [AIHUB Vietnamese MDD](https://www.aihub.ml/competitions/1053) | The terms restrict data use to participation in the competition. |

## Independent comparison when data becomes available

1. Check public reuse terms, adult learner status, stable pseudonymous speaker IDs, audio,
   expected syllables, dialect, and human ratings linked to each take. For the six-class
   head, a rejected take needs the **heard tone**. A human binary tone judgment alone
   supports evaluation, but an overall word error might concern a consonant or vowel.
2. Before training, reserve an independent corpus or a fixed set of unseen speakers.
   Keep repeats, source sentences and derived clips together. Check audio overlap with
   training and earlier benchmarks. Keep test ratings out of model selection.
3. Use speaker-grouped folds within training to fit and calibrate. Freeze the candidate
   before opening test ratings. Compare it with the unchanged [v4 baseline](checksums.txt)
   on the same eligible clips. Report coverage and abstentions for both systems.
4. Require more human-confirmed errors detected and no increase in total false rejections.
   Report individual decision changes, per-tone and dialect counts, and paired uncertainty
   intervals resampling speakers. Any revision informed by test results needs a fresh test.
