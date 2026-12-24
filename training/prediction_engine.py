#!/usr/bin/env python3
"""Probability calculations for Bet Gamer's independent-goals Poisson model.

This module is deliberately pure: it does not access the database, place bets,
or write predictions. Inputs are expected goals (lambda) from the trained
home/away Poisson regressors.
"""
from __future__ import annotations

from math import exp
from typing import Any

import numpy as np
from scipy.stats import poisson

MODEL_VERSION = "bet-gamer-goals-poisson-v1"
MAX_EXPECTED_GOALS = 6.0
SCORE_GRID_MAX = 12


def _probability(value: float) -> float:
    return float(np.clip(value, 0.0, 1.0))


def calculate_markets(home_lambda: float, away_lambda: float) -> dict[str, Any]:
    """Return 1X2, totals, BTTS and most likely scorelines.

    A 0..12 score grid is used for correct-score ranking and normalised to
    account for the tiny Poisson tail outside the grid. Totals probabilities
    are calculated analytically from the Poisson distribution of total goals.
    """
    if not np.isfinite(home_lambda) or not np.isfinite(away_lambda):
        raise ValueError("Expected goals must be finite numbers.")
    if home_lambda < 0 or away_lambda < 0:
        raise ValueError("Expected goals cannot be negative.")

    home_lambda = float(np.clip(home_lambda, 0.0, MAX_EXPECTED_GOALS))
    away_lambda = float(np.clip(away_lambda, 0.0, MAX_EXPECTED_GOALS))

    scores = np.arange(SCORE_GRID_MAX + 1)
    home_p = poisson.pmf(scores, home_lambda)
    away_p = poisson.pmf(scores, away_lambda)
    matrix = np.outer(home_p, away_p)
    grid_mass = float(matrix.sum())
    if grid_mass <= 0:
        raise ArithmeticError("Could not calculate a valid score probability grid.")
    matrix = matrix / grid_mass

    home_win = float(np.tril(matrix, k=-1).sum())
    draw = float(np.trace(matrix))
    away_win = float(np.triu(matrix, k=1).sum())

    total_lambda = home_lambda + away_lambda
    totals = {}
    for line in (0.5, 1.5, 2.5, 3.5, 4.5):
        threshold = int(line + 0.5)
        over = _probability(poisson.sf(threshold - 1, total_lambda))
        totals[str(line)] = {"over": over, "under": 1.0 - over}

    btts_yes = _probability((1.0 - exp(-home_lambda)) * (1.0 - exp(-away_lambda)))
    flat = [
        (float(matrix[h, a]), h, a)
        for h in range(SCORE_GRID_MAX + 1)
        for a in range(SCORE_GRID_MAX + 1)
    ]
    flat.sort(reverse=True)
    correct_scores = [
        {"score": f"{h}-{a}", "probability": probability}
        for probability, h, a in flat[:5]
    ]

    return {
        "model_version": MODEL_VERSION,
        "expected_home_goals": home_lambda,
        "expected_away_goals": away_lambda,
        "result_1x2": {
            "home_win": home_win,
            "draw": draw,
            "away_win": away_win,
        },
        "total_goals": totals,
        "both_teams_to_score": {
            "yes": btts_yes,
            "no": 1.0 - btts_yes,
        },
        "top_correct_scores": correct_scores,
        "probability_checks": {
            "result_1x2_sum": home_win + draw + away_win,
            "correct_score_grid_mass_before_normalisation": grid_mass,
        },
        "status": "candidate_model_output_not_a_betting_recommendation",
    }


def predict_from_models(home_model: Any, away_model: Any, features: Any) -> dict[str, Any]:
    """Run fitted sklearn PoissonRegressor models for one feature row."""
    home_lambda = float(np.asarray(home_model.predict(features)).reshape(-1)[0])
    away_lambda = float(np.asarray(away_model.predict(features)).reshape(-1)[0])
    return calculate_markets(home_lambda, away_lambda)
