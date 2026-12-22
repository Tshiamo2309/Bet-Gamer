
-- ============================================================
-- BET GAMER
-- MIGRATION 008
-- REGISTER FOOTBALL-DATA.CO.UK 2026-27 SEASONS
-- ============================================================

BEGIN;

-- ------------------------------------------------------------
-- 1. REGISTER THE SOURCE AND CURRENT SEASONS
-- ------------------------------------------------------------

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1
        FROM public.data_sources
        WHERE id = '7a6e62b1-c1b8-4d51-99e9-4b6751f16792'
          AND source_name = 'Football-Data.co.uk'
          AND permission_status = 'approved'
    ) THEN
        RAISE EXCEPTION
            'Approved Football-Data.co.uk source record not found.';
    END IF;

    IF (
        SELECT COUNT(*)
        FROM public.competitions
        WHERE id IN (
            'bc40e52d-f6c7-46cd-bc72-6f7da4d47774',
            '3efecabe-9341-4688-b3fc-9b344ec4b9aa',
            '37a35979-2fe7-4777-9796-8b8ffdd4ce47',
            'bbc71192-1c93-4a98-8570-c0f22b90b112',
            '6308829d-7297-4daf-88cb-bf700e8dcf1c',
            '74b6b550-43c3-4bec-9d7d-e3cbd9cb9341',
            '3d1f1dc5-ffe9-4fc1-a909-e4f131502aa9',
            'cab4b995-0da1-47b2-b4d1-7eb50ab7d785',
            '80031d86-afe1-42d8-9ca2-5752e07d4676',
            '1cbd5796-a0a3-4f85-be0e-9c2e3c08ff83',
            'cf2f211c-9b8b-4a1c-b637-bc23294dc158',
            '3a59920c-3beb-4dd7-8f07-5329d8f29df8',
            'acbb36a3-10cf-48b4-a4df-8fb806429a04',
            '42a07d86-566a-47cb-8dc7-7fc5a854c1f0',
            '2ad46f25-5cc8-49bf-b0fa-2b9ae64b0081',
            '3299d09a-1633-47ca-bcb8-ceba832b3db2',
            'ef2492ae-a1e7-4392-93c0-8f7504fa19f0'
        )
    ) <> 17 THEN
        RAISE EXCEPTION
            'Expected 17 existing competition records.';
    END IF;
END $$;


INSERT INTO public.competition_seasons (
    competition_id,
    season_name,
    season_status,
    completeness_status
)
VALUES
('bc40e52d-f6c7-46cd-bc72-6f7da4d47774', '2026-27', 'ongoing', 'pending'),
('3efecabe-9341-4688-b3fc-9b344ec4b9aa', '2026-27', 'ongoing', 'pending'),
('37a35979-2fe7-4777-9796-8b8ffdd4ce47', '2026-27', 'ongoing', 'pending'),
('bbc71192-1c93-4a98-8570-c0f22b90b112', '2026-27', 'ongoing', 'pending'),
('6308829d-7297-4daf-88cb-bf700e8dcf1c', '2026-27', 'ongoing', 'pending'),
('74b6b550-43c3-4bec-9d7d-e3cbd9cb9341', '2026-27', 'ongoing', 'pending'),
('3d1f1dc5-ffe9-4fc1-a909-e4f131502aa9', '2026-27', 'ongoing', 'pending'),
('cab4b995-0da1-47b2-b4d1-7eb50ab7d785', '2026-27', 'ongoing', 'pending'),
('80031d86-afe1-42d8-9ca2-5752e07d4676', '2026-27', 'ongoing', 'pending'),
('1cbd5796-a0a3-4f85-be0e-9c2e3c08ff83', '2026-27', 'ongoing', 'pending'),
('cf2f211c-9b8b-4a1c-b637-bc23294dc158', '2026-27', 'ongoing', 'pending'),
('3a59920c-3beb-4dd7-8f07-5329d8f29df8', '2026-27', 'ongoing', 'pending'),
('acbb36a3-10cf-48b4-a4df-8fb806429a04', '2026-27', 'ongoing', 'pending'),
('42a07d86-566a-47cb-8dc7-7fc5a854c1f0', '2026-27', 'ongoing', 'pending'),
('2ad46f25-5cc8-49bf-b0fa-2b9ae64b0081', '2026-27', 'ongoing', 'pending'),
('3299d09a-1633-47ca-bcb8-ceba832b3db2', '2026-27', 'ongoing', 'pending'),
('ef2492ae-a1e7-4392-93c0-8f7504fa19f0', '2026-27', 'ongoing', 'pending')

ON CONFLICT (competition_id, season_name)
DO NOTHING;


-- ------------------------------------------------------------
-- 2. REGISTER PROVIDER DIVISION-CODE MAPPINGS
-- ------------------------------------------------------------

INSERT INTO public.competition_source_mappings (
    competition_id,
    data_source_id,
    external_competition_id,
    external_competition_name,
    season,
    source_url,
    last_seen_at
)
VALUES

