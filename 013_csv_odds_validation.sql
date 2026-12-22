
CREATE OR REPLACE FUNCTION public.validate_csv_odds(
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
    v_field TEXT;
    v_value TEXT;
    v_odds NUMERIC;
    v_odds_fields TEXT[] := ARRAY[
        'B365>2.5',
        'B365<2.5',
        'Max>2.5',
        'Max<2.5',
        'Avg>2.5',
        'Avg<2.5',
        'BFE>2.5',
        'BFE<2.5',
        'B365C>2.5',
        'B365C<2.5',
        'MaxC>2.5',
        'MaxC<2.5',
        'AvgC>2.5',
        'AvgC<2.5',
        'BFEC>2.5',
        'BFEC<2.5'
    ];
BEGIN
    FOR v_row IN
        SELECT id, raw_row, validation_errors
        FROM public.csv_import_staging
        WHERE import_batch_id = p_import_batch_id
          AND validation_status <> 'rejected'
    LOOP
        v_errors := COALESCE(v_row.validation_errors, '[]'::JSONB);

        FOREACH v_field IN ARRAY v_odds_fields
        LOOP
            v_value := NULLIF(TRIM(v_row.raw_row->>v_field), '');

            IF v_value IS NOT NULL THEN
                BEGIN
                    v_odds := v_value::NUMERIC;

                    IF v_odds <= 1 THEN
                        RAISE EXCEPTION 'Odds must be greater than 1';
                    END IF;

                EXCEPTION WHEN OTHERS THEN
                    v_errors := v_errors || jsonb_build_array(
                        jsonb_build_object(
                            'code', 'INVALID_ODDS',
                            'field', v_field,
                            'value', v_value,
                            'message', 'Odds must be numeric and greater than 1.00.'
                        )
                    );
                END;
            END IF;
        END LOOP;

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
