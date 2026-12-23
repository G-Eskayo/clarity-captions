# Language ID Evaluation Package

Evaluates language-identification models on FLEURS test splits to inform ADR 0032 (LanguageID contract).

## Usage

```bash
cd scripts/engine-eval
python -m langid_eval.cli --help
```

### Evaluate all shippable models

```bash
cd scripts/engine-eval
python -m langid_eval.cli --shards-dir /path/to/fleurs --languages es,fr,de,it,pt,he,vi
```

## Structure

- **candidates.py**: Model table with HuggingFace repo, license, language coverage
  - `CANDIDATES`: All candidate models (including non-commercial)
  - `shippable_candidates()`: Only Apache-2.0, MIT, and other commercial-friendly licenses
  - License rule enforced in code: CC-BY-NC models are excluded, not silently used

- **score.py**: Accuracy calculation and bootstrap confidence intervals
  - `Accuracy`: Hit/miss counts per language
  - `pool_accuracy()`: Pooled accuracy across languages
  - `bootstrap_ci()`: 95% CI via resampling language groups (1000 iterations)

- **cli.py**: Command-line driver
  - `evaluate_model_on_shards()`: Evaluates one model on FLEURS audio for one language
  - `main()`: Parses arguments, validates inputs, coordinates evaluation (not yet wired to actual models)

## Tests

```bash
pytest scripts/engine-eval/tests/test_langid_eval.py -v
```

Tests cover:
1. Happy path: accuracy computation on correct/incorrect predictions
2. Malformed input: duplicate clip detection
3. Empty input: zero clips flagged, not silently reported as NaN
4. Bad dependency output: out-of-set predictions counted as misses
5. Tiny input: bootstrap CI on k=1 language group
6. Licence rule: non-commercial models excluded from shippable

## Integration

- **FLEURS source**: FLEURS test sets organized in shards by language (source: HuggingFace)
- **Bootstrap shape**: Defined in `score.py` for language-level resampling of accuracy estimates
- **Reporting**: Follows `docs/perf/<topic>-comparison.md` + `<topic>-design.md` + evidence entries pattern

## Results

- **language-id-comparison.md**: Results table with accuracy and CI
- **language-id-design.md**: Full methodology and assumptions
- **Evidence entries**: One per model in `docs/research/evidence/YYYY-MM-DD-<slug>.md`

## Limitations

- **No real-world speaker variation**: FLEURS is read speech
- **No code-switching**: Monolingual clips only
- **Mac mini timing**: Device performance may differ
- **Training data not inspected**: Models' training may include test overlaps
