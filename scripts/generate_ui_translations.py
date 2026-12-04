"""Generate offline UI translations for all Chinese literals in the app."""

from __future__ import annotations

import ast
import json
import re
import sys
import time
import urllib.parse
import urllib.request
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
LIB = ROOT / "apps" / "translator_app" / "lib"
OUTPUT = LIB / "l10n" / "ui_translations.dart"
CACHE = ROOT / "artifacts" / "android" / "ui-translations-cache.json"
OVERRIDES = ROOT / "scripts" / "ui_translation_overrides.json"
LOCALES = {
    "ar": "ar",
    "de": "de",
    "en": "en",
    "es": "es",
    "fr": "fr",
    "ja": "ja",
    "ko": "ko",
    "pt": "pt",
    "ru": "ru",
    "zh_Hant": "zh-TW",
}
HAN = re.compile(r"[\u3400-\u9fff]")
PLACEHOLDER = re.compile(r"\$\{[^{}\r\n]+\}|\$[A-Za-z_][A-Za-z0-9_]*")
QUOTED = re.compile(
    r"""(?<![A-Za-z0-9_$])(?:'(?:\\.|[^'\\\r\n])*'|"(?:\\.|[^"\\\r\n])*")"""
)
SECTION = "\n⟪LINGORA_SECTION⟫\n"
EXTRA_STRINGS = {
    "译文，待更新：$text。查看原文和完整译文",
    "译文，正在跟踪：$text。查看原文和完整译文",
    "第 $index 个文字区域尚无译文",
    "译文：$translated。查看原文和完整译文",
}


def source_strings() -> list[str]:
    values: set[str] = set(EXTRA_STRINGS)
    for path in LIB.rglob("*.dart"):
        if "l10n" in path.parts:
            continue
        text = path.read_text(encoding="utf-8")
        for match in QUOTED.finditer(text):
            literal = match.group(0)
            try:
                value = ast.literal_eval(literal)
            except (SyntaxError, ValueError):
                continue
            if isinstance(value, str) and HAN.search(value):
                values.add(value)
    arb = json.loads((LIB / "l10n" / "app_zh.arb").read_text(encoding="utf-8"))
    for key, value in arb.items():
        if not key.startswith("@") and isinstance(value, str) and HAN.search(value):
            values.add(value)
    return sorted(values, key=lambda value: (len(value), value))


def request_translation(source: str, target: str) -> str:
    placeholders: list[str] = []

    def protect(match: re.Match[str]) -> str:
        placeholders.append(match.group(0))
        return f"__LINGORA_PH_{len(placeholders) - 1}__"

    protected = PLACEHOLDER.sub(protect, source)
    encoded = urllib.parse.urlencode({"q": protected}).encode()
    endpoint = (
        "https://translate.googleapis.com/translate_a/single?"
        f"client=gtx&sl=zh-CN&tl={target}&dt=t"
    )
    last_error: Exception | None = None
    for attempt in range(7):
        try:
            request = urllib.request.Request(
                endpoint,
                data=encoded,
                method="POST",
                headers={"Content-Type": "application/x-www-form-urlencoded"},
            )
            with urllib.request.urlopen(request, timeout=45) as response:
                payload = json.load(response)
            translated = "".join(
                part[0] for part in payload[0] if isinstance(part[0], str)
            )
            for index, placeholder in enumerate(placeholders):
                translated = translated.replace(
                    f"__LINGORA_PH_{index}__", placeholder
                )
            return translated
        except Exception as error:  # Network failures get bounded retries.
            last_error = error
            status = getattr(error, "code", None)
            delay = 60 if status == 429 else 3
            time.sleep(delay * (attempt + 1))
    raise RuntimeError(f"Translation failed for {source!r}: {last_error}")


def translate_batch(strings: list[str], target: str) -> list[str]:
    joined = SECTION.join(strings)
    translated = request_translation(joined, target)
    parts = translated.split(SECTION)
    if len(parts) == len(strings):
        return parts
    raise RuntimeError("The translation service did not preserve batch sections.")


def batches(strings: list[str], limit: int = 1400) -> list[list[str]]:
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


def dart_string(value: str) -> str:
    escaped = (
        value.replace("\\", "\\\\")
        .replace('"', '\\"')
        .replace("$", "\\$")
        .replace("\r", "\\r")
        .replace("\n", "\\n")
        .replace("\t", "\\t")
    )
    return f'"{escaped}"'


def apply_arb_overrides(translations: dict[str, dict[str, str]]) -> None:
    chinese = json.loads((LIB / "l10n" / "app_zh.arb").read_text(encoding="utf-8"))
    filenames = {
        "ar": "app_ar.arb",
        "de": "app_de.arb",
        "en": "app_en.arb",
        "es": "app_es.arb",
        "fr": "app_fr.arb",
        "ja": "app_ja.arb",
        "ko": "app_ko.arb",
        "pt": "app_pt.arb",
        "ru": "app_ru.arb",
        "zh_Hant": "app_zh_Hant.arb",
    }
    for locale, filename in filenames.items():
        locale_translations = translations.setdefault(locale, {})
        target = json.loads((LIB / "l10n" / filename).read_text(encoding="utf-8"))
        for key, source in chinese.items():
            if key.startswith("@"):
                continue
            translated = target.get(key)
            if isinstance(source, str) and isinstance(translated, str):
                locale_translations[source] = translated


def apply_ui_overrides(translations: dict[str, dict[str, str]]) -> None:
    if not OVERRIDES.exists():
        return
    curated = json.loads(OVERRIDES.read_text(encoding="utf-8"))
    for locale, values in curated.items():
        translations.setdefault(locale, {}).update(values)


def main() -> None:
    strings = source_strings()
    if not strings:
        raise SystemExit("No Chinese UI strings were found.")
    translations: dict[str, dict[str, str]] = {}
    if CACHE.exists():
        translations = json.loads(CACHE.read_text(encoding="utf-8"))
    apply_arb_overrides(translations)
    apply_ui_overrides(translations)
    for locale, google_locale in LOCALES.items():
        locale_map: dict[str, str] = translations.get(locale, {})
        for index, group in enumerate(batches(strings), start=1):
            missing = [value for value in group if value not in locale_map]
            if missing:
                translated = translate_batch(missing, google_locale)
                locale_map.update(zip(missing, translated, strict=True))
                translations[locale] = locale_map
                CACHE.parent.mkdir(parents=True, exist_ok=True)
                CACHE.write_text(
                    json.dumps(translations, ensure_ascii=False, indent=2),
                    encoding="utf-8",
                )
                time.sleep(0.8)
            print(
                f"{locale}: {index}/{len(batches(strings))}",
                file=sys.stderr,
                flush=True,
            )
        translations[locale] = locale_map
    apply_arb_overrides(translations)
    apply_ui_overrides(translations)

    lines = [
        "// Generated by scripts/generate_ui_translations.py. Do not edit.",
        "const Map<String, Map<String, String>> uiTranslations = {",
    ]
    for locale, values in translations.items():
        lines.append(f"  {dart_string(locale)}: {{")
        for source in strings:
            lines.append(
                f"    {dart_string(source)}: {dart_string(values[source])},"
            )
        lines.append("  },")
    lines.append("};")
    OUTPUT.write_text("\n".join(lines) + "\n", encoding="utf-8")
    print(f"Wrote {len(strings)} strings to {OUTPUT}")


if __name__ == "__main__":
    main()
