-- 012: Record verified source availability for English League One and League Two.
-- This is coverage metadata only. It does NOT import fixtures or mark seasons complete.
-- OpenFootball source files: CC0; Football Charts files: CC BY 4.0 (attribution required).

insert into public.competition_season_source_coverage
  (competition_season_id, data_source_id, coverage_status, matches_available,
   supports_fixtures, supports_results, usage_permitted, source_url,
   verification_notes, verified_at)
values
('3aa2818c-feb8-42e6-aeb3-ddb80f80f637','44c26896-1d5d-4984-82ce-2614f685b36e','available',552,true,true,true,'https://github.com/openfootball/england/tree/master/2021-22','Read-only source audit: OpenFootball England League One 2021-22 file declares 552 matches; parsed 552 scored results across 24 teams. Kickoff time is absent for most records (134 timed, 418 date-only); exact-date matching, team mapping and duplicate validation still required before import. CC0 repository licence verified.',now()),
('8673ebdf-cc2b-4cd7-8cce-4c155ebe09d8','44c26896-1d5d-4984-82ce-2614f685b36e','available',552,true,true,true,'https://github.com/openfootball/england/tree/master/2021-22','Read-only source audit: OpenFootball England League Two 2021-22 file declares 552 matches; parsed 552 scored results across 24 teams. Kickoff time is absent for most records (128 timed, 424 date-only); exact-date matching, team mapping and duplicate validation still required before import. CC0 repository licence verified.',now()),
('59c38966-566d-44f3-b862-68af1392dbc5','44c26896-1d5d-4984-82ce-2614f685b36e','available',552,true,true,true,'https://github.com/openfootball/england/tree/master/2022-23','Read-only source audit: OpenFootball England League One 2022-23 file declares 552 matches; parsed 552 scored results across 24 teams. Kickoff time is absent for most records (117 timed, 435 date-only); exact-date matching, team mapping and duplicate validation still required before import. CC0 repository licence verified.',now()),
('19a44388-d3e4-4d55-b415-9b50fbb15379','44c26896-1d5d-4984-82ce-2614f685b36e','available',552,true,true,true,'https://github.com/openfootball/england/tree/master/2022-23','Read-only source audit: OpenFootball England League Two 2022-23 file declares 552 matches; parsed 552 scored results across 24 teams. Kickoff time is absent for most records (115 timed, 437 date-only); exact-date matching, team mapping and duplicate validation still required before import. CC0 repository licence verified.',now()),
('089efca2-1878-4d2b-90db-f5b3f775bda4','b93c36e5-93b8-4404-9f22-e277a5f74b07','available',552,true,true,true,'https://github.com/ddevetak/football-results-dataset/blob/main/leagues/england-league-one.csv','Read-only source audit: CC BY 4.0 Football Charts dataset contains 552 League One rows for 2023-24. Team alias reconciliation and fixture-level duplicate/date checks still required before import; attribution required.',now()),
('0f551817-ab3f-40e0-93e1-6b6d445afcec','b93c36e5-93b8-4404-9f22-e277a5f74b07','available',552,true,true,true,'https://github.com/ddevetak/football-results-dataset/blob/main/leagues/england-league-two.csv','Read-only source audit: CC BY 4.0 Football Charts dataset contains 552 League Two rows for 2023-24. Team alias reconciliation and fixture-level duplicate/date checks still required before import; attribution required.',now()),
('73d81a7b-3c74-4616-83c4-5bb4d72a4716','b93c36e5-93b8-4404-9f22-e277a5f74b07','available',552,true,true,true,'https://github.com/ddevetak/football-results-dataset/blob/main/leagues/england-league-one.csv','Read-only source audit: CC BY 4.0 Football Charts dataset contains 552 League One rows for 2024-25. Team alias reconciliation and fixture-level duplicate/date checks still required before import; attribution required.',now()),
('5cfbe838-7c24-42c4-b50c-fa760685190d','b93c36e5-93b8-4404-9f22-e277a5f74b07','available',552,true,true,true,'https://github.com/ddevetak/football-results-dataset/blob/main/leagues/england-league-two.csv','Read-only source audit: CC BY 4.0 Football Charts dataset contains 552 League Two rows for 2024-25. Team alias reconciliation and fixture-level duplicate/date checks still required before import; attribution required.',now()),
('55e60f9d-a208-402b-8e1b-c227b452aaad','b93c36e5-93b8-4404-9f22-e277a5f74b07','available',557,true,true,true,'https://github.com/ddevetak/football-results-dataset/blob/main/leagues/england-league-one.csv','Read-only source audit: CC BY 4.0 Football Charts dataset contains 557 League One rows for 2025-26, five above the 552-match league schedule; duplicate/rescheduled-row reconciliation required before import. Attribution required.',now()),
('e84ca6c2-41c9-4adb-ad58-487296e90409','b93c36e5-93b8-4404-9f22-e277a5f74b07','available',556,true,true,true,'https://github.com/ddevetak/football-results-dataset/blob/main/leagues/england-league-two.csv','Read-only source audit: CC BY 4.0 Football Charts dataset contains 556 League Two rows for 2025-26, four above the 552-match league schedule; duplicate/rescheduled-row reconciliation required before import. Attribution required.',now())
on conflict (competition_season_id, data_source_id) do update set
  coverage_status=excluded.coverage_status,
  matches_available=excluded.matches_available,
  supports_fixtures=excluded.supports_fixtures,
  supports_results=excluded.supports_results,
  usage_permitted=excluded.usage_permitted,
  source_url=excluded.source_url,
  verification_notes=excluded.verification_notes,
  verified_at=excluded.verified_at,
  updated_at=now();
