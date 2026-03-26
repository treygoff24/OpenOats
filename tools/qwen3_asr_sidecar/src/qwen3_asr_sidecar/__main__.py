from __future__ import annotations

import argparse
import os

import uvicorn

from .server import create_app


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Run the OpenOats Qwen3 ASR sidecar")
    parser.add_argument("--port", type=int, default=51878)
    parser.add_argument("--model", default=os.environ.get("QWEN3_ASR_MODEL", "Qwen/Qwen3-ASR-1.7B"))
    parser.add_argument("--device", default=os.environ.get("QWEN3_ASR_DEVICE", "cpu"))
    parser.add_argument("--dtype", default=os.environ.get("QWEN3_ASR_DTYPE", "float32"))
    parser.add_argument(
        "--max-new-tokens",
        type=int,
        default=int(os.environ.get("QWEN3_ASR_MAX_NEW_TOKENS", "512")),
    )
    return parser.parse_args()


def main() -> None:
    args = parse_args()
    app = create_app(
        model_name=args.model,
        device=args.device,
        dtype_name=args.dtype,
        max_new_tokens=args.max_new_tokens,
    )
    uvicorn.run(app, host="127.0.0.1", port=args.port, log_level="info")


if __name__ == "__main__":
    main()
