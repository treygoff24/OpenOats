#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
ROOT_DIR="$(pwd)"

LABEL="com.openoats.qwen3-asr-sidecar"
DOMAIN="gui/$(id -u)"
SERVICE_TARGET="$DOMAIN/$LABEL"
LAUNCH_AGENTS_DIR="$HOME/Library/LaunchAgents"
PLIST_PATH="$LAUNCH_AGENTS_DIR/$LABEL.plist"
LOG_DIR="$HOME/Library/Logs/OpenOats"
STDOUT_LOG="$LOG_DIR/qwen3-asr-sidecar.log"
STDERR_LOG="$LOG_DIR/qwen3-asr-sidecar.err.log"
PYTHON_BIN="${QWEN3_ASR_SIDECAR_PYTHON:-$ROOT_DIR/.venv-qwen3-asr/bin/python}"
SERVICE_PORT="${QWEN3_ASR_SIDECAR_PORT:-51878}"
HF_CACHE_DIR="${HF_HOME:-$HOME/.cache/huggingface}"

usage() {
  cat <<EOF
Usage: ./scripts/qwen3_asr_sidecar_service.sh <command>

Commands:
  install    Write/update the LaunchAgent plist and start the sidecar service
  start      Start the installed sidecar service
  stop       Stop the sidecar service
  restart    Restart the sidecar service
  status     Show launchd status and current /health response if available
  logs       Tail recent sidecar logs
  uninstall  Stop the service and remove the LaunchAgent plist
EOF
}

ensure_dirs() {
  mkdir -p "$LAUNCH_AGENTS_DIR" "$LOG_DIR"
}

require_python() {
  if [[ ! -x "$PYTHON_BIN" ]]; then
    cat <<EOF
Qwen sidecar Python was not found at:
  $PYTHON_BIN

Run:
  ./scripts/setup_qwen3_asr_sidecar.sh
EOF
    exit 1
  fi
}

write_plist() {
  ensure_dirs
  cat > "$PLIST_PATH" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>$LABEL</string>
  <key>ProgramArguments</key>
  <array>
    <string>$ROOT_DIR/scripts/run_qwen3_asr_sidecar.sh</string>
    <string>--port</string>
    <string>$SERVICE_PORT</string>
  </array>
  <key>EnvironmentVariables</key>
  <dict>
    <key>QWEN3_ASR_SIDECAR_PYTHON</key>
    <string>$PYTHON_BIN</string>
    <key>HF_HUB_DISABLE_XET</key>
    <string>1</string>
    <key>HF_HOME</key>
    <string>$HF_CACHE_DIR</string>
  </dict>
  <key>WorkingDirectory</key>
  <string>$ROOT_DIR</string>
  <key>RunAtLoad</key>
  <true/>
  <key>KeepAlive</key>
  <true/>
  <key>StandardOutPath</key>
  <string>$STDOUT_LOG</string>
  <key>StandardErrorPath</key>
  <string>$STDERR_LOG</string>
</dict>
</plist>
EOF
  plutil -lint "$PLIST_PATH" >/dev/null
}

bootout_service() {
  launchctl bootout "$SERVICE_TARGET" >/dev/null 2>&1 || \
    launchctl bootout "$DOMAIN" "$PLIST_PATH" >/dev/null 2>&1 || true
}

bootstrap_service() {
  bootout_service
  launchctl bootstrap "$DOMAIN" "$PLIST_PATH"
  launchctl enable "$SERVICE_TARGET" >/dev/null 2>&1 || true
  launchctl kickstart -k "$SERVICE_TARGET"
}

print_health() {
  if command -v curl >/dev/null 2>&1; then
    curl -fsS "http://127.0.0.1:$SERVICE_PORT/health" || true
  fi
}

show_status() {
  echo "Service label: $LABEL"
  echo "Plist: $PLIST_PATH"
  echo "Python: $PYTHON_BIN"
  echo "Logs: $STDOUT_LOG"
  echo "      $STDERR_LOG"
  echo
  launchctl print "$SERVICE_TARGET" 2>/dev/null || echo "launchd: service is not currently loaded"
  echo
  local health
  health="$(print_health)"
  if [[ -n "$health" ]]; then
    echo "HTTP health:"
    echo "$health"
  else
    echo "HTTP health: sidecar is not ready yet"
  fi
}

tail_logs() {
  ensure_dirs
  touch "$STDOUT_LOG" "$STDERR_LOG"
  tail -n 40 "$STDOUT_LOG" "$STDERR_LOG"
}

cmd="${1:-}"

case "$cmd" in
  install)
    require_python
    write_plist
    bootstrap_service
    echo "Installed and started $LABEL"
    echo "First startup may take a while while Qwen3 ASR 1.7B downloads into:"
    echo "  $HF_CACHE_DIR"
    echo
    show_status
    ;;
  start)
    require_python
    if [[ ! -f "$PLIST_PATH" ]]; then
      echo "LaunchAgent plist not found. Run ./scripts/setup_qwen3_asr_sidecar.sh first."
      exit 1
    fi
    bootstrap_service
    show_status
    ;;
  stop)
    bootout_service
    echo "Stopped $LABEL"
    ;;
  restart)
    require_python
    if [[ ! -f "$PLIST_PATH" ]]; then
      echo "LaunchAgent plist not found. Run ./scripts/setup_qwen3_asr_sidecar.sh first."
      exit 1
    fi
    bootstrap_service
    show_status
    ;;
  status)
    show_status
    ;;
  logs)
    tail_logs
    ;;
  uninstall)
    bootout_service
    rm -f "$PLIST_PATH"
    echo "Removed $PLIST_PATH"
    ;;
  *)
    usage
    exit 1
    ;;
esac
