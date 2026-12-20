-- Device sync schema applied to the shared Argus Supabase project.
CREATE TABLE IF NOT EXISTS public.devices (
 device_id uuid PRIMARY KEY DEFAULT gen_random_uuid(), device_name text NOT NULL,
 device_type text NOT NULL CHECK (device_type IN ('laptop','desktop','phone','server','external_drive')),
 owner_email text NOT NULL, last_seen_at timestamptz, last_sync_at timestamptz,
 repo_version text, os_info text, notes text, is_active boolean NOT NULL DEFAULT true,
 created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE IF NOT EXISTS public.device_files (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), device_id uuid NOT NULL REFERENCES public.devices(device_id) ON DELETE CASCADE,
 file_id uuid NOT NULL REFERENCES public.files(file_id) ON DELETE CASCADE, local_path text,
 status text NOT NULL DEFAULT 'present' CHECK (status IN ('present','missing','outdated','queued_for_pull','queued_for_push')),
 last_verified_at timestamptz, created_at timestamptz NOT NULL DEFAULT now(), UNIQUE(device_id,file_id)
);
CREATE TABLE IF NOT EXISTS public.device_snapshots (
 snapshot_id uuid PRIMARY KEY DEFAULT gen_random_uuid(), device_id uuid NOT NULL REFERENCES public.devices(device_id) ON DELETE CASCADE,
 snapshot_at timestamptz NOT NULL DEFAULT now(), repo_version text, file_count integer NOT NULL DEFAULT 0,
 total_size_bytes bigint NOT NULL DEFAULT 0, manifest jsonb NOT NULL DEFAULT '[]'::jsonb, notes text
);
ALTER TABLE public.files ADD COLUMN IF NOT EXISTS source_of_truth text NOT NULL DEFAULT 'cloud-supabase';
ALTER TABLE public.files ADD COLUMN IF NOT EXISTS is_local_only boolean NOT NULL DEFAULT false;
ALTER TABLE public.files DROP CONSTRAINT IF EXISTS files_source_of_truth_check;
ALTER TABLE public.files ADD CONSTRAINT files_source_of_truth_check CHECK (source_of_truth IN ('device','cloud-supabase','cloud-github','cloud-google-drive','cloud-r2','cloud-modal','mixed'));
ALTER TABLE public.devices ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.device_files ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.device_snapshots ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS devices_owner_or_admin ON public.devices;
CREATE POLICY devices_owner_or_admin ON public.devices FOR ALL TO authenticated
USING (public.current_company_role() IN ('owner','admin') OR lower(owner_email)=lower(auth.jwt()->>'email'))
WITH CHECK (public.current_company_role() IN ('owner','admin') OR lower(owner_email)=lower(auth.jwt()->>'email'));
DROP POLICY IF EXISTS device_files_owner_or_admin ON public.device_files;
CREATE POLICY device_files_owner_or_admin ON public.device_files FOR ALL TO authenticated
USING (public.current_company_role() IN ('owner','admin') OR EXISTS (SELECT 1 FROM public.devices d WHERE d.device_id=device_files.device_id AND lower(d.owner_email)=lower(auth.jwt()->>'email')))
WITH CHECK (public.current_company_role() IN ('owner','admin') OR EXISTS (SELECT 1 FROM public.devices d WHERE d.device_id=device_files.device_id AND lower(d.owner_email)=lower(auth.jwt()->>'email')));
DROP POLICY IF EXISTS device_snapshots_owner_or_admin ON public.device_snapshots;
CREATE POLICY device_snapshots_owner_or_admin ON public.device_snapshots FOR ALL TO authenticated
USING (public.current_company_role() IN ('owner','admin') OR EXISTS (SELECT 1 FROM public.devices d WHERE d.device_id=device_snapshots.device_id AND lower(d.owner_email)=lower(auth.jwt()->>'email')))
WITH CHECK (public.current_company_role() IN ('owner','admin') OR EXISTS (SELECT 1 FROM public.devices d WHERE d.device_id=device_snapshots.device_id AND lower(d.owner_email)=lower(auth.jwt()->>'email')));
CREATE INDEX IF NOT EXISTS devices_owner_email_idx ON public.devices(lower(owner_email));
CREATE INDEX IF NOT EXISTS devices_last_seen_idx ON public.devices(last_seen_at DESC);
CREATE INDEX IF NOT EXISTS device_files_device_status_idx ON public.device_files(device_id,status);
CREATE INDEX IF NOT EXISTS device_snapshots_device_time_idx ON public.device_snapshots(device_id,snapshot_at DESC);

CREATE OR REPLACE FUNCTION public.claim_next_scan_run(p_worker_id text DEFAULT NULL)
RETURNS SETOF public.scan_runs LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
 RETURN QUERY WITH candidate AS (
  SELECT s.scan_run_id FROM public.scan_runs s WHERE s.status='queued' ORDER BY s.created_at FOR UPDATE SKIP LOCKED LIMIT 1
 ) UPDATE public.scan_runs s SET status='acquiring',started_at=COALESCE(s.started_at,now()),
 analyst_notes=concat_ws(E'\n',NULLIF(s.analyst_notes,''),'[',now()::text,'] claimed by worker ',COALESCE(p_worker_id,'unspecified'))
 FROM candidate c WHERE s.scan_run_id=c.scan_run_id RETURNING s.*;
END; $$;
REVOKE ALL ON FUNCTION public.claim_next_scan_run(text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.claim_next_scan_run(text) TO service_role;
