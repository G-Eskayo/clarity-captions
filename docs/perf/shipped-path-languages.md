# Russian, Ukrainian and Polish through the app's own caption path

For ticket #332 (2026-12-19). Numbers: [shipped-path-languages-results.json](shipped-path-languages-results.json). Code:
`scripts/system-replay/languages.py`.

60 FLEURS recordings per language (the first 60 of #318's fixed order), played in real time at 48 kHz through the app's
engine plan, session controller and caption lines on the Mac mini, then scored on the text a reader sees. A run
fails unless every session stays on Parakeet from start to end.

| Language | App, before the fixes | App now | Parakeet alone, whole file | Apple dictation, whole file | App minus Apple (95%) | App minus Parakeet alone (95%) |
|---|---:|---:|---:|---:|---|---|
| Russian | 6.4% | **5.5%** | 4.1% | 11.0% | -5.4 (-7.3 to -3.6) | +1.4 (+0.3 to +2.8) |
| Ukrainian | 36.6% | **7.3%** | 4.6% | 10.7% | -3.3 (-6.4 to -0.4) | +2.8 (+1.1 to +4.6) |
| Polish | 9.0% | **8.8%** | 5.8% | 12.4% | -3.7 (-6.0 to -1.1) | +3.0 (+1.3 to +4.8) |

- **All three beat Apple**, intervals clear of zero, though Apple had the easier job: it was given whole files.
  Apple's live engine has none of these languages, so in the app there is no Apple alternative.
- **Ukrainian lost 18 of 60 recordings entirely at first.** All peak at -50 dBFS or below, under the line where the live loop skipped
  the decode (#365). `SpeechGate` replaced that line; no session is empty now.
- **The wrong alphabet is gone** ("Energija" in Russian, "Смішай" in Polish): the new languages are kept to their own.
- **Live costs 1.4 to 3.0 points** against the whole file. That is #285, not new here. Danish beat Apple by only 2.6 points
  on whole files (#318), so live it may be no better than a tie.
- FLEURS is read speech in quiet rooms, and this is a Mac, not a phone.

The two fixes ran together, so the table can't split their effect; the alphabet's own is measured in
[apple-less-languages.md](apple-less-languages.md).

## Serbian (#204, 2026-12-21)

The same 60-recording run, with captions written in Cyrillic by `SerbianScript` as the app does it, scored in Latin on both
sides so only words count.

| Language | App | Parakeet alone, whole file | Apple's Croatian dictation, whole file | App minus Apple (95%) | App minus Parakeet alone (95%) |
|---|---:|---:|---:|---|---|
| Serbian | **21.8%** | 18.5% | 25.9% | -4.1 (-8.1 to -0.1) | +3.3 (+0.8 to +5.5) |

- **About one word in five is wrong**, on read speech in quiet rooms. It is ahead of the nearest thing Apple has (Croatian;
  Apple has no Serbian), but it is the weakest caption language in the app. A Serbian fine-tune is step 2 of #204.
- 7 of the words stayed in Latin letters: names (`Washingtona`) and words the model wrote in Czech or Polish
  (`školských`). `SerbianScript` leaves a word alone when it has a letter Serbian doesn't use.
- The Mini's Neural Engine was shared with other runs, and some sessions hit a Core ML time-out. Those were run again until
  every session was clean, a rule set before any score was read.
