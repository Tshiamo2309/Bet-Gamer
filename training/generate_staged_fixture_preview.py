#!/usr/bin/env python3
"""Generate a read-only prediction preview for freshly validated staged fixtures.

This script consumes the validation report created in the same workflow run,
reads approved historical results using the training SQL, loads the freshly
trained model artifacts, and writes JSON/CSV preview files only.
It never writes to Supabase or publishes to the dashboard.
"""
from __future__ import annotations

import csv
import json
import os
from datetime import datetime, timezone
from pathlib import Path

import pandas as pd
import psycopg2

from training.inference import (
    build_fixture_feature_row,
    load_model_artifacts,
    predict_fixture,
)
from training.train_goals_model import AUDIT_RUN_ID, SQL

ROOT = Path(__file__).resolve().parents[1]
VALIDATION_REPORT = ROOT / "fixture_validation_artifacts" / "validation-report.json"
MODEL_DIR = ROOT / "training_artifacts"
OUTPUT_DIR = ROOT / "prediction_preview_artifacts"


def main() -> None:
    if not VALIDATION_REPORT.exists():
        raise SystemExit("Validation report missing; refusing to generate predictions.")
    if not os.environ.get("SUPABASE_DB_URL"):
        raise SystemExit("Missing read-only SUPABASE_DB_URL.")

    report = json.loads(VALIDATION_REPORT.read_text(encoding="utf-8"))
    if report.get("report_type") != "read_only_staging_fixture_validation":
        raise SystemExit("Unexpected validation report type.")
    if report.get("writes_performed") != {
        "staging_rows": 0, "live_fixtures": 0, "fixture_source_records": 0
    }:
        raise SystemExit("Validation report does not confirm read-only operation.")

    fixtures = [row for row in report.get("records", []) if row.get("status") == "VALID"]
    if not fixtures:
        raise SystemExit("No VALID fixture candidates; refusing to create an empty preview.")
    if any(not row.get(k) for row in fixtures for k in (
        "country", "competition", "home_team", "away_team", "kickoff_utc", "staging_id"
    )):
        raise SystemExit("A VALID fixture is missing required metadata; refusing preview.")

    with psycopg2.connect(
        os.environ["SUPABASE_DB_URL"], connect_timeout=20, sslmode="require"
    ) as conn:
        history = pd.read_sql_query(SQL, conn, params=(AUDIT_RUN_ID,))

    if history.empty:
        raise SystemExit("Approved historical dataset is empty; refusing preview.")
    history["match_date"] = pd.to_datetime(history["match_date"], errors="raise")
    history["home_goals"] = pd.to_numeric(history["home_goals"], errors="raise")
    history["away_goals"] = pd.to_numeric(history["away_goals"], errors="raise")

    home_model, away_model = load_model_artifacts(MODEL_DIR)
    OUTPUT_DIR.mkdir(parents=True, exist_ok=True)

    predictions = []
    skipped = []
    for fixture in fixtures:
        try:
            kickoff = pd.Timestamp(fixture["kickoff_utc"])
            feature_row = build_fixture_feature_row(
                history,
                country=fixture["country"],
                competition=fixture["competition"],
                home_team=fixture["home_team"],
                away_team=fixture["away_team"],
                kickoff_date=kickoff,
            )
            result = predict_fixture(
                home_model,
                away_model,
                history,
                country=fixture["country"],
                competition=fixture["competition"],
                home_team=fixture["home_team"],
                away_team=fixture["away_team"],
                kickoff_date=kickoff,
            )
            result["fixture"].update({
                "country": fixture["country"],
                "source": fixture["source"],
                "competition_code": fixture["competition_code"],
                "season": fixture["season"],
                "kickoff_utc": kickoff.isoformat(),
                "source_match_key": fixture["source_match_key"],
                "staging_id": fixture["staging_id"],
            })
            result["historical_form"] = {
                "home_prior_matches": int(feature_row.iloc[0]["home_prior_matches"]),
                "away_prior_matches": int(feature_row.iloc[0]["away_prior_matches"]),
            }
            predictions.append(result)
        except Exception as exc:
            skipped.append({
                "staging_id": fixture.get("staging_id"),
                "fixture": f'{fixture.get("home_team")} vs {fixture.get("away_team")}',
                "reason": str(exc),
            })

    if not predictions:
        diagnostic = {
            "report_type": "read_only_fixture_preview_diagnostics",
            "valid_fixture_candidates": len(fixtures),
            "predictions_generated": 0,
            "fixtures_skipped": len(skipped),
            "skip_reasons": {},
            "skipped": skipped,
            "database_writes": 0,
            "published": False,
        }
        for item in skipped:
            reason = item.get("reason", "unknown error")
            diagnostic["skip_reasons"][reason] = diagnostic["skip_reasons"].get(reason, 0) + 1
        (OUTPUT_DIR / "skipped-fixtures.json").write_text(
            json.dumps(diagnostic, indent=2, ensure_ascii=False), encoding="utf-8"
        )
        print(json.dumps(diagnostic, indent=2))
        raise SystemExit("No fixtures could be scored; diagnostic report saved.")

    payload = {
        "report_type": "read_only_candidate_prediction_preview",
        "generated_at_utc": datetime.now(timezone.utc).isoformat(),
        "model_version": predictions[0]["model_version"],
        "audit_run_id": AUDIT_RUN_ID,
        "historical_rows_loaded": int(len(history)),
        "valid_fixture_candidates": len(fixtures),
        "predictions_generated": len(predictions),
        "fixtures_skipped": len(skipped),
        "status": "candidate_model_output_not_a_betting_recommendation",
        "publication": "not_published",
        "database_writes": 0,
        "predictions": predictions,
        "skipped": skipped,
    }
    (OUTPUT_DIR / "prediction-preview.json").write_text(
        json.dumps(payload, indent=2, ensure_ascii=False), encoding="utf-8"
    )

    fields = [
        "country", "competition", "season", "kickoff_utc", "home_team", "away_team",
        "source", "expected_home_goals", "expected_away_goals",
        "home_win_probability", "draw_probability", "away_win_probability",
        "over_2_5_probability", "under_2_5_probability",
        "btts_yes_probability", "btts_no_probability",
        "home_prior_matches", "away_prior_matches", "top_correct_scores",
        "status", "staging_id",
    ]
    with (OUTPUT_DIR / "prediction-preview.csv").open(
        "w", newline="", encoding="utf-8"
    ) as handle:
        writer = csv.DictWriter(handle, fieldnames=fields)
        writer.writeheader()
        for item in predictions:
            f = item["fixture"]
            writer.writerow({
                "country": f["country"],
                "competition": f["competition"],
                "season": f["season"],
                "kickoff_utc": f["kickoff_utc"],
                "home_team": f["home_team"],
                "away_team": f["away_team"],
                "source": f["source"],
                "expected_home_goals": item["expected_home_goals"],
                "expected_away_goals": item["expected_away_goals"],
                "home_win_probability": item["result_1x2"]["home_win"],
                "draw_probability": item["result_1x2"]["draw"],
                "away_win_probability": item["result_1x2"]["away_win"],
                "over_2_5_probability": item["total_goals"]["2.5"]["over"],
                "under_2_5_probability": item["total_goals"]["2.5"]["under"],
                "btts_yes_probability": item["both_teams_to_score"]["yes"],
                "btts_no_probability": item["both_teams_to_score"]["no"],
                "home_prior_matches": item["historical_form"]["home_prior_matches"],
                "away_prior_matches": item["historical_form"]["away_prior_matches"],
                "top_correct_scores": " | ".join(
                    f'{score["score"]} ({score["probability"]:.4f})'
                    for score in item["top_correct_scores"]
                ),
                "status": item["status"],
                "staging_id": f["staging_id"],
            })

    print(json.dumps({
        "preview_status": "completed",
        "valid_candidates": len(fixtures),
        "predictions_generated": len(predictions),
        "fixtures_skipped": len(skipped),
        "historical_rows_loaded": int(len(history)),
        "database_writes": 0,
        "published": False,
        "outputs": [
            "prediction_preview_artifacts/prediction-preview.json",
            "prediction_preview_artifacts/prediction-preview.csv",
        ],
    }, indent=2))


if __name__ == "__main__":
    main()
