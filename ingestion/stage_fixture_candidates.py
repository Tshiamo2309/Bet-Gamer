#!/usr/bin/env python3
"""Load verified fixture candidates into Bet Gamer staging only.

This importer NEVER writes to public.fixtures or fixture_source_records.
It preserves source-specific rows, including cross-source overlaps, for review.
"""
from __future__ import annotations

import csv
import hashlib
import json
import os
from collections import defaultdict
from pathlib import Path

import psycopg

DB_URL = os.environ["SUPABASE_DB_URL"]
SEASON = "2026-27"

SOURCES = {
    "OpenFootball": {
        "id": "44c26896-1d5d-4984-82ce-2614f685b36e",
        "competitions": {
            "en.1": ("bc40e52d-f6c7-46cd-bc72-6f7da4d47774", "48ade2ae-15e3-4d7a-987b-6cb71ed11099"),
            "en.2": ("3efecabe-9341-4688-b3fc-9b344ec4b9aa", "513ea7c7-91d8-4e74-8043-aef33dcb6f3a"),
            "de.1": ("cab4b995-0da1-47b2-b4d1-7eb50ab7d785", "a96a0468-0d14-44be-8a83-361dc93c9fbe"),
            "es.1": ("3a59920c-3beb-4dd7-8f07-5329d8f29df8", "a9167ee6-109e-4eda-8238-0c53348fdb65"),
            "fr.1": ("42a07d86-566a-47cb-8dc7-7fc5a854c1f0", "457cba54-b968-4031-b490-9fb8c519d36b"),
            "it.1": ("1cbd5796-a0a3-4f85-be0e-9c2e3c08ff83", "326bee2c-bf6e-4ab6-90a4-30f73a0b8bab"),
            "nl.1": ("3299d09a-1633-47ca-bcb8-ceba832b3db2", "1a6ac92a-bd61-4e75-b7e3-956011fb1aba"),
            "pt.1": ("ef2492ae-a1e7-4392-93c0-8f7504fa19f0", "d12b0966-14ed-479c-b307-774400d89ba7"),
        },
        "file": Path("fixture_collection_artifacts/fixture_candidates.csv"),
    },
    "OpenLigaDB": {
        "id": "82a216d5-cc1c-4d3c-8a24-4f80d85da702",
        "competitions": {
            "bl1": ("cab4b995-0da1-47b2-b4d1-7eb50ab7d785", "a96a0468-0d14-44be-8a83-361dc93c9fbe"),
            "bl2": ("80031d86-afe1-42d8-9ca2-5752e07d4676", "6cf3720a-514d-4dba-afab-d8d0fefca6b2"),
        },
        "file": Path("openligadb_artifacts/fixture_candidates.csv"),
    },
}

def read_rows(path: Path) -> list[dict]:
    if not path.exists():
        raise FileNotFoundError(f"Candidate file missing: {path}")
    with path.open(newline="", encoding="utf-8") as f:
        return list(csv.DictReader(f))

def source_code(source: str, row: dict) -> str:
    return row["source_competition_code"] if source == "OpenFootball" else row["league_shortcut"]

def stable_key(source: str, row: dict) -> str:
    return str(row["source_match_key"]).strip()

