#!/usr/bin/env python3
"""Import delayed public FootballOddsAPI demo totals into Bet Gamer.

The demo feed is 15 minutes delayed. This importer stores only current prices
for supported .5 goal lines and only links a source fixture when both teams
and kickoff time match one unique scheduled Bet Gamer fixture.
"""
from __future__ import annotations

import json
import os
import re
import sys
import unicodedata
from datetime import datetime, timezone
from urllib.error import HTTPError, URLError
from urllib.parse import urlencode
from urllib.request import Request, urlopen

import psycopg2
from psycopg2.extras import execute_values

API_URL = "https://footballoddsapi.com/v1/odds"
API_KEY = "demo"
SOURCE_NAME = "FootballOddsAPI demo"
SUPPORTED_LINES = {0.5: "0_5", 1.5: "1_5", 2.5: "2_5", 3.5: "3_5", 4.5: "4_5"}
MATCH_TOLERANCE_SECONDS = 3 * 60 * 60


def norm(value: object) -> str:
    value = unicodedata.normalize("NFKD", str(value or ""))
    value = "".join(ch for ch in value if not unicodedata.combining(ch))
    return re.sub(r"[^a-z0-9]", "", value.lower())


def team_key(value: object) -> str:
    """Normalize common provider abbreviations without guessing club identity."""
    text = unicodedata.normalize("NFKD", str(value or "")).lower()
    text = "".join(ch for ch in text if not unicodedata.combining(ch))
    text = re.sub(r"\b(man utd)\b", "manchester united", text)
    text = re.sub(r"\b(sheff)\b", "sheffield", text)
    text = re.sub(r"\b(utd)\b", "united", text)
    text = re.sub(r"\b(fc|afc|sc|scc|kv|cf)\b", " ", text)
    key = re.sub(r"[^a-z0-9]", "", text)
    # Common official-name versus broadcast/provider short-name equivalents.
    aliases = {
        "leeds": "leedsunited",
        "brighton": "brightonhovealbion",
        "bolton": "boltonwanderers",
        "sheffwed": "sheffieldwednesday",
        "sheffieldwed": "sheffieldwednesday",
        "manunited": "manchesterunited",
        "hull": "hullcity",
        "coventry": "coventrycity",
        "leicester": "leicestercity",
        "wolves": "wolverhamptonwanderers",
    }
    return aliases.get(key, key)


def fetch_odds() -> dict:
    query = urlencode({"market": "ou", "status": "prematch"})
    request = Request(
        f"{API_URL}?{query}",
        headers={"X-Api-Key": API_KEY, "Accept": "application/json", "User-Agent": "Bet-Gamer/1.0"},
    )
    try:
        with urlopen(request, timeout=25) as response:
            payload = json.loads(response.read().decode("utf-8"))
    except HTTPError as exc:
        body = exc.read().decode("utf-8", errors="replace")[:500]
        raise RuntimeError(f"FootballOddsAPI returned HTTP {exc.code}: {body}") from exc
    except (URLError, TimeoutError) as exc:
        raise RuntimeError(f"Could not reach FootballOddsAPI: {exc}") from exc
    if not isinstance(payload, dict) or not isinstance(payload.get("fixtures"), list):
        raise RuntimeError("FootballOddsAPI response did not contain a fixtures list.")
    if not isinstance(payload.get("ts"), (int, float)):
        raise RuntimeError("FootballOddsAPI response did not contain a valid timestamp.")
    return payload


