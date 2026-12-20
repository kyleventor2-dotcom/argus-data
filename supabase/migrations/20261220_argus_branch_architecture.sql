-- Shared ARGUS DATA LLC branch architecture. Applied to Supabase project vbgradrfremdmzvphjns.
DO $$ BEGIN CREATE TYPE public.branch_type AS ENUM ('security','lead_gen','corporate'); EXCEPTION WHEN duplicate_object THEN NULL; END $$;

-- Shared operational records default to Security for backwards compatibility.
ALTER TABLE public.projects ADD COLUMN IF NOT EXISTS branch public.branch_type NOT NULL DEFAULT 'security';
ALTER TABLE public.contacts ADD COLUMN IF NOT EXISTS branch public.branch_type NOT NULL DEFAULT 'security';
ALTER TABLE public.tasks ADD COLUMN IF NOT EXISTS branch public.branch_type NOT NULL DEFAULT 'security';
ALTER TABLE public.money_transactions ADD COLUMN IF NOT EXISTS branch public.branch_type NOT NULL DEFAULT 'security';
ALTER TABLE public.service_contracts ADD COLUMN IF NOT EXISTS branch public.branch_type NOT NULL DEFAULT 'security';
ALTER TABLE public.activity_log ADD COLUMN IF NOT EXISTS branch public.branch_type NOT NULL DEFAULT 'security';
ALTER TABLE public.deliverables ADD COLUMN IF NOT EXISTS branch public.branch_type NOT NULL DEFAULT 'security';
ALTER TABLE public.scan_runs ADD COLUMN IF NOT EXISTS branch public.branch_type NOT NULL DEFAULT 'security';
ALTER TABLE public.scan_runs ALTER COLUMN lease_id DROP NOT NULL;
ALTER TABLE public.operators ADD COLUMN IF NOT EXISTS branch text[] NOT NULL DEFAULT ARRAY['security']::text[];
ALTER TABLE public.operators ADD COLUMN IF NOT EXISTS parent_company text DEFAULT 'Argus Data LLC';
ALTER TABLE public.company_users ADD COLUMN IF NOT EXISTS allowed_branches text[] NOT NULL DEFAULT ARRAY['security']::text[];
ALTER TABLE public.operators DROP CONSTRAINT IF EXISTS operators_branch_allowed_check;
ALTER TABLE public.operators ADD CONSTRAINT operators_branch_allowed_check CHECK (branch <@ ARRAY['security','lead_gen']::text[] AND cardinality(branch)>0);
ALTER TABLE public.company_users DROP CONSTRAINT IF EXISTS company_users_allowed_branches_check;
ALTER TABLE public.company_users ADD CONSTRAINT company_users_allowed_branches_check CHECK (allowed_branches <@ ARRAY['security','lead_gen']::text[] AND cardinality(allowed_branches)>0);

CREATE TABLE IF NOT EXISTS public.company_branches (
 branch_id uuid PRIMARY KEY DEFAULT gen_random_uuid(), branch_key text NOT NULL UNIQUE CHECK(branch_key IN ('security','lead_gen')),
 branch_name text NOT NULL, is_active boolean NOT NULL DEFAULT true, metadata jsonb NOT NULL DEFAULT '{}'::jsonb, created_at timestamptz NOT NULL DEFAULT now()
);
INSERT INTO public.company_branches(branch_key,branch_name,is_active) VALUES
 ('security','Argus Security',true),('lead_gen','Argus Data Lead Gen',true)
ON CONFLICT(branch_key) DO UPDATE SET branch_name=EXCLUDED.branch_name,is_active=EXCLUDED.is_active;

-- Lead Gen's specialist data tables are branch-scoped as well.
DO $$ DECLARE t text; BEGIN
 FOREACH t IN ARRAY ARRAY['locations','assignments','outputs','workers','snapshots','snapshot_pads','deltas','permits','bids','triggers','forward_signals','phase2_records','sender_affinity','daily_quota','outreach_log','pads'] LOOP
  EXECUTE format('ALTER TABLE public.%I ADD COLUMN IF NOT EXISTS branch public.branch_type NOT NULL DEFAULT ''lead_gen''',t);
  EXECUTE format('CREATE INDEX IF NOT EXISTS %I ON public.%I(branch)',t||'_branch_idx',t);
 END LOOP;
