-- Add evidence-backed OpenFootball English club aliases for existing canonical teams.
-- The audit mapping was derived from repeated unique OpenFootball/Football Charts
-- fixture matches agreeing on date and score. Only aliases whose canonical team
-- already exists in the production teams table are inserted; missing clubs are
-- deliberately left unmapped for a separate review.
with mapping(source_alias, team_name) as (
  values
    ('Bournemouth','AFC Bournemouth'),
    ('Arsenal','Arsenal'),
    ('Aston Villa','Aston Villa FC'),
    ('Blackburn','Blackburn Rovers FC'),
    ('Bolton','Bolton Wanderers FC'),
    ('Brentford','Brentford FC'),
    ('Brighton','Brighton & Hove Albion FC'),
    ('Bristol City','Bristol City FC'),
    ('Burnley','Burnley FC'),
    ('Chelsea','Chelsea FC'),
    ('Coventry','Coventry'),
    ('Derby','Derby County FC'),
    ('Everton','Everton FC'),
    ('Fulham','Fulham FC'),
    ('Hull','Hull'),
    ('Ipswich','Ipswich Town FC'),
    ('Leeds','Leeds United FC'),
    ('Liverpool','Liverpool FC'),
    ('Manchester Utd','Man United'),
    ('Manchester City','Manchester City FC'),
    ('Middlesbrough','Middlesbrough FC'),
    ('Millwall','Millwall FC'),
    ('Newcastle','Newcastle United FC'),
    ('Norwich','Norwich City FC'),
    ('Nottingham','Nottingham Forest FC'),
    ('Portsmouth','Portsmouth FC'),
    ('Preston','Preston North End FC'),
    ('QPR','Queens Park Rangers FC'),
    ('Sheffield Utd','Sheffield United FC'),
    ('Southampton','Southampton FC'),
    ('Stoke','Stoke City FC'),
    ('Sunderland','Sunderland AFC'),
    ('Swansea','Swansea City AFC'),
    ('Tottenham','Tottenham Hotspur FC'),
    ('Watford','Watford FC'),
    ('West Brom','West Bromwich Albion FC'),
    ('West Ham','West Ham United FC'),
    ('Wolves','Wolverhampton Wanderers FC'),
    ('Wrexham','Wrexham AFC')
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
