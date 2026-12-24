"""一念 data model: the same JSON as Packages/PRPMind/Sources/MindModel (Swift)."""
from __future__ import annotations

from prp_backend.health.model import Model

# Swift encodes Date as seconds since 2001-01-01 (a float); kept as that number so rows stay identical.
SWIFT_EPOCH = 978307200.0


class MindMood(Model):
    """A mood to choose from. Built-in ids: calm / bright / energy / low / quiet."""
    id: str
    symbol: str  # one emoji or character
    name: str  # 1–6 characters
    order: int
    hidden: bool
    builtIn: bool
    color: str | None = None  # an own mood's colour set; None = calm


class MindEntry(Model):
    """One record. `date` is the local day of `at` in `timeZone`."""
    id: str
    at: float  # seconds since 2001-01-01 (Swift Date)
    timeZone: str
    date: str
    moodId: str
    text: str | None = None

    @property
    def unix(self) -> float:
        return self.at + SWIFT_EPOCH
