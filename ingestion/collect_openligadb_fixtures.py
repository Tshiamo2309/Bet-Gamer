#!/usr/bin/env python3
"""Read-only OpenLigaDB fixture coverage probe for Bet Gamer.

Fetches the 2026/27 German Bundesliga and 2. Bundesliga season fixtures.
Writes review artifacts only; never writes to Supabase.
OpenLigaDB data is ODbL 1.0; attribution and share-alike obligations apply
if the database is redistributed. API use must follow provider fair-use terms.
"""
from __future__ import annotations
import csv, json, os
from datetime import datetime, timezone
from pathlib import Path
from urllib.request import Request, urlopen

BASE = "https://api.openligadb.de"
SEASON = int(os.getenv("SEASON", "2026"))
LEAGUES = [
    {"shortcut": "bl1", "country": "Germany", "competition": "Bundesliga"},
    {"shortcut": "bl2", "country": "Germany", "competition": "2 Bundesliga"},
]
OUT = Path("openligadb_artifacts")
OUT.mkdir(exist_ok=True)

def get_json(url: str):
    req = Request(url, headers={"User-Agent": "BetGamer/1.0 (personal non-commercial fixture verification)", "Accept": "application/json"})
    with urlopen(req, timeout=30) as response:
        return json.loads(response.read().decode("utf-8"))

now = datetime.now(timezone.utc)
report = {
    "source": "OpenLigaDB",
    "license": "Open Database License (ODbL) 1.0",
    "attribution": "Data from OpenLigaDB (www.openligadb.de), licensed under ODbL 1.0",
    "season_start_year": SEASON,
    "generated_at": now.isoformat(),
    "mode": "read-only coverage probe; no database writes",
    "fair_use": "Single season request per league; cache artifacts; no frequent polling.",
    "leagues": [],
    "candidate_count": 0,
    "errors": [],
}
rows = []
for league in LEAGUES:
    url = f"{BASE}/getmatchdata/{league['shortcut']}/{SEASON}"
    try:
        matches = get_json(url)
        if not isinstance(matches, list):
            raise ValueError(f"Unexpected response type: {type(matches).__name__}")
        usable = 0
        future = 0
        missing_time = 0
        missing_team = 0
        for match in matches:
            if not isinstance(match, dict):
                continue
            dt = match.get("matchDateTimeUTC") or match.get("matchDateTime")
            home = (match.get("team1") or {}).get("teamName")
            away = (match.get("team2") or {}).get("teamName")
            if not dt:
                missing_time += 1
                continue
            if not home or not away:
                missing_team += 1
                continue
            try:
                kickoff = datetime.fromisoformat(dt.replace("Z", "+00:00"))
                if kickoff.tzinfo is None:
                    tzid = match.get("timeZoneID")
                    if not tzid:
                        missing_time += 1
                        continue
                    from zoneinfo import ZoneInfo
                    kickoff = kickoff.replace(tzinfo=ZoneInfo(tzid)).astimezone(timezone.utc)
                else:
                    kickoff = kickoff.astimezone(timezone.utc)
            except Exception:
                missing_time += 1
                continue
            usable += 1
            if kickoff > now and not match.get("matchIsFinished", False):
                future += 1
                rows.append({
                    "source": "OpenLigaDB",
                    "source_match_key": str(match.get("matchID")),
                    "league_shortcut": league["shortcut"],
                    "competition": league["competition"],
                    "country": league["country"],
                    "season": f"{SEASON}-{str(SEASON+1)[-2:]}",
                    "kickoff_utc": kickoff.isoformat(),
                    "home_team": home,
                    "away_team": away,
                    "match_finished": bool(match.get("matchIsFinished", False)),
                    "source_url": url,
                })
        report["leagues"].append({
            **league, "season_start_year": SEASON, "source_url": url,
            "source_match_count": len(matches), "usable_match_count": usable,
            "future_candidates": future, "missing_time": missing_time,
            "missing_team": missing_team, "status": "ok",
        })
    except Exception as exc:
        report["leagues"].append({**league, "source_url": url, "status": "error", "error": str(exc)})
        report["errors"].append(f"{league['shortcut']}: {exc}")

report["candidate_count"] = len(rows)
report["generated_at"] = datetime.now(timezone.utc).isoformat()
with (OUT / "fixture_candidates.json").open("w", encoding="utf-8") as f:
    json.dump(rows, f, indent=2, ensure_ascii=False)
with (OUT / "fixture_candidates.csv").open("w", newline="", encoding="utf-8") as f:
    writer = csv.DictWriter(f, fieldnames=list(rows[0].keys()) if rows else [
        "source","source_match_key","league_shortcut","competition","country","season","kickoff_utc","home_team","away_team","match_finished","source_url"
    ])
    writer.writeheader()
    writer.writerows(rows)
with (OUT / "source_report.json").open("w", encoding="utf-8") as f:
    json.dump(report, f, indent=2, ensure_ascii=False)
print(json.dumps(report, indent=2, ensure_ascii=False))
if report["errors"]:
    raise SystemExit(1)
