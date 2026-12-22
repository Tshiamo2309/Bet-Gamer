
CREATE OR REPLACE FUNCTION public.validate_csv_match_data(
    p_import_batch_id UUID
)
RETURNS TABLE (
    total_rows BIGINT,
    rejected_rows BIGINT,
    valid_rows BIGINT
)
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = public
AS $$
DECLARE
    v_row RECORD;
    v_errors JSONB;
    v_date DATE;
    v_time TIME;
    v_fthg INTEGER;
    v_ftag INTEGER;
    v_hthg INTEGER;
    v_htag INTEGER;
    v_result TEXT;
BEGIN
    FOR v_row IN
        SELECT id, raw_row, validation_errors
        FROM public.csv_import_staging
        WHERE import_batch_id = p_import_batch_id
          AND validation_status <> 'rejected'
    LOOP
        v_errors := COALESCE(v_row.validation_errors, '[]'::JSONB);

        BEGIN
            v_date := TO_DATE(v_row.raw_row->>'Date', 'DD/MM/YYYY');

            IF TO_CHAR(v_date, 'DD/MM/YYYY') <>
               v_row.raw_row->>'Date' THEN
                RAISE EXCEPTION 'Invalid match date';
            END IF;
        EXCEPTION WHEN OTHERS THEN
            v_errors := v_errors || jsonb_build_array(
                jsonb_build_object(
                    'code', 'INVALID_DATE',
                    'message', 'Date must use DD/MM/YYYY format.'
                )
            );
        END;

        BEGIN
            v_time := (v_row.raw_row->>'Time')::TIME;
        EXCEPTION WHEN OTHERS THEN
            v_errors := v_errors || jsonb_build_array(
                jsonb_build_object(
                    'code', 'INVALID_TIME',
                    'message', 'Invalid match time.'
                )
            );
        END;

        BEGIN
            v_fthg := (v_row.raw_row->>'FTHG')::INTEGER;
            v_ftag := (v_row.raw_row->>'FTAG')::INTEGER;
            v_hthg := (v_row.raw_row->>'HTHG')::INTEGER;
            v_htag := (v_row.raw_row->>'HTAG')::INTEGER;

            IF v_fthg < 0 OR v_ftag < 0
               OR v_hthg < 0 OR v_htag < 0 THEN
                RAISE EXCEPTION 'Negative score';
            END IF;

            IF v_hthg > v_fthg OR v_htag > v_ftag THEN
                RAISE EXCEPTION 'Half-time score exceeds full-time score';
            END IF;
        EXCEPTION WHEN OTHERS THEN
            v_errors := v_errors || jsonb_build_array(
                jsonb_build_object(
                    'code', 'INVALID_SCORE',
                    'message', 'Scores must be non-negative integers and half-time scores cannot exceed full-time scores.'
                )
            );
        END;

        v_result := UPPER(TRIM(v_row.raw_row->>'FTR'));

        IF v_result NOT IN ('H', 'D', 'A')
           OR (v_fthg > v_ftag AND v_result <> 'H')
           OR (v_fthg < v_ftag AND v_result <> 'A')
           OR (v_fthg = v_ftag AND v_result <> 'D') THEN
            v_errors := v_errors || jsonb_build_array(
                jsonb_build_object(
                    'code', 'INVALID_FULL_TIME_RESULT',
                    'message', 'Full-time result must match the full-time scores.'
                )
            );
        END IF;

        UPDATE public.csv_import_staging
        SET
            validation_status = CASE
                WHEN jsonb_array_length(v_errors) > 0
                    THEN 'rejected'
                ELSE 'pending'
            END,
            validation_errors = v_errors,
            validated_at = NOW()
        WHERE id = v_row.id;
    END LOOP;

    RETURN QUERY
    SELECT
        COUNT(*)::BIGINT,
        COUNT(*) FILTER (
            WHERE validation_status = 'rejected'
        )::BIGINT,
        COUNT(*) FILTER (
            WHERE validation_status = 'pending'
        )::BIGINT
    FROM public.csv_import_staging
    WHERE import_batch_id = p_import_batch_id;
END;
$$;
