# Language ID Candidate Evaluation

## Motivation

ADR 0032 establishes `LanguageID` as an engine contract (later), enabling automatic language detection from audio. This measurement evaluates which open-source models are suitable for shipping: accuracy under real conversational speech, model size, and latency.

## Methodology

### Evaluation dataset
- **Source**: FLEURS (Massively Multilingual Speech Recognition) test splits
- **Selection**: All clips in each language's test set, stratified by gender
- **Resampling**: To 16 kHz mono, the format our caption engine uses
- **Audio duration**: ~1–15 seconds per clip (real conversational English/Spanish/French/etc.)
- **Bootstrap unit**: By sentence ID (FLEURS has no speaker IDs), not by individual clip

### Models evaluated

| Model | License | HF Repo | Languages | Commercial-OK |
|-------|---------|---------|-----------|---------------|
| **FastLID** | Apache-2.0 | cis-lmu/glotlid | 224 | ✓ |
| **Panlingua** | Apache-2.0 | panlingua/panlingua-langid-0.2 | 45 | ✓ |
| ~~LID-FBK~~ | CC-BY-NC-4.0 | facebook/xlm-roberta-base-finetuned-lid | 5 | ✗ (non-commercial only) |

**Note**: LID-FBK is excluded from the "shippable" comparison per ADR 0007 (paid app constraint). Its license forbids commercial use; Seal is a $4.99 paid app.

### Accuracy metric

**Definition**: For each clip, predict the language from audio:
```
accuracy = (# correct predictions) / (# total clips)
```

**Pooling**: Hits and total clips summed across all languages; CI via bootstrap over languages:
```
pooled_accuracy = sum(hits per language) / sum(total clips per language)
```

**Confidence interval**: 1000 bootstrap resamples, each resampling all languages with replacement, percentile CI at α=0.05 (95%).

### On-device constraints

- **Model size**: Sum of all files the model loads at runtime (weights, vocabularies, config). E.g., FastLID ~350 MB; Panlingua ~200 MB.
- **Latency**: Wall-clock per-clip time on Mac mini. Device latency measured separately if needed.
- **Memory**: FLEURS clips are short; memory footprint measured only if size is substantial.

## Results

See `language-id-comparison.md` for the results table.

## Implementation

Language ID evaluation runs via `scripts/engine-eval/langid_eval/`:
- `candidates.py`: Model table with licenses and language coverage
- `score.py`: Accuracy scoring and bootstrap CI (reusing `wer.bootstrap_ci` shape)
- `evaluate.py`: Model evaluation on FLEURS shards
- `cli.py`: Command-line driver

Tests in `scripts/engine-eval/tests/test_langid_eval.py` verify:
1. Accuracy computation on correct/incorrect predictions
2. Bootstrap CI on single and multiple language groups
3. Licence rule enforced (non-commercial models excluded from shippable)
4. Duplicate clip detection (data integrity)
5. Empty input (zero clips) flagged instead of silently reporting NaN
6. Out-of-set predictions (e.g., "Yiddish" for Hebrew audio) counted as misses

## Assumptions and limitations

- **No real-world speaker variation**: FLEURS is read speech, not spontaneous conversation. Real language-ID errors may differ.
- **No code-switching**: Clips are monolingual. Multilingual or mixed-language audio untested.
- **Mac mini timing only**: Device performance on actual iPhone hardware deferred.
- **No streaming/online ID**: Both models assume full audio is available. Live-streaming language ID (e.g., per-frame) not tested.
- **Training data not inspected**: Models' training data may include our caption-language test clips (data leakage unknown).

## Next steps

1. **If accuracy is high (>95% pooled)**: Recommend FastLID or Panlingua as a shipping candidate; defer to implementation phase for integration with ADR 0032's contract.
2. **If accuracy is moderate (80–95%)**: Document per-language breakdown to identify weak points (e.g., poor performance on Vietnamese). Consider ensemble (run both models, vote).
3. **If accuracy is low (<80%)**: Language ID via Whisper's built-in language detection, deferred to a separate ticket.
