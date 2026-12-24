"""Widget parity with the Swift App (tests/golden/rules_widget.json, from GoldenWidgetTests.swift): the Health part of
the home-screen widget — the day's training card, the day's diet and tomorrow. Swift's JSON leaves nil out."""
import pytest
from fastapi.encoders import jsonable_encoder

from golden_support import fmt, load
from prp_backend.health.rules import widget
from test_rules_golden_board import plain

STATE, CASES = load("rules_widget.json")


@pytest.mark.parametrize("i", range(len(CASES)), ids=lambda i: f"{i}-{CASES[i]['args']['today']}")
def test_matches_swift(i: int) -> None:
    c = CASES[i]
    a = c["args"]
    assert plain(jsonable_encoder(widget.health(STATE, a["today"], fmt(a)))) == c["result"]
