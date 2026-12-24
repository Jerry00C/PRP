"""一念 rules, ported from Packages/PRPMind/Sources/MindDomain/MindRules.swift. Times are Swift Dates (seconds since
2001-01-01), as stored. Parity with Swift is checked in tests/test_rules_golden_mind.py."""
import datetime as _dt
from dataclasses import dataclass, field
from typing import Callable
from zoneinfo import ZoneInfo, ZoneInfoNotFoundError

from prp_backend.health.rules.common import count, swift_int, trim_nl
from prp_backend.mind.model import SWIFT_EPOCH, MindEntry, MindMood
from prp_backend.mind.state import MindChanges, MindState

MAX_TEXT = 2000
MAX_MOODS = 20
MAX_NAME = 6
FALLBACK_TZ = "Asia/Tokyo"  # the App falls back to the device's time zone; the backend has none


class MindError(Exception):
    def __init__(self, message: str):
        super().__init__(message)
        self.message = message


@dataclass
class EntryDraft:
    """The 「添加心情」/ edit sheet as typed."""
    id: str | None  # None = new
    moodId: str | None
    text: str
    at: float
    timeZone: str


@dataclass
class MoodDraft:
    """「新心情」/ 编辑 dialog."""
    symbol: str
    name: str
    color: str = "mist"
    id: str | None = None


@dataclass(frozen=True)
class MindPalette:
    id: str
    name: str


@dataclass
class TileRow:
    """A row of the Home 一念 card: 「☁ 低落 · 今 21:40」."""
    id: str
    symbol: str
    name: str
    when: str


@dataclass
class EntryRow:
    id: str
    time: str
    symbol: str
    name: str
    text: str | None


@dataclass
class DayGroup:
    """A day on the 一念 page: 「今天 · 11/29 周日」."""
    date: str
    title: str
    rows: list[EntryRow] = field(default_factory=list)


@dataclass
class LegacyMood:
    """One day of the old Home mood (mood_entries), for the one-time upgrade."""
    date: str
    mood: str
    updatedAt: float
    timeZone: str


def _mood(id: str, symbol: str, name: str, order: int) -> MindMood:
    return MindMood(id=id, symbol=symbol, name=name, order=order, hidden=False, builtIn=True)


BUILT_INS = [_mood("calm", "◡", "平静", 0), _mood("bright", "☼", "开心", 1), _mood("energy", "ϟ", "活力", 2),
             _mood("low", "☁", "低落", 3), _mood("quiet", "☾", "安静", 4)]

PALETTES = [MindPalette(i, n) for i, n in [
    ("calm", "鼠尾草"), ("bright", "麦穗"), ("energy", "陶土"), ("low", "雾蓝"), ("quiet", "薰衣草"),
    ("mist", "雾青"), ("moss", "苔绿"), ("pine", "松针"), ("mint", "薄荷"), ("sky", "天青"),
    ("sea", "深海"), ("indigo", "靛蓝"), ("plum", "李子"), ("rose", "玫瑰"), ("coral", "珊瑚"),
    ("apricot", "杏子"), ("mustard", "芥末"), ("tea", "茶褐"), ("sand", "沙丘"), ("graphite", "石墨")]]
_PALETTE_IDS = {p.id for p in PALETTES}


# MARK: dates (MindDate): local days and clock times, in a record's own time zone

def _zone(tz: str) -> ZoneInfo:
    try:
        return ZoneInfo(tz)
    except (ZoneInfoNotFoundError, ValueError):
        return ZoneInfo(FALLBACK_TZ)


def _local(at: float, tz: str) -> _dt.datetime:
    return _dt.datetime.fromtimestamp(at + SWIFT_EPOCH, _zone(tz))


def day(at: float, tz: str) -> str:
    """「2026-11-29」."""
    d = _local(at, tz)
    return f"{d.year:04d}-{d.month:02d}-{d.day:02d}"


def clock(at: float, tz: str) -> str:
    """「21:40」."""
    d = _local(at, tz)
    return f"{d.hour:02d}:{d.minute:02d}"


def _parts(s: str) -> list[int]:
    return [n for n in (swift_int(p) for p in s.split("-") if p) if n is not None]


