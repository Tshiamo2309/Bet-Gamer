-- Preserve fixture calendar dates separately from kickoff timestamps.
-- Date-only historical sources must never be represented as invented midnight kickoffs.
ALTER TABLE public.fixtures
  ADD COLUMN IF NOT EXISTS match_date date,
  ADD COLUMN IF NOT EXISTS kickoff_precision text NOT NULL DEFAULT 'exact';

UPDATE public.fixtures
SET match_date = (kickoff_at AT TIME ZONE 'UTC')::date
WHERE match_date IS NULL AND kickoff_at IS NOT NULL;

ALTER TABLE public.fixtures
  ALTER COLUMN kickoff_at DROP NOT NULL;

ALTER TABLE public.fixtures
  DROP CONSTRAINT IF EXISTS fixtures_kickoff_precision_check;

ALTER TABLE public.fixtures
  ADD CONSTRAINT fixtures_kickoff_precision_check
  CHECK (kickoff_precision IN ('exact', 'date_only'));

ALTER TABLE public.fixtures
  ADD CONSTRAINT fixtures_match_date_required
  CHECK (match_date IS NOT NULL OR kickoff_at IS NOT NULL);

DROP INDEX IF EXISTS public.unique_fixture_match_identity;

CREATE UNIQUE INDEX unique_fixture_match_identity
ON public.fixtures (
  competition_id,
  competition_season_id,
  home_team_id,
  away_team_id,
  match_date,
  COALESCE(kickoff_at, '-infinity'::timestamptz)
);
