#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."

PYTHON_BIN="${QWEN3_ASR_SIDECAR_PYTHON:-python3}"

PYTHONPATH="$PWD/tools/qwen3_asr_sidecar/src${PYTHONPATH:+:$PYTHONPATH}" \
  "$PYTHON_BIN" -m qwen3_asr_sidecar "$@"