def _date(s: str) -> _dt.date | None:
    """Lenient like Calendar.date(from:): month 13 or day 32 roll over."""
    p = _parts(s)
    if len(p) != 3:
        return None
    try:
        y, m = divmod(p[0] * 12 + p[1] - 1, 12)
        return _dt.date(y, m + 1, 1) + _dt.timedelta(days=p[2] - 1)
    except (ValueError, OverflowError):
        return None


def adding(days: int, s: str) -> str:
    """「2026-11-28」 from 「2026-11-29」 and -1."""
    d = _date(s)
    if d is None:
        return s
    try:
        n = d + _dt.timedelta(days=days)
    except OverflowError:
        return s
    return f"{n.year:04d}-{n.month:02d}-{n.day:02d}"


def short(s: str) -> str:
    """「11/29」."""
    p = _parts(s)
    return f"{p[1]}/{p[2]}" if len(p) == 3 else s


def weekday(s: str) -> str:
    """「周日」."""
    d = _date(s)
    return "" if d is None else ["周一", "周二", "周三", "周四", "周五", "周六", "周日"][d.weekday()]


# MARK: moods shown and their colours

def visible_moods(s: MindState) -> list[MindMood]:
    """Home row and every picker: the moods not hidden, in order."""
    return [m for m in s.moods if not m.hidden]


def theme_id(mood_id: str | None, state: MindState) -> str:
    """The colour set of a mood: a built-in mood's own, an own mood's pick; none / unknown → calm."""
    m = state.mood(mood_id) if mood_id is not None else None
    if m is None:
        return "calm"
    if m.builtIn:
        return m.id
    return m.color if m.color in _PALETTE_IDS else "calm"


def seed() -> MindChanges:
    return MindChanges(moods=list(BUILT_INS))


# MARK: records

def record(mood_id: str, at: float, tz: str, state: MindState, new_id: Callable[[], str]) -> MindChanges:
    """Home: a tap on a mood records it now."""
    if state.mood(mood_id) is None:
        raise MindError("找不到这个心情")
    return MindChanges(entries=[MindEntry(id=new_id(), at=at, timeZone=tz, date=day(at, tz), moodId=mood_id, text=None)])


def new_draft(now: float, tz: str) -> EntryDraft:
    """「添加心情」: no mood chosen, now."""
    return EntryDraft(None, None, "", now, tz)


def draft(entry_id: str, state: MindState) -> EntryDraft | None:
    e = state.entry(entry_id)
    return EntryDraft(e.id, e.moodId, e.text or "", e.at, e.timeZone) if e else None


def save(d: EntryDraft, state: MindState, now: float, new_id: Callable[[], str]) -> tuple[MindChanges, str]:
    """Saves a new or changed record: a mood, 0–2000 characters, not later than now."""
    if d.id is not None and state.entry(d.id) is None:
        raise MindError("这条已经删掉了")
    if d.moodId is None:
        raise MindError("先选一个心情")
    if state.mood(d.moodId) is None:
        raise MindError("找不到这个心情")
    text = trim_nl(d.text)
    if count(text) > MAX_TEXT:
        raise MindError("最多 2000 字")
    if d.at > now + 59:
        raise MindError("时间不能晚于现在")
    id = d.id if d.id is not None else new_id()
    e = MindEntry(id=id, at=d.at, timeZone=d.timeZone, date=day(d.at, d.timeZone), moodId=d.moodId, text=text or None)
    return MindChanges(entries=[e]), id


def delete(id: str) -> MindChanges:
    return MindChanges(deleteEntryIds={id})


# MARK: what Home and the 一念 page show

def today_mood(state: MindState, today: str) -> str | None:
    """Home highlight: the mood of today's latest record (by time)."""
    return next((e.moodId for e in state.entries if e.date == today), None)


def recent(state: MindState, today: str, n: int = 3) -> list[TileRow]:
    """Home 一念 card: the newest records — 「今 21:40」「昨 16:20」「11/25」「2025/12/31」."""
    yesterday = adding(-1, today)
    out = []
    for e in state.entries[:max(n, 0)]:
        m = state.mood(e.moodId)
        if e.date == today:
            when = "今 " + clock(e.at, e.timeZone)
        elif e.date == yesterday:
            when = "昨 " + clock(e.at, e.timeZone)
        elif e.date[:4] == today[:4]:
            when = short(e.date)
        else:
            when = e.date.replace("-0", "/").replace("-", "/")
        out.append(TileRow(e.id, m.symbol if m else "?", m.name if m else "?", when))
    return out


