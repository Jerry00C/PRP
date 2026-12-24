"""TrainFormat: display copy for training (values stored in kg / seconds / km/h, converted only here)."""
from __future__ import annotations

import datetime as _dt
import math
import re
from dataclasses import dataclass

from prp_backend.health.model import (RunDisplayUnit, RunRecord, RunSegment, RunSetting, SetsRepsSetting, TimedSetting,
                                      WeightUnit)
from prp_backend.health.rules.common import plain, swift_round

POUNDS_PER_KG = 2.20462262185
KM_PER_MILE = 1.609344


def _qr(a: int, b: int) -> tuple[int, int]:
    """Swift `/` and `%` on Int: truncate toward zero."""
    q = int(a / b) if a * b >= 0 else -(abs(a) // abs(b))
    return q, a - q * b


def n(v: float) -> str:
    return plain(v)


def range_text(a: float, b: float | None) -> str:
    """「a」, or 「a–b」 when b differs."""
    return n(a) if b is None or b == a else f"{n(a)}–{n(b)}"


def rest(sec: float) -> str:
    """≥ 60 s → 「m:ss」, else 「Ns」."""
    s = int(swift_round(sec))
    if s >= 60:
        q, r = _qr(s, 60)
        return f"{q}:{r:02d}"
    return f"{s}s"


def hold(sec: float) -> str:
    s = int(swift_round(sec))
    if s < 60:
        return f"{s}s"
    q, r = _qr(s, 60)
    return f"{q} min" if r == 0 else f"{q}m {r}s"


def mmss(sec: float) -> str:
    q, r = _qr(int(swift_round(sec)), 60)
    return f"{q}:{r:02d}"


def incline(pct: float) -> str:
    """「2%」「2.5%」."""
    return f"{n(swift_round(pct * 10) / 10)}%"


def timer(sec: float) -> str:
    """「12:05」; 「1:02:05」 from an hour on."""
    s = max(0, math.floor(sec))
    return f"{s // 3600}:{s // 60 % 60:02d}:{s % 60:02d}" if s >= 3600 else f"{s // 60:02d}:{s % 60:02d}"


_ISO = re.compile(r"[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}(?:\.[0-9]+)?(?:Z|[+-][0-9]{2}:?[0-9]{2})")


def parse_iso(s: str) -> _dt.datetime | None:
    if not _ISO.fullmatch(s):
        return None
    try:
        return _dt.datetime.fromisoformat(s.replace("Z", "+00:00"))
    except ValueError:
        return None


@dataclass(frozen=True)
class TrainFormat:
    weightUnit: WeightUnit = WeightUnit.kg
    runUnit: RunDisplayUnit = RunDisplayUnit.kmh
    timeZone: str = "Asia/Tokyo"

    def display_weight(self, kg: float) -> float:
        v = kg * POUNDS_PER_KG if self.weightUnit == WeightUnit.lb else kg
        return swift_round(v * 100) / 100

    def weight(self, kg: float) -> str:
        """「32.5 kg」; 0 → 「Bodyweight」."""
        return f"{n(self.display_weight(kg))} {self.weightUnit.value}" if kg > 0 else "Bodyweight"

    def speed(self, kmh: float) -> str:
        """「11.5」 in the chosen unit, one decimal."""
        return "%.1f" % (kmh / KM_PER_MILE if self.runUnit == RunDisplayUnit.mph else kmh)

    @property
    def speed_label(self) -> str:
        return self.runUnit.value

    def speed_text(self, kmh: float) -> str:
        return f"{self.speed(kmh)} {self.speed_label}"

    def clock(self, iso: str | None) -> str:
        """「HH:MM」 in the user's time zone; 「--:--」 when missing."""
        from zoneinfo import ZoneInfo
        d = parse_iso(iso) if iso else None
        if d is None:
            return "--:--"
        return d.astimezone(ZoneInfo(self.timeZone)).strftime("%H:%M")

    def weight_text(self, s: SetsRepsSetting) -> str:
        if s.bodyweight:
            return "Bodyweight" + (f" + {self.weight(s.weightKg)}" if s.weightKg > 0 else "")
        return self.weight(s.weightKg) if s.weightKg > 0 else "重量待定"

    def setting(self, setting, superset_rounds: int | None = None) -> str:
        """「3 × 12–15 · 重量待定 · RIR 2–3 · 休息 1:30」「2 × 30s/侧」「3 段 · 30 min」."""
        if isinstance(setting, SetsRepsSetting):
            s = setting
            if superset_rounds is not None:
                s = s.model_copy(update={"sets": superset_rounds, "restSec": 0})
            t = f"{s.sets} × {range_text(float(s.reps), float(s.repsMax) if s.repsMax is not None else None)}"
            t += "/侧" if s.perSide else ""
            t += f" · {self.weight_text(s)}"
            if s.isPrTest:
                t += " · PR test"
            if s.rir is not None:
                t += f" · RIR {range_text(float(s.rirMin if s.rirMin is not None else s.rir), float(s.rir))}"
            if s.restSec > 0:
                t += f" · 休息 {rest(s.restSec)}"
            return t
        if isinstance(setting, TimedSetting):
            d = [x.seconds for x in setting.sets]
            first = d[0] if d else 0
            if all(x == first for x in d):
                body = hold(first) if first >= 60 and setting.secondsMin is None else \
                    (f"{n(setting.secondsMin)}–" if setting.secondsMin is not None else "") + f"{n(first)}s"
            else:
                body = " / ".join(f"{n(x)}s" for x in d)
            t = f"{len(d)} × {body}{'/侧' if setting.perSide else ''}"
            if setting.restSec is not None and setting.restSec > 0:
                t += f" · 休息 {rest(setting.restSec)}"
            return t
        assert isinstance(setting, RunSetting)
        lo = sum(g.minutes for g in setting.segments)
        hi = sum(g.minutesMax if g.minutesMax is not None else g.minutes for g in setting.segments)
        return f"{len(setting.segments)} 段 · {range_text(lo, hi)} min"

    def segment_target(self, s: RunSegment) -> str:
        """「11.5 km/h · 2%」; no speed → 「速度待定」."""
        p = [self.speed_text(s.speedKmh) if s.speedKmh is not None else "速度待定"]
        if s.inclinePct is not None:
            p.append(incline(s.inclinePct))
        return " · ".join(p)

    def segment(self, s: RunSegment) -> str:
        return f"{s.name} {range_text(s.minutes, s.minutesMax)}′ · {self.segment_target(s)}"

    def run_summary(self, r: RunRecord) -> str:
        """「30:12 · 5.2 km · ♥ 142」."""
        from prp_backend.health.rules.run import average_heart
        p = [timer(r.durationSec)]
        if r.distanceKm is not None:
            p.append(f"{n(r.distanceKm)} km")
        hr = average_heart(r.heartLog)
        if hr is not None:
            p.append(f"♥ {hr}")
        return " · ".join(p)


