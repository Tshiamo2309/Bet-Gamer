# Bet Gamer goals model training

This first training pipeline fits two Poisson regression models: expected home goals and expected away goals. Their sum is used to estimate Over 0.5, 1.5, 2.5, 3.5 and 4.5 goal probabilities.

## Data safeguards

- Reads only from `public.dataset_audit_canonical_fixtures` for audit run `b830dc53-e299-42eb-a05c-82ac9c2e51b0`.
- Uses only rows with `included_in_training = true` and complete full-time scores.
- Explicitly excludes every canonical fixture whose source list contains `football_data_co_uk`; those records are not used for AI/model training.
- Uses completed historical seasons 2021-22 through 2025-26. The 2026-27 season is not part of this historical fit.
- Does not write to Supabase. It does not touch production fixtures, bookmaker odds, or predictions.
- Builds rolling team and competition features using results strictly before each fixture date. Same-day results are added only after that date's features are created.

## Validation design

2025-26 is held out as the chronological test season. Earlier eligible seasons are used to fit evaluation models. After evaluation, candidate models are refit on all eligible historical rows and saved as workflow artifacts. The report includes home/away goal MAE and Brier scores for each Over line.

## Run

1. Add a GitHub Actions repository secret named `SUPABASE_DB_URL` containing a **read-only** PostgreSQL connection string for the Bet Gamer Supabase database.
2. Open Actions → Train Bet Gamer Goals Model → Run workflow.
3. Download the `bet-gamer-goals-model` artifact and inspect `metrics.json` before considering any deployment.

Do not use a service-role key or a connection string with write privileges. Model artifacts are candidates only; this workflow does not deploy them to the live prediction engine.


## Historical team statistics

The database exposes two read-only, security-invoker views built from the approved canonical audit run:

- `public.team_competition_statistics`: one row per team and competition across the available historical seasons, including overall/home/away W-D-L, goals for/against, goal difference, points, clean sheets, failed-to-score count, and last-five form.
- `public.team_season_statistics`: the same core statistics split by season.

Both views use only rows marked `included_in_training = true`, require complete scores, and explicitly exclude any record whose source list contains `football_data_co_uk`. They are derived views; they do not alter the canonical audit records, production fixtures, or prediction tables. Access is restricted to the read-only `bet_gamer_training_reader` database role. The views are intended as historical descriptive features and must not be used to leak holdout-season outcomes into chronological model evaluation.


## Prediction engine

`training/prediction_engine.py` converts expected home and away goals into:
- Home/draw/away probabilities (1X2).
- Over/under probabilities for 0.5 through 4.5 total goals.
- Both-teams-to-score yes/no probabilities.
- The five most likely correct scores.

The engine is pure calculation code and does not write to the database, publish dashboard predictions, or place bets. The 1X2, totals, and BTTS probabilities are calculated from independent Poisson goal counts. Correct-score rankings use a 0–12 goal grid and normalise the tiny probability tail outside that grid.

The GitHub Actions training workflow runs unit tests for probability consistency before fitting the model. These calculations are candidate outputs, not proof of profitable betting performance.


## Offline fixture inference

`training/inference.py` loads the paired model artifacts and applies the same feature builder used during training to one upcoming fixture. It accepts approved completed historical match rows as input, excludes all rows on or after the fixture's calendar date, and returns the candidate market probabilities in memory. It performs no database writes and does not publish predictions.

The artifact files must be downloaded from the successful GitHub Actions run before calling `load_model_artifacts()`. The historical input must use the same approved source filter as training and include the columns documented in `REQUIRED_HISTORY_COLUMNS`. Verified source-team labels that differ from the historical dataset are translated through the explicit `HISTORICAL_TEAM_NAME_ALIASES` map; unlisted teams retain the competition-average cold-start behaviour. The alias map is deliberately conservative and must only contain labels verified against the approved historical dataset. This inference module is not yet connected to the production fixture or prediction tables.
