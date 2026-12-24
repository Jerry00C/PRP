"""MindState / MindChanges: Packages/PRPMind/Sources/MindModel/Mind.swift."""
from __future__ import annotations

from dataclasses import dataclass, field

from prp_backend.mind.model import MindEntry, MindMood


@dataclass
class MindState:
    moods: list[MindMood] = field(default_factory=list)
    entries: list[MindEntry] = field(default_factory=list)  # newest first

    def mood(self, id: str) -> MindMood | None:
        return next((m for m in self.moods if m.id == id), None)

    def entry(self, id: str) -> MindEntry | None:
        return next((e for e in self.entries if e.id == id), None)

    def normalized(self) -> "MindState":
        """Moods by order; entries newest first (same time: larger id first)."""
        return MindState(moods=sorted(self.moods, key=lambda m: (m.order, m.id)),
                         entries=sorted(self.entries, key=lambda e: (e.at, e.id), reverse=True))

    def applying(self, c: "MindChanges") -> "MindState":
        moods = [m for m in self.moods if m.id not in c.deleteMoodIds]
        for m in c.moods:
            i = next((j for j, x in enumerate(moods) if x.id == m.id), None)
            moods.append(m) if i is None else moods.__setitem__(i, m)
        entries = [e for e in self.entries if e.id not in c.deleteEntryIds]
        for e in c.entries:
            i = next((j for j, x in enumerate(entries) if x.id == e.id), None)
            entries.append(e) if i is None else entries.__setitem__(i, e)
        return MindState(moods=moods, entries=entries).normalized()


@dataclass
class MindChanges:
    moods: list[MindMood] = field(default_factory=list)
    deleteMoodIds: set[str] = field(default_factory=set)
    entries: list[MindEntry] = field(default_factory=list)
    deleteEntryIds: set[str] = field(default_factory=set)

    @property
    def is_empty(self) -> bool:
        return not (self.moods or self.deleteMoodIds or self.entries or self.deleteEntryIds)
