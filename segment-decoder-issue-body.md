## Task and purpose
- **Task:** build the app-side segment decoder for the zipformer family of offline models (gipformer, VietASR, etc.), so live captions can re-decode the current sentence every ~0.5 s as it grows, instead of waiting for a pause to end the sentence.
- **Purpose:** offline models like gipformer and VietASR have no native streaming API (unlike Parakeet, see #222). Without a segment decoder, Vietnamese captions would appear only at sentence boundaries (pauses). The decoder lets words appear live, one of the design decisions already made on PR #334 (linked below).
- **North star:** the best engine for every scenario at the smallest size (project-seal-best-engine-per-scenario), on iPhone and on Android.

## Specification: "live" decision from PR #334

The model is offline. How should Vietnamese captions appear while someone speaks?

**Decision: Words appear as you speak** — re-decode the current sentence about every half second (about 60 ms each time), so words may change as the sentence grows. This decision applies to every offline zipformer2 model (gipformer, VietASR, etc.) once they ship.

**Current streaming pattern to extend from:** `ZipformerBackend.swift` (#222) decodes a stream of audio chunks and emits words as they stabilize. The segment decoder carries the same approach — decode the current sentence repeatedly as new audio arrives, tracking word positions, and emit changes on the app side.

## Related decisions
- PR #334: licence, live, and build decisions for Vietnamese gipformer
- PR #350: vi-model decision (VietASR 4-bit, Apache-2.0)
- Issue #319: the Vietnamese pack tracking ticket
- Issue #353: owner decisions tracking

## Acceptance criteria
- [ ] Segment decoder built and tested in Packages/CaptionCore with XCTest
- [ ] ZipformerBackend or a new backend extended to use it
- [ ] App layer (SwiftUI) updated to handle re-decoding and word position changes
- [ ] Tested on the owner's devices: words appear as you speak, no jitter or flicker
- [ ] Ready for every offline zipformer model (gipformer, VietASR, future models)

## What is *not* in scope
- Streaming API changes to the core models (they remain offline / batch)
- Changes to Android's streaming path (#259); app-side parity deferred to Android PR
