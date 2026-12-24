import unittest

from training.prediction_engine import calculate_markets


class PredictionEngineTests(unittest.TestCase):
    def test_result_probabilities_sum_to_one(self):
        result = calculate_markets(1.45, 1.10)
        self.assertAlmostEqual(result["probability_checks"]["result_1x2_sum"], 1.0, places=10)

    def test_total_goals_over_under_are_complements(self):
        result = calculate_markets(1.6, 1.2)
        for market in result["total_goals"].values():
            self.assertAlmostEqual(market["over"] + market["under"], 1.0, places=12)

    def test_btts_are_complements(self):
        result = calculate_markets(1.3, 0.9)
        self.assertAlmostEqual(
            result["both_teams_to_score"]["yes"] + result["both_teams_to_score"]["no"],
            1.0,
            places=12,
        )

    def test_equal_strength_is_symmetric(self):
        result = calculate_markets(1.4, 1.4)
        self.assertAlmostEqual(
            result["result_1x2"]["home_win"],
            result["result_1x2"]["away_win"],
            places=10,
        )

    def test_correct_scores_are_ranked(self):
        scores = calculate_markets(1.5, 1.0)["top_correct_scores"]
        self.assertEqual(len(scores), 5)
        self.assertEqual(
            scores,
            sorted(scores, key=lambda item: item["probability"], reverse=True),
        )

    def test_invalid_expected_goals_rejected(self):
        with self.assertRaises(ValueError):
            calculate_markets(-0.1, 1.0)
        with self.assertRaises(ValueError):
            calculate_markets(float("nan"), 1.0)


if __name__ == "__main__":
    unittest.main()
