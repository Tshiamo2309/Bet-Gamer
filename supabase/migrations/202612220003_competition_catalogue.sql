-- ============================================================
-- BET GAMER
-- MIGRATION 003: VERIFIED EUROPEAN MEN'S COMPETITION CATALOGUE
-- ============================================================

BEGIN;

-- 1. Add explicit Betway availability status
ALTER TABLE public.competitions
ADD COLUMN IF NOT EXISTS betway_availability_status TEXT
NOT NULL DEFAULT 'pending';

-- 2. Add status validation
DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1
        FROM pg_constraint
        WHERE conname = 'competitions_betway_status_check'
          AND conrelid = 'public.competitions'::regclass
    ) THEN
        ALTER TABLE public.competitions
        ADD CONSTRAINT competitions_betway_status_check
        CHECK (
            betway_availability_status IN (
                'pending',
                'available',
                'unavailable'
            )
        );
    END IF;
END
$$;

-- 3. Synchronise status for any existing competitions
UPDATE public.competitions
SET betway_availability_status =
    CASE
        WHEN betway_available = TRUE THEN 'available'
        ELSE 'pending'
    END;

-- 4. Prepare the verified competition catalogue
WITH catalogue (
    competition_name,
    country,
    competition_type
) AS (
    VALUES

    -- --------------------------------------------------------
    -- ENGLAND: 8
    -- --------------------------------------------------------
    ('Premier League', 'England', 'league'),
    ('Championship', 'England', 'league'),
    ('League One', 'England', 'league'),
    ('League Two', 'England', 'league'),
    ('National League', 'England', 'league'),
    ('FA Cup', 'England', 'cup'),
    ('EFL Cup', 'England', 'cup'),
    ('EFL Trophy', 'England', 'cup'),

    -- --------------------------------------------------------
    -- SPAIN: 7
    -- --------------------------------------------------------
    ('LaLiga', 'Spain', 'league'),
    ('LaLiga 2', 'Spain', 'league'),
    ('Primera Federacion', 'Spain', 'league'),
    ('Copa Del Rey', 'Spain', 'cup'),
    ('Supercopa', 'Spain', 'cup'),
    ('Copa Catalunya', 'Spain', 'cup'),
    ('U19 Division de Honor Juvenil', 'Spain', 'league'),

    -- --------------------------------------------------------
    -- GERMANY: 4
    -- --------------------------------------------------------
    ('Bundesliga', 'Germany', 'league'),
    ('2 Bundesliga', 'Germany', 'league'),
    ('3. Liga', 'Germany', 'league'),
    ('DFB Pokal', 'Germany', 'cup'),

    -- --------------------------------------------------------
    -- ITALY: 8
    -- --------------------------------------------------------
    ('Serie A', 'Italy', 'league'),
    ('Serie B', 'Italy', 'league'),
    ('Serie C - Group A', 'Italy', 'league'),
    ('Serie C - Group B', 'Italy', 'league'),
    ('Serie C - Group C', 'Italy', 'league'),
    ('Coppa Italia', 'Italy', 'cup'),
    ('Coppa Italia Serie C', 'Italy', 'cup'),
    ('Supercoppa', 'Italy', 'cup'),

    -- --------------------------------------------------------
    -- FRANCE: 4
    -- --------------------------------------------------------
    ('Ligue 1', 'France', 'league'),
    ('Ligue 2', 'France', 'league'),
    ('Ligue 3', 'France', 'league'),
    ('Coupe de France', 'France', 'cup'),

    -- --------------------------------------------------------
    -- PORTUGAL: 5
    -- --------------------------------------------------------
    ('Liga Portugal', 'Portugal', 'league'),
    ('Liga Portugal 2', 'Portugal', 'league'),
    ('Taca de Portugal', 'Portugal', 'cup'),
    ('League Cup', 'Portugal', 'cup'),
    ('U23 Liga Next Gen', 'Portugal', 'league'),

    -- --------------------------------------------------------
    -- NETHERLANDS: 3
    -- --------------------------------------------------------
    ('Eredivisie', 'Netherlands', 'league'),
    ('Eerste Divisie', 'Netherlands', 'league'),
    ('KNVB Beker', 'Netherlands', 'cup'),

    -- --------------------------------------------------------
    -- SCOTLAND: 2
    -- --------------------------------------------------------
    ('Premiership', 'Scotland', 'league'),
    ('Championship', 'Scotland', 'league'),

    -- --------------------------------------------------------
    -- UEFA INTERNATIONAL: 3
    -- --------------------------------------------------------
    ('UEFA Nations League', 'Europe', 'international'),
    ('UEFA Euro', 'Europe', 'international'),
    ('UEFA Euro Qualification', 'Europe', 'international'),

    -- --------------------------------------------------------
    -- UEFA INTERNATIONAL CLUBS: 3
    -- --------------------------------------------------------
    ('UEFA Champions League', 'Europe', 'international_club'),
    ('UEFA Europa League', 'Europe', 'international_club'),
    ('UEFA Conference League', 'Europe', 'international_club')
)

-- 5. Insert without creating duplicate catalogue entries
INSERT INTO public.competitions (
    competition_name,
    country,
    competition_type,
    betway_available,
    betway_availability_status,
    data_supported,
    prediction_ready,
    is_active
)
SELECT
    c.competition_name,
    c.country,
    c.competition_type,
    TRUE,
    'available',
    FALSE,
    FALSE,
    TRUE
FROM catalogue c
WHERE NOT EXISTS (
    SELECT 1
    FROM public.competitions existing
    WHERE LOWER(existing.competition_name) =
          LOWER(c.competition_name)
      AND LOWER(existing.country) =
          LOWER(c.country)
      AND existing.season IS NULL
);

COMMIT;
