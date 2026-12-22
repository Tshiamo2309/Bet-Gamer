CREATE OR REPLACE FUNCTION public.validate_csv_import_structure(
    p_import_batch_id UUID
)
RETURNS TABLE (
    total_rows BIGINT,
    rejected_rows BIGINT,
    structurally_valid_rows BIGINT
)
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = public
AS $$
DECLARE
    v_row RECORD;
    v_key TEXT;
    v_errors JSONB;
    v_column_count INTEGER;

    v_required_fields TEXT[] := ARRAY[
        'Div',
        'Date',
        'Time',
        'HomeTeam',
        'AwayTeam',
        'FTHG',
        'FTAG',
        'FTR',
        'HTHG',
        'HTAG',
        'HTR'
    ];
BEGIN
    FOR v_row IN
        SELECT id, raw_row
        FROM public.csv_import_staging
        WHERE import_batch_id = p_import_batch_id
    LOOP
        v_errors := '[]'::JSONB;

        IF jsonb_typeof(v_row.raw_row) <> 'object' THEN

            v_errors := v_errors || jsonb_build_array(
                jsonb_build_object(
                    'code', 'INVALID_ROW_FORMAT',
                    'message', 'CSV row must be stored as a JSON object.'
                )
            );

        ELSE

            SELECT COUNT(*)::INTEGER
            INTO v_column_count
            FROM jsonb_object_keys(v_row.raw_row);

            IF v_column_count <> 114 THEN

                v_errors := v_errors || jsonb_build_array(
                    jsonb_build_object(
                        'code', 'INVALID_COLUMN_COUNT',
                        'expected', 114,
                        'actual', v_column_count
                    )
                );

            END IF;

            FOREACH v_key IN ARRAY v_required_fields
            LOOP

                IF NOT (v_row.raw_row ? v_key) THEN

                    v_errors := v_errors || jsonb_build_array(
                        jsonb_build_object(
                            'code', 'MISSING_REQUIRED_FIELD',
                            'field', v_key
                        )
                    );

                END IF;

            END LOOP;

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
