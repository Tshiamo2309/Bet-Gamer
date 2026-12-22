
BEGIN;

ALTER TABLE public.data_sources
    ADD COLUMN IF NOT EXISTS license_name TEXT,
    ADD COLUMN IF NOT EXISTS terms_url TEXT,
    ADD COLUMN IF NOT EXISTS permission_status TEXT
        NOT NULL DEFAULT 'pending',
    ADD COLUMN IF NOT EXISTS commercial_use_allowed BOOLEAN,
    ADD COLUMN IF NOT EXISTS attribution_required BOOLEAN,
    ADD COLUMN IF NOT EXISTS automated_download_allowed BOOLEAN,
    ADD COLUMN IF NOT EXISTS data_categories TEXT[]
        NOT NULL DEFAULT '{}',
    ADD COLUMN IF NOT EXISTS attribution_text TEXT,
    ADD COLUMN IF NOT EXISTS usage_restrictions TEXT,
    ADD COLUMN IF NOT EXISTS permission_review_notes TEXT,
    ADD COLUMN IF NOT EXISTS last_terms_reviewed_at TIMESTAMPTZ;

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1
        FROM pg_constraint
        WHERE conname = 'data_sources_permission_status_check'
          AND conrelid = 'public.data_sources'::regclass
    ) THEN
        ALTER TABLE public.data_sources
        ADD CONSTRAINT data_sources_permission_status_check
        CHECK (
            permission_status IN (
                'pending',
                'approved',
                'restricted',
                'prohibited'
            )
        );
    END IF;
END $$;

CREATE INDEX IF NOT EXISTS
    idx_data_sources_permission_status
ON public.data_sources(permission_status);

COMMIT;
