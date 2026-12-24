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
