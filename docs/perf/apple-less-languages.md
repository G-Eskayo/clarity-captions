# The six languages Apple has no on-device model for: Parakeet on three test sets, and what would fix each

For ticket #332 (2026-12-19). Numbers: [apple-less-languages-results.json](apple-less-languages-results.json). Code:
`scripts/engine-eval/edacc_eval/extra_sets.py`.

None of the six is offered in the app. On everyday recordings only Maltese and Lithuanian come near 12%, and none is
under 10%.

## Word error rate

Parakeet as shipped (`ultra-pal6`), whole files, Mac mini, 95% intervals (by speaker; by sentence on FLEURS).

| Language | FLEURS (read, quiet) | VoxPopuli (parliament) | Common Voice 22 (people's own microphones) |
|---|---|---|---|
| Bulgarian | 10.5% (9.4–11.7) | – | 18.0% (15.5–21.5) |
| Lithuanian | 16.3% (14.8–17.7) | 26.8% (18.1–41.4) | 12.6% (10.6–14.8) |
| Slovenian | 18.6% (16.7–20.4) | 28.7% (21.2–35.7) | 20.8% (17.5–24.1) |
| Latvian | 16.9% (15.1–18.6) | – | 23.3% (20.9–25.8) |
| Estonian | 14.1% (12.6–15.8) | 22.2% (18.2–26.4) | 20.3% (17.7–23.0) |
| Maltese | 18.0% (16.1–19.8) | – | 11.8% (9.9–13.7) |

- Clips follow #318's rule: no digits in the reference, first 300 by hash. Same normalizer as #318.
- **VoxPopuli** has human transcripts for only three of the six. Lithuanian is 38 clips from 7 speakers and Estonian 51
  from 6, so their intervals are wide.
- **Slovenian VoxPopuli reads worse than the engine is.** 27 clips are lost, and those we read have a transcript that
  belongs to a neighbouring sentence, not to the audio. Don't steer by that number.
- **Common Voice** is release 22 (CC0), from a public mirror of the files as released before Mozilla moved downloads
  behind a login. Parakeet may have seen other Common Voice releases in training (not checked), which would flatter it here.

## What kind of mistakes

Points of WER. *Other word*: a different word. *Ending*: the right word with the wrong ending. *Spacing*: split or
joined differently. *Lost*: clips at least 80% wrong.

| Language | Set | Clips | Other word | Ending | Missed | Extra | Spacing | Accent mark | Lost |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| Bulgarian | FLEURS | 300 | 4.5 | 3.3 | 1.2 | 0.6 | 0.9 | 0.1 | 0 |
| Bulgarian | Common Voice 22 | 300 | 10.2 | 3.2 | 1.1 | 1.1 | 2.4 | 0.1 | 14 |
| Lithuanian | FLEURS | 300 | 6.6 | 6.1 | 0.6 | 0.4 | 0.6 | 1.9 | 0 |
| Lithuanian | VoxPopuli | 38 | 6.3 | 3.3 | 9.4 | 6.1 | 0.6 | 1.2 | 0 |
| Lithuanian | Common Voice 22 | 300 | 4.7 | 4.6 | 0.7 | 0.2 | 0.7 | 1.6 | 1 |
| Slovenian | FLEURS | 300 | 8.9 | 5.2 | 1.7 | 1.7 | 1.0 | 0.1 | 3 |
| Slovenian | VoxPopuli | 282 | 9.4 | 2.8 | 9.7 | 5.9 | 0.9 | 0.1 | 27 |
| Slovenian | Common Voice 22 | 300 | 12.5 | 2.5 | 2.6 | 1.4 | 1.6 | 0.1 | 35 |
| Latvian | FLEURS | 300 | 6.4 | 7.6 | 0.5 | 0.7 | 0.8 | 0.9 | 0 |
| Latvian | Common Voice 22 | 300 | 10.0 | 8.2 | 1.6 | 0.9 | 1.4 | 1.2 | 14 |
| Estonian | FLEURS | 300 | 5.3 | 2.6 | 0.7 | 1.0 | 4.3 | 0.1 | 0 |
| Estonian | VoxPopuli | 51 | 8.4 | 3.8 | 3.9 | 2.7 | 3.4 | 0.0 | 0 |
| Estonian | Common Voice 22 | 300 | 9.3 | 5.1 | 1.5 | 1.4 | 2.8 | 0.1 | 8 |
| Maltese | FLEURS | 300 | 10.3 | 4.1 | 1.4 | 1.0 | 0.9 | 0.3 | 0 |
| Maltese | Common Voice 22 | 300 | 6.6 | 2.5 | 1.4 | 0.5 | 0.6 | 0.2 | 7 |

## What would bring each under 10%, best first

| Language | First | Then | Why |
|---|---|---|---|
| **Estonian** | Use TalTech's open streaming model (#366). Measured here: FLEURS **7.7%**, Common Voice 10.6%, VoxPopuli 16.6%; 71 MB; MIT | Train it further on parliament speech | Beats Parakeet on all three sets, intervals clear of zero |
| **Latvian** | Train our small streaming model with Canary 1B v2 as teacher (CC BY 4.0; its card reports 9.7% on FLEURS) | Common Voice Latvian has 212 hours of open speech | Endings are the largest single kind on FLEURS (7.6 points): the engine hears the word and lacks the grammar, which more Latvian fixes |
| **Lithuanian** | Train on LIEPA-3 (CC BY 4.0 by the agirdi card). Proof it works: agirdi, a Whisper turbo trained on it, reports 10.5% on FLEURS (MIT) | Canary as a second teacher (12.4%) | Endings again (6.1 points) |
| **Bulgarian** | Keep it to Cyrillic: free, measured, **−1.1 points** on Common Voice | Canary as teacher (9.3% on FLEURS) | Closest to the line already (10.5%); 11 of 300 everyday clips came out in Latin letters |
| **Maltese** | Find more speech: the largest set found is 64 hours (MASRI; terms unread) | Fine-tune on it | No open model found beats Parakeet: Canary 18.3%, the best Whisper fine-tune 25.3% on FLEURS |
| **Slovenian** | Find a clean Slovenian training set (ARTUR; terms unread) | Canary as teacher (13.3%) | Furthest away. A published fine-tune of this same model reached only 17.7% on FLEURS, so fine-tuning on Common Voice isn't enough |

Scores "reported" by a model card use that card's own normalizer and can't be set against ours point for point.

### Keeping the words to one alphabet

Parakeet isn't told the language, and sometimes answers in the wrong alphabet ("hrast ne pade" came out "храст не паде").
Restricting it, scored on every set: Common Voice Bulgarian −1.1 points (−1.9 to −0.4), Slovenian −0.8 (−1.6 to −0.2),
Latvian −0.1; FLEURS Bulgarian +0.2 (0.0 to +0.3); no change anywhere else. Worth having because it costs nothing, but
it is no substitute for training.
