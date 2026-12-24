"""What Swift does for free and Python does differently: number parsing, trimming, rounding, character counts."""
from __future__ import annotations

import math
import re
import unicodedata


class RuleError(Exception):
    """A refusal with the message the user sees (Swift `RuleError`)."""

    def __init__(self, message: str):
        super().__init__(message)
        self.message = message


# MARK: trimming (Foundation CharacterSet.whitespaces / .whitespacesAndNewlines)

_NEWLINES = set("\n\u000b\u000c\r\u0085\u2028\u2029")


def _ws(ch: str) -> bool:
    return ch == "\t" or unicodedata.category(ch) == "Zs"


def trim(s: str) -> str:
    """`trimmingCharacters(in: .whitespaces)`: spaces and tabs, not newlines."""
    i, j = 0, len(s)
    while i < j and _ws(s[i]):
        i += 1
    while j > i and _ws(s[j - 1]):
        j -= 1
    return s[i:j]


def trim_nl(s: str) -> str:
    """`trimmingCharacters(in: .whitespacesAndNewlines)`."""
    i, j = 0, len(s)
    while i < j and (_ws(s[i]) or s[i] in _NEWLINES):
        i += 1
    while j > i and (_ws(s[j - 1]) or s[j - 1] in _NEWLINES):
        j -= 1
    return s[i:j]


# MARK: numbers

_INT = re.compile(r"[+-]?[0-9]+")
_DOUBLE = re.compile(r"[+-]?(?:[0-9]+\.?[0-9]*|\.[0-9]+)(?:[eE][+-]?[0-9]+)?|[+-]?(?:inf|infinity|nan)", re.IGNORECASE)
_HEX = re.compile(r"[+-]?0[xX](?:[0-9a-fA-F]+\.?[0-9a-fA-F]*|\.[0-9a-fA-F]+)(?:[pP][+-]?[0-9]+)?")


def swift_int(s: str) -> int | None:
    """`Int(s)`: ASCII digits with an optional sign, nothing else (no spaces); None when it does not fit in 64 bits."""
    if not _INT.fullmatch(s):
        return None
    v = int(s)
    return v if -(2**63) <= v < 2**63 else None


def swift_double(s: str) -> float | None:
    """`Double(s)`: decimal (1, 1.5, .5, 5., 1e3), inf / infinity / nan, or hex; no spaces."""
    if _DOUBLE.fullmatch(s):
        return float(s)
    if _HEX.fullmatch(s):
        neg = s.startswith("-")
        v = float.fromhex(s.lstrip("+-"))
        return -v if neg else v
    return None


def swift_round(x: float) -> float:
    """`x.rounded()`: half away from zero (Python's round() rounds half to even)."""
    if not math.isfinite(x):
        return x
    f = math.floor(abs(x))
    r = f + 1 if abs(x) - f >= 0.5 else f
    return math.copysign(r, x)


def plain(v: float) -> str:
    """NumberText.plain: 80 → "80", 83.2 → "83.2" (at most 6 decimals, no trailing zeros)."""
    if math.isfinite(v) and v == swift_round(v) and abs(v) < 1e15:
        return str(int(v))
    s = "%.6f" % v
    if "." in s:
        s = s.rstrip("0").rstrip(".")
    return s


def in_range(v: float | int | None, lo: float, hi: float) -> bool:
    return v is not None and lo <= v <= hi


# MARK: characters (Swift String.count counts what the user sees as one character)

def graphemes(s: str) -> list[str]:
    """User-visible characters, close to Swift's: combining marks, variation selectors, skin tones and ZWJ sequences
    stay with the character before them; a regional-indicator pair is one flag."""
    out: list[str] = []
    join = False
    for ch in s:
        cp = ord(ch)
        attach = out and (join or unicodedata.category(ch) in ("Mn", "Me", "Mc") or cp == 0x200D
                          or 0xFE00 <= cp <= 0xFE0F or 0x1F3FB <= cp <= 0x1F3FF or 0xE0020 <= cp <= 0xE007F
                          or (0x1F1E6 <= cp <= 0x1F1FF and len(out[-1]) == 1 and 0x1F1E6 <= ord(out[-1]) <= 0x1F1FF))
        if attach:
            out[-1] += ch
        else:
            out.append(ch)
        join = cp == 0x200D
    return out


def count(s: str) -> int:
    return len(graphemes(s))


def prefix(s: str, n: int) -> str:
    return "".join(graphemes(s)[:n])
