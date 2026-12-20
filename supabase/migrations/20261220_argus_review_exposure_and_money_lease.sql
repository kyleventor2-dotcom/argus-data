-- Analyst misidentification exposure fields and lease-aware finance records.
ALTER TABLE public.scan_detections ADD COLUMN IF NOT EXISTS adversarial_risk_note text;
ALTER TABLE public.scan_detections ADD COLUMN IF NOT EXISTS secondary_risk_level text;
ALTER TABLE public.scan_detections ADD COLUMN IF NOT EXISTS suggested_action text;
ALTER TABLE public.scan_detections ADD COLUMN IF NOT EXISTS adversarial_flagged_by uuid REFERENCES auth.users(id);
ALTER TABLE public.scan_detections ADD COLUMN IF NOT EXISTS adversarial_flagged_at timestamptz;
ALTER TABLE public.scan_detections DROP CONSTRAINT IF EXISTS scan_detections_secondary_risk_level_check;
ALTER TABLE public.scan_detections ADD CONSTRAINT scan_detections_secondary_risk_level_check CHECK (secondary_risk_level IS NULL OR secondary_risk_level IN ('low','moderate','high'));
CREATE INDEX IF NOT EXISTS scan_detections_adversarial_flag_idx ON public.scan_detections(secondary_risk_level) WHERE secondary_risk_level IS NOT NULL;

CREATE OR REPLACE FUNCTION public.get_lease_pad_count(p_lease_id uuid) RETURNS integer
LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,auth AS $$
DECLARE v_role text; v_count integer;
BEGIN
 v_role:=public.current_company_role();
 IF v_role NOT IN ('owner','admin','analyst') THEN RAISE EXCEPTION 'Insufficient role to inspect linked pad count.'; END IF;
 SELECT count(DISTINCT pad_id) INTO v_count FROM public.pads WHERE lease_id=p_lease_id AND lat IS NOT NULL AND lon IS NOT NULL;
 RETURN COALESCE(v_count,0);
END; $$;
REVOKE ALL ON FUNCTION public.get_lease_pad_count(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_lease_pad_count(uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.sync_money_transaction_lease() RETURNS trigger
LANGUAGE plpgsql SET search_path=public AS $$
BEGIN
 IF NEW.lease_id IS NULL OR (TG_OP='UPDATE' AND NEW.project_id IS DISTINCT FROM OLD.project_id AND NEW.lease_id IS NOT DISTINCT FROM OLD.lease_id) THEN
  IF NEW.project_id IS NOT NULL THEN SELECT p.lease_id INTO NEW.lease_id FROM public.projects p WHERE p.project_id=NEW.project_id;
  ELSE NEW.lease_id:=NULL; END IF;
 END IF;
 RETURN NEW;
END; $$;
DROP TRIGGER IF EXISTS money_transactions_lease_sync ON public.money_transactions;
CREATE TRIGGER money_transactions_lease_sync BEFORE INSERT OR UPDATE OF project_id,lease_id ON public.money_transactions
FOR EACH ROW EXECUTE FUNCTION public.sync_money_transaction_lease();