def main() -> None:
    db_url = os.environ.get("SUPABASE_PREDICTION_DB_URL")
    if not db_url:
        raise SystemExit("SUPABASE_PREDICTION_DB_URL is not configured.")

    payload = fetch_odds()
    source_fixtures = payload["fixtures"]
    now = datetime.now(timezone.utc)
    fetched_at = now

    with psycopg2.connect(db_url, connect_timeout=20, sslmode="require") as conn:
        with conn.cursor() as cur:
            cur.execute("""
                SELECT session_user, current_user,
                       has_table_privilege(current_user, 'public.bookmaker_odds', 'SELECT'),
                       has_table_privilege(current_user, 'public.bookmaker_odds', 'INSERT'),
                       has_table_privilege(current_user, 'public.bookmaker_odds', 'UPDATE'),
                       has_table_privilege(current_user, 'public.fixtures', 'SELECT'),
                       has_table_privilege(current_user, 'public.teams', 'SELECT'),
                       has_table_privilege(current_user, 'public.competitions', 'SELECT'),
                       has_table_privilege(current_user, 'public.data_sources', 'SELECT')
            """)
            role = cur.fetchone()
            if not all(role[2:]):
                raise PermissionError("Odds importer role is missing a required table privilege.")
            if role[1] != "bet_gamer_prediction_publisher":
                raise PermissionError("Refusing to import odds with an unexpected database role.")

            cur.execute("SELECT id FROM public.data_sources WHERE source_name=%s AND permission_status='restricted' AND terms_reviewed IS TRUE", (SOURCE_NAME,))
            source_row = cur.fetchone()
            if not source_row:
                raise RuntimeError("The restricted, terms-reviewed FootballOddsAPI source record is missing.")
            source_id = source_row[0]

            cur.execute("""
                SELECT f.id::text, f.kickoff_at, ht.team_name, at.team_name, c.competition_name
                FROM public.fixtures f
                JOIN public.teams ht ON ht.id=f.home_team_id
                JOIN public.teams at ON at.id=f.away_team_id
                JOIN public.competitions c ON c.id=f.competition_id
                WHERE f.match_status='scheduled'
                  AND f.kickoff_at > now() - interval '2 hours'
            """)
            fixtures = cur.fetchall()

            by_teams: dict[tuple[str, str], list[tuple]] = {}
            for fixture in fixtures:
                key = (team_key(fixture[2]), team_key(fixture[3]))
                by_teams.setdefault(key, []).append(fixture)

            rows = []
            matched_fixtures = set()
            unmatched = []
            for source_fixture in source_fixtures:
                try:
                    source_kickoff = datetime.fromtimestamp(float(source_fixture["kickoff"]) / 1000, timezone.utc)
                    home_key, away_key = team_key(source_fixture.get("home")), team_key(source_fixture.get("away"))
                    candidates = by_teams.get((home_key, away_key), [])
                    name_match_count = len(candidates)
                    candidates = [
                        row for row in candidates
                        if abs((row[1] - source_kickoff).total_seconds()) <= MATCH_TOLERANCE_SECONDS
                    ]
                    if len(candidates) != 1:
                        if candidates or source_fixture.get("odds"):
                            unmatched.append({
                                "fixture": f'{source_fixture.get("home")} vs {source_fixture.get("away")}',
                                "source_kickoff_utc": source_kickoff.isoformat(),
                                "candidate_count": len(candidates),
                                "team_name_matches_before_kickoff_check": name_match_count,
                            })
                        continue

                    fixture = candidates[0]
                    fixture_id = fixture[0]
                    matched_fixtures.add(fixture_id)
                    for feed, feed_odds in (source_fixture.get("odds") or {}).items():
                        totals = feed_odds.get("ou") or {}
                        lines = totals.get("lines") or []
                        overs = totals.get("over") or []
                        unders = totals.get("under") or []
                        captured_at = fetched_at
                        for index, raw_line in enumerate(lines):
                            try:
                                line = round(float(raw_line), 2)
                            except (TypeError, ValueError):
                                continue
                            if line not in SUPPORTED_LINES:
                                continue
                            market_suffix = SUPPORTED_LINES[line]
                            for side, values in (("over", overs), ("under", unders)):
                                if index >= len(values) or values[index] is None:
                                    continue
                                try:
                                    price = float(values[index])
                                except (TypeError, ValueError):
                                    continue
                                if price <= 1.0:
                                    continue
                                market = f"{side}_{market_suffix}"
                                source_key = f'{source_fixture["fixture_id"]}:{feed}:{line:.1f}:{side}'
                                rows.append((
                                    fixture_id, str(feed), market, side, price,
                                    captured_at, source_id, source_key,
                                ))
                except (KeyError, TypeError, ValueError, OverflowError) as exc:
                    unmatched.append({
                        "fixture": f'{source_fixture.get("home")} vs {source_fixture.get("away")}',
                        "error": str(exc),
                    })

            if rows:
                execute_values(cur, """
                    INSERT INTO public.bookmaker_odds
                      (fixture_id, bookmaker, market, selection, decimal_odds,
                       captured_at, data_source_id, odds_phase, source_odds_key)
                    VALUES %s
                    ON CONFLICT (data_source_id, source_odds_key)
                    WHERE source_odds_key IS NOT NULL AND data_source_id IS NOT NULL
                    DO UPDATE SET
                      fixture_id=EXCLUDED.fixture_id,
                      bookmaker=EXCLUDED.bookmaker,
                      market=EXCLUDED.market,
                      selection=EXCLUDED.selection,
                      decimal_odds=EXCLUDED.decimal_odds,
                      captured_at=EXCLUDED.captured_at,
                      odds_phase='unknown'
                """, [row[:7] + ("unknown", row[7]) for row in rows], page_size=500)
        conn.commit()

    unmatched.sort(
        key=lambda item: (
            item.get("team_name_matches_before_kickoff_check", 0) == 0,
            -item.get("team_name_matches_before_kickoff_check", 0),
        )
    )
    report = {
        "status": "completed",
        "source": SOURCE_NAME,
        "demo_delay_minutes": 15,
        "api_response_timestamp_utc": datetime.fromtimestamp(payload["ts"] / 1000, timezone.utc).isoformat(),
        "source_fixtures_received": len(source_fixtures),
        "bet_gamer_fixtures_matched": len(matched_fixtures),
        "odds_rows_upserted": len(rows),
        "unmatched_source_fixtures_with_odds": len(unmatched),
        "unmatched_examples": unmatched[:20],
        "imported_at_utc": now.isoformat(),
    }
    print(json.dumps(report, indent=2))
    if not rows:
        print("No supported odds were matched to Bet Gamer fixtures in this run.", file=sys.stderr)


if __name__ == "__main__":
    main()
