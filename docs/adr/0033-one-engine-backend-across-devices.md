# 0033 — One engine backend across every device: ONNX is the master copy, Core ML is the Apple build

## Status

Accepted (owner's decisions on PR #338, 2026-12-19, #336). Builds on [[0026]] (Apple first,
portable next), [[0029]] (models download as packs) and [[0032]] (own engine must beat Apple's in every language and task, PR #328). It amends [[0025]] and
[[0014]] where they run Parakeet and Sortformer through FluidAudio. Design: `docs/design/cross-device-backend.md`.
Numbering: two drafts on open branches already use 0032, so this one takes 0033.

## Context

- The owner (2026-12-19): "I am trying to get to a backend that would work across all devices." Apple's engines and
  Translation can't go to Android (#259), and [[0032]] says every model we build must also run there.
- Scope set by the owner the same day: the base app holds **one caption-language engine at a time**, chosen by the
  user; the translation add-on allows **up to about four** languages; **no server of our own**.
- Already measured on the M4 Mac mini, same model and clips: Core ML is about **3× faster** than ONNX Runtime on CPU
  (Vietnamese gipformer 175× vs 51× real time, PR #334; Greek fine-tune 66× vs 20×, PR #335), and 4-bit palettized
  Core ML packs are about **half the size** of int8 ONNX ones (39.7 MB vs 73.2 MB). iPhone numbers are not measured.
- The same weights score differently per build: Parakeet v3 on Russian FLEURS is 3.9% WER as 6-bit Core ML and 5.3%
  as sherpa-onnx int8 (PR #330). Each build needs its own score.
- Our ONNX → Core ML translator (`scripts/engine-eval/zipformer_coreml/onnx_mil.py`, FastConformer ops in PR #329)
  already makes the Hebrew, Vietnamese and Arabic Core ML builds from the ONNX file the Android build uses.
- Bundling ONNX Runtime + sherpa-onnx in an iOS app costs **16.1 MB on disk, 5.8 MB compressed**, linked and stripped
  (evidence `2026-12-19-onnx-runtime-on-ios-costs-16-mb-linked`).

## Decision

1. **Every model's ONNX file is the master copy**, pinned by revision and sha256. The Core ML build is generated from
   it by our translator. Both builds are scored on the same clips with the same scorer, and each must pass the ship
   rule on its own.
2. **One engine contract** (CaptionEngine, SpeakerLabeler, later Translator, Voice, LanguageID) on a **ModelRunner**
   seam: Core ML on Apple devices, ONNX Runtime (through sherpa-onnx where it hosts the model) everywhere else.
3. **Apple devices get only the Core ML build.** The iPhone app does not carry ONNX Runtime unless a model can't be
   converted to Core ML.
4. **One pack format** (`LanguagePack`, `pack.json`) with a per-runtime file list. Apple-hosted Background Assets
   deliver the Core ML files and Play Asset Delivery the ONNX files. GitHub Releases stay build and backup sources
   only; the shipped app never downloads from them.
5. **Engine logic behaves the same on every platform**, proven by one set of golden fixtures (recorded audio →
   expected captions and speaker labels) that both the Swift and the Android test suites must pass.
6. **Our own Core ML hosts replace FluidAudio** for Parakeet and Sortformer (closes #32's question by removing it).
7. **Apple's engines stay an interim fallback on Apple devices only** ([[0032]]). Apple-only system features (Live
   Activities, Lock Screen, Live Translation in calls, the Mac call tap) stay per platform.
8. **Parakeet is replaced only language by language, and only by a model that measures as good**: its 95% WER interval
   must overlap Parakeet's on a clip set fixed in advance, and the paired difference must be at most 1.0 point at the top
   of its 95% interval (owner, 2026-12-19), each against the Parakeet build for the same device. This holds on FLEURS and
   on a second set, with first-word time, heat and battery no worse. The first test is Russian (#342), starting with the open Russian zipformers that already exist.
   Parakeet itself can't be split by language: its languages share one set of weights.
9. **First step: the shared golden recordings (#361).** Before any Kotlin engine logic, a one-day spike of Swift on
   Android (#362) decides between sharing the Swift code and porting it.

## Consequences

- Android, Windows, Linux and small-model web builds share the models, packs, routing table and scores with the
  Apple apps.
- The iPhone keeps its speed and battery path and pays 0 MB for a second runtime.
- If the Swift-on-Android spike fails, the engine logic exists twice (Swift and Kotlin); the fixtures keep the two in
  step.
- Android packs are larger (int8 ONNX ~1.8× a 4-bit Core ML pack) and update only with an app update; Apple packs
  update alone.
- A one-language user's install could fall from about 617 MB (Parakeet) to about 159 MB (a 40 MB student) if the
  small-model test passes. That is an estimate until it runs.
