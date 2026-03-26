from __future__ import annotations

import os
import tempfile
import wave
from pathlib import Path


def write_wav_bytes(audio_bytes: bytes) -> Path:
    fd, raw_path = tempfile.mkstemp(prefix="openoats-qwen3-", suffix=".wav")
    os.close(fd)
    path = Path(raw_path)
    path.write_bytes(audio_bytes)
    try:
        with wave.open(str(path), "rb"):
            pass
    except Exception as exc:  # pragma: no cover - validation only
        path.unlink(missing_ok=True)
        raise ValueError("Uploaded file is not a valid WAV file") from exc
    return path
