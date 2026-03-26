#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
ROOT_DIR="$(pwd)"
VENV_DIR="${QWEN3_ASR_VENV_DIR:-$ROOT_DIR/.venv-qwen3-asr}"
PYTHON_BOOTSTRAP="${QWEN3_ASR_BOOTSTRAP_PYTHON:-python3}"

echo "== OpenOats Qwen3 ASR sidecar setup =="

if [[ ! -d "$VENV_DIR" ]]; then
  echo "Creating virtual environment at $VENV_DIR"
  "$PYTHON_BOOTSTRAP" -m venv "$VENV_DIR"
else
  echo "Using existing virtual environment at $VENV_DIR"
fi

echo "Installing sidecar package into $VENV_DIR"
"$VENV_DIR/bin/pip" install -e ./tools/qwen3_asr_sidecar

echo "Installing and starting the launchd service"
QWEN3_ASR_SIDECAR_PYTHON="$VENV_DIR/bin/python" \
  ./scripts/qwen3_asr_sidecar_service.sh install

cat <<EOF

Done.

Simplest daily workflow:
  1. Leave the launchd service installed.
  2. Launch OpenOats normally.
  3. Keep Transcription -> Model set to Qwen3 ASR 1.7B.

Useful commands:
  ./scripts/qwen3_asr_sidecar_service.sh status
  ./scripts/qwen3_asr_sidecar_service.sh logs
  ./scripts/qwen3_asr_sidecar_service.sh restart
  ./scripts/qwen3_asr_sidecar_service.sh uninstall
EOF
