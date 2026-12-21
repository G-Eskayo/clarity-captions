#!/bin/sh
# Fetches the speaker-labelling model, our 6-bit Sortformer v2.1 (pal6, #271), into the app's gitignored
# Resources/Models/Sortformer_v2.1.mlmodelc so it ships inside the app and first launch needs no network.
# It is a Derivative Model under the NVIDIA Open Model License (NOTICE.md): FluidInference's fp16 Core ML conversion
# with the main network's weights compressed to 6 bits, scored against fp16 in docs/perf/speaker-scoreboard.md.
#
# The same fetcher as the speech models: GitHub Release asset models-sortformer-pal6, every file checked against
# scripts/models/sortformer-pal6.sha256 before it replaces anything. The model's config is unchanged
# (SortformerConfig.default, fastV2_1), so the app's code doesn't change with the file.
#   scripts/fetch-diarizer-models.sh                                   # iPhone/iPad app
#   SEAL_MODEL_DEST=Apps/Mac/Resources/Models/Sortformer_v2.1.mlmodelc scripts/fetch-diarizer-models.sh   # Mac app
#   SEAL_MODEL_SOURCE=local SEAL_MODEL_PATH=<dir under ~> ...          # from a local copy (<dir>/sortformer-pal6/...)
set -eu
SEAL_ASR_MODEL=sortformer exec sh "$(cd "$(dirname "$0")" && pwd)/fetch-asr-models.sh" "$@"
