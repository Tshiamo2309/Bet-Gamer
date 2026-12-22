-- ============================================================
-- BET GAMER
-- MIGRATION 004: COMPETITION DATA COVERAGE
-- ============================================================

BEGIN;

CREATE TABLE IF NOT EXISTS public.competition_data_coverage (

    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    competition_id UUID NOT NULL
        REFERENCES public.competitions(id)
        ON DELETE CASCADE,

    data_source_id UUID NOT NULL
        REFERENCES public.data_sources(id),

    coverage_status TEXT NOT NULL DEFAULT 'pending'
        CHECK (
            coverage_status IN (
                'pending',
                'available',
                'insufficient',
                'unavailable',
                'restricted'
            )
        ),

    earliest_season TEXT,
    latest_season TEXT,

    seasons_available INTEGER DEFAULT 0,
    matches_available INTEGER DEFAULT 0,

    supports_fixtures BOOLEAN DEFAULT FALSE,
    supports_results BOOLEAN DEFAULT FALSE,
    supports_xg BOOLEAN DEFAULT FALSE,
    supports_shots BOOLEAN DEFAULT FALSE,
    supports_possession BOOLEAN DEFAULT FALSE,
    supports_corners BOOLEAN DEFAULT FALSE,

    usage_permitted BOOLEAN DEFAULT NULL,
    permission_notes TEXT,

    source_url TEXT,
    assessment_notes TEXT,

    last_checked_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT unique_competition_data_source
        UNIQUE (competition_id, data_source_id),

    CONSTRAINT valid_season_count
        CHECK (seasons_available >= 0),

    CONSTRAINT valid_match_count
        CHECK (matches_available >= 0)
);

-- Indexes
CREATE INDEX IF NOT EXISTS idx_coverage_competition
ON public.competition_data_coverage (competition_id);

CREATE INDEX IF NOT EXISTS idx_coverage_source
ON public.competition_data_coverage (data_source_id);

CREATE INDEX IF NOT EXISTS idx_coverage_status
ON public.competition_data_coverage (coverage_status);

-- Row Level Security
ALTER TABLE public.competition_data_coverage
ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Private authenticated access"
ON public.competition_data_coverage;

CREATE POLICY "Private authenticated access"
ON public.competition_data_coverage
FOR ALL
TO authenticated
USING (true)
WITH CHECK (true);

-- Documentation
COMMENT ON TABLE public.competition_data_coverage IS
'Tracks historical football data availability and permissions for every competition and data source.';

COMMENT ON COLUMN public.competition_data_coverage.usage_permitted IS
'NULL means permission has not yet been established.';

COMMENT ON COLUMN public.competition_data_coverage.coverage_status IS
'Assessment of historical data availability for this competition and source.';

COMMIT;
