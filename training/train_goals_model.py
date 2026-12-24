#!/usr/bin/env python3
"""Train Bet Gamer's first goals model from approved historical audit fixtures.

Read-only source: public.dataset_audit_canonical_fixtures.
The Football-Data.co.uk source is explicitly excluded from model training.
No production fixtures, odds, or prediction tables are modified.
"""
from __future__ import annotations

import json
import os
from collections import defaultdict, deque
from datetime import date
from pathlib import Path

import joblib
import numpy as np
import pandas as pd
import psycopg2
from scipy.stats import poisson
from sklearn.linear_model import PoissonRegressor
from sklearn.metrics import mean_absolute_error

PROJECT_ROOT = Path(__file__).resolve().parents[1]
OUTPUT_DIR = PROJECT_ROOT / "training_artifacts"
AUDIT_RUN_ID = "b830dc53-e299-42eb-a05c-82ac9c2e51b0"
HOLDOUT_SEASON = "2025-26"
OVER_LINES = (0.5, 1.5, 2.5, 3.5, 4.5)

SQL = """
SELECT country, competition, season, canonical_date AS match_date,
       home_team, away_team, home_goals, away_goals
FROM public.dataset_audit_canonical_fixtures
WHERE audit_run_id = %s
  AND included_in_training IS TRUE
  AND home_goals IS NOT NULL AND away_goals IS NOT NULL
  AND NOT ('football_data_co_uk' = ANY(sources))
  AND (country, competition) IN (
      ('England', 'Premier League'),
      ('England', 'Championship'),
      ('England', 'League One'),
      ('England', 'League Two'),
      ('England', 'National League'),
      ('France', 'Ligue 1'),
      ('France', 'Ligue 2'),
      ('Germany', 'Bundesliga'),
      ('Germany', '2 Bundesliga'),
      ('Italy', 'Serie A'),
      ('Italy', 'Serie B'),
      ('Netherlands', 'Eredivisie'),
      ('Portugal', 'Liga Portugal'),
      ('Scotland', 'Premiership'),
      ('Scotland', 'Championship'),
      ('Spain', 'LaLiga'),
      ('Spain', 'LaLiga 2')
  )
  AND season IN ('2021-22','2022-23','2023-24','2024-25','2025-26')
ORDER BY canonical_date, country, competition, home_team, away_team
"""

FEATURES = [
    "competition_home_goal_avg", "competition_away_goal_avg",
    "home_scored_5", "home_conceded_5", "home_scored_10", "home_conceded_10",
    "away_scored_5", "away_conceded_5", "away_scored_10", "away_conceded_10",
    "home_prior_matches", "away_prior_matches",
]


def build_pre_match_features(df: pd.DataFrame) -> pd.DataFrame:
    """Build features using only matches strictly earlier than the fixture date."""
    team_history: dict[tuple[str, str, str], deque] = defaultdict(lambda: deque(maxlen=10))
    comp_history: dict[tuple[str, str], list[tuple[int, int]]] = defaultdict(list)
    rows: list[dict] = []

    for match_date, day in df.groupby("match_date", sort=True):
        day_rows = []
        # All fixtures on the same date are featurised before any result from that date is added.
        for row in day.itertuples():
            comp = (row.country, row.competition)
            home_key = (*comp, row.home_team)
            away_key = (*comp, row.away_team)
            hist = comp_history[comp]
            comp_home = float(np.mean([x[0] for x in hist])) if hist else 1.35
            comp_away = float(np.mean([x[1] for x in hist])) if hist else 1.15

            def team_means(key):
                h = list(team_history[key])
                if not h:
                    return (comp_home, comp_away, comp_home, comp_away, 0, 0) if key == home_key else (comp_away, comp_home, comp_away, comp_home, 0, 0)
                last5 = h[-5:]
                last10 = h[-10:]
                return (
                    float(np.mean([x[0] for x in last5])),
                    float(np.mean([x[1] for x in last5])),
                    float(np.mean([x[0] for x in last10])),
                    float(np.mean([x[1] for x in last10])),
                    len(h), len(h)
                )

            hs5, hc5, hs10, hc10, hprior, _ = team_means(home_key)
            as5, ac5, as10, ac10, aprior, _ = team_means(away_key)
            day_rows.append({
                "row_index": row.Index,
                "competition_home_goal_avg": comp_home,
                "competition_away_goal_avg": comp_away,
                "home_scored_5": hs5, "home_conceded_5": hc5,
                "home_scored_10": hs10, "home_conceded_10": hc10,
                "away_scored_5": as5, "away_conceded_5": ac5,
                "away_scored_10": as10, "away_conceded_10": ac10,
                "home_prior_matches": hprior, "away_prior_matches": aprior,
            })
        rows.extend(day_rows)

        # Update histories only after all same-day features have been generated.
        for row in day.itertuples(index=False):
            comp = (row.country, row.competition)
            team_history[(*comp, row.home_team)].append((int(row.home_goals), int(row.away_goals)))
            team_history[(*comp, row.away_team)].append((int(row.away_goals), int(row.home_goals)))
            comp_history[comp].append((int(row.home_goals), int(row.away_goals)))

    feature_frame = pd.DataFrame(rows).set_index("row_index").sort_index()
    return feature_frame[FEATURES].replace([np.inf, -np.inf], np.nan).fillna(0.0)


