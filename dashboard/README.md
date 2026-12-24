# Bet Gamer dashboard

This is a responsive, browser-based dashboard for the private Bet Gamer project.

## Features

- Supabase email/password sign-in.
- Overview of upcoming production fixtures, available predictions, pending multiples, and settled total payout.
- Displays all five Over Goals markets.
- Allows a market to be selected only when its model probability is at least 80% and valid bookmaker odds are present.
- Builds one multiple from the selected markets using any stake amount entered by the user.
- Saves the bet and its selections to Supabase.
- Allows manual entry of actual total payout or cash-out. The dashboard displays total payout, not profit.
- Shows the historical candidate model's holdout evaluation.
- Known import/test fixtures are hidden from the dashboard.

## Supabase security

The browser uses the project's **publishable** key only. Never put a Supabase secret/service-role key in this folder.

A database access gate is now in place: signed-in users can access production tables only if their Auth user ID has an active row in `public.bet_gamer_access`. The access table has no owner row yet because the project currently has no Auth users. This means no signed-in account has data access until the owner account is created and explicitly approved. The gate prevents unrelated sign-ups from reading or changing Bet Gamer data.

To finish account setup:
1. Create the owner's account under Supabase Dashboard → Authentication → Users.
2. Tell the assistant that the account has been created. The owner ID can then be looked up securely and added to `public.bet_gamer_access`.
3. Add the final dashboard origin to Supabase Auth's allowed redirect URLs before sign-in.

The access gate is applied to the app-facing tables. Internal audit-only tables remain unavailable through client policies. Never publish the dashboard until the intended owner account has been approved.

## Model status

The model artifact has been trained and evaluated, but the live inference/deployment process that writes predictions to `public.predictions` is a separate step. The production predictions table is currently empty, so the dashboard intentionally shows an empty state until live predictions are generated.

## Preview

Open `index.html` from a static web server. Supabase Auth redirect URLs must include the final dashboard origin before sign-in will work.

The JavaScript syntax is checked by the GitHub Actions workflow in `.github/workflows/validate-dashboard.yml`.

## Important

The model is a baseline candidate, not a proven betting system. Historical holdout metrics are descriptive and do not guarantee future performance.
