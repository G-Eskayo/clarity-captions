# 0032 — Seal's own engine is the target in every language and task; Apple is interim fallback

## Status

Proposed (2026-12-18, #317). Amends [[0029]] decision 2 (the three-tier Parakeet/Apple/Seal-pack routing and its "15% WER bar" framing for own packs). Reflects the owner's decision (2026-12-17, #317 comment) on how the languages plan reaches Android. Child tickets already filed: [[#318]], [[#319]], [[#320]], [[#321]], [[#322]], [[#323]], [[#324]], [[#325]], and [[#259]] (Android).

## Context

- ADR 0029 set a provisional routing: Parakeet for languages it wins, Apple's built-in engines as a resting state where Parakeet doesn't reach or loses, and Seal's own packs only as a tier-3 fallback where both are above 15% WER.
- The owner's decision (2026-12-17, #317) replaces that framing:

> the target is **Seal's own engine beating Apple's in every language and task**. Apple's engines and Apple's Translation can't go to Android, so where Apple still wins, the next step is the work that beats it (a better model, fine-tuning, more data), never "keep Apple". Apple stays only as the interim fallback on Apple devices until ours wins. **Every model we build must also run on Android:** an ONNX / sherpa-onnx build next to the Core ML one, scored the same way.

- Seal's north star (per #236/#240): **the best engine for every scenario at the smallest size, on iPhone and on Android** (`project-seal-best-engine-per-scenario`). That north star is impossible if Apple is a resting state.

## Decision

1. **Seal's own engine must beat Apple's in every language and task.** Parakeet Ultra is Seal's own engine for the six languages it covers (English, Spanish, French, German, Italian, Portuguese: #145, #158, #234). Hebrew's zipformer is Seal's own engine for Hebrew (#227). For every other language, the question is whether we build a Seal pack (a research effort) or rely on Parakeet if it wins there. Once Seal's model beats Apple's in a language, that's the permanent route.

2. **Apple's engines and Apple's Translation are interim fallback only**, on Apple devices only, until Seal's model is built, measured, and deployed. Once Seal's wins in a language, Apple is no longer used—the route is permanent.

3. **A language where Seal's best effort still loses to Apple is not a closed chapter.** It spawns a follow-up ticket to close the gap (a better model, fine-tuning, more data, a conversational test set for tuning). The routing for that language stays in tier 2 (Apple) until the gap is closed in that follow-up. It never drops back to "Apple is good enough"—that defeats the goal.

4. **Every model Seal builds—Core ML on iOS, ONNX/sherpa-onnx on Android—is built and scored the same way.** No model ships only on Apple platforms. This applies retroactively: Parakeet Ultra will ship as ONNX on Android (via sherpa-onnx) alongside its Core ML path on iOS. Hebrew (ADR 0008, #227) likewise: Core ML on iOS, ONNX on Android, same test set, same WER gate.

## Consequences

- The language → engine table in `CaptionCore` keeps the same three-tier structure as 0029, but the semantics change: Tier 1 is "Seal's model" (permanent; Parakeet for English/Spanish/French/German/Italian/Portuguese, Hebrew's zipformer for Hebrew); Tier 2 is "Apple fallback" (temporary, no longer a resting state—it signals a follow-up ticket); Tier 3, where it exists, is a Seal model in development or pending measurement.
- Parity across iOS and Android becomes a hard design constraint, not an optional feature. Any model added to iOS gets an Android path in the same PR or is marked as blocked.
- 0029 decision 2's "15% WER bar" is reframed: it's no longer the threshold to *keep* Apple. It's the threshold to *start* a follow-up ticket if Seal's best effort is above it—the signal that "this language needs more work", not "this language is done".
- Greek, Swedish, Turkish, and other languages Parakeet supports but hasn't been measured against Apple yet (0029 §Consequences) now carry a follow-up ticket: measure Parakeet, and if it doesn't beat Apple, build a Seal pack. No more "measured later, maybe never".
- Seal's routing table is no longer language-specific platform business logic—it's a pure quality table: "our model works here, theirs doesn't yet", with every gap marked for improvement.

## Notes for implementers

- **No code changes needed today.** The routes in `CaptionEngineFactory` and `EngineFallbackPolicy` already handle Seal's models where they exist: Parakeet Ultra for English, Spanish, French, German, Italian, and Portuguese; Hebrew's zipformer for Hebrew. Every other language currently routes to Apple's engine. The tier-2 routes (Apple fallback) are unchanged today.
- **When child tickets land**, each PR that adds a Seal pack (Arabic in #320/#321, Vietnamese in #319, etc.) will also update `CaptionEngineFactory` and CONTEXT.md. This ADR just reframes the target; the routing updates happen per-language as the models are built and measured.
- **Child tickets #318–#325 track the specific languages and models.** This ADR just reframes the bar: they carry the technical work.
