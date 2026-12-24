"""HealthDate: local calendar dates as `YYYY-MM-DD` strings; weeks run Monday–Sunday."""
from __future__ import annotations

import datetime as _dt
import re
from dataclasses import dataclass

_DATE = re.compile(r"[0-9]{4}-[0-9]{2}-[0-9]{2}")


def _parse(s: str) -> _dt.date | None:
    """Like Swift's: three numbers, and month / day out of range roll over (2026-13-01 → 2027-01-01)."""
    p = s.split("-")
    if len(p) != 3 or not all(re.fullmatch(r"[+-]?[0-9]+", x) for x in p):
        return None
    y, m, d = (int(x) for x in p)
    y2, m2 = divmod(y * 12 + (m - 1), 12)
    try:
        return _dt.date(y2, m2 + 1, 1) + _dt.timedelta(days=d - 1)
    except (ValueError, OverflowError):
        return None


def is_valid(s: str) -> bool:
    if not _DATE.fullmatch(s):
        return False
    d = _parse(s)
    return d is not None and d.isoformat() == s


def adding(days: int, s: str) -> str:
    d = _parse(s)
    if d is None:
        return s
    try:
        return (d + _dt.timedelta(days=days)).isoformat()
    except OverflowError:
        return s


def weekday(s: str) -> int:
    """1 = Monday … 7 = Sunday."""
    d = _parse(s)
    return d.isoweekday() if d else 1


def monday(s: str) -> str:
    return adding(1 - weekday(s), s)


def next_monday(s: str) -> str:
    return adding(7, monday(s))


def short(d: str) -> str:
    """「11/25」."""
    return d[-5:].replace("-", "/")


def today(tz: str = "Asia/Tokyo", now: _dt.datetime | None = None) -> str:
    from zoneinfo import ZoneInfo
    return (now or _dt.datetime.now(_dt.timezone.utc)).astimezone(ZoneInfo(tz)).date().isoformat()


@dataclass(frozen=True)
class DateRange:
    """Inclusive; None = open."""
    start: str | None = None
    end: str | None = None

    def contains(self, d: str) -> bool:
        return (self.start is None or d >= self.start) and (self.end is None or d <= self.end)