END $$;
ALTER TABLE public.pads ADD COLUMN IF NOT EXISTS lease_id uuid REFERENCES public.leases(lease_id);
ALTER TABLE public.money_transactions ADD COLUMN IF NOT EXISTS lease_id uuid REFERENCES public.leases(lease_id);
ALTER TABLE public.projects DROP CONSTRAINT IF EXISTS projects_branch_project_type_check;
ALTER TABLE public.projects ADD CONSTRAINT projects_branch_project_type_check CHECK (project_type IS NULL OR (branch='security' AND project_type IN ('lease_intelligence','asset_inventory','monitoring','custom')) OR (branch='lead_gen' AND project_type IN ('parking_lot','porta_potty','custom')) OR (branch='corporate' AND project_type IN ('corporate','custom')));

CREATE INDEX IF NOT EXISTS projects_branch_idx ON public.projects(branch);
CREATE INDEX IF NOT EXISTS contacts_branch_idx ON public.contacts(branch);
CREATE INDEX IF NOT EXISTS tasks_branch_idx ON public.tasks(branch);
CREATE INDEX IF NOT EXISTS money_transactions_branch_idx ON public.money_transactions(branch);
CREATE INDEX IF NOT EXISTS service_contracts_branch_idx ON public.service_contracts(branch);
CREATE INDEX IF NOT EXISTS activity_log_branch_idx ON public.activity_log(branch);
CREATE INDEX IF NOT EXISTS deliverables_branch_idx ON public.deliverables(branch);
CREATE INDEX IF NOT EXISTS scan_runs_branch_idx ON public.scan_runs(branch);
CREATE INDEX IF NOT EXISTS operators_branch_gin_idx ON public.operators USING gin(branch);

CREATE OR REPLACE FUNCTION public.current_company_role() RETURNS text LANGUAGE sql STABLE SECURITY DEFINER SET search_path=public,auth AS $$
 SELECT cu.role FROM public.company_users cu WHERE cu.user_id=auth.uid() AND cu.is_active=true LIMIT 1 $$;
CREATE OR REPLACE FUNCTION public.current_allowed_branches() RETURNS text[] LANGUAGE sql STABLE SECURITY DEFINER SET search_path=public,auth AS $$
 SELECT CASE WHEN public.current_company_role() IN ('owner','admin') THEN ARRAY['security','lead_gen']::text[]
 ELSE COALESCE((SELECT cu.allowed_branches FROM public.company_users cu WHERE cu.user_id=auth.uid() AND cu.is_active=true LIMIT 1),ARRAY[]::text[]) END $$;
CREATE OR REPLACE FUNCTION public.can_access_branch(p_branch text) RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=public,auth AS $$
 SELECT public.current_company_role() IN ('owner','admin') OR p_branch=ANY(public.current_allowed_branches()) $$;
CREATE OR REPLACE FUNCTION public.can_access_operator_branches(p_branches text[]) RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=public,auth AS $$
 SELECT public.current_company_role() IN ('owner','admin') OR COALESCE(p_branches,ARRAY[]::text[]) && public.current_allowed_branches() $$;
CREATE OR REPLACE FUNCTION public.can_view_all_branches() RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=public,auth AS $$
 SELECT public.current_company_role() IN ('owner','admin') $$;

-- Restrictive policies layer branch scope over the existing role-specific RLS policies.
DO $$ DECLARE t text; BEGIN
 FOREACH t IN ARRAY ARRAY['projects','contacts','tasks','money_transactions','service_contracts','activity_log','deliverables','scan_runs','locations','assignments','outputs','workers','snapshots','snapshot_pads','deltas','permits','bids','triggers','forward_signals','phase2_records','sender_affinity','daily_quota','outreach_log','pads'] LOOP
  EXECUTE format('DROP POLICY IF EXISTS branch_scope_guard ON public.%I',t);
  EXECUTE format('CREATE POLICY branch_scope_guard ON public.%I AS RESTRICTIVE FOR ALL TO authenticated USING (public.can_access_branch(branch::text)) WITH CHECK (public.can_access_branch(branch::text))',t);
 END LOOP;
