# Vietnamese speech in Vavy

Vavy runs **VieNeu-TTS v3 Turbo** locally. The model, pronunciation table, both voice
presets and audio decoder ship in the app. Speech works on first launch without Python,
a network connection, a model download or a server.

The current pack contains 1,620 prompts per voice, about 79 minutes of audio in 33 MB.
The first pass reused 755 exact Whisper matches from the bench and rendered 2,485 new clips.
An additional Vietnamese speech recognizer helped flag possible omissions, repetitions and
tone mismatches for retakes. The six-tone exercise also received a pitch-contour check.
These automated checks do not replace a native listener review, particularly for very
short words and loanwords. The app always uses recordings first where available.

- In Settings › Speech, **VieNeu · Match dialect** follows the current scene or phrasebook
  override, then the app dialect. Bắc uses Đoan Trang. Nam uses Mỹ Duyên. Pick a specific
  voice to override that behavior. Existing explicit Apple voice selections are preserved.
- Recorded reference examples take priority for pronunciation comparisons. The speed slider
  affects synthesized examples. Human references and learner replay stay at their recorded rate.
- New lines in AI roleplay, imported packs and word lookups use the on-device model.
  The next sentence can render while one plays. Stopping, starting a recording or tapping
  another line cancels pending speech. Apple speech handles synthesis or playback failure.
- **Test voice** in Settings › Speech bypasses the bundled and in-memory clips when VieNeu
  is selected. It reports whether the device successfully generated and started playing a line.
- For offline roleplay choose **Apple Intelligence (on-device)** under Settings › AI on a
  supported iPhone with the Vietnamese-capable model installed. External AI providers still
  receive conversation text. Microphone input separately needs Vietnamese on-device speech
  recognition for offline use. Typed replies work without dictation.

## Speech test results

The sibling `speech-test/out` directory contained 3,844 WAV sidecars. The four extensively
tested voices had 530 common prompts with numeric recognition results, covering 2,316 syllables.
These counts use the last judged result per exact input and exclude unscored examples.
Whisper round-trip checks are a proxy. They can miss tone mistakes, confuse regional accents
and produce unrelated text on short clips. No exported listening ratings were found.

| Voice | Exact transcriptions | Tone errors |
|---|---:|---:|
| VieNeu Turbo · Mỹ Duyên | 396 | 21 |
| ZeroTTS · Quang Minh | 364 | 21 |
| ZeroTTS · Mai Chi | 364 | 38 |
| VieNeu Turbo · Đoan Trang | 359 | 43 |

Mỹ Duyên led on exact matches and tied for fewest tone errors. Mai Chi had fewer total
syllable edits when counting all insertions and deletions. The voice decision prioritizes
exact matches, tone accuracy and availability of both regions in one engine.

## On-device inference

The Swift tokenizer uses NFC Vietnamese syllables and punctuation encoded at export time
by SEA-G2P and the checkpoint tokenizer. It expands integers using the Vietnamese locale.
Unfamiliar names may be spelled out. Mixed languages, abbreviations, dates and numbers with
separators may sound different from the desktop text normalizer.

The speech actor lazily loads the model for uncached text. The Objective-C++ bridge runs
the prompt, autoregressive decoder and 16-codebook acoustic transformer through the CPU
provider in [ONNX Runtime](../../Vendor/README.md). Accelerate projects the output heads.
The MOSS decoder produces 48 kHz audio, downmixed to mono PCM for AVAudioPlayer.
A 12 MiB memory cache holds recent clips. Sessions unload after 60 seconds idle or on
a memory warning. Generated speech stays in memory.

The model assets add about 202 MiB before the statically linked runtime. Both backbone
graphs share a 99 MiB per-channel int8 weight file. The projection heads, speaker reference
embeddings and decoder retain the original precision. Keep the ONNX graphs and external
data files together at the app bundle root. Model and library licenses ship in
`Vavy/Resources/Speech/VieNeuNotices.txt`.

### Simulator speech check

