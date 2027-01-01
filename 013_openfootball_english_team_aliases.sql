-- Add observed OpenFootball English club-name variants for canonical teams
-- that already exist in production. Variants were confirmed in the raw
-- OpenFootball League One/Two fixture records; unrepresented clubs are left
-- unmapped for a separate review instead of creating speculative team records.
with mapping(source_alias, team_name) as (
  values
    ('Bolton Wanderers','Bolton Wanderers FC'),
    ('Ipswich Town','Ipswich Town FC'),
    ('Lincoln City','Lincoln City FC'),
    ('Derby County','Derby County FC'),
    ('Birmingham City','Birmingham City FC'),
    ('Charlton Athletic','Charlton Athletic FC'),
    ('Cardiff City','Cardiff City FC')
)
insert into public.team_aliases(team_id, data_source_id, alias_name)
select t.id, ds.id, m.source_alias
from mapping m
join public.teams t
  on t.team_name = m.team_name
 and t.country = 'England'
join public.data_sources ds
  on ds.source_name = 'OpenFootball'
where not exists (
  select 1
  from public.team_aliases existing
  where existing.team_id = t.id
    and existing.data_source_id = ds.id
    and lower(existing.alias_name) = lower(m.source_alias)
);
