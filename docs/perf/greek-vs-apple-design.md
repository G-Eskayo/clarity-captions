# Greek: beating Apple's engine (#331)

Greek was the one European language where Apple's on-device `DictationTranscriber` beat the shipped Parakeet Ultra
(#318, PR #330: 31.1% vs 12.8% WER on 300 FLEURS clips). This measures, on exactly those 300 clips and against exactly
those Apple results, the ticket's first two steps: (1) write the final sigma `ς` back in the app's text path, (2) the
existing Greek fine-tune of the same model, converted to Core ML with our own translator. Results:
[`greek-vs-apple.md`](greek-vs-apple.md) (generated, `.json` beside it). Part of #318 and #317.

## Data, scoring, rule

Reused from #318 unchanged ([`europe-gap-languages-design.md`](europe-gap-languages-design.md)): FLEURS `el_gr` test
(CC BY 4.0, dataset commit `70bb2e8`), the same 300 digit-free clips (`shards/el/shard-001` on the cold drive), the
same `normalize_gap` (NFKC, casefold, punctuation out, accents kept; casefold makes `ς` and `σ` the same letter, so a
build is never charged for which sigma it writes, only for a missing or wrong one), the same paired bootstrap of
build-minus-Apple over FLEURS sentences (1,000 resamples), the same rule: **the whole 95% interval below 0 is a win**.
Apple's and the shipped Ultra's lines are #318's own result file, not re-run. Every build is scored on the clips every
build and Apple finished (all 300). `edacc_eval/greek.py`, `cli report-greek`, tested in `tests/test_greek.py`.

Read speech only (FLEURS flatters every engine; see #318). Engine-only, whole files, not the app's live tail-window
path. M4 Mac mini.

## 1. Final sigma in the app (`GreekFinalSigma`, CaptionCore)

Parakeet v3's 8,192-piece vocabulary has no `ς`. FluidAudio's decoder writes `<unk>` where it belongs (`της` comes out
`τη<unk>`; 846 of the 854 unknowns in the 300 clips follow a Greek letter and end a word) and, twice, a plain `σ`.
Greek spelling settles it with one rule: lower-case sigma at a word end is `ς`, anywhere else `σ`. So
`CaptionCore.GreekFinalSigma.restore`: after a Greek letter (U+0370–03FF, U+1F00–1FFF) and before a word end, `<unk>`
and `σ` become `ς`. Not a word end: a letter, a digit, an apostrophe (`σ' αγαπώ` is a cut `σε`) or another `<unk>`.
Capitals, Latin words (`Mr<unk>`, `iPhoneσ`), a lone `σ` and unknowns anywhere else are left alone. It keys on the
script, not a language setting, so it can only fire inside Greek words and needs no plumbing; it runs in
`ParakeetWords.words`, the one place the app turns Parakeet tokens into caption words. 14 adversarial tests
(`GreekFinalSigmaTests`: punctuation, quotes, hyphen, elision, capitals, mixed Latin, double unknowns, combining marks,
digits, through `ParakeetWords`).

Scored by sending #318's Ultra lines through the same Swift function (`engine-eval greek-sigma`, which links
CaptionCore): **20.7%**, as #318's regex estimate said (20.8%). Still 8.0 points behind Apple. The rest is real
recognition error (and the base model's Latin-letter and empty outputs on short clips). The rule stays useful: it is
correct Greek for any Parakeet build whose vocabulary lacks `ς`, and a no-op for one that has it.

## 2. The Greek fine-tune: `myned-ai/parakeet-tdt-0.6b-v3-greek`

NVIDIA's Parakeet TDT 0.6B v3 fully fine-tuned on 2,087 h of Greek (podcasts, Common Voice 27 el, CV Spontaneous
el-CY, FLEURS train, synthetic short clips), vocabulary extended by 33 pieces (`ς`, 24 `-ς` endings, 8 accented
capitals). Pinned at commit `c314e68a3935a5bb8e398681790ff13efb99432f`; **licence CC BY 4.0** (model card front matter
and Hugging Face metadata; the bundled `nemo128.onnx` preprocessor is onnx-asr's, MIT). The repo ships an ONNX export
(onnx-asr layout: `encoder-model.onnx` + 2.4 GB `.data`, `decoder_joint-model.onnx`, `vocab.txt`, `nemo128.onnx`), so
no `.nemo` was opened and no NeMo or PyTorch code ran. sha256 of every file in
`/Volumes/MARVIN-Cold/cache/seal-engines/greek/myned-ai-c314e68/SHA256SUMS`.

**Train/test overlap.** Its training data includes FLEURS `el_gr` *train*. FLEURS splits its sentences between train and test, so no
test sentence should have been trained on, but we have not checked whether speakers overlap; if they do, that
flatters the fine-tune a little. The card's own Common Voice numbers (8.9% on unseen speakers vs base 23.0%) say the gain is not a FLEURS
artefact. A conversational Greek set is still owed (below).

**Pipeline, all ours** (`scripts/engine-eval/parakeet_tdt/`):

- Front end: `fastconformer_coreml/frontend.py` (#329) at 128 mels. Against the export's own `nemo128.onnx` on 5
  clips: within 0.03 (log-mel, normalised). The only difference is one frame: onnx-asr counts `n // 160 + 1` valid
  frames, NeMo's `get_seq_len` (ours) `n // 160`, which shifts the per-feature mean and std slightly.
- Encoder: ONNX Runtime fp32 for the reference (the Android build's shape); Core ML from
  `zipformer_coreml/onnx_mil.py` with #329's FastConformer ops. No new op was needed. Fixed 2,600-frame window (26 s;
  the longest clip is 25.2 s), valid length as a run-time input.
- 4-bit: k-means palettisation, one table per 16 output channels, linear and conv weights only, the 5 convolutions of
  the subsampling front end left at fp16 (`zipformer_coreml/convert.py`'s `compress` and `front_end_ops`, the Hebrew
  #220 recipe).
- Decoder + joint (18M parameters): ONNX Runtime fp32 in every row; greedy TDT decoding in numpy
  (`parakeet_tdt/tdt.py`, durations 0–4, blank as start token, at most 10 tokens a frame; tested in
  `tests/test_parakeet_tdt.py`). `<unk>` is kept in text, the rest of the specials dropped.

**Where it ran.** The Core ML conversion loads the 2.4 GB fp32 graph; on the Mini it pushed swap up 1.6 GB in a minute,
so it was stopped under the swap rule and moved to the box (mac-mini-2012, Linux, 15 GB; coremltools converts and
palettises without loading the model). The packages were copied back and scored on the Mini, one model at a time; swap
did not grow while scoring.

## Results (2026-12-18)

| Build | WER (95% CI) | CER | Minus Apple, WER points (95% CI) | Verdict | Speed (x real time) |
|---|---|---:|---|---|---:|
| Shipped Parakeet Ultra (`ultra-pal6`, Core ML) | 31.1% (29.2%–32.9%) | 8.4% | +18.3 (+16.2 to +20.5) | **Apple** | 53x |
| Shipped Ultra + final-sigma rule (`GreekFinalSigma`, Swift) | 20.7% (19.3%–22.2%) | 6.5% | +8.0 (+6.4 to +9.7) | **Apple** | 53x |
| Greek fine-tune, ONNX Runtime fp32 | 10.7% (9.6%–11.8%) | 3.3% | -2.1 (-3.5 to -0.8) | **ours** | 20x |
| Greek fine-tune, our Core ML fp16 | 10.7% (9.7%–11.8%) | 3.2% | -2.0 (-3.5 to -0.8) | **ours** | 66x |
| Greek fine-tune, our Core ML 4-bit (pal4) | 11.8% (10.6%–12.9%) | 3.7% | -1.0 (-2.3 to +0.2) | tie | 70x |
| Apple DictationTranscriber el-GR | 12.8% (11.2%–14.3%) | 7.4% | – | – | 37x |

300 clips, the ones every build finished.

- **Final sigma alone is not enough.** 31.1% → 20.7%, still 8.0 points behind Apple (interval +6.4 to +9.7).
- **The Greek fine-tune beats Apple** at full and half precision: 10.7% vs 12.8%, 2.0 to 2.1 points ahead with the
  whole paired interval below 0 (-3.5 to -0.8). Its CER is less than half Apple's (3.2% vs 7.4%). Close to its
  model card's FLEURS figure (11.4% on 150 clips, with a scorer that counts `ς` against `σ`).
- **Our Core ML fp16 matches ONNX Runtime fp32**: same text on 262 of 300 clips, same WER. No new translator op was
  needed for the Parakeet encoder. 66x real time on the Mini (encoder on `ComputeUnit.ALL`, joint on the CPU), 1.2 GB.
- **4-bit (pal4, 312 MB) only ties**: 11.8%, 1.0 point ahead of Apple but the interval reaches +0.2. Same text as fp32
  on 106 of 300 clips. So the acceptance criterion (a 4-bit build whose win is clear of zero) is **not met yet**.
- 6-bit (pal6, the shipped Ultra's precision, about 450 MB) was started on the box and stopped: k-means at 64 levels
  ran at about 19 s per weight (three hours for the encoder). Next to try, with the per-layer bit plan of
  `compress_parakeet.py` (#145's mixed 4/6-bit), which is what took Ultra to 6-bit without loss.

## What's left on #331

- **Ship it in the app.** The fine-tune has its own vocabulary (8,225 pieces + blank vs 8,192) and decoder/joint, so it
  can't drop into FluidAudio's `ultra-pal6` folder as is. Needs: Core ML decoder and joint (the LSTM; `onnx_mil` has no
  LSTM op yet, or convert them as FluidAudio's own Parakeet packages are laid out), the vocabulary in FluidAudio's
  format, and a language pack packed like Hebrew's (#298) with sha256 manifest. Then route Greek to it.
- **Swift front end** at 128 mels for this path, if it does not go through FluidAudio's own preprocessor.
- **Android:** the fp32 ONNX (2.5 GB) is too big for a phone, and the card's dynamic int8 loses 7 points (18.7% on its
  FLEURS clips). Score a 4-bit ONNX export on Android, or ship the palettised weights through the same graph.
- **Conversational Greek** (Common Voice el or the card's Cypriot set), both engines, before saying it beats Apple on
  speech that isn't read.
- **A compressed build that still wins:** pal6 or a mixed 4/6-bit plan (`compress_parakeet.py`), run on the box
  (hours of k-means), scored with `GR_STAGES=pal6 scripts/engine-eval/greek-driver.sh` once the package is copied back.
- Step 3 of the ticket (our own fine-tune) only if no compressed build of this one clears Apple.

## Complexity

Sigma rule O(characters). TDT decode O(frames + tokens) joint calls a clip. Scorer O(builds × (lines + words² per clip))
plus O(builds × 1,000 × sentences) for the intervals. Disk: 2.6 GB export + 1.2 GB fp16 + 312 MB 4-bit package on
the cold drive, nothing committed.
