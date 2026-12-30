# Vavy · Học tiếng Việt

An iOS app for learning Vietnamese with a focus on the six tones, built in SwiftUI from the
"Vietnamese Learning App" Claude Design canvas.

## Run

Open `Vavy.xcodeproj` in Xcode 26 or later and run the **Vavy** scheme (iOS 26+). Tests:

```bash
xcodebuild -project Vavy.xcodeproj -scheme Vavy -destination 'platform=iOS Simulator,name=iPhone 17' test
```

In Debug builds, launch with `-VavyUnlockAll` to open every unit.

## What's inside

| Screen | From the design | Notes |
|---|---|---|
| Home (Học) | ✓ | Daily XP goal, streak, learning path from lesson JSON, practice tiles, word of the day |
| Tone explorer (Thanh điệu) | ✓ | Explore, listen, or try the speaking trainer and personalized tone contrasts |
| Lesson quiz | ✓ | Multiple choice with notes; "Hỏi AI" explains why |
| Phrasebook (Mẫu câu) | ✓ | Bắc/Nam dialect switch, word-by-word glosses, tap a word to look it up |
| Conversation (Hội thoại) | ✓ | Say each line; every syllable's tone is checked; expected vs. your pitch contour |
| Vocabulary (Từ vựng) | ✓ | Speak-to-pass flashcards with spaced repetition and tone filters |
| Spot the wrong tone (Tìm lỗi) | ✓ | |
| Build the sentence (Xếp câu) | ✓ | Tone-twin distractors and hints |
| Lesson overview | new | All activities in a unit with best scores |
| AI free conversation | new | Role-play any scene with the configured LLM, with corrections and hints |
| Word lookup | new | Lesson glossary, iOS dictionary, Apple Translate and AI explanation |
| Settings, AI, Lesson library | new | Provider setup, import/generate/share lesson packs |

## Architecture

- **Lessons are data.** `LessonPack` (Codable) mirrors the JSON in `Vavy/Resources/Lessons`. See
  [LESSON_FORMAT.md](LESSON_FORMAT.md). `ContentStore` merges bundled and imported packs and validates them.
- **Vietnamese speech.** [VieNeu-TTS v3 Turbo](scripts/speech/README.md) runs on the device.
  Settings › Speech follows the dialect by default, with Đoan Trang for Bắc and Mỹ Duyên for Nam.
  Bundled lessons use instant clips. Imported lessons and new conversation replies use the
  included model without a download or speech server. For offline AI replies, choose Apple
  Intelligence on a device with Vietnamese support. External AI providers still require a connection.
- **Pronunciation.** Graded attempts use Apple Vietnamese recognition without answer hints. The transcript
  determines progress. The app adds pitch and timing coaching, replay, and an experimental Core ML match for
  isolated tones. See [Pronunciation](PRONUNCIATION.md) for recording credits, model training and limitations.
- **LLM adapters.** `LLMClient` has two implementations: `FoundationModelsClient` (Apple Intelligence, on-device) and
  `OpenAICompatibleClient` (any `/chat/completions` server: OpenAI, OpenRouter, Groq, Mistral, Ollama, LM Studio…).
  Choose and configure them in Settings › AI; the API key is stored in the Keychain. Prompts live in `TutorPrompts`.
- **Dictionary.** `UIReferenceLibraryViewController` (the system "Look Up" dictionary; it offers to download a
  Vietnamese dictionary), Apple's Translation sheet, the lesson glossaries, and the AI tutor.
- **Progress.** SwiftData models for completed activities, XP events (daily goal and streak), flashcard scheduling
  (SM-2 style) and tone slips.

## Feedback

Shake the device on any screen (simulator: Device › Shake, ⌃⌘Z) or use Settings › Send feedback now. The app
captures the screen, lets you draw on it and pick a category, and saves a bundle to `Documents/Feedback/<date>-<category>/`:
`screenshot.png`, `annotated.png`, `feedback.json` and a `feedback.md` with your note plus screen context
(tab, open activity, device, appearance, text size). Shaking can be turned off in Settings.

- Simulator: `scripts/pull-feedback.sh` copies it into `./feedback/` (gitignored), where Claude can read it.
- iPhone: Files › On My iPhone › Vavy › Feedback, Finder file sharing, or the Share button after saving.

## Notes

- Speech recognition and Apple Intelligence need a real device for full behavior; the simulator has no speech input,
  and Foundation Models may fail there with a `SensitiveContentAnalysisML` error.
- Plain-http LLM servers are allowed only on the local network (`NSAllowsLocalNetworking`). On a device, use your
  computer's address instead of `localhost`.
- Typeface: Be Vietnam Pro (SIL Open Font License 1.1), bundled in `Vavy/Resources/Fonts`.
