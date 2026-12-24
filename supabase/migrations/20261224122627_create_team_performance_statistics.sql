-- Read-only derived team performance views based on the approved historical audit run.
-- The Football-Data.co.uk source is explicitly excluded from model/training statistics.
-- Views use invoker privileges so the underlying audit-table RLS policy remains effective.

create or replace view public.team_competition_statistics
with (security_invoker = true)
as
with eligible_fixtures as (
    select audit_run_id, country, competition, season, canonical_date,
           home_team as team_name, true as is_home,
           home_goals as goals_for, away_goals as goals_against
    from public.dataset_audit_canonical_fixtures
    where audit_run_id = 'b830dc53-e299-42eb-a05c-82ac9c2e51b0'
      and included_in_training is true
      and home_goals is not null and away_goals is not null
      and not ('football_data_co_uk' = any(sources))
    union all
    select audit_run_id, country, competition, season, canonical_date,
           away_team as team_name, false as is_home,
           away_goals as goals_for, home_goals as goals_against
    from public.dataset_audit_canonical_fixtures
    where audit_run_id = 'b830dc53-e299-42eb-a05c-82ac9c2e51b0'
      and included_in_training is true
      and home_goals is not null and away_goals is not null
      and not ('football_data_co_uk' = any(sources))
),
results as (
    select *,
           case when goals_for > goals_against then 'W'
                when goals_for = goals_against then 'D'
                else 'L' end as result,
           case when goals_for > goals_against then 3
                when goals_for = goals_against then 1 else 0 end as points
    from eligible_fixtures
),
ranked as (
    select *,
           row_number() over (
               partition by country, competition, team_name
               order by canonical_date desc
           ) as recent_rank
    from results
)
select
    max(audit_run_id::text)::uuid as audit_run_id,
    country, competition, team_name,
    count(*)::integer as matches_played,
    count(*) filter (where result='W')::integer as wins,
    count(*) filter (where result='D')::integer as draws,
    count(*) filter (where result='L')::integer as losses,
    sum(goals_for)::integer as goals_for,
    sum(goals_against)::integer as goals_against,
    (sum(goals_for)-sum(goals_against))::integer as goal_difference,
    sum(points)::integer as points,
    count(*) filter (where goals_against=0)::integer as clean_sheets,
    count(*) filter (where goals_for=0)::integer as failed_to_score,
    count(*) filter (where is_home)::integer as home_matches,
    count(*) filter (where is_home and result='W')::integer as home_wins,
    count(*) filter (where is_home and result='D')::integer as home_draws,
    count(*) filter (where is_home and result='L')::integer as home_losses,
    sum(goals_for) filter (where is_home)::integer as home_goals_for,
    sum(goals_against) filter (where is_home)::integer as home_goals_against,
    count(*) filter (where not is_home)::integer as away_matches,
    count(*) filter (where not is_home and result='W')::integer as away_wins,
    count(*) filter (where not is_home and result='D')::integer as away_draws,
    count(*) filter (where not is_home and result='L')::integer as away_losses,
    sum(goals_for) filter (where not is_home)::integer as away_goals_for,
    sum(goals_against) filter (where not is_home)::integer as away_goals_against,
    round(avg(goals_for)::numeric, 3) as avg_goals_for,
    round(avg(goals_against)::numeric, 3) as avg_goals_against,
    string_agg(result, '' order by canonical_date desc) filter (where recent_rank <= 5) as last_5_form,
    sum(points) filter (where recent_rank <= 5)::integer as last_5_points,
    max(canonical_date) as last_match_date
from ranked
group by country, competition, team_name;

create or replace view public.team_season_statistics
with (security_invoker = true)
as
with eligible_fixtures as (
    select audit_run_id, country, competition, season, canonical_date,
           home_team as team_name, true as is_home,
           home_goals as goals_for, away_goals as goals_against
    from public.dataset_audit_canonical_fixtures
    where audit_run_id = 'b830dc53-e299-42eb-a05c-82ac9c2e51b0'
      and included_in_training is true
      and home_goals is not null and away_goals is not null
      and not ('football_data_co_uk' = any(sources))
    union all
    select audit_run_id, country, competition, season, canonical_date,
           away_team as team_name, false as is_home,
           away_goals as goals_for, home_goals as goals_against
    from public.dataset_audit_canonical_fixtures
    where audit_run_id = 'b830dc53-e299-42eb-a05c-82ac9c2e51b0'
      and included_in_training is true
      and home_goals is not null and away_goals is not null
      and not ('football_data_co_uk' = any(sources))
),
results as (
    select *,
           case when goals_for > goals_against then 'W'
                when goals_for = goals_against then 'D'
                else 'L' end as result,
           case when goals_for > goals_against then 3
                when goals_for = goals_against then 1 else 0 end as points
    from eligible_fixtures
),
ranked as (
    select *,
           row_number() over (
               partition by country, competition, season, team_name
               order by canonical_date desc
           ) as recent_rank
    from results
)
select
    max(audit_run_id::text)::uuid as audit_run_id,
    country, competition, season, team_name,
    count(*)::integer as matches_played,
    count(*) filter (where result='W')::integer as wins,
    count(*) filter (where result='D')::integer as draws,
    count(*) filter (where result='L')::integer as losses,
    sum(goals_for)::integer as goals_for,
    sum(goals_against)::integer as goals_against,
    (sum(goals_for)-sum(goals_against))::integer as goal_difference,
    sum(points)::integer as points,
    count(*) filter (where goals_against=0)::integer as clean_sheets,
    count(*) filter (where goals_for=0)::integer as failed_to_score,
    count(*) filter (where is_home)::integer as home_matches,
    count(*) filter (where is_home and result='W')::integer as home_wins,
    count(*) filter (where is_home and result='D')::integer as home_draws,
    count(*) filter (where is_home and result='L')::integer as home_losses,
    sum(goals_for) filter (where is_home)::integer as home_goals_for,
    sum(goals_against) filter (where is_home)::integer as home_goals_against,
    count(*) filter (where not is_home)::integer as away_matches,
    count(*) filter (where not is_home and result='W')::integer as away_wins,
    count(*) filter (where not is_home and result='D')::integer as away_draws,
    count(*) filter (where not is_home and result='L')::integer as away_losses,
    sum(goals_for) filter (where not is_home)::integer as away_goals_for,
    sum(goals_against) filter (where not is_home)::integer as away_goals_against,
    round(avg(goals_for)::numeric, 3) as avg_goals_for,
    round(avg(goals_against)::numeric, 3) as avg_goals_against,
    string_agg(result, '' order by canonical_date desc) filter (where recent_rank <= 5) as last_5_form,
    sum(points) filter (where recent_rank <= 5)::integer as last_5_points,
    max(canonical_date) as last_match_date
from ranked
group by country, competition, season, team_name;

revoke all on public.team_competition_statistics from public, anon, authenticated;
revoke all on public.team_season_statistics from public, anon, authenticated;
grant select on public.team_competition_statistics to bet_gamer_training_reader;
grant select on public.team_season_statistics to bet_gamer_training_reader;
