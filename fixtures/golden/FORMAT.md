# Golden recordings

Real audio in, the result today's engine gave out, stored as JSON so the Apple and the Android test suites can both
check against the same files (#361, ADR 0033). An engine change that moves the result past the stated tolerance fails
a test instead of reaching users. #340 uses them to replace FluidAudio with Seal's own hosts.

So far only speaker labels have goldens (`speakers/`, built for #340 step 1). Captions goldens (#361) go in
`captions/` with the same layout.

## Speaker labels: `seal-golden-speakers/1`

One file per case. Every field is required.

| Field | Meaning |
|---|---|
| `format` | `seal-golden-speakers/1` |
| `name`, `about` | The case's name and what it checks, in plain words |
| `audio.file` | Path from this folder to a 16 kHz mono WAV (16-bit or float) |
| `audio.sha256` | sha256 of that file: a changed recording fails, never passes silently |
| `audio.sample_rate` | Always 16000 |
| `audio.source`, `audio.url` | Where the audio comes from, exactly enough to cut it again |
| `audio.licence` | Only licences that let it live in this public repo: `CC BY 4.0`, `CC0 1.0`, `public domain`, `ours` |
| `input.leading_silence_s`, `input.trailing_silence_s` | Digital silence (zeros) fed before and after the audio |
| `input.feed_samples` | Buffer size the audio is fed in (the app's tap gives 1365 samples, about 85 ms) |
| `input.stop_at_s` | Stop feeding here (may fall mid-buffer), or `null` for the whole input |
| `tolerance.min_frame_agreement` | Share of frames whose set of active speakers must match exactly |
| `tolerance.same_speaker_count` | The number of distinct speakers must match |
| `expected` | One result per model build, keyed by build name (`pal6`, `fp16`); a build without a key is skipped, never compared to another build's result |
| `expected.<build>.recorded_with` | The engine and model that produced it |
| `expected.<build>.segments` | `[speaker, start_frame, end_frame]`, end exclusive, in 0.08 s model frames: the labeler's segments after the last feed (finalized plus the tentative tail) |
| `expected.<build>.frames` | One hex digit per frame from 0 to the end of the input: bit `s` set when speaker `s` is talking. Derived from `segments`; it is what the comparison reads |

Speaker numbers are the model's slots (0 to 3, order of first appearance), not people.

Frame agreement is counted over every frame of the input, silence included, so labeling someone in silence counts
against an engine as much as missing them.

How a suite runs a case: feed `leading_silence_s` of zeros, the audio, `trailing_silence_s` of zeros, in buffers of
`feed_samples`, stopping at `stop_at_s`; wait for every buffer to be processed; end the session; take the segments.

## The speaker cases

All three use one minute of the AMI Meeting Corpus (meeting ES2004a, far-field mic Array1-01, 08:00 to 09:00; four
people, AMI's test set), CC BY 4.0, from <https://groups.inf.ed.ac.uk/ami/corpus/>. The cut is the original samples,
unchanged. AMI is credited here because the recording lives in this repo; it is not shipped in the app.

| File | Checks |
|---|---|
| `speakers-ami-overlap.json` | Four speakers with overlapping speech, at the app's buffer size |
| `speakers-ami-silence.json` | 4 s of silence before and 3 s after: nobody is labeled in silence |
| `speakers-ami-stop.json` | Stopped mid-buffer and mid-chunk at 37.37 s, fed in 4000-sample buffers |

Recorded from FluidAudio 0.17.5 through the app's `LiveDiarizer`, for both the fp16 model main ships today and the
pal6 build PR #354 ships. Re-record (while FluidAudio is still a dependency):

```bash
cd Packages/CaptionCore
SEAL_RECORD_SPEAKER_GOLDENS=1 CAPTION_DIARIZER_MODEL=/path/Sortformer_v2.1.mlmodelc \
  swift test --filter SpeakerGoldenTests/testRecordGoldensFromFluidAudio
```

The Swift check is `SpeakerGoldenTests`. It runs wherever `scripts/fetch-diarizer-models.sh` has put the model in the
app, or with `CAPTION_DIARIZER_MODEL` set.
