-- Enforce honest fixture time precision after the historical backfill.
ALTER TABLE public.fixtures
  ALTER COLUMN match_date SET NOT NULL;

ALTER TABLE public.fixtures
  ADD CONSTRAINT fixtures_kickoff_precision_consistency
  CHECK (
    (kickoff_precision = 'exact' AND kickoff_at IS NOT NULL)
    OR
    (kickoff_precision = 'date_only' AND kickoff_at IS NULL)
  );
