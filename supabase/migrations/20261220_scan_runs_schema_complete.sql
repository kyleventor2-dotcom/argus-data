-- Restore the complete current scan_runs table definition.
-- The baseline projects and leases tables must already exist.
-- branch_type is established by the earlier branch architecture migration.

CREATE TABLE IF NOT EXISTS public.scan_runs (
  scan_run_id uuid NOT NULL DEFAULT gen_random_uuid(),
  project_id uuid,
  lease_id uuid,
  run_code text,
  run_type text NOT NULL DEFAULT 'baseline',
  status text NOT NULL DEFAULT 'queued',

  imagery_start timestamptz,
  imagery_end timestamptz,
  imagery_provider text,

  model_name text,
  model_version text,
  model_weights_hash text,
  confidence_threshold numeric,

  total_tiles integer NOT NULL DEFAULT 0,
  total_detections integer NOT NULL DEFAULT 0,

  started_at timestamptz,
  completed_at timestamptz,

  audit_json jsonb,
  audit_schema_version text,

  error_message text,
  analyst_notes text,

  created_by uuid,
  created_at timestamptz NOT NULL DEFAULT now(),

  branch public.branch_type NOT NULL DEFAULT 'security',

  CONSTRAINT scan_runs_pkey PRIMARY KEY (scan_run_id),
  CONSTRAINT scan_runs_run_code_key UNIQUE (run_code),

  CONSTRAINT scan_runs_project_id_fkey
    FOREIGN KEY (project_id)
    REFERENCES public.projects(project_id)
    ON DELETE SET NULL,

  CONSTRAINT scan_runs_lease_id_fkey
    FOREIGN KEY (lease_id)
    REFERENCES public.leases(lease_id)
    ON DELETE CASCADE,

  CONSTRAINT scan_runs_created_by_fkey
    FOREIGN KEY (created_by)
    REFERENCES auth.users(id)
    ON DELETE SET NULL,

  CONSTRAINT scan_runs_run_type_check
    CHECK (
      run_type IN (
        'baseline',
        'scheduled',
        'on_demand',
        'delta',
        'quality_check'
      )
    ),

  CONSTRAINT scan_runs_status_check
    CHECK (
      status IN (
        'queued',
        'acquiring',
        'processing',
        'analyst_review',
        'complete',
        'failed',
        'cancelled'
      )
    )
);

ALTER TABLE public.scan_runs
  ADD COLUMN IF NOT EXISTS scan_run_id
  uuid NOT NULL DEFAULT gen_random_uuid();

ALTER TABLE public.scan_runs
  ADD COLUMN IF NOT EXISTS project_id uuid;

ALTER TABLE public.scan_runs
  ADD COLUMN IF NOT EXISTS lease_id uuid;

ALTER TABLE public.scan_runs
  ADD COLUMN IF NOT EXISTS run_code text;

ALTER TABLE public.scan_runs
  ADD COLUMN IF NOT EXISTS run_type
  text NOT NULL DEFAULT 'baseline';

ALTER TABLE public.scan_runs
  ADD COLUMN IF NOT EXISTS status
  text NOT NULL DEFAULT 'queued';

ALTER TABLE public.scan_runs
  ADD COLUMN IF NOT EXISTS imagery_start timestamptz;

ALTER TABLE public.scan_runs
  ADD COLUMN IF NOT EXISTS imagery_end timestamptz;

ALTER TABLE public.scan_runs
  ADD COLUMN IF NOT EXISTS imagery_provider text;

ALTER TABLE public.scan_runs
  ADD COLUMN IF NOT EXISTS model_name text;

ALTER TABLE public.scan_runs
  ADD COLUMN IF NOT EXISTS model_version text;

ALTER TABLE public.scan_runs
  ADD COLUMN IF NOT EXISTS model_weights_hash text;

ALTER TABLE public.scan_runs
  ADD COLUMN IF NOT EXISTS confidence_threshold numeric;

