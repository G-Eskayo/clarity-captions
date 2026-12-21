#!/bin/bash
# VietASR fine-tune on the laptop's Apple GPU (#319), at background priority, resumable:
#   scripts/engine-eval/vi-finetune-laptop.sh [--minutes 10] [other vi_finetune.train flags]
# Expects ~/seal-vi-ft/{code,model,data,venv} (code = scripts/engine-eval, model = the VietASR ONNX export,
# data = vi_finetune.data output). Runs in ~/seal-vi-ft/run (or VI_FT_WORK); rerun the same command to resume.
set -uo pipefail
H="${VI_FT_HOME:-$HOME/seal-vi-ft}"
WORK="${VI_FT_WORK:-$H/run}"
cd "$H/code" || exit 1
export PYTHONPATH="$H/code" PYTHONUNBUFFERED=1
exec /usr/sbin/taskpolicy -b "$H/venv/bin/python" -m vi_finetune.train --model "$H/model" --data "$H/data" \
  --work "$WORK" "$@"
