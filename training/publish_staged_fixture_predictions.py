#!/usr/bin/env python3
"""Publish candidate Over/Under probabilities for validated upcoming fixtures.

Reads approved historical data and validated staging rows. Writes only scheduled
fixture records and the ten model probabilities per fixture. Never imports odds.
Existing manually entered bookmaker_odds values are preserved on reruns.
"""
from __future__ import annotations

import json
import os
from datetime import datetime, timezone
from pathlib import Path

import pandas as pd
import psycopg2
from psycopg2.extras import execute_values

from training.inference import load_model_artifacts, predict_fixture
from training.train_goals_model import AUDIT_RUN_ID, SQL
from training.prediction_engine import MODEL_VERSION

ROOT = Path(__file__).resolve().parents[1]
REPORT = ROOT / "fixture_validation_artifacts" / "validation-report.json"
MODEL_DIR = ROOT / "training_artifacts"
OUT = ROOT / "prediction_preview_artifacts" / "publication-report.json"
MARKET_LINES = ("0.5", "1.5", "2.5", "3.5", "4.5")


def main() -> None:
    read_url = os.environ.get("SUPABASE_DB_URL")
    write_url = os.environ.get("SUPABASE_PREDICTION_DB_URL")
    if not read_url or not write_url:
        raise SystemExit("Both SUPABASE_DB_URL and SUPABASE_PREDICTION_DB_URL are required.")
    if not REPORT.exists():
        raise SystemExit("Validated fixture report is missing.")
    report = json.loads(REPORT.read_text(encoding="utf-8"))
    if report.get("report_type") != "read_only_staging_fixture_validation":
        raise SystemExit("Unexpected validation report type.")
    if report.get("writes_performed") != {
        "staging_rows": 0, "live_fixtures": 0, "fixture_source_records": 0
    }:
        raise SystemExit("Validation report does not confirm read-only validation.")

    now = datetime.now(timezone.utc)
    valid = [
        row for row in report.get("records", [])
        if row.get("status") == "VALID"
        and row.get("staging_id")
        and row.get("kickoff_utc")
        and pd.Timestamp(row["kickoff_utc"]).to_pydatetime() > now
    ]
    if not valid:
        raise SystemExit("No future VALID fixtures are available; nothing was written.")
    staging_ids = [row["staging_id"] for row in valid]

    with psycopg2.connect(read_url, connect_timeout=20, sslmode="require") as read_conn:
        history = pd.read_sql_query(SQL, read_conn, params=(AUDIT_RUN_ID,))
    if history.empty:
        raise SystemExit("Approved historical dataset is empty.")
    history["match_date"] = pd.to_datetime(history["match_date"], errors="raise")
    history["home_goals"] = pd.to_numeric(history["home_goals"], errors="raise")
    history["away_goals"] = pd.to_numeric(history["away_goals"], errors="raise")
    home_model, away_model = load_model_artifacts(MODEL_DIR)

    with psycopg2.connect(write_url, connect_timeout=20, sslmode="require") as conn:
        with conn.cursor() as cur:
            cur.execute("""
                SELECT session_user, current_user,
                       has_table_privilege(current_user, 'public.csv_import_staging', 'SELECT'),
                       has_table_privilege(current_user, 'public.data_import_batches', 'SELECT'),
                       has_table_privilege(current_user, 'public.team_aliases', 'SELECT'),
                       has_table_privilege(current_user, 'public.teams', 'SELECT'),
                       has_table_privilege(current_user, 'public.fixtures', 'SELECT'),
                       has_table_privilege(current_user, 'public.fixtures', 'INSERT'),
                       has_table_privilege(current_user, 'public.predictions', 'INSERT'),
                       has_table_privilege(current_user, 'public.predictions', 'SELECT'),
                       has_table_privilege(current_user, 'public.predictions', 'UPDATE')
            """)
            p = cur.fetchone()
            if not all(p[2:]):
                raise PermissionError("Prediction writer role lacks required read/write privileges.")
            if p[1] == "bet_gamer_staging_writer":
                raise PermissionError("Staging-only role cannot publish live predictions.")

            cur.execute("""
                SELECT s.id::text, s.raw_row, b.data_source_id::text,
                       b.competition_id::text, b.competition_season_id::text,
                       ds.source_name, c.competition_name, c.country
                FROM public.csv_import_staging s
                JOIN public.data_import_batches b ON b.id=s.import_batch_id
                JOIN public.data_sources ds ON ds.id=b.data_source_id
                JOIN public.competitions c ON c.id=b.competition_id
                WHERE s.id = ANY(%s::uuid[])
            """, (staging_ids,))
            staged = {r[0]: r for r in cur.fetchall()}
            if len(staged) != len(staging_ids):
                raise RuntimeError("One or more validated staging rows could not be reloaded.")

            cur.execute("""
                SELECT data_source_id::text, lower(trim(alias_name)),
                       array_agg(DISTINCT team_id::text)
                FROM public.team_aliases
                GROUP BY data_source_id, lower(trim(alias_name))
            """)
            aliases = {(r[0], r[1]): r[2] for r in cur.fetchall()}
            cur.execute("""
                SELECT id::text, lower(trim(team_name))
                FROM public.teams
            """)
            canonical = {}
            for team_id, team_key in cur.fetchall():
                canonical.setdefault(team_key, []).append(team_id)

            fixtures_inserted = 0
            fixtures_reused = 0
            prediction_rows = []
            skipped = []
            for item in valid:
                row = staged[item["staging_id"]]
                raw = row[1] or {}
                source_id, competition_id, season_id = row[2], row[3], row[4]
                country, competition = item["country"], item["competition"]
                home_name, away_name = item["home_team"], item["away_team"]

                def resolve(name: str) -> str:
                    key = str(name).strip().lower()
                    matches = aliases.get((source_id, key), [])
                    if len(matches) == 1:
                        return matches[0]
                    if len(matches) > 1:
                        raise ValueError(f"Ambiguous source alias for team {name}")
                    matches = canonical.get(key, [])
                    if len(matches) == 1:
                        return matches[0]
                    raise ValueError(f"Could not uniquely resolve canonical team {name}")

                try:
                    home_id, away_id = resolve(home_name), resolve(away_name)
                    if home_id == away_id:
                        raise ValueError("Home and away teams resolve to the same team.")
                    kickoff = pd.Timestamp(item["kickoff_utc"])
                    result = predict_fixture(
                        home_model, away_model, history,
                        country=country, competition=competition,
                        home_team=home_name, away_team=away_name,
                        kickoff_date=kickoff,
                    )
                    external_id = str(item["source_match_key"])
                    cur.execute("""
                        SELECT id::text, competition_id::text, home_team_id::text,
                               away_team_id::text, match_status
                        FROM public.fixtures
                        WHERE data_source_id=%s AND external_id=%s
                        ORDER BY created_at
                        LIMIT 1
                    """, (source_id, external_id))
                    existing = cur.fetchone()
                    if existing:
                        fixture_id = existing[0]
                        if existing[1:4] != (competition_id, home_id, away_id):
                            raise RuntimeError("Existing source fixture identity conflicts with validated data.")
                        if existing[4] != "scheduled":
                            raise RuntimeError("Existing source fixture is not scheduled; refusing to overwrite.")
                        fixtures_reused += 1
                    else:
                        cur.execute("""
                            INSERT INTO public.fixtures
                              (competition_id, home_team_id, away_team_id, external_id,
                               kickoff_at, match_status, data_source_id, competition_season_id)
                            VALUES (%s,%s,%s,%s,%s,'scheduled',%s,%s)
                            RETURNING id::text
                        """, (competition_id, home_id, away_id, external_id,
                              kickoff.to_pydatetime(), source_id, season_id))
                        fixture_id = cur.fetchone()[0]
                        fixtures_inserted += 1

                    for line in MARKET_LINES:
                        for side in ("over", "under"):
                            prediction_rows.append((
                                fixture_id, f"{side}_{line.replace('.', '_')}",
                                float(result["total_goals"][line][side]),
                                MODEL_VERSION,
                            ))
                except Exception as exc:
                    skipped.append({
                        "staging_id": item["staging_id"],
                        "fixture": f"{home_name} vs {away_name}",
                        "reason": str(exc),
                    })
                    raise RuntimeError(
                        f"Publication stopped at {home_name} vs {away_name}; transaction will roll back: {exc}"
                    ) from exc

            if not prediction_rows:
                raise RuntimeError("No prediction rows were generated.")
            execute_values(cur, """
                INSERT INTO public.predictions
                  (fixture_id, market, predicted_probability, model_version)
                VALUES %s
                ON CONFLICT (fixture_id, market, model_version)
                WHERE model_version IS NOT NULL
                DO UPDATE SET
                  predicted_probability=EXCLUDED.predicted_probability,
                  calculated_at=now()
            """, prediction_rows, page_size=500)

        conn.commit()

    summary = {
        "status": "published",
        "model_version": MODEL_VERSION,
        "valid_future_fixtures": len(valid),
        "fixtures_inserted": fixtures_inserted,
        "fixtures_reused": fixtures_reused,
        "prediction_rows_upserted": len(prediction_rows),
        "markets": [f"{side}_{line.replace('.', '_')}" for line in MARKET_LINES for side in ("over", "under")],
        "bookmaker_odds_imported": 0,
        "manual_odds_preserved_on_rerun": True,
        "skipped": skipped,
        "published_at_utc": datetime.now(timezone.utc).isoformat(),
    }
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(json.dumps(summary, indent=2), encoding="utf-8")
    print(json.dumps(summary, indent=2))


if __name__ == "__main__":
    main()