END $$;
DROP POLICY IF EXISTS branch_scope_guard ON public.operators;
CREATE POLICY branch_scope_guard ON public.operators AS RESTRICTIVE FOR ALL TO authenticated USING(public.can_access_operator_branches(branch)) WITH CHECK(public.can_access_operator_branches(branch));
ALTER TABLE public.company_branches ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS company_branches_member_read ON public.company_branches;
CREATE POLICY company_branches_member_read ON public.company_branches FOR SELECT TO authenticated USING(public.can_access_branch(branch_key));
DROP POLICY IF EXISTS company_branches_admin_manage ON public.company_branches;
CREATE POLICY company_branches_admin_manage ON public.company_branches FOR ALL TO authenticated USING(public.can_view_all_branches()) WITH CHECK(public.can_view_all_branches());

-- Lead Gen detection runs use scan_runs but do not require a Security lease.
CREATE OR REPLACE FUNCTION private.require_authorized_scan_scope() RETURNS trigger LANGUAGE plpgsql SET search_path TO '' AS $function$
DECLARE v_scope_status text; v_authorization_reference text; v_authorization_start date; v_authorization_end date; v_operator_id uuid; v_project_operator_id uuid; v_project_lease_id uuid; v_project_branch text;
BEGIN
 IF NEW.branch='lead_gen' THEN
  IF NEW.project_id IS NULL THEN RAISE EXCEPTION 'Lead Gen detection run requires a project.'; END IF;
  SELECT p.operator_id,p.lease_id,p.branch::text INTO v_project_operator_id,v_project_lease_id,v_project_branch FROM public.projects p WHERE p.project_id=NEW.project_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'Detection run references a project that does not exist.'; END IF;
  IF v_project_branch<>'lead_gen' THEN RAISE EXCEPTION 'Lead Gen detection run must reference a Lead Gen project.'; END IF;
  IF NEW.lease_id IS NOT NULL THEN RAISE EXCEPTION 'Lead Gen detection runs do not use Security lease authorization; leave lease_id empty.'; END IF;
  RETURN NEW;
 END IF;
 SELECT l.scope_status,l.authorization_reference,l.authorization_start,l.authorization_end,l.operator_id INTO v_scope_status,v_authorization_reference,v_authorization_start,v_authorization_end,v_operator_id FROM public.leases l WHERE l.lease_id=NEW.lease_id;
 IF NOT FOUND THEN RAISE EXCEPTION 'Security scan run requires an existing lease.'; END IF;
 IF v_scope_status<>'authorized' OR nullif(btrim(v_authorization_reference),'') IS NULL THEN RAISE EXCEPTION 'Scan run blocked: lease scope is not authorized or has no authorization reference.'; END IF;
 IF v_authorization_start IS NOT NULL AND v_authorization_start>current_date THEN RAISE EXCEPTION 'Scan run blocked: lease authorization has not started.'; END IF;
 IF v_authorization_end IS NOT NULL AND v_authorization_end<current_date THEN RAISE EXCEPTION 'Scan run blocked: lease authorization has expired.'; END IF;
 IF NEW.project_id IS NOT NULL THEN
  SELECT p.operator_id,p.lease_id,p.branch::text INTO v_project_operator_id,v_project_lease_id,v_project_branch FROM public.projects p WHERE p.project_id=NEW.project_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'Scan run references a project that does not exist.'; END IF;
  IF v_project_branch<>'security' THEN RAISE EXCEPTION 'Security scan run must reference a Security project.'; END IF;
  IF v_project_operator_id IS NOT NULL AND v_project_operator_id<>v_operator_id THEN RAISE EXCEPTION 'Scan run project and lease belong to different operators.'; END IF;
  IF v_project_lease_id IS NOT NULL AND v_project_lease_id<>NEW.lease_id THEN RAISE EXCEPTION 'Scan run project is already assigned to a different lease.'; END IF;
 END IF;
 RETURN NEW;
END; $function$;

