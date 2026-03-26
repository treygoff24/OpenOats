# Qwen3 ASR 1.7B Sidecar

Local localhost-only HTTP sidecar for the OpenOats fork. It runs `Qwen/Qwen3-ASR-1.7B` through the official `qwen-asr` Python package and exposes a narrow contract:

- `GET /health`
- `POST /transcribe`

The app sends WAV audio chunks plus optional `language` and `prompt` form fields. The sidecar maps `prompt` to Qwen's `context` parameter.

## Setup

```bash
python3 -m venv .venv-qwen3-asr
./.venv-qwen3-asr/bin/pip install -e ./tools/qwen3_asr_sidecar
```

Run it:

```bash
QWEN3_ASR_SIDECAR_PYTHON="$PWD/.venv-qwen3-asr/bin/python" ./scripts/run_qwen3_asr_sidecar.sh
```

By default it binds to `127.0.0.1:51878`.

## Configuration

Environment variables:

- `QWEN3_ASR_MODEL`
  Default: `Qwen/Qwen3-ASR-1.7B`
- `QWEN3_ASR_DEVICE`
  Default: `cpu`
- `QWEN3_ASR_DTYPE`
  Default: `float32`
- `QWEN3_ASR_MAX_NEW_TOKENS`
  Default: `512`

CLI flags:

```bash
./scripts/run_qwen3_asr_sidecar.sh --port 51878
```

## API

`GET /health`

```json
{
  "ready": true,
  "modelLoaded": true,
  "model": "Qwen/Qwen3-ASR-1.7B",
  "device": "cpu",
  "dtype": "float32"
}
```

`POST /transcribe`

Multipart form fields:

- `file`
  Required WAV upload
- `language`
  Optional BCP-47 locale or English language name
- `prompt`
  Optional prior-context string

Success:

```json
{
  "text": "transcribed text"
}
```

Failure:

```json
{
  "error": "human readable message"
}
```