ALTER TABLE public.scan_runs
  ADD COLUMN IF NOT EXISTS total_tiles
  integer NOT NULL DEFAULT 0;

ALTER TABLE public.scan_runs
  ADD COLUMN IF NOT EXISTS total_detections
  integer NOT NULL DEFAULT 0;

ALTER TABLE public.scan_runs
  ADD COLUMN IF NOT EXISTS started_at timestamptz;

ALTER TABLE public.scan_runs
  ADD COLUMN IF NOT EXISTS completed_at timestamptz;

ALTER TABLE public.scan_runs
  ADD COLUMN IF NOT EXISTS audit_json jsonb;

ALTER TABLE public.scan_runs
  ADD COLUMN IF NOT EXISTS audit_schema_version text;

ALTER TABLE public.scan_runs
  ADD COLUMN IF NOT EXISTS error_message text;

ALTER TABLE public.scan_runs
  ADD COLUMN IF NOT EXISTS analyst_notes text;

ALTER TABLE public.scan_runs
  ADD COLUMN IF NOT EXISTS created_by uuid;

ALTER TABLE public.scan_runs
  ADD COLUMN IF NOT EXISTS created_at
  timestamptz NOT NULL DEFAULT now();

ALTER TABLE public.scan_runs
  ADD COLUMN IF NOT EXISTS branch
  public.branch_type NOT NULL DEFAULT 'security';

-- Add missing constraints without duplicating constraints already present.
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid = 'public.scan_runs'::regclass
      AND conname = 'scan_runs_pkey'
  ) THEN
    ALTER TABLE public.scan_runs
      ADD CONSTRAINT scan_runs_pkey PRIMARY KEY (scan_run_id);
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid = 'public.scan_runs'::regclass
      AND conname = 'scan_runs_run_code_key'
  ) THEN
    ALTER TABLE public.scan_runs
      ADD CONSTRAINT scan_runs_run_code_key UNIQUE (run_code);
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid = 'public.scan_runs'::regclass
      AND conname = 'scan_runs_project_id_fkey'
  ) THEN
    ALTER TABLE public.scan_runs
      ADD CONSTRAINT scan_runs_project_id_fkey
      FOREIGN KEY (project_id)
      REFERENCES public.projects(project_id)
      ON DELETE SET NULL;
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid = 'public.scan_runs'::regclass
      AND conname = 'scan_runs_lease_id_fkey'
  ) THEN
    ALTER TABLE public.scan_runs
      ADD CONSTRAINT scan_runs_lease_id_fkey
      FOREIGN KEY (lease_id)
      REFERENCES public.leases(lease_id)
      ON DELETE CASCADE;
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid = 'public.scan_runs'::regclass
      AND conname = 'scan_runs_created_by_fkey'
  ) THEN
    ALTER TABLE public.scan_runs
      ADD CONSTRAINT scan_runs_created_by_fkey
      FOREIGN KEY (created_by)
      REFERENCES auth.users(id)
      ON DELETE SET NULL;
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid = 'public.scan_runs'::regclass
      AND conname = 'scan_runs_run_type_check'
  ) THEN
    ALTER TABLE public.scan_runs
      ADD CONSTRAINT scan_runs_run_type_check
      CHECK (
        run_type IN (
          'baseline',
          'scheduled',
          'on_demand',
          'delta',
          'quality_check'
        )
      );
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid = 'public.scan_runs'::regclass
      AND conname = 'scan_runs_status_check'
  ) THEN
    ALTER TABLE public.scan_runs
      ADD CONSTRAINT scan_runs_status_check
      CHECK (
        status IN (
          'queued',
          'acquiring',
          'processing',
          'analyst_review',
          'complete',
          'failed',
          'cancelled'
        )
      );
  END IF;
END
$$;

CREATE INDEX IF NOT EXISTS scan_runs_branch_idx
  ON public.scan_runs(branch);
