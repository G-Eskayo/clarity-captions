# Two Apache-2.0 Vietnamese models can replace gipformer; the 30M sherpa-onnx model is CC BY-NC-ND

- **Source:** the model cards and their Hugging Face histories, checked 2026-12-19:
  [`dangvansam/viet-asr`](https://huggingface.co/dangvansam/viet-asr) at `fe418359` (`license: apache-2.0`; "Apache 2.0
  for the SDK code and the viet-asr model"), [`zzasdf/viet_iter3_pseudo_label`](https://huggingface.co/zzasdf/viet_iter3_pseudo_label)
  at `e827965a` (`license: apache-2.0` since its first upload `850df64f`; code repo
  [zzasdf/VietASR](https://github.com/zzasdf/VietASR), Apache-2.0), and
  [`hynt/Zipformer-30M-RNNT-6000h`](https://huggingface.co/hynt/Zipformer-30M-RNNT-6000h) at `ad6f873b`
  (`license: cc-by-nc-nd-4.0`, also at `24ed3024` of 2026-02-01). The sherpa-onnx `asr-models` release's READMEs name
  those sources: `sherpa-onnx-zipformer-vi-2025-04-20` "from https://huggingface.co/zzasdf/viet_iter3_pseudo_label",
  `sherpa-onnx-zipformer-vi-30M-2026-02-09` "from https://huggingface.co/hynt/Zipformer-30M-RNNT-6000h".
- **What we took:** viet-asr and VietASR (zzasdf) are Apache-2.0, fine for a paid app with the licence notice. The 30M
  model is non-commercial and no-derivatives, so neither its weights nor a Core ML build of them can ship; its card
  also lists FLEURS among its training sets, so its FLEURS score is not a clean test. Neither Apache model discloses
  its training-data sources (viet-asr says nothing; VietASR says 70,000 h pseudo-labelled). viet-asr's GitHub `LICENSE`
  is an Apache header with the full text "to be inserted at release time"; the model card's Apache-2.0 grant is what
  we rely on.
- **Confidence:** Strong for the licences as published. No legal advice.
- **Drives:** the Vietnamese model Decision on the #319 alternatives PR; `docs/perf/vietnamese-alternatives.md`.
- **Public use:** Internal.
