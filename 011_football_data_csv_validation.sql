
-- ============================================================
-- BET GAMER
-- MIGRATION 011: FOOTBALL-DATA CSV VALIDATION ENGINE
--
-- Validates staged CSV records only.
-- Does NOT insert teams, fixtures, statistics or bookmaker odds.
-- ============================================================

CREATE OR REPLACE FUNCTION public.validate_football_data_import(
    p_import_batch_id UUID
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = public
AS $function$

DECLARE
    v_batch RECORD;
    v_season_name TEXT;
    v_source_name TEXT;

    v_row RECORD;
    v_data JSONB;
    v_errors JSONB;
    v_source_key TEXT;

    v_div TEXT;
    v_date TEXT;
    v_time TEXT;
    v_home TEXT;
    v_away TEXT;
    v_ftr TEXT;

    v_home_score INTEGER;
    v_away_score INTEGER;

    v_expected_result TEXT;
    v_field TEXT;
    v_value TEXT;

    v_total INTEGER := 0;
    v_accepted INTEGER := 0;
    v_rejected INTEGER := 0;
    v_duplicated INTEGER := 0;

    v_odds_fields TEXT[] := ARRAY[
        'B365H','B365D','B365A',
        'BFDH','BFDD','BFDA',
        'BVH','BVD','BVA',
        'BWH','BWD','BWA',
        'PPH','PPD','PPA',
        'SKBH','SKBD','SKBA',
        'MaxH','MaxD','MaxA',
        'AvgH','AvgD','AvgA',
        'BFEH','BFED','BFEA',

        'B365>2.5','B365<2.5',
        'Max>2.5','Max<2.5',
        'Avg>2.5','Avg<2.5',
        'BFE>2.5','BFE<2.5',

        'B365AHH','B365AHA',
        'MaxAHH','MaxAHA',
        'AvgAHH','AvgAHA',
        'BFEAHH','BFEAHA',

        'B365CH','B365CD','B365CA',
        'BFDCH','BFDCD','BFDCA',
        'BVCH','BVCD','BVCA',
        'BWCH','BWCD','BWCA',
        'PPCH','PPCD','PPCA',
        'SKBCH','SKBCD','SKBCA',
        'MaxCH','MaxCD','MaxCA',
        'AvgCH','AvgCD','AvgCA',
        'BFECH','BFECD','BFECA',

        'B365C>2.5','B365C<2.5',
        'MaxC>2.5','MaxC<2.5',
        'AvgC>2.5','AvgC<2.5',
        'BFEC>2.5','BFEC<2.5',

        'B365CAHH','B365CAHA',
        'MaxCAHH','MaxCAHA',
        'AvgCAHH','AvgCAHA',
        'BFECAHH','BFECAHA'
    ];

BEGIN

    -- --------------------------------------------------------
    -- 1. FIND AND VERIFY IMPORT BATCH
    -- --------------------------------------------------------

    SELECT *
    INTO v_batch
    FROM public.data_import_batches
    WHERE id = p_import_batch_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION
            'Import batch % does not exist.',
            p_import_batch_id;
    END IF;

    SELECT season_name
    INTO v_season_name
    FROM public.competition_seasons
    WHERE id = v_batch.competition_season_id
      AND competition_id = v_batch.competition_id;

    IF v_season_name IS NULL THEN
        RAISE EXCEPTION
            'The import batch has no valid competition season.';
    END IF;

    SELECT source_name
    INTO v_source_name
    FROM public.data_sources
    WHERE id = v_batch.data_source_id;

    IF v_source_name IS DISTINCT FROM 'Football-Data.co.uk' THEN
        RAISE EXCEPTION
            'This validation function only accepts Football-Data.co.uk batches.';
    END IF;

    -- --------------------------------------------------------
    -- 2. CHECK THAT STAGING RECORDS EXIST
    -- --------------------------------------------------------

    SELECT COUNT(*)::INTEGER
    INTO v_total
    FROM public.csv_import_staging
    WHERE import_batch_id = p_import_batch_id;

    IF v_total = 0 THEN
        RAISE EXCEPTION
            'No staged CSV records were found for this batch.';
    END IF;

    -- --------------------------------------------------------
    -- 3. VALIDATE EACH STAGED RECORD
    -- --------------------------------------------------------

    FOR v_row IN
        SELECT *
        FROM public.csv_import_staging
        WHERE import_batch_id = p_import_batch_id
        ORDER BY row_number
    LOOP

        v_data := v_row.raw_row;
        v_errors := '[]'::jsonb;
        v_source_key := NULL;

        v_div := NULLIF(BTRIM(v_data->>'Div'), '');
        v_date := NULLIF(BTRIM(v_data->>'Date'), '');
        v_time := NULLIF(BTRIM(v_data->>'Time'), '');
        v_home := NULLIF(BTRIM(v_data->>'HomeTeam'), '');
        v_away := NULLIF(BTRIM(v_data->>'AwayTeam'), '');
        v_ftr := UPPER(NULLIF(BTRIM(v_data->>'FTR'), ''));

        -- ----------------------------------------------------
        -- 3A. CHECK COLUMN COUNT
        -- ----------------------------------------------------

        IF jsonb_typeof(v_data) <> 'object'
           OR (
               SELECT COUNT(*)
               FROM jsonb_object_keys(v_data)
           ) <> 114
        THEN
            v_errors := v_errors || jsonb_build_array(
                'Record must contain exactly 114 CSV fields.'
            );
        END IF;

        -- ----------------------------------------------------
        -- 3B. CHECK REQUIRED FIELD NAMES
        -- ----------------------------------------------------

        IF NOT (
            v_data ?& ARRAY[
                'Div','Date','Time','HomeTeam','AwayTeam',
                'FTHG','FTAG','FTR','HTHG','HTAG','HTR',
                'Referee','B365>2.5','B365<2.5',
                'B365C>2.5','B365C<2.5'
            ]
        ) THEN
            v_errors := v_errors || jsonb_build_array(
                'One or more required CSV column names are missing.'
            );
        END IF;

        -- ----------------------------------------------------
        -- 3C. CHECK COMPETITION MAPPING
        -- ----------------------------------------------------

        IF v_div IS NULL THEN

            v_errors := v_errors || jsonb_build_array(
                'Competition code Div is missing.'
            );

        ELSIF NOT EXISTS (
            SELECT 1
            FROM public.competition_source_mappings m
            WHERE m.external_competition_id = v_div
              AND m.competition_id = v_batch.competition_id
              AND m.data_source_id = v_batch.data_source_id
              AND m.season = v_season_name
        ) THEN

            v_errors := v_errors || jsonb_build_array(
                'Competition code is not registered for this batch and season: '
                || v_div
            );

        END IF;

        -- ----------------------------------------------------
        -- 3D. CHECK DATE
        -- ----------------------------------------------------

        IF v_date IS NULL THEN

            v_errors := v_errors || jsonb_build_array(
                'Match date is missing.'
            );

        ELSIF v_date !~ '^[0-9]{2}/[0-9]{2}/[0-9]{4}$' THEN

            v_errors := v_errors || jsonb_build_array(
                'Date must use DD/MM/YYYY format.'
            );

        ELSE

            BEGIN
                IF TO_CHAR(
                    TO_DATE(v_date, 'DD/MM/YYYY'),
                    'DD/MM/YYYY'
                ) <> v_date THEN

                    v_errors := v_errors || jsonb_build_array(
                        'Match date is not a valid calendar date.'
                    );

                END IF;

            EXCEPTION WHEN OTHERS THEN

                v_errors := v_errors || jsonb_build_array(
                    'Match date is invalid.'
                );

            END;

        END IF;

        -- ----------------------------------------------------
        -- 3E. CHECK TIME
        -- ----------------------------------------------------

        IF v_time IS NULL THEN

            v_errors := v_errors || jsonb_build_array(
                'Kickoff time is missing.'
            );

        ELSIF v_time !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' THEN

            v_errors := v_errors || jsonb_build_array(
                'Kickoff time must use 24-hour HH:MM format.'
            );

        END IF;

        -- ----------------------------------------------------
        -- 3F. CHECK TEAM NAMES
        -- ----------------------------------------------------

        IF v_home IS NULL THEN
            v_errors := v_errors || jsonb_build_array(
                'Home team name is missing.'
            );
        END IF;

        IF v_away IS NULL THEN
            v_errors := v_errors || jsonb_build_array(
                'Away team name is missing.'
            );
        END IF;

        IF v_home IS NOT NULL
           AND v_away IS NOT NULL
           AND LOWER(v_home) = LOWER(v_away)
        THEN
            v_errors := v_errors || jsonb_build_array(
                'Home and away teams cannot be identical.'
            );
        END IF;

        -- ----------------------------------------------------
        -- 3G. CHECK FULL-TIME AND HALF-TIME SCORES
        -- ----------------------------------------------------

        IF COALESCE(BTRIM(v_data->>'FTHG'), '')
            !~ '^[0-9]+$'
        THEN
            v_errors := v_errors || jsonb_build_array(
                'Full-time home score must be a non-negative integer.'
            );
        ELSE
            v_home_score := (v_data->>'FTHG')::INTEGER;
        END IF;

        IF COALESCE(BTRIM(v_data->>'FTAG'), '')
            !~ '^[0-9]+$'
        THEN
            v_errors := v_errors || jsonb_build_array(
                'Full-time away score must be a non-negative integer.'
            );
        ELSE
            v_away_score := (v_data->>'FTAG')::INTEGER;
        END IF;

        IF COALESCE(BTRIM(v_data->>'HTHG'), '')
            !~ '^[0-9]+$'
        THEN
            v_errors := v_errors || jsonb_build_array(
                'Half-time home score must be a non-negative integer.'
            );
        END IF;

        IF COALESCE(BTRIM(v_data->>'HTAG'), '')
            !~ '^[0-9]+$'
        THEN
            v_errors := v_errors || jsonb_build_array(
                'Half-time away score must be a non-negative integer.'
            );
        END IF;

        -- ----------------------------------------------------
        -- 3H. CHECK FULL-TIME RESULT
        -- ----------------------------------------------------

        IF v_ftr IS NULL OR v_ftr NOT IN ('H','D','A') THEN

            v_errors := v_errors || jsonb_build_array(
                'Full-time result must be H, D or A.'
            );

        ELSIF COALESCE(BTRIM(v_data->>'FTHG'), '')
                  ~ '^[0-9]+$'
          AND COALESCE(BTRIM(v_data->>'FTAG'), '')
                  ~ '^[0-9]+$'
        THEN

            IF v_home_score > v_away_score THEN
                v_expected_result := 'H';
            ELSIF v_home_score < v_away_score THEN
                v_expected_result := 'A';
            ELSE
                v_expected_result := 'D';
            END IF;

            IF v_ftr <> v_expected_result THEN
                v_errors := v_errors || jsonb_build_array(
                    'Full-time result does not agree with the scores.'
                );
            END IF;

        END IF;

        -- ----------------------------------------------------
        -- 3I. CHECK HALF-TIME RESULT
        -- ----------------------------------------------------

        IF UPPER(COALESCE(v_data->>'HTR', '')) NOT IN ('H','D','A') THEN

            v_errors := v_errors || jsonb_build_array(
                'Half-time result must be H, D or A.'
            );

        ELSIF COALESCE(BTRIM(v_data->>'HTHG'), '')
                  ~ '^[0-9]+$'
          AND COALESCE(BTRIM(v_data->>'HTAG'), '')
                  ~ '^[0-9]+$'
        THEN

            IF (v_data->>'HTHG')::INTEGER >
               (v_data->>'HTAG')::INTEGER THEN
                v_expected_result := 'H';
            ELSIF (v_data->>'HTHG')::INTEGER <
                  (v_data->>'HTAG')::INTEGER THEN
                v_expected_result := 'A';
            ELSE
                v_expected_result := 'D';
            END IF;

            IF UPPER(v_data->>'HTR') <> v_expected_result THEN
                v_errors := v_errors || jsonb_build_array(
                    'Half-time result does not agree with the scores.'
                );
            END IF;

        END IF;

        -- ----------------------------------------------------
        -- 3J. CHECK ODDS FIELDS
        --
        -- Blank odds are allowed.
        -- Asian handicap lines AHh and AHCh are excluded.
        -- ----------------------------------------------------

        FOREACH v_field IN ARRAY v_odds_fields
        LOOP

            v_value := NULLIF(
                BTRIM(v_data->>v_field),
                ''
            );

            IF v_value IS NOT NULL THEN

                IF v_value !~ '^[0-9]+(\.[0-9]+)?$' THEN

                    v_errors := v_errors || jsonb_build_array(
                        'Invalid numerical odds value in ' || v_field
                    );

                ELSIF v_value::NUMERIC <= 1 THEN

                    v_errors := v_errors || jsonb_build_array(
                        'Odds must be greater than 1 in ' || v_field
                    );

                END IF;

            END IF;

        END LOOP;

        -- ----------------------------------------------------
        -- 3K. GENERATE SOURCE MATCH KEY
        -- ----------------------------------------------------

        IF v_div IS NOT NULL
           AND v_date IS NOT NULL
           AND v_time IS NOT NULL
           AND v_home IS NOT NULL
           AND v_away IS NOT NULL
        THEN

            v_source_key := CONCAT_WS(
                '|',
                v_div,
                v_date,
                v_time,
                LOWER(v_home),
                LOWER(v_away)
            );

        END IF;

        -- ----------------------------------------------------
        -- 3L. CHECK DUPLICATES
        -- ----------------------------------------------------

        IF v_source_key IS NOT NULL
           AND jsonb_array_length(v_errors) = 0
        THEN

            IF EXISTS (
                SELECT 1
                FROM public.fixture_source_records fsr
                WHERE fsr.data_source_id = v_batch.data_source_id
                  AND fsr.source_match_key = v_source_key
            ) OR EXISTS (
                SELECT 1
                FROM public.csv_import_staging previous
                WHERE previous.import_batch_id = p_import_batch_id
                  AND previous.row_number < v_row.row_number
                  AND previous.source_match_key = v_source_key
                  AND previous.validation_status IN (
                      'accepted',
                      'duplicate'
                  )
            ) THEN

                UPDATE public.csv_import_staging
                SET
                    validation_status = 'duplicate',
                    validation_errors = jsonb_build_array(
                        'Duplicate match record.'
                    ),
                    source_match_key = v_source_key,
                    validated_at = NOW()
                WHERE id = v_row.id;

                v_duplicated := v_duplicated + 1;

                CONTINUE;

            END IF;

        END IF;

        -- ----------------------------------------------------
        -- 3M. SAVE VALIDATION RESULT
        -- ----------------------------------------------------

        IF jsonb_array_length(v_errors) = 0 THEN

            UPDATE public.csv_import_staging
            SET
                validation_status = 'accepted',
                validation_errors = '[]'::jsonb,
                source_match_key = v_source_key,
                validated_at = NOW()
            WHERE id = v_row.id;

            v_accepted := v_accepted + 1;

        ELSE

            UPDATE public.csv_import_staging
            SET
                validation_status = 'rejected',
                validation_errors = v_errors,
                source_match_key = v_source_key,
                validated_at = NOW()
            WHERE id = v_row.id;

            v_rejected := v_rejected + 1;

        END IF;

    END LOOP;

    -- --------------------------------------------------------
    -- 4. UPDATE IMPORT BATCH COUNTS
    -- --------------------------------------------------------

    UPDATE public.data_import_batches
    SET
        records_found = v_total,
        records_imported = 0,
        records_rejected = v_rejected,
        records_duplicated = v_duplicated,
        error_summary = CASE
            WHEN v_rejected > 0 OR v_duplicated > 0
            THEN
                'CSV validation completed. '
                || v_accepted || ' accepted, '
                || v_rejected || ' rejected, '
                || v_duplicated || ' duplicates. '
                || 'No live records were imported.'
            ELSE
                'CSV validation completed successfully. '
                || v_accepted || ' records accepted. '
                || 'No live records were imported.'
        END
    WHERE id = p_import_batch_id;

    -- --------------------------------------------------------
    -- 5. RETURN VALIDATION SUMMARY
    -- --------------------------------------------------------

    RETURN jsonb_build_object(
        'import_batch_id', p_import_batch_id,
        'records_found', v_total,
        'records_accepted', v_accepted,
        'records_rejected', v_rejected,
        'records_duplicated', v_duplicated,
        'records_imported', 0,
        'live_tables_modified', FALSE,
        'validation_completed', TRUE
    );

END;

$function$;

COMMENT ON FUNCTION public.validate_football_data_import(UUID)
IS 'Validates Football-Data CSV records in staging without importing live match or odds records.';

-- ============================================================
-- END OF MIGRATION 011
-- ============================================================
