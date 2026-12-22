-- Bet Gamer
-- Migration 002: Competition source mapping

CREATE TABLE IF NOT EXISTS public.competition_source_mappings (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    competition_id UUID NOT NULL
        REFERENCES public.competitions(id)
        ON DELETE CASCADE,

    data_source_id UUID NOT NULL
        REFERENCES public.data_sources(id),

    external_competition_id TEXT NOT NULL,
    external_competition_name TEXT,

    season TEXT NOT NULL DEFAULT '',
    source_url TEXT,

    last_seen_at TIMESTAMPTZ DEFAULT NOW(),
    created_at TIMESTAMPTZ DEFAULT NOW(),

    CONSTRAINT unique_competition_source_mapping
        UNIQUE (
            data_source_id,
            external_competition_id,
            season
        )
);

-- Indexes
CREATE INDEX IF NOT EXISTS idx_comp_source_mapping_competition
ON public.competition_source_mappings (competition_id);

CREATE INDEX IF NOT EXISTS idx_comp_source_mapping_source
ON public.competition_source_mappings (data_source_id);

-- Enable Row Level Security
ALTER TABLE public.competition_source_mappings
ENABLE ROW LEVEL SECURITY;

-- Private authenticated access
DROP POLICY IF EXISTS "Private authenticated access"
ON public.competition_source_mappings;

CREATE POLICY "Private authenticated access"
ON public.competition_source_mappings
FOR ALL
TO authenticated
USING (true)
WITH CHECK (true);

-- Documentation
COMMENT ON TABLE public.competition_source_mappings IS
'Maps one Bet Gamer competition to its identifiers across different data sources.';

COMMENT ON COLUMN public.competition_source_mappings.external_competition_id IS
'Competition identifier used by the external data source.';

COMMENT ON COLUMN public.competition_source_mappings.season IS
'Season identifier used by the external data source.';
