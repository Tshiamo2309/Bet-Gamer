#!/usr/bin/env python3
"""Load the trained Poisson artifacts and predict one upcoming fixture.

This module is intentionally read-only: it calculates probabilities in memory
and never inserts or updates Supabase records.
"""
from __future__ import annotations

from pathlib import Path
from typing import Any

import joblib
import pandas as pd

from training.prediction_engine import MODEL_VERSION, predict_from_models
from training.train_goals_model import FEATURES, build_pre_match_features

# Source fixture names are mapped to the labels used by the approved historical
# training dataset. Only verified aliases are listed; unknown teams retain the
# model's competition-average cold-start behaviour.
HISTORICAL_TEAM_NAME_ALIASES = {
    ("France", "Ligue 1", "Olympique de Marseille"): "Marseille",
    ("France", "Ligue 1", "Olympique Lyonnais"): "Lyon",
    ("France", "Ligue 1", "Paris Saint-Germain FC"): "PSG",
    ("France", "Ligue 1", "Racing Club de Lens"): "Lens",
    ("Germany", "Bundesliga", "TSG Hoffenheim"): "TSG 1899 Hoffenheim",
    ("Germany", "2 Bundesliga", "DSC Arminia Bielefeld"): "Arminia Bielefeld",
    ("Netherlands", "Eredivisie", "SC Cambuur-Leeuwarden"): "SC Cambuur",
}


def historical_team_name(country: str, competition: str, team: str) -> str:
    """Resolve a verified source label to its historical training-data label."""
    return HISTORICAL_TEAM_NAME_ALIASES.get((country, competition, team), team)


REQUIRED_HISTORY_COLUMNS = [
    "country", "competition", "season", "match_date",
    "home_team", "away_team", "home_goals", "away_goals",
]


def load_model_artifacts(artifact_dir: str | Path) -> tuple[Any, Any]:
    """Load and validate the paired home/away model artifacts."""
    directory = Path(artifact_dir)
    home_bundle = joblib.load(directory / "home_goals_poisson.joblib")
    away_bundle = joblib.load(directory / "away_goals_poisson.joblib")

    for label, bundle, target in (
        ("home", home_bundle, "home_goals"),
        ("away", away_bundle, "away_goals"),
    ):
        if not isinstance(bundle, dict) or "model" not in bundle:
            raise ValueError(f"Invalid {label}-goals model artifact.")
        if bundle.get("features") != FEATURES or bundle.get("target") != target:
            raise ValueError(f"Incompatible {label}-goals model feature schema.")

    return home_bundle["model"], away_bundle["model"]


def build_fixture_feature_row(
    history: pd.DataFrame,
    *,
    country: str,
    competition: str,
    home_team: str,
    away_team: str,
    kickoff_date: str | pd.Timestamp,
) -> pd.DataFrame:
    """Build the exact training feature schema from completed prior-date matches.

    Matches on the fixture date are excluded. This is deliberately conservative:
    the historical training pipeline groups by calendar date, not kickoff time.
    """
    missing = sorted(set(REQUIRED_HISTORY_COLUMNS) - set(history.columns))
    if missing:
        raise ValueError(f"Historical data is missing columns: {', '.join(missing)}")

    target_date = pd.Timestamp(kickoff_date)
    # Historical canonical dates are UTC calendar dates stored timezone-naive.
    # Normalize incoming source timestamps to UTC, then remove tz metadata so
    # comparisons use the same representation without shifting the calendar day.
    if target_date.tzinfo is not None:
        target_date = target_date.tz_convert("UTC").tz_localize(None)
    target_date = target_date.normalize()
    prior = history.copy()
    prior["match_date"] = pd.to_datetime(prior["match_date"], errors="raise").dt.normalize()
    prior = prior.loc[
        (prior["country"] == country)
        & (prior["competition"] == competition)
        & (prior["match_date"] < target_date)
        & prior["home_goals"].notna()
        & prior["away_goals"].notna()
    ].copy()

    # A zero-score placeholder is safe because features are computed before
    # results for the target date are added to the rolling history.
    target_index = len(prior)
    target = pd.DataFrame([{
        "country": country,
        "competition": competition,
        "season": "upcoming",
        "match_date": target_date,
        "home_team": historical_team_name(country, competition, home_team),
        "away_team": historical_team_name(country, competition, away_team),
        "home_goals": 0,
        "away_goals": 0,
    }], index=[target_index])

    combined = pd.concat([prior[REQUIRED_HISTORY_COLUMNS], target], axis=0)
    combined = combined.reset_index(drop=True)
    target_index = len(combined) - 1
    features = build_pre_match_features(combined)
    row = features.loc[[target_index], FEATURES]
    if row.isna().any().any():
        raise ValueError("Feature generation produced missing values.")
    return row


def predict_fixture(
    home_model: Any,
    away_model: Any,
    history: pd.DataFrame,
    *,
    country: str,
    competition: str,
    home_team: str,
    away_team: str,
    kickoff_date: str | pd.Timestamp,
) -> dict[str, Any]:
    """Calculate candidate markets for a fixture using pre-match history only."""
    feature_row = build_fixture_feature_row(
        history,
        country=country,
        competition=competition,
        home_team=home_team,
        away_team=away_team,
        kickoff_date=kickoff_date,
    )
    result = predict_from_models(home_model, away_model, feature_row)
    result["fixture"] = {
        "country": country,
        "competition": competition,
        "home_team": home_team,
        "away_team": away_team,
        "kickoff_date": pd.Timestamp(kickoff_date).date().isoformat(),
    }
    result["feature_policy"] = "completed_matches_before_fixture_calendar_date_only"
    result["status"] = "candidate_model_output_not_a_betting_recommendation"
    return result
