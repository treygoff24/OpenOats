from __future__ import annotations

LANGUAGE_BY_CODE = {
    "ar": "Arabic",
    "cs": "Czech",
    "da": "Danish",
    "de": "German",
    "el": "Greek",
    "en": "English",
    "es": "Spanish",
    "fa": "Persian",
    "fi": "Finnish",
    "fil": "Filipino",
    "fr": "French",
    "hi": "Hindi",
    "hu": "Hungarian",
    "id": "Indonesian",
    "it": "Italian",
    "ja": "Japanese",
    "ko": "Korean",
    "mk": "Macedonian",
    "ms": "Malay",
    "nl": "Dutch",
    "pl": "Polish",
    "pt": "Portuguese",
    "ro": "Romanian",
    "ru": "Russian",
    "sv": "Swedish",
    "th": "Thai",
    "tr": "Turkish",
    "vi": "Vietnamese",
    "yue": "Cantonese",
    "zh": "Chinese",
}

CANONICAL_NAMES = {name.lower(): name for name in LANGUAGE_BY_CODE.values()}


def normalize_language(value: str | None) -> str | None:
    if value is None:
        return None
    raw = value.strip()
    if not raw:
        return None

    if raw.lower() in CANONICAL_NAMES:
        return CANONICAL_NAMES[raw.lower()]

    normalized = raw.replace("_", "-")
    code = normalized.split("-", 1)[0].lower()
    return LANGUAGE_BY_CODE.get(code)
