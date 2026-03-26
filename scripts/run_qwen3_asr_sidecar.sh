#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."

PYTHON_BIN="${QWEN3_ASR_SIDECAR_PYTHON:-python3}"

export HF_HUB_DISABLE_XET="${HF_HUB_DISABLE_XET:-1}"
export HF_HOME="${HF_HOME:-$HOME/.cache/huggingface}"
export PYTHONUNBUFFERED="${PYTHONUNBUFFERED:-1}"

PYTHONPATH="$PWD/tools/qwen3_asr_sidecar/src${PYTHONPATH:+:$PYTHONPATH}" \
  "$PYTHON_BIN" -m qwen3_asr_sidecar "$@"
