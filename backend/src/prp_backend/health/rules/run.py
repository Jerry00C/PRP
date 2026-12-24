"""Treadmill input boxes (RunRules): speed, incline, heart rate, distance, clock."""
from __future__ import annotations

from dataclasses import dataclass

from prp_backend.health.model import HeartEntry, RunDisplayUnit
from prp_backend.health.rules.common import swift_double, swift_int, swift_round, trim
from prp_backend.health.rules.fmt import KM_PER_MILE

SPEED_KMH = (1.0, 25.0)
INCLINE = (0.0, 15.0)
BPM = (30, 250)
DISTANCE_KM = (0.01, 100.0)


@dataclass(frozen=True)
class FieldParse:
    """A typed number box: empty, a value, or not valid."""
    kind: str  # "empty" | "value" | "invalid"
    value: float | None = None


EMPTY = FieldParse("empty")
INVALID = FieldParse("invalid")


def _value(v: float) -> FieldParse:
    return FieldParse("value", v)


def number(text: str) -> float | None:
    return swift_double(trim(text).replace("，", ".").replace(",", "."))


def parse_speed(text: str, unit: RunDisplayUnit) -> FieldParse:
    """Speed in the display unit → km/h (two decimals); 1–25 km/h."""
    t = trim(text).replace("km/h", "").replace("mph", "")
    if not trim(t):
        return EMPTY
    v = number(t)
    if v is None:
        return INVALID
    kmh = swift_round((v * KM_PER_MILE if unit == RunDisplayUnit.mph else v) * 100) / 100
    return _value(kmh) if SPEED_KMH[0] <= kmh <= SPEED_KMH[1] else INVALID


def parse_incline(text: str) -> FieldParse:
    t = text.replace("%", "").replace("％", "")
    if not trim(t):
        return EMPTY
    v = number(t)
    return _value(v) if v is not None and INCLINE[0] <= v <= INCLINE[1] else INVALID


def parse_bpm(text: str) -> FieldParse:
    t = trim(text)
    if not t:
        return EMPTY
    v = swift_int(t)
    return _value(float(v)) if v is not None and BPM[0] <= v <= BPM[1] else INVALID


def parse_distance(text: str) -> FieldParse:
    t = text.replace("km", "")
    if not trim(t):
        return EMPTY
    v = number(t)
    if v is None or not DISTANCE_KM[0] <= v <= DISTANCE_KM[1]:
        return INVALID
    return _value(swift_round(v * 100) / 100)


def average_heart(log: list[HeartEntry]) -> int | None:
    return int(swift_round(sum(e.bpm for e in log) / len(log))) if log else None


def max_heart(log: list[HeartEntry]) -> int | None:
    return max((e.bpm for e in log), default=None)


def parse_clock(text: str) -> FieldParse:
    """「30:12」 (mm:ss) or 「1:02:05」 → seconds; up to 10 hours."""
    t = trim(text).replace("：", ":")
    if not t:
        return EMPTY
    p = t.split(":")
    v = [swift_int(x) for x in p]
    if not (2 <= len(p) <= 3 and all(x and x.isascii() for x in p) and None not in v
            and all(len(x) == 2 for x in p[1:]) and all(x >= 0 for x in v) and all(x < 60 for x in v[1:])):
        return INVALID
    sec = 0
    for x in v:
        sec = sec * 60 + x
    return _value(float(sec)) if sec <= 36000 else INVALID


def parse_countdown(text: str) -> float | None:
    """The countdown typed as digits (「400」 = 4:00) or 「m:ss」; 0:01–99:59."""
    from prp_backend.health.rules.common import count
    t = trim(text).replace("：", ":")
    if ":" in t:
        p = t.split(":")
        if len(p) != 2:
            return None
        a, b = swift_int(p[0]), swift_int(p[1])
        if a is None or b is None or count(p[1]) != 2:
            return None
        m, s = a, b
    else:
        v = swift_int(t) if t and count(t) <= 4 else None
        if v is None:
            return None
        m, s = int(v / 100), v - int(v / 100) * 100          # Swift / and % truncate
    if not (0 <= m <= 99 and 0 <= s <= 59 and m * 60 + s > 0):
        return None
    return float(m * 60 + s)


def default_ranges(at: list[float], duration_sec: float) -> list[tuple[int, int]]:
    """From each entry's minute to the next entry's (the last one to the end)."""
    import math
    starts = [int(swift_round(a / 60)) for a in at]
    end = int(math.ceil(duration_sec / 60))
    return [(f, starts[i + 1] if i + 1 < len(starts) else end) for i, f in enumerate(starts)]


def check_ranges(r: list[tuple[int, int]], duration_sec: float) -> str | None:
    """Each range within 0…end (minutes) with from < to; one kind's ranges may not overlap (gaps are fine)."""
    import math
    end = int(math.ceil(duration_sec / 60))
    if any(a < 0 or b > end or a >= b for a, b in r):
        return f"每段要 0–{end} 分钟，开始早于结束"
    s = sorted(r, key=lambda x: x[0])
    if any(s[i][0] < s[i - 1][1] for i in range(1, len(s))):
        return "时间段不能重叠"
    return None


def apply_ranges(rec, speed: list[tuple[int, int]], heart: list[tuple[int, int]]):
    """The ranges into the record (seconds, the end at most the run's time)."""
    def sec(m: int) -> float:
        return min(float(m * 60), rec.durationSec)
    sl = [e.model_copy(update={"fromSec": sec(speed[i][0]), "toSec": sec(speed[i][1])}) if i < len(speed) else e
          for i, e in enumerate(rec.speedLog)]
    hl = [e.model_copy(update={"fromSec": sec(heart[i][0]), "toSec": sec(heart[i][1])}) if i < len(heart) else e
          for i, e in enumerate(rec.heartLog)]
    return rec.model_copy(update={"speedLog": sl, "heartLog": hl})
