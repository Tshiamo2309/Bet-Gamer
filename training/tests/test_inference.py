import unittest

import numpy as np
import pandas as pd

from training.inference import build_fixture_feature_row, predict_fixture
from training.train_goals_model import FEATURES


class ConstantModel:
    def __init__(self, value):
        self.value = value

    def predict(self, frame):
        return np.full(len(frame), self.value)


def history_frame():
    return pd.DataFrame([
        {"country":"England","competition":"Premier League","season":"2025-26","match_date":"2025-08-10","home_team":"Alpha","away_team":"Beta","home_goals":2,"away_goals":1},
        {"country":"England","competition":"Premier League","season":"2025-26","match_date":"2025-08-17","home_team":"Beta","away_team":"Alpha","home_goals":0,"away_goals":1},
        # Same-day match must not affect the target fixture's features.
        {"country":"England","competition":"Premier League","season":"2025-26","match_date":"2025-08-24","home_team":"Alpha","away_team":"Gamma","home_goals":5,"away_goals":0},
        # Other competitions must not affect competition or team history.
        {"country":"Spain","competition":"LaLiga","season":"2025-26","match_date":"2025-08-01","home_team":"Alpha","away_team":"Beta","home_goals":9,"away_goals":0},
    ])


class InferenceTests(unittest.TestCase):
    def test_feature_row_matches_training_schema_and_excludes_same_day(self):
        row = build_fixture_feature_row(
            history_frame(),
            country="England",
            competition="Premier League",
            home_team="Alpha",
            away_team="Beta",
            kickoff_date="2025-08-24",
        )
        self.assertEqual(list(row.columns), FEATURES)
        self.assertEqual(len(row), 1)
        # Alpha scored 2 and conceded 1 in its only prior eligible match.
        self.assertAlmostEqual(row.iloc[0]["home_scored_5"], 1.5)
        self.assertAlmostEqual(row.iloc[0]["home_conceded_5"], 0.5)
        # Beta scored 1 and conceded 2 in its only prior eligible match.
        self.assertAlmostEqual(row.iloc[0]["away_scored_5"], 0.5)
        self.assertAlmostEqual(row.iloc[0]["away_conceded_5"], 1.5)

    def test_timezone_aware_kickoff_is_normalized_to_utc_calendar_date(self):
        row = build_fixture_feature_row(
            history_frame(),
            country="England",
            competition="Premier League",
            home_team="Alpha",
            away_team="Beta",
            kickoff_date="2025-08-24T18:00:00+00:00",
        )
        self.assertEqual(list(row.columns), FEATURES)
        self.assertEqual(len(row), 1)

    def test_prediction_runs_models_and_returns_candidate_markets(self):
        result = predict_fixture(
            ConstantModel(1.4),
            ConstantModel(1.0),
            history_frame(),
            country="England",
            competition="Premier League",
            home_team="Alpha",
            away_team="Beta",
            kickoff_date="2025-08-24",
        )
        self.assertEqual(result["expected_home_goals"], 1.4)
        self.assertEqual(result["expected_away_goals"], 1.0)
        self.assertEqual(result["fixture"]["home_team"], "Alpha")
        self.assertEqual(result["feature_policy"], "completed_matches_before_fixture_calendar_date_only")
        self.assertEqual(result["status"], "candidate_model_output_not_a_betting_recommendation")


    def test_verified_source_team_aliases_match_historical_team_form(self):
        history = pd.DataFrame([
            {
                "country": "France", "competition": "Ligue 1", "season": "2025-26",
                "match_date": "2025-08-10", "home_team": "PSG",
                "away_team": "Marseille", "home_goals": 2, "away_goals": 0,
            }
        ])
        row = build_fixture_feature_row(
            history,
            country="France",
            competition="Ligue 1",
            home_team="Paris Saint-Germain FC",
            away_team="Olympique de Marseille",
            kickoff_date="2025-08-17",
        )
        self.assertEqual(row.iloc[0]["home_prior_matches"], 1)
        self.assertEqual(row.iloc[0]["away_prior_matches"], 1)
        self.assertAlmostEqual(row.iloc[0]["home_scored_5"], 2.0)
        self.assertAlmostEqual(row.iloc[0]["away_scored_5"], 0.0)

    def test_missing_history_columns_are_rejected(self):
        with self.assertRaises(ValueError):
            build_fixture_feature_row(
                pd.DataFrame(),
                country="England",
                competition="Premier League",
                home_team="Alpha",
                away_team="Beta",
                kickoff_date="2025-08-24",
            )


if __name__ == "__main__":
    unittest.main()
