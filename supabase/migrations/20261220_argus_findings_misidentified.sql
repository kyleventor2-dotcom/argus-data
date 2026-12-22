-- Restore adversarial-risk and misidentified-target classification fields.

ALTER TABLE public.scan_detections
  ADD COLUMN IF NOT EXISTS adversarial_risk_flag
  boolean NOT NULL DEFAULT false;

ALTER TABLE public.findings
  ADD COLUMN IF NOT EXISTS finding_type
  text NOT NULL DEFAULT 'primary';

ALTER TABLE public.findings
  ADD COLUMN IF NOT EXISTS misidentified_source_detection_ids
  uuid[] NOT NULL DEFAULT '{}'::uuid[];

ALTER TABLE public.findings
  ADD COLUMN IF NOT EXISTS misidentified_count
  integer NOT NULL DEFAULT 0;

ALTER TABLE public.findings
  DROP CONSTRAINT IF EXISTS findings_finding_type_check;

ALTER TABLE public.findings
  ADD CONSTRAINT findings_finding_type_check
  CHECK (
    finding_type IN (
      'primary',
      'watchlist',
      'misidentified_target'
    )
  );

ALTER TABLE public.findings
  DROP CONSTRAINT IF EXISTS findings_misidentified_count_check;

ALTER TABLE public.findings
  ADD CONSTRAINT findings_misidentified_count_check
  CHECK (misidentified_count >= 0);
