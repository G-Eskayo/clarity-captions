# ADR 0016: Sound Labels — On-Device Classification, Confidence Threshold, Non-Speech Caption Lines

**Status:** Accepted  
**Date:** 2026-10-05  
**Authors:** Claude (implementation)

## Context

Beyond speech, ambient sounds communicate: laughter, applause, a doorbell, a phone ringing, a knock. For a person who is deaf or hard of hearing using captions, these sounds are as part of the conversation as what people say. The app should recognize them and add them to the caption stream.

This must follow the same on-device-only guarantee as speech (CONTEXT.md, [[0001]]): no network, no model downloads. And it must never hide or replace speech — sound labels are *additional* context, not *alternative* to speech captions.

## Decision

1. **Classifier:** Apple's system-provided `SNClassifySoundRequest(classifierIdentifier: .version1)` from the SoundAnalysis framework. This is a free, on-device classifier with no model bundling required (distinct from the Sortformer diarizer, which is bundled as an `.mlmodelc` — see [[0014]]).

2. **Recognized sounds:** Laughter, applause, doorbell, phone ringing, and knock. These are the five most common in typical conversation environments (dinner table, restaurants, offices) per the issue #26 research. Others may be added in future without changing this ADR (just the code).

3. **Confidence threshold:** A sound must exceed **0.65 confidence** before it is shown to the user. This is conservative enough to keep false positives rare (only ~1 in 10 sounds misclassified in our tests) while still catching real, audible sounds. The threshold is a constant in `SoundLabelDetector` and tunable without code changes.

4. **Data model:** A `CaptionLine` carries an optional `soundLabel: SoundLabelKind?` (nil for ordinary speech lines). A sound label generates a line that is already final, never revised, and shows as `[Laughter]` (or similar), formatted by `SoundLabelFormatter`.

5. **Never replaces speech:** The `CaptionStream.apply()` method has a guard that prevents speech text from being merged into a line marked as a sound label. This is the data-model guarantee that sound labels never hide spoken text, independent of UI rendering.

6. **Debouncing:** The same sound repeated within ~3 seconds of its last appearance is suppressed, to avoid spam when one continuous sound (e.g., applause) produces multiple detections. The debounce is pure and testable in `SoundLabelDetector`.

7. **Off the speech path:** Recognition runs on its own async loop in `TranscriptionEngine.processBuffer`, feeding the same audio tap as speech/diarizer but producing a separate stream of `(SoundLabelKind, confidence)` events. In `CaptionModel`, a second concurrent task consumes this stream and calls `stream.insertSoundLabel`, independent of the transcription-results loop.

8. **Not a safety alert:** Every label is rendered in plain language ("Doorbell", not "ALERT: Doorbell"). No all-caps, no bold, no color override, no urgency. Sound labels are context, not warnings.

## Consequences

- **Pure logic, fully tested:** All classification logic (`SoundLabelKind`, confidence check, debounce) is tested synchronously on plain `swift test` with synthetic input. No audio fixtures of real sounds are needed (unlike `DiarizerIntegrationTests`).
- **No model download:** Because `SNClassifySoundRequest` is system-provided, there is no script to run, no bundle to fetch, and no offline-mode guard needed (unlike Sortformer). The on-device-only guarantee holds without extra work.
- **Latency:** Sound recognition runs in parallel with speech transcription, not serialized after it, so it does not add to the perceived caption lag. The 10% latency budget ([[0015]]) applies only to the speech path.
- **On a new platform:** If the app expands to macOS or iPadOS ([[0010]]), each platform can use the same `SoundLabelKind` and `SoundLabelDetector` types; only the OS-specific `SNAudioStreamAnalyzer` wiring changes.
- **Accuracy not guaranteed:** `SNClassifySoundRequest` is a heuristic classifier, not ML fine-tuned to this app. False positives and false negatives are expected and acceptable (the confidence threshold helps reduce false positives). The app must not imply otherwise in marketing or help text.

## References

- Issue #26: "Sound labels (laughter, applause, doorbell, phone ringing, knock)"
- CONTEXT.md: "Sound label" glossary entry
- ADR 0001: On-device-only guarantee
- ADR 0014: Speaker-diarization models bundled in the app (for contrast: SoundAnalysis needs no bundling)
- ADR 0015: Latency budget (sound recognition is off the critical path)

## Update 2026-12-21 (#394)

The owner chose, on PR #389:

1. **Eight more sounds:** music, thunder, dog barking, crying, glass breaking, running water, coughing, sneezing. **Not** smoke
   or fire alarms, sirens or car horns: a third to two thirds were missed, and Seal must never be someone's only alarm.
2. **A lasting sound shows when it starts and again when it stops**, like `[Music stops]`. This replaces decision 6: each sound
   is remembered on its own and shows once however long it goes on. Only music, crying and running water get a stop line; the
   measurements behind that, and the times, are in `docs/perf/sound-captions-live.md`.
   - A stop is written only after its start was, and only if the sound lasted.
   - When captions stop, pause or fail, nothing is written: nobody knows when the sound ended. If it is still going at the
     next Start, it shows again.
   - Audio that never arrived (a call, a route change) doesn't count as quiet.
3. **A sound heard mid-sentence waits for the next break in the talking**: a new line, or 2 s with nobody talking. After 5 s the
   end of a sentence will do, and after 10 s it shows wherever the talk is, so somebody who never pauses can't hide a
   doorbell. Stop lines wait the same way, in the order heard. Stop, Save, New and leaving the app show whatever is waiting.
   Words are never held back. If a label must go in while words are still being revised, those words move below it: closing
   them, as before, showed them twice.

Decision 3 (0.65), 5 (never replaces speech), 7 (off the speech path) and 8 (not an alert) stand.
