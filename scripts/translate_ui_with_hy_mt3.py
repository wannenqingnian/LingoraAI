"""Translate UI strings with the user-downloaded Hy-MT3 model."""

from __future__ import annotations

import argparse
import json
import re
import subprocess
import sys
from pathlib import Path

from generate_ui_translations import CACHE, ROOT, source_strings


ADB = Path(r"C:\Users\MCT\AppData\Local\Android\sdk\platform-tools\adb.exe")
SERIAL = "emulator-5554"
MODEL = "/data/data/app.lingora.lingora_ai/files/hy-mt3-1.8b-q4-k-m.gguf"
BUILD = (
    ROOT
    / "apps/translator_app/build/app/intermediates/cxx/Debug"
    / "65472b3r/obj/x86_64"
)
JNI = ROOT / "apps/translator_app/android/app/src/main/jniLibs/x86_64"
REMOTE = "/data/local/tmp/lingora-ui-translate"
SECTION = "\n<<<LINGORA_SECTION>>>\n"
PLACEHOLDER = re.compile(r"\$\{[^{}\r\n]+\}|\$[A-Za-z_][A-Za-z0-9_]*")
TARGETS = {
    "ar": "Arabic",
    "de": "German",
    "en": "English",
    "es": "Spanish",
    "fr": "French",
    "ja": "Japanese",
    "ko": "Korean",
    "pt": "Portuguese",
    "ru": "Russian",
    "zh_Hant": "Traditional Chinese",
}


def adb(*args: str, timeout: int = 7200) -> subprocess.CompletedProcess[bytes]:
    return subprocess.run(
        [str(ADB), "-s", SERIAL, *args],
        check=True,
        capture_output=True,
        timeout=timeout,
    )


def batches(strings: list[str], limit: int = 1300) -> list[list[str]]:
    result: list[list[str]] = []
    current: list[str] = []
    size = 0
    for value in strings:
        length = len(value) + len(SECTION)
        if current and size + length > limit:
            result.append(current)
            current = []
            size = 0
        current.append(value)
        size += length
    if current:
        result.append(current)
    return result


def protect(value: str) -> tuple[str, list[str]]:
    placeholders: list[str] = []

    def replace(match: re.Match[str]) -> str:
        placeholders.append(match.group(0))
        return f"__LINGORA_PH_{len(placeholders) - 1}__"

    return PLACEHOLDER.sub(replace, value), placeholders


def restore(value: str, placeholders: list[str]) -> str:
    for index, placeholder in enumerate(placeholders):
        value = value.replace(f"__LINGORA_PH_{index}__", placeholder)
    return value


def prompt_for(group: list[str], target: str) -> str:
    protected = [protect(value)[0] for value in group]
    return (
        "<｜hy_begin▁of▁sentence｜><｜hy_User｜>"
        f"Translate every section below into {target}. "
        "Keep the ASCII markers and placeholders unchanged. "
        "Return only the translated sections in the original order.\n\n"
        + SECTION.join(protected)
        + "<｜hy_Assistant｜>"
    )


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--locales", default="ar,de,en,es,fr,ja,ko,pt,ru,zh_Hant")
    parser.add_argument("--max-batches", type=int)
    parser.add_argument("--force", action="store_true")
    args = parser.parse_args()
    requested_locales = args.locales.split(",")

    strings = source_strings()
    groups = batches(strings)
    if args.max_batches is not None:
        groups = groups[: args.max_batches]
    print(f"{len(strings)} strings in {len(groups)} batches", flush=True)

    adb("shell", f"rm -rf {REMOTE} && mkdir -p {REMOTE}")
    adb("push", str(BUILD / "lingora_smoke"), f"{REMOTE}/lingora_smoke")
    adb("push", str(BUILD / "liblingora_ai.so"), f"{REMOTE}/liblingora_ai.so")
    adb("push", str(JNI / "libsherpa-onnx-c-api.so"), f"{REMOTE}/libsherpa-onnx-c-api.so")
    adb("push", str(JNI / "libonnxruntime.so"), f"{REMOTE}/libonnxruntime.so")
    adb("shell", f"chmod 755 {REMOTE}/lingora_smoke")

    cache: dict[str, dict[str, str]] = {}
    if CACHE.exists():
        cache = json.loads(CACHE.read_text(encoding="utf-8"))

    local_prompts = ROOT / ".tool-state" / "ui-translation-prompts"
    for locale in requested_locales:
        target = TARGETS[locale]
        locale_cache = cache.setdefault(locale, {})
        missing_groups = groups if args.force else [
            group
            for group in groups
            if any(value not in locale_cache for value in group)
        ]
        if not missing_groups:
            print(f"{locale}: cached", flush=True)
            continue
        directory = local_prompts / locale
        if directory.exists():
            for file in directory.glob("*.txt"):
                file.unlink()
        directory.mkdir(parents=True, exist_ok=True)
        for index, group in enumerate(missing_groups):
            (directory / f"{index:03d}.txt").write_text(
                prompt_for(group, target), encoding="utf-8"
            )
        adb("shell", f"rm -rf {REMOTE}/{locale} && mkdir -p {REMOTE}/{locale}")
        adb("push", "--sync", str(directory), f"{REMOTE}/{locale}")
        remote_prompts = f"{REMOTE}/{locale}/{directory.name}"
        command = (
            f"cd {REMOTE} && LINGORA_SMOKE_FRAMED=1 LD_LIBRARY_PATH=. "
            f"./lingora_smoke {MODEL} {remote_prompts}/*.txt"
        )
        print(f"{locale}: running {len(missing_groups)} batches", flush=True)
        result = adb("shell", command)
        records = result.stdout.decode("utf-8").split("\x1e")
        if records and not records[-1].strip():
            records.pop()
        if len(records) != len(missing_groups):
            raise RuntimeError(
                f"{locale}: expected {len(missing_groups)} records, got {len(records)}"
            )
        for group, record in zip(missing_groups, records, strict=True):
            sections = [part.strip() for part in record.split(SECTION)]
            if len(sections) != len(group):
                print(record, file=sys.stderr)
                raise RuntimeError(
                    f"{locale}: expected {len(group)} sections, got {len(sections)}"
                )
            for source, translated in zip(group, sections, strict=True):
                _, placeholders = protect(source)
                locale_cache[source] = restore(translated, placeholders)
            cache[locale] = locale_cache
            CACHE.parent.mkdir(parents=True, exist_ok=True)
            CACHE.write_text(
                json.dumps(cache, ensure_ascii=False, indent=2),
                encoding="utf-8",
            )
        print(f"{locale}: completed", flush=True)


if __name__ == "__main__":
    main()
