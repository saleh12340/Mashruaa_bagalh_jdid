"""Arabic text reshaping & BiDi helper for Kivy / ReportLab / Pillow.

Uses arabic_reshaper + python-bidi when available (installed in Buildozer APK).
Falls back cleanly to raw UTF-8 text during headless logic-only tests.
"""

try:
    import arabic_reshaper  # type: ignore
    from bidi.algorithm import get_display  # type: ignore
    HAS_ARABIC_LIBS = True
except Exception:
    arabic_reshaper = None
    get_display = None
    HAS_ARABIC_LIBS = False


def has_arabic_chars(text: str) -> bool:
    if not text:
        return False
    for ch in text:
        code = ord(ch)
        if 0x0600 <= code <= 0x06FF or 0x0750 <= code <= 0x077F or 0x08A0 <= code <= 0x08FF:
            return True
    return False


def ar(text) -> str:
    """Shape and reorder Arabic text for proper RTL rendering in Kivy."""
    value = "" if text is None else str(text)
    if not value or not has_arabic_chars(value) or not HAS_ARABIC_LIBS:
        return value
    lines = value.split("\n")
    shaped_lines = []
    for line in lines:
        if has_arabic_chars(line):
            shaped_lines.append(get_display(arabic_reshaper.reshape(line)))
        else:
            shaped_lines.append(line)
    return "\n".join(shaped_lines)
