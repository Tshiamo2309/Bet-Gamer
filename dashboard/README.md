# Bet Gamer dashboard

This is a responsive, browser-based dashboard for the private Bet Gamer project.

## Features

- Supabase email/password sign-in (no sign-up control in the dashboard).
- Overview of upcoming production fixtures, available predictions, pending multiples, and settled total payout.
- Displays all five Over Goals markets.
- Allows a market to be selected only when its model probability is at least 80% and valid bookmaker odds are present.
- Builds one multiple from the selected markets using any stake amount entered by the user.
- Saves the bet and its selections to Supabase.
- Allows manual entry of actual total payout or cash-out. The dashboard displays total payout, not profit.
- Shows the historical candidate model's holdout evaluation.

## Supabase configuration and security

The browser uses the project's **publishable** key only. Never put a Supabase secret/service-role key in this folder.

The current database policies were originally created for authenticated users. Before publishing this dashboard publicly, restrict access to the intended account and disable public account registration in Supabase Auth. The current project has no Auth users yet, so create the owner's Auth account first, then replace the broad authenticated policies with owner-only policies. Do not make the dashboard public until that restriction is verified.

The production `predictions` table is currently empty. The model artifact has been trained and evaluated, but the inference/deployment process that writes live predictions is a separate step. The dashboard intentionally shows an empty state until predictions are available.

## Preview

Open `index.html` from a static web server. Supabase Auth redirect URLs must include the final dashboard origin before sign-in will work.

## Important

The model is a baseline candidate, not a proven betting system. Historical holdout metrics are descriptive and do not guarantee future performance.


Dashboard source validation is run by the GitHub Actions workflow in `.github/workflows/validate-dashboard.yml`.