def main() -> None:
    groups: dict[tuple[str, str], list[dict]] = defaultdict(list)
    total_candidates = 0

    for source, cfg in SOURCES.items():
        rows = read_rows(cfg["file"])
        total_candidates += len(rows)
        for row in rows:
            code = source_code(source, row)
            if code not in cfg["competitions"]:
                raise ValueError(f"Unmapped competition code {code!r} for {source}")
            if not stable_key(source, row):
                raise ValueError(f"Missing source match key in {source} row")
            if not row.get("home_team") or not row.get("away_team"):
                raise ValueError(f"Missing team name in {source} row")
            kickoff = row.get("kickoff_at_utc") or row.get("kickoff_utc")
            if not kickoff:
                raise ValueError(f"Missing UTC kickoff in {source} row {stable_key(source,row)}")
            row["_source"] = source
            row["_competition_code"] = code
            groups[(source, code)].append(row)

    inserted_batches = 0
    skipped_batches = 0
    staged_rows = 0
    summaries = []

    with psycopg.connect(DB_URL, connect_timeout=20) as conn:
        with conn.cursor() as cur:
            # The dedicated login has no inherited write privileges. Assume the
            # narrowly scoped NOLOGIN role explicitly for this import transaction.
            cur.execute("SET ROLE bet_gamer_staging_writer")
            cur.execute("""
                select session_user,
                       current_user,
                       has_table_privilege(current_user, 'public.data_import_batches', 'INSERT'),
                       has_table_privilege(current_user, 'public.data_import_batches', 'SELECT'),
                       has_table_privilege(current_user, 'public.csv_import_staging', 'INSERT'),
                       has_table_privilege(current_user, 'public.csv_import_staging', 'SELECT')
            """)
            login_role, db_role, batch_insert, batch_select, staging_insert, staging_select = cur.fetchone()
            print(json.dumps({
                "login_role": login_role,
                "active_role": db_role,
                "permissions": {
                    "data_import_batches_insert": batch_insert,
                    "data_import_batches_select": batch_select,
                    "csv_import_staging_insert": staging_insert,
                    "csv_import_staging_select": staging_select,
                },
                "preflight": "diagnostic_only"
            }), flush=True)
            if login_role != "bet_gamer_staging_ingest" or db_role != "bet_gamer_staging_writer":
                raise PermissionError(
                    f"Unexpected database roles: login={login_role!r}, active={db_role!r}; "
                    "expected bet_gamer_staging_ingest -> bet_gamer_staging_writer."
                )
            if not all((batch_insert, batch_select, staging_insert, staging_select)):
                raise PermissionError(
                    f"Database role {db_role!r} lacks required staging-table privileges; 
                    "no staging writes attempted."
                )

            for (source, code), rows in sorted(groups.items()):
                cfg = SOURCES[source]
                competition_id, season_id = cfg["competitions"][code]
                # Canonical serialization makes the checksum stable across reruns.
                payload = json.dumps(rows, sort_keys=True, separators=(",", ":"), ensure_ascii=False)
                checksum = hashlib.sha256(payload.encode("utf-8")).hexdigest()
                batch_name = f"{source}_{code}_{SEASON}_fixture_candidates.json"

                cur.execute(
                    """
                    select id from public.data_import_batches
                    where data_source_id = %s and file_checksum = %s
                    """,
                    (cfg["id"], checksum),
                )
                existing = cur.fetchone()
                if existing:
                    batch_id = existing[0]
                    cur.execute(
                        "select count(*) from public.csv_import_staging where import_batch_id = %s",
                        (batch_id,),
                    )
                    existing_count = cur.fetchone()[0]
                    if existing_count != len(rows):
                        raise RuntimeError(
                            f"Existing batch {batch_id} has {existing_count} rows; expected {len(rows)}. "
                            "Stopping rather than altering prior staging data."
                        )
                    skipped_batches += 1
                    summaries.append({"source": source, "competition_code": code,
                                      "rows": len(rows), "status": "already_staged"})
                    continue

                cur.execute(
                    """
                    insert into public.data_import_batches
                      (data_source_id, competition_id, competition_season_id,
                       import_status, original_file_name, file_checksum, records_found)
                    values (%s, %s, %s, 'pending', %s, %s, %s)
                    returning id
                    """,
                    (cfg["id"], competition_id, season_id, batch_name, checksum, len(rows)),
                )
                batch_id = cur.fetchone()[0]

                for row_number, row in enumerate(rows, start=1):
                    source_key = stable_key(source, row)
                    raw = {k: v for k, v in row.items() if not k.startswith("_")}
                    raw["staging_metadata"] = {
                        "source": source,
                        "competition_code": code,
                        "season": SEASON,
                        "source_match_key": source_key,
                        "import_mode": "candidate_staging_only",
                        "source_license": "CC0-1.0" if source == "OpenFootball" else "ODbL-1.0",
                    }
                    cur.execute(
                        """
                        insert into public.csv_import_staging
                          (import_batch_id, row_number, raw_row, source_match_key,
                           validation_status, validation_errors)
                        values (%s, %s, %s::jsonb, %s, 'pending', '[]'::jsonb)
                        """,
                        (batch_id, row_number, json.dumps(raw, ensure_ascii=False), source_key),
                    )
                inserted_batches += 1
                staged_rows += len(rows)
                summaries.append({"source": source, "competition_code": code,
                                  "rows": len(rows), "status": "staged", "batch_id": str(batch_id)})

        conn.commit()

    print(json.dumps({
        "season": SEASON,
        "candidate_rows_read": total_candidates,
        "new_batches": inserted_batches,
        "existing_batches_skipped": skipped_batches,
        "new_rows_staged": staged_rows,
        "live_fixtures_written": 0,
        "source_groups": summaries,
    }, indent=2, ensure_ascii=False))

if __name__ == "__main__":
    main()
