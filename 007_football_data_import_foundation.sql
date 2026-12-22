
-- ============================================================
-- BET GAMER
-- MIGRATION 007: FOOTBALL DATA IMPORT FOUNDATION
-- ============================================================

BEGIN;

-- ============================================================
-- 1. COMPETITION SEASONS
-- ============================================================

CREATE TABLE public.competition_seasons (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    competition_id UUID NOT NULL
        REFERENCES public.competitions(id)
        ON DELETE CASCADE,

    season_name TEXT NOT NULL,

    start_date DATE,
    end_date DATE,

    season_status TEXT NOT NULL DEFAULT 'upcoming'
        CHECK (
            season_status IN (
                'upcoming',
                'ongoing',
                'completed'
            )
        ),

    completeness_status TEXT NOT NULL DEFAULT 'pending'
        CHECK (
            completeness_status IN (
                'pending',
                'incomplete',
                'complete',
                'insufficient'
            )
        ),

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT unique_competition_season
        UNIQUE (competition_id, season_name),

    CONSTRAINT valid_season_dates
        CHECK (
            start_date IS NULL
            OR end_date IS NULL
            OR end_date >= start_date
        ),

    CONSTRAINT unique_season_reference
        UNIQUE (id, competition_id)
);

CREATE INDEX idx_competition_seasons_competition
    ON public.competition_seasons (competition_id);

CREATE INDEX idx_competition_seasons_status
    ON public.competition_seasons (season_status);


-- ============================================================
-- 2. FIXTURES: SEASON AND HALF-TIME SCORES
-- ============================================================

ALTER TABLE public.fixtures
    ADD COLUMN competition_season_id UUID;

ALTER TABLE public.fixtures
    ADD COLUMN halftime_home_score INTEGER;

ALTER TABLE public.fixtures
    ADD COLUMN halftime_away_score INTEGER;

-- Required for composite foreign-key validation.

ALTER TABLE public.fixtures
    ADD CONSTRAINT unique_fixture_competition_reference
    UNIQUE (id, competition_id);

-- A fixture's season must belong to its competition.

ALTER TABLE public.fixtures
    ADD CONSTRAINT fixtures_season_competition_fkey
    FOREIGN KEY (competition_season_id, competition_id)
    REFERENCES public.competition_seasons (id, competition_id);

ALTER TABLE public.fixtures
    ADD CONSTRAINT fixtures_halftime_home_score_check
    CHECK (
        halftime_home_score IS NULL
        OR halftime_home_score >= 0
    );

ALTER TABLE public.fixtures
    ADD CONSTRAINT fixtures_halftime_away_score_check
    CHECK (
        halftime_away_score IS NULL
        OR halftime_away_score >= 0
    );

CREATE INDEX idx_fixtures_season
    ON public.fixtures (competition_season_id);


-- ============================================================
-- 3. DATA IMPORT BATCHES
-- ============================================================

CREATE TABLE public.data_import_batches (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    data_source_id UUID NOT NULL
        REFERENCES public.data_sources(id),

    competition_id UUID NOT NULL
        REFERENCES public.competitions(id),

    competition_season_id UUID NOT NULL,

    collection_run_id UUID
        REFERENCES public.collection_runs(id)
        ON DELETE SET NULL,

    original_file_name TEXT,

    file_checksum TEXT,

    import_status TEXT NOT NULL DEFAULT 'pending'
        CHECK (
            import_status IN (
                'pending',
                'validating',
                'completed',
                'completed_with_errors',
                'failed'
            )
        ),

    records_found INTEGER NOT NULL DEFAULT 0,
    records_imported INTEGER NOT NULL DEFAULT 0,
    records_rejected INTEGER NOT NULL DEFAULT 0,
    records_duplicated INTEGER NOT NULL DEFAULT 0,

    error_summary TEXT,

    started_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    completed_at TIMESTAMPTZ,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT import_counts_nonnegative
        CHECK (
            records_found >= 0
            AND records_imported >= 0
            AND records_rejected >= 0
            AND records_duplicated >= 0
        ),

    CONSTRAINT import_batch_season_competition_fkey
        FOREIGN KEY (competition_season_id, competition_id)
        REFERENCES public.competition_seasons (id, competition_id)
);