-- ENGLAND
(
'bc40e52d-f6c7-46cd-bc72-6f7da4d47774',
'7a6e62b1-c1b8-4d51-99e9-4b6751f16792',
'E0', 'Premier League', '2026-27',
'https://football-data.co.uk/englandm.php', NOW()
),
(
'3efecabe-9341-4688-b3fc-9b344ec4b9aa',
'7a6e62b1-c1b8-4d51-99e9-4b6751f16792',
'E1', 'Championship', '2026-27',
'https://football-data.co.uk/englandm.php', NOW()
),
(
'37a35979-2fe7-4777-9796-8b8ffdd4ce47',
'7a6e62b1-c1b8-4d51-99e9-4b6751f16792',
'E2', 'League One', '2026-27',
'https://football-data.co.uk/englandm.php', NOW()
),
(
'bbc71192-1c93-4a98-8570-c0f22b90b112',
'7a6e62b1-c1b8-4d51-99e9-4b6751f16792',
'E3', 'League Two', '2026-27',
'https://football-data.co.uk/englandm.php', NOW()
),
(
'6308829d-7297-4daf-88cb-bf700e8dcf1c',
'7a6e62b1-c1b8-4d51-99e9-4b6751f16792',
'EC', 'Conference', '2026-27',
'https://football-data.co.uk/englandm.php', NOW()
),

-- SCOTLAND
(
'74b6b550-43c3-4bec-9d7d-e3cbd9cb9341',
'7a6e62b1-c1b8-4d51-99e9-4b6751f16792',
'SC0', 'Premiership', '2026-27',
'https://football-data.co.uk/scotlandm.php', NOW()
),
(
'3d1f1dc5-ffe9-4fc1-a909-e4f131502aa9',
'7a6e62b1-c1b8-4d51-99e9-4b6751f16792',
'SC1', 'Championship', '2026-27',
'https://football-data.co.uk/scotlandm.php', NOW()
),

-- GERMANY
(
'cab4b995-0da1-47b2-b4d1-7eb50ab7d785',
'7a6e62b1-c1b8-4d51-99e9-4b6751f16792',
'D1', 'Bundesliga 1', '2026-27',
'https://football-data.co.uk/germanym.php', NOW()
),
(
'80031d86-afe1-42d8-9ca2-5752e07d4676',
'7a6e62b1-c1b8-4d51-99e9-4b6751f16792',
'D2', 'Bundesliga 2', '2026-27',
'https://football-data.co.uk/germanym.php', NOW()
),

-- ITALY
(
'1cbd5796-a0a3-4f85-be0e-9c2e3c08ff83',
'7a6e62b1-c1b8-4d51-99e9-4b6751f16792',
'I1', 'Serie A', '2026-27',
'https://football-data.co.uk/italym.php', NOW()
),
(
'cf2f211c-9b8b-4a1c-b637-bc23294dc158',
'7a6e62b1-c1b8-4d51-99e9-4b6751f16792',
'I2', 'Serie B', '2026-27',
'https://football-data.co.uk/italym.php', NOW()
),

-- SPAIN
(
'3a59920c-3beb-4dd7-8f07-5329d8f29df8',
'7a6e62b1-c1b8-4d51-99e9-4b6751f16792',
'SP1', 'La Liga Primera Division', '2026-27',
'https://football-data.co.uk/spainm.php', NOW()
),
(
'acbb36a3-10cf-48b4-a4df-8fb806429a04',
'7a6e62b1-c1b8-4d51-99e9-4b6751f16792',
'SP2', 'La Liga Segunda Division', '2026-27',
'https://football-data.co.uk/spainm.php', NOW()
),

-- FRANCE
(
'42a07d86-566a-47cb-8dc7-7fc5a854c1f0',
'7a6e62b1-c1b8-4d51-99e9-4b6751f16792',
'F1', 'Le Championnat', '2026-27',
'https://football-data.co.uk/francem.php', NOW()
),
(
'2ad46f25-5cc8-49bf-b0fa-2b9ae64b0081',
'7a6e62b1-c1b8-4d51-99e9-4b6751f16792',
'F2', 'Division 2', '2026-27',
'https://football-data.co.uk/francem.php', NOW()
),

-- NETHERLANDS
(
'3299d09a-1633-47ca-bcb8-ceba832b3db2',
'7a6e62b1-c1b8-4d51-99e9-4b6751f16792',
'N1', 'Eredivisie', '2026-27',
'https://football-data.co.uk/netherlandsm.php', NOW()
),

-- PORTUGAL
(
'ef2492ae-a1e7-4392-93c0-8f7504fa19f0',
'7a6e62b1-c1b8-4d51-99e9-4b6751f16792',
'P1', 'Liga I', '2026-27',
'https://football-data.co.uk/portugalm.php', NOW()
)

ON CONFLICT (
    data_source_id,
    external_competition_id,
    season
)
DO NOTHING;


COMMIT;

-- ============================================================
-- END MIGRATION 008
-- ============================================================
