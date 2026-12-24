#!/usr/bin/env python3
"""Read-only validation of staged fixture candidates.

The script reads staging and reference tables only. It never updates staging
statuses and never writes to live fixtures or fixture_source_records.
"""
from __future__ import annotations

import csv
import json
import os
from collections import Counter, defaultdict
from datetime import datetime, timezone
from pathlib import Path

import psycopg
from psycopg.rows import dict_row

DB_URL = os.environ["SUPABASE_DB_URL"]
OUT = Path("fixture_validation_artifacts")
EXPECTED_COMPETITIONS = {
    ("OpenFootball", "en.1"): "bc40e52d-f6c7-46cd-bc72-6f7da4d47774",
    ("OpenFootball", "en.2"): "3efecabe-9341-4688-b3fc-9b344ec4b9aa",
    ("OpenFootball", "de.1"): "cab4b995-0da1-47b2-b4d1-7eb50ab7d785",
    ("OpenFootball", "es.1"): "3a59920c-3beb-4dd7-8f07-5329d8f29df8",
    ("OpenFootball", "fr.1"): "42a07d86-566a-47cb-8dc7-7fc5a854c1f0",
    ("OpenFootball", "it.1"): "1cbd5796-a0a3-4f85-be0e-9c2e3c08ff83",
    ("OpenFootball", "nl.1"): "3299d09a-1633-47ca-bcb8-ceba832b3db2",
    ("OpenFootball", "pt.1"): "ef2492ae-a1e7-4392-93c0-8f7504fa19f0",
    ("OpenLigaDB", "bl1"): "cab4b995-0da1-47b2-b4d1-7eb50ab7d785",
    ("OpenLigaDB", "bl2"): "80031d86-afe1-42d8-9ca2-5752e07d4676",
}

def normalize_license(value):
    text = str(value or "").strip().lower().replace("_", "-")
    compact = " ".join(text.replace("-", " ").split())
    if compact in {"cc0 1.0", "cc0 1.0 universal", "creative commons zero 1.0 universal"}:
        return "cc0-1.0"
    if "open database license" in compact or compact in {"odbl 1.0", "odbl"}:
        return "odbl-1.0"
    return text

def parse_kickoff(raw: dict):
    value = raw.get("kickoff_at_utc") or raw.get("kickoff_utc")
    if not value:
        return None
    try:
        dt = datetime.fromisoformat(str(value).replace("Z", "+00:00"))
        if dt.tzinfo is None:
            return None
        return dt.astimezone(timezone.utc)
    except (TypeError, ValueError):
        return None

COUNTRY_BY_COMPETITION = {
    "Premier League": "England", "Championship": "England",
    "Bundesliga": "Germany", "2 Bundesliga": "Germany",
    "Ligue 1": "France", "Eredivisie": "Netherlands",
}

