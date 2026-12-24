#!/usr/bin/env python3
"""Read-only smoke test for FootballOddsAPI's public demo feed.

Only aggregate coverage counts are reported. Raw odds, fixture names and feed
prices are never written to disk, logs, GitHub artifacts or Supabase.
"""
from __future__ import annotations

import gzip
import json
import os
import sys
import urllib.error
import urllib.request
from collections import Counter

URL = "https://footballoddsapi.com/v1/odds"
HEADERS = {"X-Api-Key": "demo", "Accept": "application/json", "Accept-Encoding": "gzip"}
LINES = (0.5, 1.5, 2.5, 3.5, 4.5)


def main() -> int:
    request = urllib.request.Request(URL, headers=HEADERS)
    try:
        with urllib.request.urlopen(request, timeout=25) as response:
            payload = response.read()
            if response.status != 200:
                raise RuntimeError(f"Unexpected HTTP status: {response.status}")
            if response.headers.get("Content-Encoding", "").lower() == "gzip":
                payload = gzip.decompress(payload)
    except urllib.error.HTTPError as exc:
        raise RuntimeError(f"Provider returned HTTP {exc.code}") from exc
    except urllib.error.URLError as exc:
        raise RuntimeError(f"Could not reach provider: {exc.reason}") from exc

    data = json.loads(payload.decode("utf-8"))
    fixtures = data.get("fixtures")
    if not isinstance(fixtures, list):
        raise RuntimeError("Provider response did not contain a fixtures array.")

    prematch = 0
    live = 0
    feeds = set()
    fixtures_1x2 = set()
    line_fixtures = {line: set() for line in LINES}
    btts_fixtures = set()

    for fixture in fixtures:
        if not isinstance(fixture, dict):
            continue
        fixture_id = fixture.get("fixture_id")
        if fixture_id is None:
            continue
        if fixture.get("status") == "prematch":
            prematch += 1
        elif fixture.get("status") == "live":
            live += 1
        odds_by_feed = fixture.get("odds") or {}
        if not isinstance(odds_by_feed, dict):
            continue
        for feed, markets in odds_by_feed.items():
            if not isinstance(markets, dict):
                continue
            feeds.add(str(feed))
            one_x_two = markets.get("1x2")
            if isinstance(one_x_two, list) and len(one_x_two) == 3 and all(v is not None for v in one_x_two):
                fixtures_1x2.add(fixture_id)
            ou = markets.get("ou") or {}
            lines = ou.get("lines") if isinstance(ou, dict) else None
            if isinstance(lines, list):
                for line in lines:
                    try:
                        numeric_line = float(line)
                    except (TypeError, ValueError):
                        continue
                    if numeric_line in line_fixtures:
                        line_fixtures[numeric_line].add(fixture_id)
            # BTTS is counted only if explicitly exposed by the provider.
            if any(key.lower() in {"btts", "both_teams_to_score"} for key in markets):
                btts_fixtures.add(fixture_id)

    if not fixtures:
        raise RuntimeError("Provider returned zero fixtures; connection check is inconclusive.")

    summary = {
        "provider": "FootballOddsAPI",
        "feed": "demo",
        "delay_minutes": 15,
        "response_fixture_count": len(fixtures),
        "prematch_fixture_count": prematch,
        "live_fixture_count": live,
        "feed_count": len(feeds),
        "fixtures_with_complete_1x2": len(fixtures_1x2),
        "over_under_fixture_coverage": {
            str(line): len(line_fixtures[line]) for line in LINES
        },
        "fixtures_with_explicit_btts_market": len(btts_fixtures),
        "raw_odds_saved": False,
        "database_writes": 0,
    }
    print(json.dumps(summary, indent=2))

    step_summary = os.environ.get("GITHUB_STEP_SUMMARY")
    if step_summary:
        with open(step_summary, "a", encoding="utf-8") as out:
            out.write("## FootballOddsAPI demo feed check\n\n")
            out.write(f"- Fixtures returned: **{len(fixtures)}**\n")
            out.write(f"- Prematch / live: **{prematch} / {live}**\n")
            out.write(f"- Odds feeds: **{len(feeds)}**\n")
            out.write(f"- Fixtures with complete 1X2: **{len(fixtures_1x2)}**\n")
            out.write("- Over/Under coverage by line (fixture count):\n")
            for line in LINES:
                out.write(f"  - {line}: **{len(line_fixtures[line])}**\n")
            out.write(f"- Fixtures with explicit BTTS market: **{len(btts_fixtures)}**\n\n")
            out.write("> Coverage counts only. No odds, fixture names or provider data were stored. No database writes.\n")
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except Exception as exc:
        print(f"Feed check failed: {exc}", file=sys.stderr)
        raise SystemExit(1)