CREATE OR REPLACE FUNCTION public.derive_lease_boundary_from_pads(p_lease_id uuid) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,private,auth,extensions AS $$
DECLARE v_count integer; v_boundary geometry; v_acreage numeric; v_role text;
BEGIN
 v_role:=public.current_company_role(); IF v_role NOT IN ('owner','admin','analyst') THEN RAISE EXCEPTION 'Only owner, admin, or analyst roles may derive lease boundaries.'; END IF;
 SELECT count(DISTINCT p.pad_id) INTO v_count FROM public.pads p WHERE p.lease_id=p_lease_id AND p.lat IS NOT NULL AND p.lon IS NOT NULL;
 IF v_count<2 THEN RAISE EXCEPTION 'At least two linked pad locations are required.'; END IF;
 SELECT ST_Multi(ST_Buffer(ST_ConvexHull(ST_Collect(ST_SetSRID(ST_MakePoint(p.lon::double precision,p.lat::double precision),4326)))::geography,500)::geometry) INTO v_boundary FROM public.pads p WHERE p.lease_id=p_lease_id AND p.lat IS NOT NULL AND p.lon IS NOT NULL;
 IF v_boundary IS NULL OR NOT ST_IsValid(v_boundary) THEN RAISE EXCEPTION 'Derived boundary is not valid geometry.'; END IF;
 v_acreage:=round((ST_Area(v_boundary::geography)/4046.8564224)::numeric,2);
 UPDATE public.leases SET boundary=v_boundary,acreage=v_acreage,updated_at=now() WHERE lease_id=p_lease_id;
 IF NOT FOUND THEN RAISE EXCEPTION 'Lease not found.'; END IF;
 RETURN jsonb_build_object('lease_id',p_lease_id,'linked_pad_count',v_count,'acreage',v_acreage,'boundary',ST_AsGeoJSON(v_boundary)::jsonb);
END; $$;
REVOKE ALL ON FUNCTION public.derive_lease_boundary_from_pads(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.derive_lease_boundary_from_pads(uuid) TO authenticated;

CREATE OR REPLACE VIEW public.v_branch_totals WITH (security_invoker=true) AS
SELECT b.branch_key::public.branch_type AS branch,
 (SELECT count(*) FROM public.operators o WHERE b.branch_key=ANY(o.branch))::bigint AS total_operators,
 (SELECT count(*) FROM public.projects p WHERE p.branch::text=b.branch_key)::bigint AS total_projects,
 (SELECT count(*) FROM public.scan_runs s WHERE s.branch::text=b.branch_key)::bigint AS total_scan_runs,
 COALESCE((SELECT sum(m.amount) FROM public.money_transactions m WHERE m.branch::text=b.branch_key AND m.transaction_type IN ('revenue','setup_fee','monthly_fee','lead_sale','commission')),0)::numeric AS total_revenue,
 COALESCE((SELECT sum(m.amount) FROM public.money_transactions m WHERE m.branch::text=b.branch_key AND m.transaction_type='expense'),0)::numeric AS total_expenses,
 (COALESCE((SELECT sum(m.amount) FROM public.money_transactions m WHERE m.branch::text=b.branch_key AND m.transaction_type IN ('revenue','setup_fee','monthly_fee','lead_sale','commission')),0)-COALESCE((SELECT sum(m.amount) FROM public.money_transactions m WHERE m.branch::text=b.branch_key AND m.transaction_type='expense'),0))::numeric AS net_position
FROM public.company_branches b WHERE b.is_active=true AND public.can_access_branch(b.branch_key);
CREATE OR REPLACE VIEW public.v_corporate_totals WITH (security_invoker=true) AS
SELECT (SELECT count(DISTINCT o.operator_id) FROM public.operators o WHERE o.branch && ARRAY['security','lead_gen']::text[])::bigint AS total_operators,
 COALESCE(sum(v.total_projects),0)::bigint AS total_projects,COALESCE(sum(v.total_scan_runs),0)::bigint AS total_scan_runs,
 COALESCE(sum(v.total_revenue),0)::numeric AS total_revenue,COALESCE(sum(v.total_expenses),0)::numeric AS total_expenses,COALESCE(sum(v.net_position),0)::numeric AS net_position
FROM public.v_branch_totals v WHERE public.can_view_all_branches();
CREATE OR REPLACE VIEW public.v_project_type_revenue WITH (security_invoker=true) AS
SELECT p.branch,p.project_type,count(DISTINCT p.project_id)::bigint AS project_count,
 COALESCE(sum(m.amount) FILTER(WHERE m.transaction_type IN ('revenue','setup_fee','monthly_fee','lead_sale','commission')),0)::numeric AS total_revenue
FROM public.projects p LEFT JOIN public.money_transactions m ON m.project_id=p.project_id AND m.branch=p.branch
WHERE public.can_access_branch(p.branch::text) GROUP BY p.branch,p.project_type;
GRANT SELECT ON public.v_branch_totals,public.v_corporate_totals,public.v_project_type_revenue TO authenticated;