def main():
    OUT.mkdir(parents=True, exist_ok=True)
    with psycopg.connect(DB_URL, connect_timeout=20, row_factory=dict_row) as conn:
        with conn.cursor() as cur:
            cur.execute("SET ROLE bet_gamer_staging_writer")
            cur.execute("""
                select session_user, current_user,
                       has_table_privilege(current_user, 'public.csv_import_staging', 'SELECT') as staging_select,
                       has_table_privilege(current_user, 'public.data_import_batches', 'SELECT') as batch_select,
                       has_table_privilege(current_user, 'public.team_aliases', 'SELECT') as aliases_select,
                       has_table_privilege(current_user, 'public.teams', 'SELECT') as teams_select,
                       has_table_privilege(current_user, 'public.competitions', 'SELECT') as competitions_select,
                       has_table_privilege(current_user, 'public.competition_seasons', 'SELECT') as seasons_select,
                       has_table_privilege(current_user, 'public.data_sources', 'SELECT') as sources_select,
                       has_table_privilege(current_user, 'public.csv_import_staging', 'UPDATE') as staging_update,
                       has_table_privilege(current_user, 'public.fixtures', 'INSERT') as fixtures_insert
            """)
            preflight = cur.fetchone()
            if preflight["session_user"] != "bet_gamer_staging_ingest" or preflight["current_user"] != "bet_gamer_staging_writer":
                raise PermissionError("Unexpected database role; validation stopped.")
            read_checks = [preflight[k] for k in (
                "staging_select", "batch_select", "aliases_select", "teams_select",
                "competitions_select", "seasons_select", "sources_select"
            )]
            if not all(read_checks) or preflight["staging_update"] or preflight["fixtures_insert"]:
                raise PermissionError("Read-only validation permissions check failed.")

            cur.execute("""
                select s.id::text as staging_id, s.import_batch_id::text as batch_id,
                       s.row_number, s.source_match_key as staged_source_key,
                       s.raw_row, b.data_source_id::text as data_source_id,
                       ds.source_name, ds.license_name as registered_license,
                       b.competition_id::text as competition_id,
                       c.competition_name, b.competition_season_id::text as season_id,
                       cs.season_name, cs.start_date::text as season_start,
                       cs.end_date::text as season_end
                from public.csv_import_staging s
                join public.data_import_batches b on b.id=s.import_batch_id
                join public.data_sources ds on ds.id=b.data_source_id
                join public.competitions c on c.id=b.competition_id
                join public.competition_seasons cs
                  on cs.id=b.competition_season_id and cs.competition_id=b.competition_id
                where ds.source_name in ('OpenFootball', 'OpenLigaDB')
                order by ds.source_name, b.competition_id, s.row_number
            """)
            rows = cur.fetchall()

            cur.execute("""
                select data_source_id::text, lower(trim(alias_name)) as alias_key,
                       array_agg(distinct team_id::text) as team_ids
                from public.team_aliases
                group by data_source_id, lower(trim(alias_name))
            """)
            alias_rows = cur.fetchall()
            aliases = {(r["data_source_id"], r["alias_key"]): r["team_ids"] for r in alias_rows}

            cur.execute("select id::text, lower(trim(team_name)) as team_key from public.teams")
            team_rows = cur.fetchall()
            canonical = defaultdict(set)
            for r in team_rows:
                canonical[r["team_key"]].add(r["id"])

    def resolve_team(source_id, name):
        key = str(name or "").strip().lower()
        if not key:
            return "missing", None
        found = aliases.get((source_id, key), [])
        if len(found) == 1:
            return "mapped", found[0]
        if len(found) > 1:
            return "ambiguous", None
        found = canonical.get(key, set())
        if len(found) == 1:
            return "mapped", next(iter(found))
        if len(found) > 1:
            return "ambiguous", None
        return "unmapped", None

    # Count repeated source keys before classifying individual records.
    source_key_counts = Counter()
    for r in rows:
        raw = r["raw_row"] or {}
        source = r["source_name"]
        key = str(r["staged_source_key"] or raw.get("source_match_key") or "").strip()
        source_key_counts[(source, key)] += 1

    prepared = []
    for r in rows:
        raw = r["raw_row"] or {}
        meta = raw.get("staging_metadata") or {}
        source = r["source_name"]
        code = str(meta.get("competition_code") or raw.get("source_competition_code") or raw.get("league_shortcut") or "")
        home_status, home_id = resolve_team(r["data_source_id"], raw.get("home_team"))
        away_status, away_id = resolve_team(r["data_source_id"], raw.get("away_team"))
        kickoff = parse_kickoff(raw)
        key = str(r["staged_source_key"] or meta.get("source_match_key") or "").strip()
        errors, reviews = [], []

        if not key:
            errors.append("Missing source match key")
        elif source_key_counts[(source, key)] > 1:
            errors.append("Source match key is repeated within the same source")
        if not str(raw.get("home_team") or "").strip():
            errors.append("Missing home team")
        if not str(raw.get("away_team") or "").strip():
            errors.append("Missing away team")
        if not (raw.get("kickoff_at_utc") or raw.get("kickoff_utc")):
            errors.append("Missing kickoff timestamp")
        elif kickoff is None:
            errors.append("Kickoff timestamp is invalid or has no timezone")
        if home_status == "ambiguous" or away_status == "ambiguous":
            reviews.append("Team alias maps to multiple canonical teams")
        elif home_status != "mapped" or away_status != "mapped":
            reviews.append("Home or away team is not mapped to a canonical team")
        if home_id and away_id and home_id == away_id:
            reviews.append("Home and away resolve to the same canonical team")
        expected_comp = EXPECTED_COMPETITIONS.get((source, code))
        if not expected_comp:
            reviews.append("Source competition code is not in the approved mapping")
        elif expected_comp != r["competition_id"]:
            reviews.append("Batch competition does not match source competition code")
        if not r["season_id"] or not r["season_name"]:
            reviews.append("Competition season link is missing")
        if not str(raw.get("source_url") or "").strip():
            reviews.append("Source URL is missing")
        source_license = normalize_license(meta.get("source_license"))
        registered_license = normalize_license(r["registered_license"])
        if not source_license or (registered_license and source_license != registered_license):
            reviews.append("Source licence metadata is missing or differs from registry")
        if kickoff and kickoff <= datetime.now(timezone.utc):
            reviews.append("Kickoff is not in the future; confirm fixture status")
        if not str(raw.get("home_team") or "").strip() or not str(raw.get("away_team") or "").strip() or not key or kickoff is None:
            # The same defects are already recorded as hard errors above.
            pass

        prepared.append({
            "staging_id": r["staging_id"], "batch_id": r["batch_id"],
            "row_number": r["row_number"], "source": source, "competition_code": code,
            "competition": r["competition_name"], "country": raw.get("country") or COUNTRY_BY_COMPETITION.get(r["competition_name"]), "season": r["season_name"],
            "source_match_key": key, "home_team": raw.get("home_team"),
            "away_team": raw.get("away_team"),
            "kickoff_utc": kickoff.isoformat() if kickoff else None,
            "_kickoff": kickoff, "_home_id": home_id, "_away_id": away_id,
            "status": None, "reasons": errors + reviews,
            "_hard_errors": errors, "_review_reasons": reviews,
        })

    # Same canonical pair + exact UTC kickoff is a cross-source duplicate.
    exact_groups = defaultdict(list)
    pair_kickoffs = defaultdict(set)
    for item in prepared:
        if item["_home_id"] and item["_away_id"] and item["_kickoff"]:
            pair = (item["_home_id"], item["_away_id"])
            pair_kickoffs[pair].add(item["_kickoff"])
            exact_groups[pair + (item["_kickoff"],)].append(item)

    for item in prepared:
        pair = (item["_home_id"], item["_away_id"])
        if item["_hard_errors"]:
            item["status"] = "REJECTED"
        elif item["_review_reasons"]:
            item["status"] = "REVIEW"
        elif item["_home_id"] and item["_away_id"] and len(pair_kickoffs[pair]) > 1:
            item["status"] = "REVIEW"
            item["reasons"].append("Same canonical team pairing appears with conflicting kickoff times")
        else:
            item["status"] = "VALID"

    for group in exact_groups.values():
        if len(group) > 1:
            # Keep a deterministic primary row as VALID; retain all other source rows as DUPLICATE.
            ordered = sorted(group, key=lambda x: (x["source"], x["competition_code"], x["staging_id"]))
            primary = next((x for x in ordered if x["status"] == "VALID"), None)
            if primary:
                for item in ordered:
                    if item is not primary and item["status"] == "VALID":
                        item["status"] = "DUPLICATE"
                        item["reasons"].append("Exact fixture already represented by another source row")

    counts = Counter(x["status"] for x in prepared)
    public_rows = []
    for item in prepared:
        public_rows.append({k: v for k, v in item.items() if not k.startswith("_")})

    with psycopg.connect(DB_URL, connect_timeout=20, row_factory=dict_row) as conn:
        with conn.cursor() as cur:
            cur.execute("SET ROLE bet_gamer_staging_writer")
            cur.execute("""
                select count(*) as excluded_non_candidate_rows
                from public.csv_import_staging s
                join public.data_import_batches b on b.id=s.import_batch_id
                join public.data_sources ds on ds.id=b.data_source_id
                where ds.source_name not in ('OpenFootball', 'OpenLigaDB')
            """)
            excluded_non_candidate_rows = cur.fetchone()["excluded_non_candidate_rows"]

    report = {
        "report_type": "read_only_staging_fixture_validation",
        "excluded_non_candidate_rows": excluded_non_candidate_rows,
        "generated_at_utc": datetime.now(timezone.utc).isoformat(),
        "records_examined": len(public_rows),
        "status_counts": {k: counts.get(k, 0) for k in ["VALID", "DUPLICATE", "REVIEW", "REJECTED"]},
        "distinct_exact_fixture_groups": len(exact_groups),
        "important_note": "VALID means structurally and referentially consistent candidate data; it does not certify that a future schedule is official or final. Only OpenFootball and OpenLigaDB fixture candidate batches are in scope. Other sources and legacy test batches are counted as excluded, not rejected.",
        "writes_performed": {"staging_rows": 0, "live_fixtures": 0, "fixture_source_records": 0},
        "records": public_rows,
    }
    (OUT / "validation-report.json").write_text(json.dumps(report, indent=2, ensure_ascii=False), encoding="utf-8")
    with (OUT / "validation-report.csv").open("w", newline="", encoding="utf-8") as f:
        fields = ["status", "source", "competition_code", "competition", "season",
                  "home_team", "away_team", "kickoff_utc", "source_match_key",
                  "staging_id", "batch_id", "row_number", "reasons"]
        writer = csv.DictWriter(f, fieldnames=fields)
        writer.writeheader()
        for item in public_rows:
            row = dict(item)
            row["reasons"] = " | ".join(row["reasons"])
            writer.writerow({k: row.get(k) for k in fields})

    print(json.dumps({
        "preflight": "passed",
        "database_role": "bet_gamer_staging_writer",
        "read_only": True,
        "records_examined": len(public_rows),
        "status_counts": report["status_counts"],
        "exact_fixture_groups": len(exact_groups),
        "live_fixtures_written": 0,
        "reports": ["fixture_validation_artifacts/validation-report.json",
                    "fixture_validation_artifacts/validation-report.csv"],
    }, indent=2))

if __name__ == "__main__":
    main()
