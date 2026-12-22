
-- ============================================================
-- BET GAMER
-- Initial Database Foundation
-- Version: 001
-- ============================================================

CREATE EXTENSION IF NOT EXISTS pgcrypto;

-- ============================================================
-- 1. DATA SOURCES
-- ============================================================

CREATE TABLE IF NOT EXISTS public.data_sources (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    source_name TEXT NOT NULL UNIQUE,
    source_type TEXT NOT NULL,
    website_url TEXT,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    terms_reviewed BOOLEAN NOT NULL DEFAULT FALSE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- ============================================================
-- 2. DATA COLLECTION HISTORY
-- ============================================================

CREATE TABLE IF NOT EXISTS public.collection_runs (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    data_source_id UUID REFERENCES public.data_sources(id),
    collection_type TEXT NOT NULL,
    status TEXT NOT NULL DEFAULT 'pending',
    records_found INTEGER NOT NULL DEFAULT 0,
    records_saved INTEGER NOT NULL DEFAULT 0,
    error_message TEXT,
    started_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    completed_at TIMESTAMPTZ
);

-- ============================================================
-- 3. COMPETITIONS
-- ============================================================

CREATE TABLE IF NOT EXISTS public.competitions (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    competition_name TEXT NOT NULL,
    country TEXT NOT NULL,
    competition_type TEXT NOT NULL DEFAULT 'league',
    season TEXT,
    external_id TEXT,
    data_source_id UUID REFERENCES public.data_sources(id),
    betway_available BOOLEAN NOT NULL DEFAULT FALSE,
    data_supported BOOLEAN NOT NULL DEFAULT FALSE,
    prediction_ready BOOLEAN NOT NULL DEFAULT FALSE,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    last_checked_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (competition_name, country, season)
);

-- ============================================================
-- 4. TEAMS
-- ============================================================

CREATE TABLE IF NOT EXISTS public.teams (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    team_name TEXT NOT NULL,
    country TEXT,
    external_id TEXT,
    data_source_id UUID REFERENCES public.data_sources(id),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (team_name, country)
);

-- ============================================================
-- 5. FIXTURES AND RESULTS
-- ============================================================

CREATE TABLE IF NOT EXISTS public.fixtures (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    competition_id UUID NOT NULL REFERENCES public.competitions(id),
    home_team_id UUID NOT NULL REFERENCES public.teams(id),
    away_team_id UUID NOT NULL REFERENCES public.teams(id),
    external_id TEXT,
    kickoff_at TIMESTAMPTZ NOT NULL,
    match_status TEXT NOT NULL DEFAULT 'scheduled',
    home_score INTEGER,
    away_score INTEGER,
    data_source_id UUID REFERENCES public.data_sources(id),
    last_updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CHECK (home_team_id <> away_team_id),
    CHECK (home_score IS NULL OR home_score >= 0),
    CHECK (away_score IS NULL OR away_score >= 0)
);

-- ============================================================
-- 6. TEAM MATCH STATISTICS
-- ============================================================

CREATE TABLE IF NOT EXISTS public.team_match_stats (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    fixture_id UUID NOT NULL REFERENCES public.fixtures(id) ON DELETE CASCADE,
    team_id UUID NOT NULL REFERENCES public.teams(id),
    is_home BOOLEAN NOT NULL,
    goals_scored NUMERIC(5,2),
    goals_conceded NUMERIC(5,2),
    expected_goals NUMERIC(7,3),
    expected_goals_against NUMERIC(7,3),
    shots INTEGER,
    shots_on_target INTEGER,
    possession NUMERIC(5,2),
    corners INTEGER,
    data_source_id UUID REFERENCES public.data_sources(id),
    collected_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (fixture_id, team_id)
);

-- ============================================================
-- 7. BOOKMAKER ODDS
-- ============================================================

CREATE TABLE IF NOT EXISTS public.bookmaker_odds (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    fixture_id UUID NOT NULL REFERENCES public.fixtures(id) ON DELETE CASCADE,
    bookmaker TEXT NOT NULL DEFAULT 'Betway',
    market TEXT NOT NULL,
    selection TEXT NOT NULL,
    decimal_odds NUMERIC(10,3) NOT NULL,
    captured_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    data_source_id UUID REFERENCES public.data_sources(id),
    CHECK (decimal_odds > 1),
    CHECK (market IN (
        'over_0_5',
        'over_1_5',
        'over_2_5',
        'over_3_5',
        'over_4_5'
    ))
);

-- ============================================================
-- 8. PREDICTIONS
-- ============================================================

CREATE TABLE IF NOT EXISTS public.predictions (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    fixture_id UUID NOT NULL REFERENCES public.fixtures(id) ON DELETE CASCADE,
    market TEXT NOT NULL,
    predicted_probability NUMERIC(7,4) NOT NULL,
    bookmaker_odds NUMERIC(10,3),
    implied_probability NUMERIC(7,4),
    probability_difference NUMERIC(7,4),
    model_version TEXT,
    confidence_level TEXT,
    recommendation TEXT NOT NULL DEFAULT 'pending',
    calculated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CHECK (predicted_probability >= 0 AND predicted_probability <= 1),
    CHECK (market IN (
        'over_0_5',
        'over_1_5',
        'over_2_5',
        'over_3_5',
        'over_4_5'
    ))
);

-- ============================================================
-- 9. BETTING RECORDS
-- ============================================================

CREATE TABLE IF NOT EXISTS public.bets (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    bet_reference TEXT UNIQUE,
    bet_type TEXT NOT NULL DEFAULT 'single',
    stake NUMERIC(12,2) NOT NULL,
    combined_odds NUMERIC(10,3),
    potential_return NUMERIC(12,2),
    actual_return NUMERIC(12,2),
    status TEXT NOT NULL DEFAULT 'pending',
    placed_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    settled_at TIMESTAMPTZ,
    notes TEXT,
    CHECK (stake > 0)
);

-- ============================================================
-- 10. BET SELECTIONS
-- ============================================================

CREATE TABLE IF NOT EXISTS public.bet_selections (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    bet_id UUID NOT NULL REFERENCES public.bets(id) ON DELETE CASCADE,
    fixture_id UUID NOT NULL REFERENCES public.fixtures(id),
    market TEXT NOT NULL,
    odds NUMERIC(10,3) NOT NULL,
    selection_status TEXT NOT NULL DEFAULT 'pending',
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CHECK (odds > 1),
    CHECK (market IN (
        'over_0_5',
        'over_1_5',
        'over_2_5',
        'over_3_5',
        'over_4_5'
    ))
);

-- ============================================================
-- 11. INDEXES
-- ============================================================

CREATE INDEX IF NOT EXISTS idx_competitions_active
ON public.competitions(is_active, country);

CREATE INDEX IF NOT EXISTS idx_fixtures_kickoff
ON public.fixtures(kickoff_at);

CREATE INDEX IF NOT EXISTS idx_fixtures_competition
ON public.fixtures(competition_id);

CREATE INDEX IF NOT EXISTS idx_fixtures_status
ON public.fixtures(match_status);

CREATE INDEX IF NOT EXISTS idx_team_stats_team
ON public.team_match_stats(team_id);

CREATE INDEX IF NOT EXISTS idx_odds_fixture
ON public.bookmaker_odds(fixture_id, captured_at DESC);

CREATE INDEX IF NOT EXISTS idx_predictions_fixture
ON public.predictions(fixture_id, calculated_at DESC);

CREATE INDEX IF NOT EXISTS idx_bets_status
ON public.bets(status);

CREATE INDEX IF NOT EXISTS idx_collection_runs_source
ON public.collection_runs(data_source_id, started_at DESC);

-- ============================================================
-- 12. PRIVATE DATABASE ACCESS
-- ============================================================

ALTER TABLE public.data_sources ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.collection_runs ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.competitions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.teams ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.fixtures ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.team_match_stats ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.bookmaker_odds ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.predictions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.bets ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.bet_selections ENABLE ROW LEVEL SECURITY;

DO $$
DECLARE
    table_name TEXT;
BEGIN
    FOREACH table_name IN ARRAY ARRAY[
        'data_sources',
        'collection_runs',
        'competitions',
        'teams',
        'fixtures',
        'team_match_stats',
        'bookmaker_odds',
        'predictions',
        'bets',
        'bet_selections'
    ]
    LOOP
        EXECUTE FORMAT(
            'CREATE POLICY "Private authenticated access"
             ON public.%I
             FOR ALL
             TO authenticated
             USING (true)
             WITH CHECK (true)',
            table_name
        );
    END LOOP;
END $$;

-- ============================================================
-- END OF INITIAL DATABASE FOUNDATION
-- ============================================================
