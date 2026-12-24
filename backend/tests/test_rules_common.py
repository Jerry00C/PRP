"""The helpers that make Python read input the way Swift does."""
import math

import pytest

from prp_backend.health.rules import dates
from prp_backend.health.rules.common import count, plain, prefix, swift_double, swift_int, swift_round, trim, trim_nl


@pytest.mark.parametrize("s,v", [("5", 5), ("+5", 5), ("-0", 0), ("007", 7), (" 5", None), ("5 ", None), ("", None), ("+", None),
                                 ("1_000", None), ("٥", None), ("1.0", None), ("9223372036854775808", None)])
def test_swift_int(s, v):
    assert swift_int(s) == v


@pytest.mark.parametrize("s,v", [("1.5", 1.5), (".5", 0.5), ("5.", 5.0), ("1e3", 1000.0), ("+2", 2.0), ("0x10", 16.0),
                                 (" 1", None), ("1 ", None), ("1_0", None), ("١", None), ("", None), (".", None), ("1,5", None)])
def test_swift_double(s, v):
    assert swift_double(s) == v


def test_swift_double_inf_nan():
    assert swift_double("inf") == math.inf and swift_double("-Infinity") == -math.inf and math.isnan(swift_double("nan"))


@pytest.mark.parametrize("x,r", [(0.5, 1), (1.5, 2), (2.5, 3), (-0.5, -1), (-2.5, -3), (2.4999, 2), (0.49999999999999994, 0)])
def test_round_half_away_from_zero(x, r):
    assert swift_round(x) == r


@pytest.mark.parametrize("v,s", [(80, "80"), (83.2, "83.2"), (282.5, "282.5"), (0.1 + 0.2, "0.3"), (-0.0, "0"), (1e15, "1000000000000000.000000".rstrip("0").rstrip("."))])
def test_plain(v, s):
    assert plain(v) == s


def test_trim_keeps_newlines_but_trim_nl_does_not():
    assert trim("\u3000 a \t") == "a" and trim("\na\n") == "\na\n" and trim_nl("\n a \r\n") == "a"


def test_characters_count_like_swift():
    assert count("字字") == 2 and count("👍🏽") == 1 and count("👨‍👩‍👧") == 1 and count("🇯🇵") == 1 and count("é") == 1
    assert prefix("a👍🏽b", 2) == "a👍🏽"


def test_dates():
    assert dates.is_valid("2026-02-28") and not dates.is_valid("2026-02-30") and not dates.is_valid("2026-2-28")
    assert dates.adding(1, "2026-12-31") == "2027-01-01" and dates.weekday("2026-11-23") == 1
    assert dates.monday("2026-11-29") == "2026-11-23" and dates.next_monday("2026-11-23") == "2026-11-30"
    assert dates.short("2026-11-25") == "11/25"