def evaluate(home_model, away_model, x, test):
    home_lambda = np.clip(home_model.predict(x), 0.05, 6.0)
    away_lambda = np.clip(away_model.predict(x), 0.05, 6.0)
    total_lambda = home_lambda + away_lambda
    actual_total = test["home_goals"].to_numpy() + test["away_goals"].to_numpy()
    report = {
        "test_fixtures": int(len(test)),
        "home_goals_mae": float(mean_absolute_error(test["home_goals"], home_lambda)),
        "away_goals_mae": float(mean_absolute_error(test["away_goals"], away_lambda)),
        "over_lines": {},
    }
    for line in OVER_LINES:
        threshold = int(line + 0.5)
        probabilities = poisson.sf(threshold - 1, total_lambda)
        outcomes = (actual_total >= threshold).astype(float)
        report["over_lines"][str(line)] = {
            "brier_score": float(np.mean((probabilities - outcomes) ** 2)),
            "mean_predicted_probability": float(np.mean(probabilities)),
            "actual_hit_rate": float(np.mean(outcomes)),
        }
    return report


def main():
    db_url = os.environ.get("SUPABASE_DB_URL")
    if not db_url:
        raise SystemExit("Missing SUPABASE_DB_URL secret (read-only database connection string).")

    with psycopg2.connect(db_url, connect_timeout=20, sslmode="require") as conn:
        df = pd.read_sql_query(SQL, conn, params=(AUDIT_RUN_ID,))

    if df.empty:
        raise SystemExit("No eligible historical fixtures returned; refusing to train.")
    df["match_date"] = pd.to_datetime(df["match_date"], errors="raise")
    df["home_goals"] = pd.to_numeric(df["home_goals"], errors="raise").astype(int)
    df["away_goals"] = pd.to_numeric(df["away_goals"], errors="raise").astype(int)
    df = df.reset_index(drop=True).sort_values(["match_date", "country", "competition"]).reset_index(drop=True)

    # Defensive checks: source exclusion, score integrity, and season boundary.
    if ((df.home_goals < 0) | (df.away_goals < 0)).any():
        raise SystemExit("Negative score found; refusing to train.")
    if not set(df.season.unique()).issubset({"2021-22", "2022-23", "2023-24", "2024-25", "2025-26"}):
        raise SystemExit("Unexpected season found; refusing to train.")

    x_all = build_pre_match_features(df)
    train_mask = df["season"] != HOLDOUT_SEASON
    test_mask = df["season"] == HOLDOUT_SEASON
    if train_mask.sum() < 1000 or test_mask.sum() < 100:
        raise SystemExit("Insufficient chronological train/holdout data; refusing to train.")

    train_x, test_x = x_all.loc[train_mask], x_all.loc[test_mask]
    train_df, test_df = df.loc[train_mask], df.loc[test_mask]

    eval_home = PoissonRegressor(alpha=0.15, max_iter=1000)
    eval_away = PoissonRegressor(alpha=0.15, max_iter=1000)
    eval_home.fit(train_x, train_df["home_goals"])
    eval_away.fit(train_x, train_df["away_goals"])
    evaluation = evaluate(eval_home, eval_away, test_x, test_df)

    # Final production candidate is refit on every eligible completed historical season.
    final_home = PoissonRegressor(alpha=0.15, max_iter=1000).fit(x_all, df["home_goals"])
    final_away = PoissonRegressor(alpha=0.15, max_iter=1000).fit(x_all, df["away_goals"])

    OUTPUT_DIR.mkdir(parents=True, exist_ok=True)
    joblib.dump({"model": final_home, "features": FEATURES, "target": "home_goals"}, OUTPUT_DIR / "home_goals_poisson.joblib")
    joblib.dump({"model": final_away, "features": FEATURES, "target": "away_goals"}, OUTPUT_DIR / "away_goals_poisson.joblib")
    metadata = {
        "model_version": "bet-gamer-goals-poisson-v1",
        "audit_run_id": AUDIT_RUN_ID,
        "holdout_season": HOLDOUT_SEASON,
        "training_fixtures": int(len(df)),
        "train_fixtures_before_holdout": int(train_mask.sum()),
        "holdout_fixtures": int(test_mask.sum()),
        "source_exclusion": "football_data_co_uk excluded from AI/model training",
        "seasons": sorted(df.season.unique().tolist()),
        "competitions": int(df[["country", "competition"]].drop_duplicates().shape[0]),
        "features": FEATURES,
        "evaluation": evaluation,
    }
    (OUTPUT_DIR / "metrics.json").write_text(json.dumps(metadata, indent=2), encoding="utf-8")
    print(json.dumps(metadata, indent=2))


if __name__ == "__main__":
    main()
