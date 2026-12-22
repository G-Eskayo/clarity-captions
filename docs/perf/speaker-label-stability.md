# Speaker label stability (#91)

The owner, talking alone on an iPhone 17 Pro, was labeled Speaker 1, then Speaker 2, and sometimes Speaker 3.
This records what was measured, what caused it, and what changed.

## How it's measured

`SpeakerStabilityReplayTests` (opt-in, needs the bundled model and macOS `say`):

```sh
cd Packages/CaptionCore
CAPTION_INTEGRATION=1 swift test --filter SpeakerStabilityReplay          # add CAPTION_STABILITY_DUMP=1 for every label and segment
CAPTION_DIARIZER_MODEL_BALANCED=/path/SortformerNvidiaLow_v2.1.mlmodelc ... # also compare another Sortformer variant
```

Synthetic speech goes through the real `LiveDiarizer` in the app's buffer size (~85 ms). At each moment the app
would label a caption (a live result about every 0.5 s, the final about 1 s after a phrase ends), the label is
computed from the segments the app would have had then, and fed into `CaptionStream` as the app does. The
transcript it ends with is scored word by word against who really spoke.

Material: two one-voice monologues (~70 s, pitch and pace changing every sentence, one laugh), and three
two-person dialogues (clearly different voices, two women, and a near-identical pair).

**Synthetic voices are not a phone on a table in a room.** This separates "the labeling logic is unsteady" from
"the room confuses the model". It does not replace a check on a real device.

## What causes it

