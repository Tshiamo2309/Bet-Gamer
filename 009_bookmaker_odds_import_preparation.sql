
-- ============================================================
-- BET GAMER
-- MIGRATION 009
-- BOOKMAKER ODDS IMPORT PREPARATION
-- ============================================================

BEGIN;

-- 1. Add odds phase identification.
-- Existing records will be classified as unknown.

ALTER TABLE public.bookmaker_odds
ADD COLUMN IF NOT EXISTS odds_phase TEXT NOT NULL DEFAULT 'unknown';

-- 2. Restrict odds phase to supported values.

ALTER TABLE public.bookmaker_odds
DROP CONSTRAINT IF EXISTS bookmaker_odds_odds_phase_check;

ALTER TABLE public.bookmaker_odds
ADD CONSTRAINT bookmaker_odds_odds_phase_check
CHECK (
    odds_phase IN ('opening', 'closing', 'unknown')
);

-- 3. Expand supported markets to include Over and Under
-- for goal lines 0.5, 1.5, 2.5, 3.5 and 4.5.

ALTER TABLE public.bookmaker_odds
DROP CONSTRAINT IF EXISTS bookmaker_odds_market_check;

ALTER TABLE public.bookmaker_odds
ADD CONSTRAINT bookmaker_odds_market_check
CHECK (
    market IN (
        'over_0_5',
        'under_0_5',
        'over_1_5',
        'under_1_5',
        'over_2_5',
        'under_2_5',
        'over_3_5',
        'under_3_5',
        'over_4_5',
        'under_4_5'
    )
);

-- 4. Link odds records to their import batches.

ALTER TABLE public.bookmaker_odds
ADD COLUMN IF NOT EXISTS import_batch_id UUID;

-- Add foreign key only if it does not already exist.

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1
        FROM pg_constraint
        WHERE conname = 'bookmaker_odds_import_batch_id_fkey'
          AND conrelid = 'public.bookmaker_odds'::regclass
    ) THEN
        ALTER TABLE public.bookmaker_odds
        ADD CONSTRAINT bookmaker_odds_import_batch_id_fkey
        FOREIGN KEY (import_batch_id)
        REFERENCES public.data_import_batches(id)
        ON DELETE SET NULL;
    END IF;
END;
$$;

-- 5. Add a source-specific key for idempotent imports.

ALTER TABLE public.bookmaker_odds
ADD COLUMN IF NOT EXISTS source_odds_key TEXT;

-- A source cannot insert the same identified odds record twice.

CREATE UNIQUE INDEX IF NOT EXISTS
idx_bookmaker_odds_source_key
ON public.bookmaker_odds (
    data_source_id,
    source_odds_key
)
WHERE source_odds_key IS NOT NULL
  AND data_source_id IS NOT NULL;

-- 6. Index import batch references.

CREATE INDEX IF NOT EXISTS
idx_bookmaker_odds_import_batch
ON public.bookmaker_odds (import_batch_id);

-- 7. Document the purpose of the new fields.

COMMENT ON COLUMN public.bookmaker_odds.odds_phase IS
'Identifies whether odds represent opening, closing or an unknown phase.';

COMMENT ON COLUMN public.bookmaker_odds.import_batch_id IS
'Links the odds record to the batch that imported it.';

COMMENT ON COLUMN public.bookmaker_odds.source_odds_key IS
'Stable source-specific identifier used to prevent duplicate odds imports.';

COMMIT;

-- ============================================================
-- END OF MIGRATION 009
-- ============================================================
