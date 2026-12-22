BEGIN;

INSERT INTO public.data_sources (
    source_name,
    source_type,
    website_url,
    is_active,
    terms_reviewed
)
VALUES
(
    'Open-Matchday',
    'football_data',
    'https://github.com/oladeeayo/open-matchday',
    true,
    false
),
(
    '11footy',
    'historical_data',
    'https://github.com/fm-devlab/11footy-dataset',
    true,
    false
),
(
    'StatsBomb Open Data',
    'event_data',
    'https://github.com/statsbomb/open-data',
    true,
    false
),
(
    'Football Charts',
    'football_data',
    'https://www.football-charts.com/free-football-data',
    true,
    false
),
(
    'OpenLigaDB',
    'football_data',
    'https://www.openligadb.de/',
    true,
    false
),
(
    'football-data.org',
    'football_data_api',
    'https://www.football-data.org/',
    true,
    false
)
ON CONFLICT DO NOTHING;

COMMIT;
