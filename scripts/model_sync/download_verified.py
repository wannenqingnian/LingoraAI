import argparse
import concurrent.futures
import hashlib
import http.client
import pathlib
import time
import urllib.error
import urllib.request


CHUNK_SIZE = 8 * 1024 * 1024


def complete(path: pathlib.Path, size: int) -> bool:
    return path.exists() and path.stat().st_size == size


def download_chunk(
    url: str,
    start: int,
    end: int,
    path: pathlib.Path,
) -> None:
    expected = end - start
    for attempt in range(10):
        offset = path.stat().st_size if path.exists() else 0
        if offset == expected:
            return
        if offset > expected:
            path.unlink()
            offset = 0
        request = urllib.request.Request(
            url,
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
                    while chunk := response.read(256 * 1024):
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
    parser = argparse.ArgumentParser()
    parser.add_argument("url")
    parser.add_argument("output", type=pathlib.Path)
    parser.add_argument("size", type=int)
    parser.add_argument("sha256")
    args = parser.parse_args()

    output = args.output.resolve()
    output.parent.mkdir(parents=True, exist_ok=True)
    parts = output.with_name(output.name + ".parts")
    parts.mkdir(parents=True, exist_ok=True)
    ranges = []
    with concurrent.futures.ThreadPoolExecutor(max_workers=12) as pool:
        futures = []
        for start in range(0, args.size, CHUNK_SIZE):
            end = min(start + CHUNK_SIZE, args.size)
            part = parts / f"{start:012d}-{end:012d}.part"
            ranges.append((start, end, part))
            futures.append(
                pool.submit(download_chunk, args.url, start, end, part)
            )
        completed = 0
        for future in concurrent.futures.as_completed(futures):
            future.result()
            completed += 1
            print(f"completed={completed}/{len(ranges)}", flush=True)

    temporary = output.with_name(output.name + ".complete")
    with temporary.open("wb") as combined:
        for start, end, part in ranges:
            if not complete(part, end - start):
                raise RuntimeError(f"Missing range starting at {start}")
            with part.open("rb") as source:
                while chunk := source.read(1024 * 1024):
                    combined.write(chunk)
    if temporary.stat().st_size != args.size:
        raise RuntimeError("Assembled file size does not match the manifest.")

    digest = hashlib.sha256()
    with temporary.open("rb") as source:
        for chunk in iter(lambda: source.read(1024 * 1024), b""):
            digest.update(chunk)
    actual = digest.hexdigest()
    print(f"sha256={actual}", flush=True)
    if actual != args.sha256.lower():
        raise RuntimeError("Downloaded file SHA-256 does not match the manifest.")
    temporary.replace(output)
    for _, _, part in ranges:
        part.unlink(missing_ok=True)
    parts.rmdir()
    print(f"installed={output} bytes={args.size}", flush=True)


if __name__ == "__main__":
    main()