def days(state: MindState, today: str, limit: int | None = None) -> list[DayGroup]:
    """The 一念 page: days newest first (at most `limit`), each newest first."""
    yesterday = adding(-1, today)
    out: list[DayGroup] = []
    for e in state.entries:
        if not out or out[-1].date != e.date:
            if limit is not None and len(out) == limit:
                break
            head = short(e.date) if e.date[:4] == today[:4] else e.date
            wd = weekday(e.date)
            title = (f"今天 · {head} {wd}" if e.date == today else f"昨天 · {head} {wd}" if e.date == yesterday else f"{head} {wd}")
            out.append(DayGroup(e.date, title))
        m = state.mood(e.moodId)
        out[-1].rows.append(EntryRow(e.id, clock(e.at, e.timeZone), m.symbol if m else "?", m.name if m else "?", e.text))
    return out


# MARK: moods

def save_mood(d: MoodDraft, state: MindState, new_id: Callable[[], str]) -> MindChanges:
    """「新心情」/ 编辑: one emoji or character, a name of 1–6 characters not used by another mood; at most 20 moods."""
    old = state.mood(d.id) if d.id is not None else None
    if d.id is not None:
        if old is None:
            raise MindError("找不到这个心情")
        if old.builtIn:
            raise MindError("自带的心情不能改，只能隐藏")
    elif len(state.moods) >= MAX_MOODS:
        raise MindError("最多 20 个心情")
    symbol = trim_nl(d.symbol)
    if count(symbol) != 1:
        raise MindError("符号填一个 emoji 或字符")
    name = trim_nl(d.name)
    if not 1 <= count(name) <= MAX_NAME:
        raise MindError("名字 1–6 个字")
    if any(m.id != d.id and m.name == name for m in state.moods):
        raise MindError(f"已经有「{name}」了")
    if d.color not in _PALETTE_IDS:
        raise MindError("选一个配色")
    base = old or MindMood(id=new_id(), symbol=symbol, name=name, order=max((m.order for m in state.moods), default=-1) + 1,
                           hidden=False, builtIn=False)
    return MindChanges(moods=[base.model_copy(update={"symbol": symbol, "name": name, "color": d.color})])


def set_hidden(id: str, hidden: bool, state: MindState) -> MindChanges:
    """The switch on 「心情 ⚙」: hidden moods leave Home and the pickers; old records still show them."""
    m = state.mood(id)
    if m is None:
        raise MindError("找不到这个心情")
    if hidden and not m.hidden and len(visible_moods(state)) <= 1:
        raise MindError("至少留一个心情")
    return MindChanges(moods=[m.model_copy(update={"hidden": hidden})])


def delete_mood(id: str, state: MindState) -> MindChanges:
    """Only the user's own moods, and only when no record uses them."""
    m = state.mood(id)
    if m is None:
        raise MindError("找不到这个心情")
    if m.builtIn:
        raise MindError("自带的心情不能删，只能隐藏")
    used = sum(1 for e in state.entries if e.moodId == id)
    if used > 0:
        raise MindError(f"有 {used} 条记录用了它，只能隐藏")
    if not m.hidden and len(visible_moods(state)) <= 1:
        raise MindError("至少留一个心情")
    return MindChanges(deleteMoodIds={id})


def reorder(ids: list[str], state: MindState) -> MindChanges:
    """Drag ≡: the new order of all moods."""
    if len(ids) != len(state.moods) or set(ids) != {m.id for m in state.moods}:
        raise MindError("顺序不对，请重试")
    return MindChanges(moods=[state.mood(id).model_copy(update={"order": i}) for i, id in enumerate(ids)])


# MARK: upgrade

def legacy(rows: list[LegacyMood]) -> MindChanges:
    """Old Home moods (one a day) → one record that day, no line. Ids are fixed, so running it again changes nothing."""
    ids = {m.id for m in BUILT_INS}
    return MindChanges(entries=[MindEntry(id=f"legacy_{r.date}", at=r.updatedAt, timeZone=r.timeZone, date=r.date, moodId=r.mood,
                                          text=None) for r in rows if r.mood in ids])