On the iPhone 17 simulator, eight prompts in each of the two voices gave **11 of 16**
exact matches after Vietnamese wav2vec2 transcription, lowercase normalization, writing
25 as words and omitting punctuation. This small development check helped choose a
sampling temperature of 0.6. It is not an independent quality estimate. Both 0.6 and
0.8 had the same exact-match count, but at 0.6 the recognizer no longer reported an
extra word after “Chúng mình cùng đi nào.” Recognition errors and accent differences
can also cause mismatches. Phone speed, power use and human listening quality still
need testing on hardware.

| Prompt | Mỹ Duyên | Đoan Trang |
|---|---|---|
| Hôm nay chúng ta cùng luyện nói tiếng Việt. | Exact | Exact |
| Được rồi, hẹn gặp bạn lúc bảy giờ ở nhà ga nhé! | Different | Different |
| Tôi muốn mua 25 quả cam. | Exact | Exact |
| Quyển sách màu xanh nằm trên bàn cạnh cửa sổ. | Exact | Different |
| Tuyệt quá! Chúng mình cùng đi nào. | Exact | Different |
| Mình vừa chuyển đến thành phố Hồ Chí Minh nên chưa biết đường đến bảo tàng. | Exact | Exact |
| Đường phố | Exact | Different |
| Chiều mai bạn có muốn đi uống cà phê với mình không? | Exact | Exact |

### Rebuilding the mobile assets

No export step is needed for normal builds. To regenerate from the local Speech Test
mirror, use the same Python environment as the clip generator with `sea-g2p==0.10.0`.
Install the conversion tools separately so the bench environment stays unchanged.

```bash
PY=../speech-test/local/.venv-vieneu/bin/python
uv pip install --python "$PY" --target build/mobile-tools --no-deps onnx==1.24.0 protobuf ml_dtypes
HF_HUB_OFFLINE=1 PYTHONPATH=build/mobile-tools "$PY" -B scripts/speech/export_mobile.py
```

The exporter expects [VieNeu v3 Turbo](https://huggingface.co/pnnbao-ump/VieNeu-TTS-v3-Turbo)
in `pnnbao-ump--VieNeu-TTS-v3-Turbo/onnx_update` and the
[MOSS Nano ONNX decoder](https://huggingface.co/OpenMOSS-Team/MOSS-Audio-Tokenizer-Nano-ONNX)
in `OpenMOSS-Team--MOSS-Audio-Tokenizer-Nano-ONNX`. Both live under
`../speech-test/local/models` by default. Override with `--models`. The two preset
embeddings come from the installed VieNeu package. Run `VieNeuTests` after export to
check tokenizer parity and actual synthesis of unseen text in both voices.

## Rebuilding the offline pack

The generator uses the same local `vieneu` 3.8.3 environment, ONNX model and audio tokenizer
as the speech test. It reads `../speech-test/local/models` and reuses matching clips from
`../speech-test/out` with zero reported syllable and tone errors. It writes newly generated
WAVs to a separate working directory. Install the `lame` executable for packaging.

```bash
export HF_HUB_OFFLINE=1
work=build/vieneu
../speech-test/local/.venv-vieneu/bin/python -B scripts/speech/voice_pack.py render "$work"
python3 -B scripts/speech/voice_pack.py pack "$work"
```

Rendering resumes from existing WAVs. Use an empty working directory after changing the
model. Generation can vary between takes. To override a take, place a reviewed WAV under
`$work/reviewed/` with the same hashed name used by the generator. Each name uses the
first 24 hex digits of SHA-256 over the UTF-8 preset name, a pipe, and the normalized prompt.
The index preserves punctuation, tone marks and vowel quality while ignoring case and
whitespace differences.

`VieNeu.audio` contains independent 24 kHz mono MP3 clips. `VieNeu.json` indexes each clip by
voice and prompt with a byte offset and count. Keep the two files together. Run the Vavy
tests after rebuilding to verify every lesson, alphabet prompt and preview has both voices.

