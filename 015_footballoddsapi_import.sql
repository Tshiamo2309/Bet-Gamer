-- Bet Gamer: FootballOddsAPI free demo odds import.
-- The source is restricted to private personal use under its terms.

INSERT INTO public.data_sources
  (source_name, source_type, website_url, terms_reviewed, license_name, terms_url,
   permission_status, commercial_use_allowed, attribution_required,
   automated_download_allowed, data_categories, attribution_text,
   usage_restrictions, permission_review_notes, last_terms_reviewed_at)
SELECT
  'FootballOddsAPI demo', 'bookmaker_odds_api', 'https://footballoddsapi.com/', true,
  'FootballOddsAPI Terms of Service', 'https://footballoddsapi.com/terms',
  'restricted', false, false, true,
  ARRAY['prematch football over/under odds'],
  'Source: FootballOddsAPI (demo feed; 15-minute delay).',
  'Personal use in the private Bet Gamer dashboard only. Do not resell, redistribute, or pass the odds data to third parties. Demo feed is delayed by 15 minutes; full /odds requests no more than once per minute.',
  'Terms reviewed 24 December 2026. Free demo key requires no registration. Keep dashboard access owner-only.',
  now()
WHERE NOT EXISTS (
  SELECT 1 FROM public.data_sources WHERE source_name='FootballOddsAPI demo'
);

GRANT SELECT ON public.bookmaker_odds TO authenticated;
GRANT SELECT, INSERT, UPDATE ON public.bookmaker_odds TO bet_gamer_prediction_publisher;

DROP POLICY IF EXISTS "Dedicated odds importer can read bookmaker odds" ON public.bookmaker_odds;
CREATE POLICY "Dedicated odds importer can read bookmaker odds"
ON public.bookmaker_odds FOR SELECT TO bet_gamer_prediction_publisher USING (true);

DROP POLICY IF EXISTS "Dedicated odds importer can insert bookmaker odds" ON public.bookmaker_odds;
CREATE POLICY "Dedicated odds importer can insert bookmaker odds"
ON public.bookmaker_odds FOR INSERT TO bet_gamer_prediction_publisher WITH CHECK (true);

DROP POLICY IF EXISTS "Dedicated odds importer can update bookmaker odds" ON public.bookmaker_odds;
CREATE POLICY "Dedicated odds importer can update bookmaker odds"
ON public.bookmaker_odds FOR UPDATE TO bet_gamer_prediction_publisher
USING (true) WITH CHECK (true);
