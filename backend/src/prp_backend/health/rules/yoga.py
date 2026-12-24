"""Yoga: one YouTube video on the session, or none (YogaRules)."""
from __future__ import annotations

from prp_backend.health.model import CategoryType, Feel, SessionStatus, SessionVideo, TrainingSession, youtube_video_id
from prp_backend.health.rules.common import RuleError, count, swift_int, trim, trim_nl
from prp_backend.health.state import HealthChanges, HealthState

MAX_NOTE = 500
MAX_TITLE = 100
MINUTES = (1, 600)


def video(url: str, title: str, minutes: str) -> SessionVideo:
    """The video fields of the edit page → a video, or why not."""
    url = trim(url)
    if youtube_video_id(url) is None:
        raise RuleError("请填写 YouTube 链接（youtube.com / youtu.be）")
    title = trim(title)
    if not title or count(title) > MAX_TITLE:
        raise RuleError("请填写视频标题（最多 100 字）")
    m = swift_int(trim(minutes))
    if m is None or not MINUTES[0] <= m <= MINUTES[1]:
        raise RuleError("视频时长需为 1–600 分钟")
    return SessionVideo(url=url, title=title, durationMin=m)


def can_record(s: TrainingSession, today: str) -> bool:
    """The day has come; a yoga session can be recorded, or its record changed, from then on."""
    return s.type == CategoryType.yoga and s.date <= today


def record(session_id: str, completed: bool, feel: Feel | None, note: str, state: HealthState, today: str, now: str) -> HealthChanges:
    """「记录」 / 「改记录」: 完成 counts the video's length (no video: the planned length) as training time; 没做完 none.
    The first record's time stays when it is changed."""
    s = state.session(session_id)
    if s is None or s.type != CategoryType.yoga:
        raise RuleError("找不到这次瑜伽")
    if s.date > today:
        raise RuleError("还没到这一天，不能记录")
    note = trim_nl(note)
    if count(note) > MAX_NOTE:
        raise RuleError("备注最多 500 字")
    mins = s.video.durationMin if s.video else s.plannedMin
    s = s.model_copy(deep=True, update={
        "finishedAt": s.finishedAt if s.status == SessionStatus.done else now, "status": SessionStatus.done,
        "completed": completed, "feel": feel, "note": note or None,
        "activeSec": float(mins * 60) if completed and mins is not None else None})
    c = HealthChanges()
    c.sessions = [s]
    return c


def recent_videos(state: HealthState, excluding: str | None = None, limit: int = 10) -> list[SessionVideo]:
    """「用过的视频」: newest date first, one per YouTube video (as entered last); `excluding` is left out."""
    seen: set[str] = set()
    out: list[SessionVideo] = []
    ss = sorted((s for s in state.sessions if s.type == CategoryType.yoga and s.id != excluding and s.video is not None),
                key=lambda s: (s.date, s.order), reverse=True)
    for s in ss:
        key = youtube_video_id(s.video.url) or s.video.url
        if key in seen:
            continue
        seen.add(key)
        out.append(s.video)
        if len(out) == limit:
            break
    return out
