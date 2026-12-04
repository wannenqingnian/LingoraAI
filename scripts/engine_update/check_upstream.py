#!/usr/bin/env python3
"""Report pinned inference-engine versions and their latest GitHub releases."""

from __future__ import annotations

import json
import sys
import urllib.request
from dataclasses import dataclass


@dataclass(frozen=True)
class Engine:
    name: str
    pinned: str
    repository: str


ENGINES = (
    Engine("llama.cpp", "v1.1.0", "ggml-org/llama.cpp"),
    Engine("ONNX Runtime", "1.28.2", "microsoft/onnxruntime"),
    Engine("sherpa-onnx", "2.0.3", "k2-fsa/sherpa-onnx"),
)


def latest(engine: Engine) -> dict[str, str]:
    request = urllib.request.Request(
        f"https://api.github.com/repos/{engine.repository}/releases/latest",
        headers={
            "Accept": "application/vnd.github+json",
            "User-Agent": "Lingora-AI-engine-tracking",
        },
    )
    with urllib.request.urlopen(request, timeout=30) as response:
        if response.status != 200:
            raise RuntimeError(f"GitHub returned HTTP {response.status}")
        payload = json.load(response)
    return {
        "tag": str(payload["tag_name"]),
        "url": str(payload["html_url"]),
        "publishedAt": str(payload["published_at"]),
    }


def main() -> int:
    report = []
    failures = []
    for engine in ENGINES:
        record: dict[str, object] = {
            "engine": engine.name,
            "repository": engine.repository,
            "pinned": engine.pinned,
        }
        try:
            current = latest(engine)
            record["latest"] = current
            record["needsReview"] = current["tag"].lstrip("v") != engine.pinned.lstrip(
                "v"
            )
        except Exception as error:  # The report remains useful during outages.
            record["error"] = str(error)
            failures.append(f"{engine.name}: {error}")
        report.append(record)

    print(json.dumps(report, indent=2, ensure_ascii=False))
    return 0


if __name__ == "__main__":
    sys.exit(main())
