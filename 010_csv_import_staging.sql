
-- ============================================================
-- BET GAMER
-- MIGRATION 010: CSV IMPORT STAGING
-- ============================================================

CREATE TABLE IF NOT EXISTS public.csv_import_staging (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    import_batch_id UUID NOT NULL
        REFERENCES public.data_import_batches(id)
        ON DELETE CASCADE,

    row_number INTEGER NOT NULL
        CHECK (row_number > 0),

    raw_row JSONB NOT NULL
        CHECK (jsonb_typeof(raw_row) = 'object'),

    validation_status TEXT NOT NULL DEFAULT 'pending'
        CHECK (
            validation_status IN (
                'pending',
                'accepted',
                'rejected',
                'duplicate'
            )
        ),

    validation_errors JSONB NOT NULL DEFAULT '[]'::jsonb
        CHECK (jsonb_typeof(validation_errors) = 'array'),

    source_match_key TEXT,

    validated_at TIMESTAMPTZ,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT csv_import_staging_batch_row_unique
        UNIQUE (import_batch_id, row_number)
);

-- Index for retrieving all records belonging to an import batch.
CREATE INDEX IF NOT EXISTS idx_csv_staging_import_batch
ON public.csv_import_staging (import_batch_id);

-- Index for filtering records by validation status.
CREATE INDEX IF NOT EXISTS idx_csv_staging_validation_status
ON public.csv_import_staging (import_batch_id, validation_status);

-- Index for finding duplicate source match keys.
CREATE INDEX IF NOT EXISTS idx_csv_staging_source_match_key
ON public.csv_import_staging (source_match_key)
WHERE source_match_key IS NOT NULL;

-- Enable Row Level Security.
-- No public or authenticated access policies are created.
-- The future trusted backend will manage staging records.
ALTER TABLE public.csv_import_staging
ENABLE ROW LEVEL SECURITY;

COMMENT ON TABLE public.csv_import_staging IS
'Temporary staging area for Football-Data CSV records before validation and import.';

COMMENT ON COLUMN public.csv_import_staging.raw_row IS
'Original parsed CSV record stored as JSONB without modifying the source values.';

COMMENT ON COLUMN public.csv_import_staging.validation_errors IS
'Array containing validation errors identified for this CSV record.';

COMMENT ON COLUMN public.csv_import_staging.validation_status IS
'Record validation state: pending, accepted, rejected or duplicate.';

-- ============================================================
-- END OF MIGRATION 010
-- ============================================================
