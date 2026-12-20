# Russian: can a small open model replace Parakeet? (#342)

Results: [models](russian-small-results.md), [punctuation](russian-punctuation-results.md). 2026-12-19, M4 Mac mini.

## Answer so far

- **Android: yes on accuracy.** Vosk big (Zipformer2, Apache-2.0, 72.5 MB int8) ties Parakeet's int8 build: 5.1% vs 5.0%
  WER, difference +0.1 (−0.6 to +0.7).
- **iPhone: no.** At 4-bit (36.7 MB) it is 5.1% vs 3.8%, difference +1.3 (+0.7 to +1.9), over the owner's 1-point limit.
  Uncompressed it is 5.0%, so compression isn't the cause.
- **The smaller Vosk models fail**, and Vosk small's export crashes on clips longer than about 20 s (20 of 620), so it
  isn't judged.
- **Vosk writes no punctuation or capitals.** RUPunct small (MIT, 29.3 MB int8) adds both without changing a word, but
  not as well as Parakeet: commas 83.8 vs 91.1 F1 and capitals 74.6 vs 83.4 on the iPhone builds. Given perfect words its
  comma score is the same (83.9), so commas are limited by RUPunct, not by Vosk's mistakes.

## Method

- **Clips:** all 620 FLEURS ru test clips without digits (272 sentences). #318's 300 are a subset; their results are reused.
- **Bar (owner, 2026-12-19):** WER intervals overlap, and the paired difference is at most 1.0 point at the top of its 95%
  interval, against the Parakeet build for the same device.
- **Models:** pinned commits `alphacep/vosk-model-ru` `df6a54a4`, `vosk-model-small-ru` `4d68c401`,
  `vosk-model-small-streaming-ru` `e18123ee`, `ekhodzitsky/rupunct-small-onnx` `c4a35be7` (an int8 export of
  `RUPunct/RUPunct_small`; its tokenizer is byte-identical to upstream's, its weights weren't compared). Data files only;
  no code from those repos was run.
- **Punctuation:** F1 of commas, and of capitals after the first word, on the engines' real output. Each clip is one
  sentence, so the first capital and last full stop prove nothing and are reported apart.
- **Run:** `scripts/engine-eval/russian-small-driver.sh`, then `python -m edacc_eval.punct_ru`.

## Not known yet

- Everyday speech: FLEURS is read sentences and flatters every engine. The bar also needs a second set.
- What Vosk was trained on: the model cards don't say.
- iPhone speed, first-word time, heat and battery: all numbers here are from a Mac.
- Questions: only 4 distinct FLEURS ru sentences end in a question mark, far too few to judge.
- Sentence breaks in longer captions: on three joined sentences RUPunct found 66% and was right 68% of the time. There is
  no Parakeet number to compare that with.
