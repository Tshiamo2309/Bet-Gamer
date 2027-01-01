-- Bet Gamer migration 011: OpenFootball completed-results importer
-- Source: OpenFootball football.json (CC0-1.0)
-- Imports only rows with an exact date, exact kickoff time, and verified full-time score.
-- Date-only fixtures and fixtures without a full-time score are deliberately rejected.
-- This importer does not generate predictions or mark season coverage complete.

create or replace function public.import_openfootball_results(
  p_import_batch_id uuid,
  p_matches jsonb
)
returns table(processed_rows integer, imported_rows integer, rejected_rows integer, duplicate_rows integer)
language plpgsql
security definer
set search_path = public
as $$
declare
  b record;
  m jsonb;
  home_id uuid;
  away_id uuid;
  fixture_id uuid;
  kickoff timestamptz;
  source_key text;
  ft_home integer;
  ft_away integer;
  ht_home integer;
  ht_away integer;
  processed integer := 0;
  imported integer := 0;
  rejected integer := 0;
  duplicates integer := 0;
  err text;
begin
  select * into b from public.data_import_batches where id=p_import_batch_id for update;
  if not found then raise exception 'Import batch not found'; end if;
  if b.import_status not in ('pending','validating') then
    raise exception 'Batch is not pending or validating';
  end if;
  if b.data_source_id is null or b.competition_id is null or b.competition_season_id is null then
    raise exception 'Batch must have source, competition and season';
  end if;

  for m in select value from jsonb_array_elements(p_matches)
  loop
    processed := processed + 1;
    begin
      if nullif(m->>'date','') is null or nullif(m->>'time','') is null
         or nullif(m->>'team1','') is null or nullif(m->>'team2','') is null then
        raise exception 'Missing exact date, kickoff time or team name';
      end if;
      if (m->>'date') !~ '^20[0-9]{2}-[0-9]{2}-[0-9]{2}$' then
        raise exception 'Invalid ISO date';
      end if;
      if (m->>'time') !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' then
        raise exception 'Invalid 24-hour kickoff time';
      end if;
      if to_date(m->>'date','YYYY-MM-DD') < date '2026-07-01'
         or to_date(m->>'date','YYYY-MM-DD') > date '2027-06-30' then
        raise exception 'Fixture date outside 2026-27 season window';
      end if;

      select id into home_id from public.teams
       where country='England' and lower(btrim(team_name))=lower(btrim(m->>'team1'))
       order by id limit 1;
      select id into away_id from public.teams
       where country='England' and lower(btrim(team_name))=lower(btrim(m->>'team2'))
       order by id limit 1;
      if home_id is null then raise exception 'Unmatched home team: %',m->>'team1'; end if;
      if away_id is null then raise exception 'Unmatched away team: %',m->>'team2'; end if;
      if home_id=away_id then raise exception 'Home and away resolve to same team'; end if;

      kickoff := ((m->>'date')::date + (m->>'time')::time) at time zone 'Europe/London';
      source_key := 'openfootball:2026-27:en.2:'||(m->>'date')||':'||
        lower(regexp_replace(btrim(m->>'team1'),'\\s+',' ','g'))||':'||
        lower(regexp_replace(btrim(m->>'team2'),'\\s+',' ','g'));

      if jsonb_typeof(m->'score')='object'
         and jsonb_typeof(m->'score'->'ft')='array'
         and jsonb_array_length(m->'score'->'ft')=2 then
        ft_home := (m->'score'->'ft'->>0)::integer;
        ft_away := (m->'score'->'ft'->>1)::integer;
        ht_home := case when jsonb_typeof(m->'score'->'ht')='array' and jsonb_array_length(m->'score'->'ht')=2 then (m->'score'->'ht'->>0)::integer else null end;
        ht_away := case when jsonb_typeof(m->'score'->'ht')='array' and jsonb_array_length(m->'score'->'ht')=2 then (m->'score'->'ht'->>1)::integer else null end;
        if ft_home<0 or ft_away<0 or (ht_home is not null and (ht_home>ft_home or ht_away>ft_away)) then
          raise exception 'Invalid full-time or half-time score';
        end if;
      else
        raise exception 'No verified full-time score; result importer accepts completed matches only';
      end if;

      select id into fixture_id from public.fixtures
       where competition_id=b.competition_id and competition_season_id=b.competition_season_id
         and home_team_id=home_id and away_team_id=away_id and kickoff_at=kickoff;
      if fixture_id is not null then
        if exists(select 1 from public.fixtures f where f.id=fixture_id and
          (f.match_status<>'completed' or f.home_score is distinct from ft_home or f.away_score is distinct from ft_away)) then
          raise exception 'Existing fixture conflicts with source result';
        end if;
        duplicates := duplicates + 1;
      else
        insert into public.fixtures(
          competition_id,competition_season_id,home_team_id,away_team_id,
          external_id,kickoff_at,match_status,home_score,away_score,
          halftime_home_score,halftime_away_score,data_source_id
        ) values (
          b.competition_id,b.competition_season_id,home_id,away_id,
          source_key,kickoff,'completed',ft_home,ft_away,ht_home,ht_away,b.data_source_id
        ) returning id into fixture_id;
        imported := imported + 1;
      end if;

      insert into public.fixture_source_records(
        fixture_id,competition_id,data_source_id,competition_season_id,import_batch_id,
        external_match_id,source_match_key,source_competition_code,
        source_home_team_name,source_away_team_name,source_kickoff_at
      ) values (
        fixture_id,b.competition_id,b.data_source_id,b.competition_season_id,p_import_batch_id,
        source_key,source_key,'en.2',m->>'team1',m->>'team2',kickoff
      ) on conflict(data_source_id,source_match_key) do nothing;

    exception when others then
      get stacked diagnostics err = message_text;
      rejected := rejected + 1;
    end;
  end loop;

  update public.data_import_batches
  set import_status=case when rejected=0 then 'completed' else 'completed_with_errors' end,
      records_found=processed,records_imported=imported,records_rejected=rejected,
      records_duplicated=duplicates,completed_at=now(),
      error_summary=case when rejected>0 then rejected||' rows rejected; inspect source data and rerun corrected rows in a new batch.' else null end
  where id=p_import_batch_id;

  return query select processed,imported,rejected,duplicates;
end;
$$;