From the dumps (every caption label plus the diarizer's final segments):

1. **The model puts whole stretches of one voice in another slot after a pitch or pace change.** These are
   multi-second, *finalized* segments: Samantha's three highest-pitched sentences (including the laugh) went to
   slot 2; Daniel's sentences spread over all four slots. This is the main cause and none of the changes below
   fix it: on timing alone it looks exactly like a second person taking a turn.
2. **Live lines were relabeled by brief segments**: sub-second segments of another slot (and tentative segments
   later revised) flipped the label of a line while it was being spoken.
3. **`CaptionStream` relabeled whole lines.** The next person's first words often arrive before their speaker is
   known, so they join the previous line; when the label then arrived, the *whole* line, the previous person's
   words included, switched to the new speaker.
4. **Slot numbers were shown raw**, so two people could be "Speaker 1" and "Speaker 3".

## What changed

- `SpeakerLabelSmoother` (replaces `SpeakerAligner` in `TranscriptionEngine`, one per session): ignores segments
  under 0.5 s when longer ones cover the caption; keeps a live utterance's label until another slot holds 1 s of
  it (a new utterance, or a final, goes to whoever holds most of it); numbers speakers in order of appearance; a
  live scrap of an unseen slot can't take a number.
- `CaptionStream`: words that joined a line before their speaker was known move to their own line when their
  speaker turns out to be someone else.

## Results (shipped Sortformer fastV2_1)

Mislabeled = transcript words under a label that isn't their speaker's (one label per person, by majority).
Live relabels = a live line's label changing while it is spoken.

| Material | Before: mislabeled · speakers in transcript · highest "Speaker N" live · live relabels/min | After |
|---|---|---|
| One voice (Samantha) | 34% · 2 · 3 · 3.7 | **19%** · 2 · **2** · **2.8** |
| One voice (Daniel) | 53% · 4 · 4 · 8.1 | 56% · 4 · 4 · **4.5** |
| Two voices (Samantha/Daniel) | 0% · 2 · 3 · 1.4 | 0% · 2 · 3 · 1.4 |
| Two women (Samantha/Flo) | 18% · 3 · 4 · 0.0 | 18% · 3 · **3** · 0.0 |
| Near-identical voices (Eddy US/UK) | 46% · 1 · 1 · 0.0 | 46% · 1 · 1 · 0.0 (the model hears one person) |

Turn delay (start of a new person's speech to their correct label) unchanged: median 0.87–0.93 s; worst case
1.00 → 1.16 s on the two-women dialogue. No mixed lines in any run after the change.

## Tried and rejected

- **"A new speaker must prove itself"** (a never-shown slot needs 1.2–4 s of speech before it appears): fewer
  speakers on one voice at 4 s (Daniel 4 → 3), but merged the next person's first words into the previous
  person's line (two voices 0% → 7–18% mislabeled, one missed turn).
- **Holding the previous speaker across utterances** (not just within one): same merging problem; on the
  two-voice dialogue the speaker changes between lines fell from 11 to 2, i.e. turns merged.
- **Sortformer balancedV2_1** (larger FIFO, same ~1 s latency, a separate 235 MB model): no better on this
  material (Samantha 48% mislabeled, Daniel 4 → 3 speakers) at ~2.5× the compute (8× vs ~20× real time on a Mac).

## What would fix the main cause

Re-identifying voices across slots (comparing a speaker embedding of each new slot's speech with the voices
already shown, and merging when they match) — a separate model and an owner decision on size, not a tuning change.
First step: record the owner talking alone and with one other person on the phone, and replay those here.

## Real meetings (#91, December 2026)

Measured with the real-voice scoreboard (speaker-scoreboard.md) on our own Sortformer host, 6-bit weights, all on one
MacBook (M1, Xcode 27.1). One AMI meeting replayed on both the M1 and the Mini gave 8 of 1,863 labels different
(3 of 221 final ones; the segments differ by 0.8%), so every number below comes from the one machine, baseline and
candidate alike. Rules were tuned on calibration only: the 18 AMI dev meetings, plus 51 recordings cut from them of one
person alone (20) and of two people (31: one talks for 75 s, then the second joins and they take turns). CHiME-6 dev
audio (S02, S09) isn't downloaded, so nothing was tuned on CHiME-6. The test split was scored **once**, both rules
together, after the rule was fixed.

The replay now records the segments each label was chosen from (`segment_log`), and `engine-eval speakers-relabel`
labels a recorded run again with the current smoother without running the model: the rules below were tried offline,
and the Swift smoother matched the Python lab copy on every one of 106,117 calibration labels.

### Why one person gets several labels

- **One person alone stays one person** (18 of 20 recordings one label; the other two got a second label for under
  10 s at the start).
- **Two people talking is where extra people appear**: 16 of 31 recordings showed 3 or 4 speakers. Two kinds:
  - **ghosts** (9 of 20 extra people): one unsure line, under 3 s, where the model splits its belief between the
    person's own slot and an unused one, and the unused one wins by a little;
  - **hops** (6 of 20, two thirds of all mislabelled time): the model moves a voice to another slot for tens of
    seconds, confidently (slot probability 0.6–0.9 in the new slot, near 0 in the old). Timing can't tell that from a
    second person, and a cheap voice comparison (MFCC mean and spread, a 64-component GMM) catches only about half of
    them at 1% wrong merges even with 8 s of speech: re-identifying voices needs a real speaker-embedding model.
- **In meetings, monologue splits are mostly short lines.** Of 46 split calibration monologues, 25 were split only by
  lines under 1 s, usually while someone else spoke over them. When the label changes between lines it is right 98% of
  the time (1,351 of 1,380), so any rule that holds the previous speaker loses more real turns than it keeps
  monologues whole.
- **Relabelling a line once the final segments are in doesn't help:** labelling every line with the segments as they
  stood at the end of the meeting moves the split rate 33.1% → 32.8% (calibration).

### What changed

- **A one-line ghost can't make a new person:** while a slot nobody has been shown as has under 4 s of speech, a line
  where a shown slot holds at least 0.3 of what the new slot holds goes to that shown slot. A newcomer nobody talks
  over shows at once, one who talks over someone once they've said 4 s.
- **4 frames count:** segments of 0.32 s (4 model frames) are evidence now, 3 frames (0.24 s) are still a blip. On the
  calibration meetings this is what moved missed turns and short replies.

### Results, test split (scored once)

Paired difference: new rule minus today's, bootstrap over recordings (1,000, seed 271).

| | AMI test today → new | Δ (95% CI) | CHiME-6 eval today → new | Δ (95% CI) |
|---|---|---|---|---|
| Monologue split | 40.7% → 40.7% | 0.0 (−2.2 to +2.5) | 67.3% → 65.4% | −2.0 (−5.7 to +0.8) |
| DER on screen | 23.4% → 23.2% | −0.19 (−0.31 to −0.08) | 42.7% → 42.4% | −0.33 (−0.51 to −0.12) |
| Line first label, median | 0.62 → 0.62 s | 0.000 s | 0.63 → 0.63 s | −0.001 s |
| Missed turns | 48.4% → 43.7% | −4.7 (−5.8 to −3.6) | 48.9% → 45.4% | −3.6 (−4.2 to −2.9) |
| Short replies lost | 70.7% → 65.7% | −5.0 (−6.4 to −3.7) | 74.9% → 69.7% | −5.2 (−6.1 to −4.3) |
| Quick back-and-forth turns missed | 56.6% → 50.2% | −6.4 (−8.0 to −4.7) | 48.7% → 43.2% | −5.5 (−7.0 to −4.0) |
| People merged / late joiners wrong | 14.3% / 71% → same | 0 | 23.4% / 100% → same | 0 |
| Label changes per hour | 284 → 301 | **+18 (+10 to +26)** | 569 → 573 | +4 (−7 to +15) |
| of which while the line is spoken / at its settle / after | 207 / 77 / 0 → 218 / 84 / 0 | | 334 / 235 / 0 → 338 / 235 / 0 | |

So the rule doesn't move the monologue split rate the ticket asks about; it shows real people more often (fewer
missed turns and lost short replies, both sets), with no slower labels, no merged people, and no settled line ever
renamed. It costs about 6% more label changes while a line is open on AMI (about one more every 3.4 minutes); not
significant on CHiME-6. On calibration that cost didn't show (296 → 294 per hour), which is why it's a choice for the
owner, not a result.

Today's AMI split rate (40.7%) is higher than November's 37.1% (pal6, FluidAudio host on the Mini). Different machine
and the #275 tie-break fix are both in between; this work didn't separate them.

**Tried and dropped (calibration):** holding the running speaker for lines it covers 30–95% of (more missed turns at
every setting); preferring the newest segment; a 0.8–1.2 s minimum segment (worse everywhere); switch hold 0.5–2.5 s
(no effect on finals); the model host's speaker-cache update every 46 frames instead of 31 (pairs: split 8.9% →
8.1% but missed turns 0.7% → 2.1%).

**What would fix the main cause** is unchanged: telling voices apart (a speaker-embedding model, an owner decision on
size), so a slot hop is recognised as the same voice.
