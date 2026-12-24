-- Bet Gamer single-owner access gate.
-- This is a repeatable security runbook for the existing hosted project.
-- It does not create an owner account or grant access to any user.
-- After the owner creates their Supabase Auth account, add that user's UUID:
--   INSERT INTO public.bet_gamer_access (user_id) VALUES ('OWNER-AUTH-USER-UUID');

BEGIN;

CREATE TABLE IF NOT EXISTS public.bet_gamer_access (
  user_id uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  is_active boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE public.bet_gamer_access ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.bet_gamer_access FROM anon, authenticated;
GRANT SELECT ON TABLE public.bet_gamer_access TO authenticated;

DROP POLICY IF EXISTS "Bet Gamer owner can read own access" ON public.bet_gamer_access;
CREATE POLICY "Bet Gamer owner can read own access"
ON public.bet_gamer_access
FOR SELECT TO authenticated
USING ((SELECT auth.uid()) = user_id AND is_active IS TRUE);

DO $$
DECLARE
  t text;
BEGIN
  FOREACH t IN ARRAY ARRAY[
    'data_sources',
    'collection_runs',
    'competitions',
    'teams',
    'fixtures',
    'team_match_stats',
    'bookmaker_odds',
    'predictions',
    'bets',
    'bet_selections',
    'competition_seasons',
    'competition_source_mappings',
    'competition_data_coverage',
    'data_import_batches',
    'fixture_source_records'
  ]
  LOOP
    EXECUTE format('DROP POLICY IF EXISTS %I ON public.%I', 'Private authenticated access', t);
    EXECUTE format('DROP POLICY IF EXISTS %I ON public.%I', 'Approved Bet Gamer owner only', t);
    EXECUTE format(
      'CREATE POLICY %I ON public.%I FOR ALL TO authenticated USING (
         EXISTS (SELECT 1 FROM public.bet_gamer_access a
                 WHERE a.user_id = (SELECT auth.uid()) AND a.is_active IS TRUE)
       ) WITH CHECK (
         EXISTS (SELECT 1 FROM public.bet_gamer_access a
                 WHERE a.user_id = (SELECT auth.uid()) AND a.is_active IS TRUE)
       )',
      'Approved Bet Gamer owner only', t
    );
  END LOOP;
END $$;

-- Internal tables with no client-facing policies stay closed.
ALTER TABLE public.competition_season_source_coverage ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.dataset_audit_wfd_date_reconciliation ENABLE ROW LEVEL SECURITY;

-- Views that read app tables must obey the underlying table policies.
ALTER VIEW public.bet_settlement_history SET (security_invoker = true);
ALTER VIEW public.prediction_market_performance SET (security_invoker = true);
ALTER VIEW public.prediction_performance_summary SET (security_invoker = true);

-- Audit-only views are not part of the browser application.
REVOKE ALL ON public.dataset_audit_match_reconciliation FROM anon, authenticated;
REVOKE ALL ON public.dataset_audit_source_coverage FROM anon, authenticated;

COMMIT;
