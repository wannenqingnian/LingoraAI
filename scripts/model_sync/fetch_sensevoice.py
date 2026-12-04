import concurrent.futures
import hashlib
import http.client
import pathlib
import time
import urllib.error
import urllib.request


URL = (
    "https://github.com/k2-fsa/sherpa-onnx/releases/download/asr-models/"
    "sherpa-onnx-sense-voice-zh-en-ja-ko-yue-int8-2024-07-17.tar.bz2"
)
EXPECTED_SIZE = 163002883
EXPECTED_SHA256 = "7d1efa2138a65b0b488df37f8b89e3d91a60676e416f515b952358d83dfd347e"
CHUNK_SIZE = 8 * 1024 * 1024
ROOT = pathlib.Path(__file__).resolve().parents[2]
CACHE = ROOT / ".tool-cache"
OUTPUT = CACHE / "sensevoice-int8.tar.bz2"
PARTS = CACHE / "sensevoice-int8.parts"
PREFIX = CACHE / "sensevoice-int8.prefix"


def complete(path: pathlib.Path, size: int) -> bool:
    return path.exists() and path.stat().st_size == size


def download_chunk(start: int, end: int, path: pathlib.Path) -> None:
    expected = end - start
    for attempt in range(10):
        offset = path.stat().st_size if path.exists() else 0
        if offset == expected:
            return
        if offset > expected:
            path.unlink()
            offset = 0
        request = urllib.request.Request(
            URL,
            headers={
                "User-Agent": "Lingora-AI",
                "Range": f"bytes={start + offset}-{end - 1}",
                "Accept-Encoding": "identity",
            },
        )
        try:
            with urllib.request.urlopen(request, timeout=60) as response:
                if response.status != 206:
                    raise RuntimeError(f"Unexpected HTTP {response.status}")
                with path.open("ab" if offset else "wb") as output:
                    while True:
                        chunk = response.read(256 * 1024)
                        if not chunk:
                            break
                        output.write(chunk)
                        if output.tell() > expected:
                            raise RuntimeError("Range response exceeded its chunk.")
        except (
            urllib.error.URLError,
            TimeoutError,
            ConnectionError,
            http.client.IncompleteRead,
            RuntimeError,
        ):
            time.sleep(min(2**attempt, 10))
    if not complete(path, expected):
        raise RuntimeError(f"Incomplete range {start}-{end}")


def main() -> None:
    PARTS.mkdir(parents=True, exist_ok=True)
    if not PREFIX.exists() and OUTPUT.exists():
        OUTPUT.rename(PREFIX)
    if PREFIX.exists() and PREFIX.stat().st_size > EXPECTED_SIZE:
        PREFIX.unlink()

    first = PREFIX.stat().st_size if PREFIX.exists() else 0
    ranges = []
    with concurrent.futures.ThreadPoolExecutor(max_workers=12) as pool:
        futures = []
        for start in range(first, EXPECTED_SIZE, CHUNK_SIZE):
            end = min(start + CHUNK_SIZE, EXPECTED_SIZE)
            path = PARTS / f"{start:09d}-{end:09d}.part"
            ranges.append((start, end, path))
            futures.append(pool.submit(download_chunk, start, end, path))
        completed = 0
        for future in concurrent.futures.as_completed(futures):
            future.result()
            completed += 1
            received = first + sum(
                path.stat().st_size for _, _, path in ranges if path.exists()
            )
            print(f"completedChunks={completed} received={received}", flush=True)

    temporary = CACHE / "sensevoice-int8.complete"
    with temporary.open("wb") as output:
        if PREFIX.exists():
            with PREFIX.open("rb") as source:
                while chunk := source.read(1024 * 1024):
                    output.write(chunk)
        for start, end, path in ranges:
            if not complete(path, end - start):
                raise RuntimeError(f"Missing range starting at {start}")
            with path.open("rb") as source:
                while chunk := source.read(1024 * 1024):
                    output.write(chunk)

    if temporary.stat().st_size != EXPECTED_SIZE:
        raise RuntimeError(
            f"Assembled size is {temporary.stat().st_size}, expected {EXPECTED_SIZE}"
        )
    digest = hashlib.sha256()
    with temporary.open("rb") as source:
        for chunk in iter(lambda: source.read(1024 * 1024), b""):
            digest.update(chunk)
    actual = digest.hexdigest()
    print(f"sha256={actual}", flush=True)
    if actual != EXPECTED_SHA256:
        raise RuntimeError("The official archive SHA-256 did not match.")
    temporary.replace(OUTPUT)
    if PREFIX.exists():
        PREFIX.unlink()
    for _, _, path in ranges:
        path.unlink(missing_ok=True)
    PARTS.rmdir()
    print(f"installed={OUTPUT} bytes={EXPECTED_SIZE}", flush=True)


if __name__ == "__main__":
    main()
