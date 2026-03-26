from __future__ import annotations

import threading
from dataclasses import dataclass
from pathlib import Path

import torch
from fastapi import FastAPI, File, Form, UploadFile
from fastapi.responses import JSONResponse
from qwen_asr import Qwen3ASRModel

from .language import normalize_language
from .wav import write_wav_bytes


@dataclass(frozen=True)
class SidecarConfig:
    model_name: str
    device: str
    dtype_name: str
    max_new_tokens: int


class ModelHandle:
    def __init__(self, config: SidecarConfig) -> None:
        self._config = config
        self._lock = threading.Lock()
        self._model = None
        self._load_error: str | None = None

    def ensure_loaded(self):
        if self._model is not None:
            return self._model

        with self._lock:
            if self._model is not None:
                return self._model
            try:
                dtype = getattr(torch, self._config.dtype_name)
                self._model = Qwen3ASRModel.from_pretrained(
                    self._config.model_name,
                    dtype=dtype,
                    device_map=self._config.device,
                    max_new_tokens=self._config.max_new_tokens,
                )
                self._load_error = None
            except Exception as exc:  # pragma: no cover - startup failure path
                self._load_error = str(exc)
                raise
            return self._model

    def health_payload(self) -> dict[str, object]:
        return {
            "ready": self._model is not None and self._load_error is None,
            "modelLoaded": self._model is not None,
            "model": self._config.model_name,
            "device": self._config.device,
            "dtype": self._config.dtype_name,
            "error": self._load_error,
        }


def create_app(
    model_name: str = "Qwen/Qwen3-ASR-1.7B",
    device: str = "cpu",
    dtype_name: str = "float32",
    max_new_tokens: int = 512,
) -> FastAPI:
    config = SidecarConfig(
        model_name=model_name,
        device=device,
        dtype_name=dtype_name,
        max_new_tokens=max_new_tokens,
    )
    model_handle = ModelHandle(config)
    app = FastAPI(title="OpenOats Qwen3 ASR Sidecar")

    @app.on_event("startup")
    def _startup() -> None:
        try:
            model_handle.ensure_loaded()
        except Exception:
            # Health endpoint will surface the recorded error.
            pass

    @app.get("/health")
    def health() -> JSONResponse:
        payload = model_handle.health_payload()
        status_code = 200 if payload["ready"] else 503
        return JSONResponse(payload, status_code=status_code)

    @app.post("/transcribe")
    async def transcribe(
        file: UploadFile = File(...),
        language: str | None = Form(default=None),
        prompt: str | None = Form(default=None),
    ) -> JSONResponse:
        if file.filename and not file.filename.lower().endswith(".wav"):
            return JSONResponse({"error": "Only WAV uploads are supported"}, status_code=400)

        try:
            model = model_handle.ensure_loaded()
        except Exception as exc:
            return JSONResponse({"error": f"Model failed to load: {exc}"}, status_code=503)

        audio_bytes = await file.read()
        if not audio_bytes:
            return JSONResponse({"error": "Uploaded WAV file is empty"}, status_code=400)

        audio_path: Path | None = None
        try:
            audio_path = write_wav_bytes(audio_bytes)
            language_name = normalize_language(language)
            context = prompt.strip() if prompt and prompt.strip() else None
            results = model.transcribe(
                audio=str(audio_path),
                language=language_name,
                context=context,
                return_time_stamps=False,
            )
            text = results[0].text if results else ""
            return JSONResponse({"text": text.strip()})
        except ValueError as exc:
            return JSONResponse({"error": str(exc)}, status_code=400)
        except Exception as exc:  # pragma: no cover - model runtime path
            return JSONResponse({"error": str(exc)}, status_code=500)
        finally:
            if audio_path is not None:
                audio_path.unlink(missing_ok=True)

    return app
