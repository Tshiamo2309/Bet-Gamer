#!/usr/bin/env python3
"""Read-only OpenFootball fixture collector for Bet Gamer.

This stage only downloads and validates source records. It does not write to
Supabase or create predictions. Records with missing kickoff times are held
out rather than assigned an invented time.
"""
from __future__ import annotations

import csv
import json
import os
import re
import sys
import urllib.request
from datetime import datetime, timezone
from pathlib import Path
from zoneinfo import ZoneInfo

SEASON = os.getenv("SEASON", "2026-27")
BASE = "https://raw.githubusercontent.com/openfootball/football.json/master"
OUT = Path("fixture_collection_artifacts")
SOURCE_NAME = "OpenFootball"
COMPETITIONS = {
    "en.1": {"name": "Premier League", "country": "England", "timezone": "Europe/London"},
    "en.2": {"name": "Championship", "country": "England", "timezone": "Europe/London"},
    "de.1": {"name": "Bundesliga", "country": "Germany", "timezone": "Europe/Berlin"},
    "es.1": {"name": "LaLiga", "title_contains": "Primera División", "country": "Spain", "timezone": "Europe/Madrid"},
    "fr.1": {"name": "Ligue 1", "country": "France", "timezone": "Europe/Paris"},
    "it.1": {"name": "Serie A", "country": "Italy", "timezone": "Europe/Rome"},
    "nl.1": {"name": "Eredivisie", "country": "Netherlands", "timezone": "Europe/Amsterdam"},
    "pt.1": {"name": "Liga Portugal", "title_contains": "Primeira Liga", "country": "Portugal", "timezone": "Europe/Lisbon"},
}

def fetch_json(code: str) -> dict:
    url = f"{BASE}/{SEASON}/{code}.json"
    request = urllib.request.Request(url, headers={"User-Agent": "Bet-Gamer-fixture-audit/1.0"})
    with urllib.request.urlopen(request, timeout=30) as response:
        payload = json.loads(response.read().decode("utf-8"))
    if not isinstance(payload.get("matches"), list):
        raise ValueError(f"{url}: missing matches array")
    return payload

def safe_key(code: str, match: dict) -> str:
    raw = "|".join((SEASON, code, match.get("date", ""), match.get("team1", ""), match.get("team2", "")))
    return "openfootball:" + re.sub(r"[^a-zA-Z0-9:._-]+", "-", raw).strip("-")

def main() -> int:
    OUT.mkdir(parents=True, exist_ok=True)
    now = datetime.now(timezone.utc)
    candidates = []
    report = {
        "source": SOURCE_NAME,
        "license": "CC0-1.0",
        "season": SEASON,
        "generated_at_utc": now.isoformat(),
        "mode": "read-only validation; no database writes",
        "timezone_note": "Source times are interpreted in the competition's local IANA timezone; verify this assumption before production import.",
        "competitions": {},
        "candidate_count": 0,
        "skipped_missing_time": 0,
        "skipped_invalid": 0,
        "skipped_not_future": 0,
        "errors": [],
    }

    seen = set()
    for code, meta in COMPETITIONS.items():
        try:
            payload = fetch_json(code)
            expected = meta.get("title_contains", meta["name"])
            if expected not in payload.get("name", ""):
                raise ValueError(f"Unexpected competition title: {payload.get('name')!r}")
            counts = {"source_matches": len(payload["matches"]), "future_candidates": 0,
                      "missing_time": 0, "invalid": 0, "not_future": 0}
            for match in payload["matches"]:
                try:
                    date_text = match.get("date")
                    home, away = match.get("team1"), match.get("team2")
                    if not date_text or not home or not away or home.strip() == away.strip():
                        raise ValueError("missing date/team or identical teams")
                    key = safe_key(code, match)
                    if key in seen:
                        raise ValueError("duplicate source match key")
                    seen.add(key)
                    time_text = match.get("time")
                    if not time_text:
                        counts["missing_time"] += 1
                        report["skipped_missing_time"] += 1
                        continue
                    local_dt = datetime.strptime(f"{date_text} {time_text}", "%Y-%m-%d %H:%M").replace(
                        tzinfo=ZoneInfo(meta["timezone"])
                    )
                    kickoff_utc = local_dt.astimezone(timezone.utc)
                    if kickoff_utc <= now:
                        counts["not_future"] += 1
                        report["skipped_not_future"] += 1
                        continue
                    score = match.get("score") or {}
                    if score.get("ft") is not None:
                        # A future-dated record already carrying a full-time result is suspicious.
                        counts["invalid"] += 1
                        report["skipped_invalid"] += 1
                        continue
                    candidates.append({
                        "source": SOURCE_NAME,
                        "source_url": f"{BASE}/{SEASON}/{code}.json",
                        "source_competition_code": code,
                        "competition": meta["name"],
                        "country": meta["country"],
                        "season": SEASON,
                        "source_match_key": key,
                        "round": match.get("round"),
                        "home_team": home.strip(),
                        "away_team": away.strip(),
                        "source_local_kickoff": local_dt.isoformat(),
                        "timezone": meta["timezone"],
                        "kickoff_at_utc": kickoff_utc.isoformat(),
                    })
                    counts["future_candidates"] += 1
                except Exception:
                    counts["invalid"] += 1
                    report["skipped_invalid"] += 1
            report["competitions"][code] = counts
        except Exception as exc:
            report["errors"].append({"competition_code": code, "error": str(exc)})

    candidates.sort(key=lambda row: row["kickoff_at_utc"])
    report["candidate_count"] = len(candidates)
    (OUT / "source_report.json").write_text(json.dumps(report, indent=2), encoding="utf-8")
    (OUT / "fixture_candidates.json").write_text(json.dumps(candidates, indent=2), encoding="utf-8")
    if candidates:
        with (OUT / "fixture_candidates.csv").open("w", newline="", encoding="utf-8") as handle:
            writer = csv.DictWriter(handle, fieldnames=list(candidates[0]))
            writer.writeheader()
            writer.writerows(candidates)
    else:
        (OUT / "fixture_candidates.csv").write_text("", encoding="utf-8")

    print(json.dumps(report, indent=2))
    return 1 if report["errors"] else 0

if __name__ == "__main__":
    sys.exit(main())
