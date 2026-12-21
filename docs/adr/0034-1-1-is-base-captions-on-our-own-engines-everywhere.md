# 0034: 1.1 is base captions on our own engines, on Apple and Android together; translation moves to 1.2

Status: Accepted (owner, 2026-12-19)

## Context

1.1.0's contents were set on 2026-11-02: one-way translation, face to face, headphone translation, Mac call translation,
and Parakeet for English and European caption languages. TestFlight build 10 carries them. Since then:

- our own engines beat Apple's in most of the languages measured (PRs #329, #330, #334, #335);
- the cross-device backend was designed (PR #338, draft ADR 0033): ONNX as the master copy, Core ML on Apple, one pack
  format, packs from Apple's and Google Play's servers only, never a server of ours (ADR 0029);
- ADR 0032 (PR #328) sets the rule that our engine must beat Apple's in every language, because Apple's engines
  can't go to Android.

## Decision

1. **1.1 is base captions only**: Seal Speak's core use, helping people who are deaf or hard of hearing follow speech.
2. **1.1 runs on our own engines, with the refactor**: the cross-device backend (ADR 0033 once accepted), FluidAudio
   replaced by our own Core ML hosts (#340), language packs downloaded from Apple's servers (#337), one caption
   language engine at a time.
3. **1.1 ships on Android the same day** as the Apple update (#259), from the same packs and the same golden test
   recordings.
4. **Translation moves to 1.2**: one-way and Live Translation (and its in-app purchase), face to face, headphone
   translation, Mac call translation, and our own translation engine (#325). This leaves more time to test it.
5. The languages batch planned for 1.1.1 / 1.2 (Hebrew with Arabic) is part of 1.1.

## Consequences

- Translation features in today's 1.1.0 builds are hidden (kept in code) until 1.2.
- 1.1's date is set by the slower of the two platforms. Android needs its own store listing and a Google Play
  developer account (owner step).
- ADR 0025's and ADR 0029's notes about what "1.1" contains are read through this record.
