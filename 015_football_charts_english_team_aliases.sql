-- Football Charts aliases for English League One and League Two historical data.
-- Maps source-specific short names to existing canonical English clubs.
-- Idempotent: does not duplicate an alias already recorded for this source.

WITH mappings(alias_name, canonical_name) AS (
  VALUES
    ('Accrington', 'Accrington Stanley'),
    ('Barnet', 'Barnet FC'),
    ('Barnsley', 'Barnsley FC'),
    ('Barrow', 'Barrow AFC'),
    ('Birmingham', 'Birmingham City FC'),
    ('Blackpool', 'Blackpool FC'),
    ('Bolton', 'Bolton Wanderers FC'),
    ('Bromley', 'Bromley FC'),
    ('Burton', 'Burton Albion'),
    ('Cambridge Utd', 'Cambridge United'),
    ('Cardiff', 'Cardiff City FC'),
    ('Carlisle', 'Carlisle United'),
    ('Charlton', 'Charlton Athletic FC'),
    ('Cheltenham', 'Cheltenham Town'),
    ('Chesterfield', 'Chesterfield FC'),
    ('Colchester', 'Colchester United'),
    ('Crawley', 'Crawley Town'),
    ('Crewe', 'Crewe Alexandra'),
    ('Derby', 'Derby County FC'),
    ('Doncaster', 'Doncaster Rovers'),
    ('Exeter', 'Exeter City'),
    ('Fleetwood', 'Fleetwood Town'),
    ('Forest Green', 'Forest Green Rovers'),
    ('Gillingham', 'Gillingham FC'),
    ('Grimsby', 'Grimsby Town'),
    ('Harrogate', 'Harrogate Town'),
    ('Huddersfield', 'Huddersfield Town'),
    ('Lincoln', 'Lincoln City FC'),
    ('Luton', 'Luton Town'),
    ('Mansfield', 'Mansfield Town'),
    ('MK Dons', 'Milton Keynes Dons'),
    ('Morecambe', 'Morecambe FC'),
    ('Newport', 'Newport County'),
    ('Northampton', 'Northampton Town'),
    ('Notts Co', 'Notts County'),
    ('Oldham', 'Oldham Athletic'),
    ('Oxford Utd', 'Oxford United'),
    ('Peterborough', 'Peterborough United'),
    ('Plymouth', 'Plymouth Argyle'),
    ('Port Vale', 'Port Vale FC'),
    ('Portsmouth', 'Portsmouth FC'),
    ('Reading', 'Reading FC'),
    ('Rotherham', 'Rotherham United'),
    ('Salford', 'Salford City'),
    ('Shrewsbury', 'Shrewsbury Town'),
    ('Stevenage', 'Stevenage FC'),
    ('Sutton', 'Sutton United'),
    ('Swindon', 'Swindon Town'),
    ('Tranmere', 'Tranmere Rovers'),
    ('Walsall', 'Walsall FC'),
    ('Wigan', 'Wigan Athletic'),
    ('Wrexham', 'Wrexham AFC'),
    ('Wycombe', 'Wycombe Wanderers')
)
INSERT INTO public.team_aliases (team_id, data_source_id, alias_name)
SELECT t.id, 'b93c36e5-93b8-4404-9f22-e277a5f74b07'::uuid, m.alias_name
FROM mappings m
JOIN public.teams t
  ON t.country = 'England'
 AND t.team_name = m.canonical_name
WHERE NOT EXISTS (
  SELECT 1
  FROM public.team_aliases a
  WHERE a.data_source_id = 'b93c36e5-93b8-4404-9f22-e277a5f74b07'::uuid
    AND lower(trim(a.alias_name)) = lower(trim(m.alias_name))
);
