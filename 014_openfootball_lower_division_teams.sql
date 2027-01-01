-- Create canonical England club records and source aliases for OpenFootball
-- League One / League Two historical fixtures in the approved audit run.
-- The seven source variants below resolve to already-existing canonical clubs.
-- All other observed source names are kept as their own canonical team names.
-- This migration does not import fixtures or mark season coverage complete.
with src as (
  select home_team as source_name
  from public.dataset_audit_fixtures
  where audit_run_id='b830dc53-e299-42eb-a05c-82ac9c2e51b0'
    and source_name='openfootball' and country='England'
    and competition in ('League One','League Two')
  union
  select away_team
  from public.dataset_audit_fixtures
  where audit_run_id='b830dc53-e299-42eb-a05c-82ac9c2e51b0'
    and source_name='openfootball' and country='England'
    and competition in ('League One','League Two')
),
mapped as (
  select source_name,
    case source_name
      when 'Bolton Wanderers' then 'Bolton Wanderers FC'
      when 'Birmingham City' then 'Birmingham City FC'
      when 'Cardiff City' then 'Cardiff City FC'
      when 'Charlton Athletic' then 'Charlton Athletic FC'
      when 'Derby County' then 'Derby County FC'
      when 'Ipswich Town' then 'Ipswich Town FC'
      when 'Lincoln City' then 'Lincoln City FC'
      else source_name
    end as canonical_name
  from src
),
inserted_teams as (
  insert into public.teams(team_name,country,data_source_id)
  select distinct m.canonical_name,'England',ds.id
  from mapped m
  cross join public.data_sources ds
  where ds.source_name='OpenFootball'
    and not exists (
      select 1 from public.teams t
      where t.country='England' and lower(t.team_name)=lower(m.canonical_name)
    )
  returning id,team_name
),
all_teams as (
  select t.id,t.team_name from public.teams t where t.country='England'
  union all
  select id,team_name from inserted_teams
)
insert into public.team_aliases(team_id,data_source_id,alias_name)
select distinct t.id,ds.id,m.source_name
from mapped m
join all_teams t on lower(t.team_name)=lower(m.canonical_name)
cross join public.data_sources ds
where ds.source_name='OpenFootball'
  and not exists (
    select 1 from public.team_aliases a
    where a.team_id=t.id and a.data_source_id=ds.id
      and lower(a.alias_name)=lower(m.source_name)
  );