CREATE INDEX idx_import_batches_source
    ON public.data_import_batches (
        data_source_id,
        started_at DESC
    );

CREATE INDEX idx_import_batches_competition_season
    ON public.data_import_batches (
        competition_id,
        competition_season_id
    );

CREATE INDEX idx_import_batches_status
    ON public.data_import_batches (import_status);

CREATE INDEX idx_import_batches_checksum
    ON public.data_import_batches (
        data_source_id,
        file_checksum
    );


-- ============================================================
-- 4. FIXTURE SOURCE RECORDS
-- ============================================================

CREATE TABLE public.fixture_source_records (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    fixture_id UUID NOT NULL,

    competition_id UUID NOT NULL,

    data_source_id UUID NOT NULL
        REFERENCES public.data_sources(id),

    competition_season_id UUID NOT NULL,

    import_batch_id UUID
        REFERENCES public.data_import_batches(id)
        ON DELETE SET NULL,

    external_match_id TEXT,

    source_match_key TEXT NOT NULL,

    source_competition_code TEXT,

    source_home_team_name TEXT,
    source_away_team_name TEXT,

    source_kickoff_at TIMESTAMPTZ,

    source_record_created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    -- Prevent the same source match being registered twice.

    CONSTRAINT unique_source_match
        UNIQUE (data_source_id, source_match_key),

    -- Ensure the fixture belongs to the recorded competition.

    CONSTRAINT source_record_fixture_competition_fkey
        FOREIGN KEY (fixture_id, competition_id)
        REFERENCES public.fixtures (id, competition_id)
        ON DELETE CASCADE,

    -- Ensure the season belongs to that competition.

    CONSTRAINT source_record_season_competition_fkey
        FOREIGN KEY (competition_season_id, competition_id)
        REFERENCES public.competition_seasons (id, competition_id)
);

CREATE INDEX idx_fixture_source_records_fixture
    ON public.fixture_source_records (fixture_id);

CREATE INDEX idx_fixture_source_records_batch
    ON public.fixture_source_records (import_batch_id);

CREATE INDEX idx_fixture_source_records_season
    ON public.fixture_source_records (competition_season_id);

CREATE INDEX idx_fixture_source_records_external_id
    ON public.fixture_source_records (
        data_source_id,
        external_match_id
    );


-- ============================================================
-- 5. ROW LEVEL SECURITY
-- ============================================================

ALTER TABLE public.competition_seasons
    ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.data_import_batches
    ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.fixture_source_records
    ENABLE ROW LEVEL SECURITY;


CREATE POLICY "Private authenticated access"
    ON public.competition_seasons
    FOR ALL
    TO authenticated
    USING (true)
    WITH CHECK (true);


CREATE POLICY "Private authenticated access"
    ON public.data_import_batches
    FOR ALL
    TO authenticated
    USING (true)
    WITH CHECK (true);


CREATE POLICY "Private authenticated access"
    ON public.fixture_source_records
    FOR ALL
    TO authenticated
    USING (true)
    WITH CHECK (true);


-- ============================================================
-- 6. TABLE PERMISSIONS
-- ============================================================

GRANT SELECT, INSERT, UPDATE, DELETE
    ON public.competition_seasons
    TO authenticated;

GRANT SELECT, INSERT, UPDATE, DELETE
    ON public.data_import_batches
    TO authenticated;

GRANT SELECT, INSERT, UPDATE, DELETE
    ON public.fixture_source_records
    TO authenticated;


COMMIT;

-- ============================================================
-- END OF MIGRATION 007
-- ============================================================
