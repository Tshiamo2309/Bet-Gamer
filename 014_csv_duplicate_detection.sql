
CREATE OR REPLACE FUNCTION public.detect_csv_duplicates(
    p_import_batch_id UUID
)
RETURNS TABLE (
    total_rows BIGINT,
    duplicate_rows BIGINT,
    rejected_rows BIGINT,
    pending_rows BIGINT
)
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = public
AS $$
BEGIN
    WITH ranked_matches AS (
        SELECT
            id,
            ROW_NUMBER() OVER (
                PARTITION BY
                    UPPER(TRIM(raw_row->>'Div')),
                    TRIM(raw_row->>'Date'),
                    TRIM(raw_row->>'Time'),
                    LOWER(TRIM(raw_row->>'HomeTeam')),
                    LOWER(TRIM(raw_row->>'AwayTeam'))
                ORDER BY row_number, id
            ) AS duplicate_number
        FROM public.csv_import_staging
        WHERE import_batch_id = p_import_batch_id
          AND jsonb_typeof(raw_row) = 'object'
          AND NULLIF(TRIM(raw_row->>'Div'), '') IS NOT NULL
          AND NULLIF(TRIM(raw_row->>'Date'), '') IS NOT NULL
          AND NULLIF(TRIM(raw_row->>'Time'), '') IS NOT NULL
          AND NULLIF(TRIM(raw_row->>'HomeTeam'), '') IS NOT NULL
          AND NULLIF(TRIM(raw_row->>'AwayTeam'), '') IS NOT NULL
    )
    UPDATE public.csv_import_staging AS staging
    SET
        validation_status = 'rejected',
        validation_errors = CASE
            WHEN EXISTS (
                SELECT 1
                FROM jsonb_array_elements(
                    COALESCE(staging.validation_errors, '[]'::JSONB)
                ) AS error_item
                WHERE error_item->>'code' = 'DUPLICATE_MATCH'
            )
            THEN staging.validation_errors
            ELSE COALESCE(staging.validation_errors, '[]'::JSONB)
                || jsonb_build_array(
                    jsonb_build_object(
                        'code', 'DUPLICATE_MATCH',
                        'message', 'This match appears more than once in this import batch.'
                    )
                )
        END,
        validated_at = NOW()
    FROM ranked_matches
    WHERE staging.id = ranked_matches.id
      AND ranked_matches.duplicate_number > 1;

    RETURN QUERY
    SELECT
        COUNT(*)::BIGINT,
        COUNT(*) FILTER (
            WHERE EXISTS (
                SELECT 1
                FROM jsonb_array_elements(
                    COALESCE(validation_errors, '[]'::JSONB)
                ) AS error_item
                WHERE error_item->>'code' = 'DUPLICATE_MATCH'
            )
        )::BIGINT,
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
