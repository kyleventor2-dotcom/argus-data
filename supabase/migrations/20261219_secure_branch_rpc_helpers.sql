-- Move SECURITY DEFINER helpers into the private schema and expose safe invoker wrappers.
CREATE SCHEMA IF NOT EXISTS private;
CREATE OR REPLACE FUNCTION private.current_company_role() RETURNS text LANGUAGE sql STABLE SECURITY DEFINER SET search_path=public,auth AS $$ SELECT cu.role FROM public.company_users cu WHERE cu.user_id=auth.uid() AND cu.is_active=true LIMIT 1 $$;
CREATE OR REPLACE FUNCTION private.current_allowed_branches() RETURNS text[] LANGUAGE sql STABLE SECURITY DEFINER SET search_path=public,auth AS $$ SELECT CASE WHEN private.current_company_role() IN ('owner','admin') THEN ARRAY['security','lead_gen']::text[] ELSE COALESCE((SELECT cu.allowed_branches FROM public.company_users cu WHERE cu.user_id=auth.uid() AND cu.is_active=true LIMIT 1),ARRAY[]::text[]) END $$;
CREATE OR REPLACE FUNCTION private.can_access_branch(p_branch text) RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=public,auth AS $$ SELECT private.current_company_role() IN ('owner','admin') OR p_branch=ANY(private.current_allowed_branches()) $$;
CREATE OR REPLACE FUNCTION private.can_access_operator_branches(p_branches text[]) RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=public,auth AS $$ SELECT private.current_company_role() IN ('owner','admin') OR COALESCE(p_branches,ARRAY[]::text[]) && private.current_allowed_branches() $$;
CREATE OR REPLACE FUNCTION private.can_view_all_branches() RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=public,auth AS $$ SELECT private.current_company_role() IN ('owner','admin') $$;
GRANT USAGE ON SCHEMA private TO authenticated;
GRANT EXECUTE ON FUNCTION private.current_company_role(),private.current_allowed_branches(),private.can_access_branch(text),private.can_access_operator_branches(text[]),private.can_view_all_branches() TO authenticated;
REVOKE ALL ON FUNCTION private.current_company_role(),private.current_allowed_branches(),private.can_access_branch(text),private.can_access_operator_branches(text[]),private.can_view_all_branches() FROM PUBLIC,anon;
CREATE OR REPLACE FUNCTION public.current_company_role() RETURNS text LANGUAGE sql STABLE SECURITY INVOKER SET search_path=public,private,auth AS $$ SELECT private.current_company_role() $$;
CREATE OR REPLACE FUNCTION public.current_allowed_branches() RETURNS text[] LANGUAGE sql STABLE SECURITY INVOKER SET search_path=public,private,auth AS $$ SELECT private.current_allowed_branches() $$;
CREATE OR REPLACE FUNCTION public.can_access_branch(p_branch text) RETURNS boolean LANGUAGE sql STABLE SECURITY INVOKER SET search_path=public,private,auth AS $$ SELECT private.can_access_branch(p_branch) $$;
CREATE OR REPLACE FUNCTION public.can_access_operator_branches(p_branches text[]) RETURNS boolean LANGUAGE sql STABLE SECURITY INVOKER SET search_path=public,private,auth AS $$ SELECT private.can_access_operator_branches(p_branches) $$;
CREATE OR REPLACE FUNCTION public.can_view_all_branches() RETURNS boolean LANGUAGE sql STABLE SECURITY INVOKER SET search_path=public,private,auth AS $$ SELECT private.can_view_all_branches() $$;
-- See the migration's public RPC wrappers for derive_lease_boundary_from_pads and get_lease_pad_count.

CREATE OR REPLACE FUNCTION private._get_lease_pad_count(p_lease_id uuid) RETURNS integer
LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,auth AS $$
DECLARE v_role text; v_count integer;
BEGIN
 v_role:=private.current_company_role();
 IF v_role NOT IN ('owner','admin','analyst') THEN RAISE EXCEPTION 'Insufficient role to inspect linked pad count.'; END IF;
 SELECT count(DISTINCT pad_id) INTO v_count FROM public.pads WHERE lease_id=p_lease_id AND lat IS NOT NULL AND lon IS NOT NULL;
 RETURN COALESCE(v_count,0);
END; $$;
CREATE OR REPLACE FUNCTION public.get_lease_pad_count(p_lease_id uuid) RETURNS integer
LANGUAGE sql SECURITY INVOKER SET search_path=public,private AS $$ SELECT private._get_lease_pad_count(p_lease_id) $$;
GRANT EXECUTE ON FUNCTION private._get_lease_pad_count(uuid) TO authenticated;
REVOKE ALL ON FUNCTION private._get_lease_pad_count(uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.get_lease_pad_count(uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.get_lease_pad_count(uuid) FROM PUBLIC,anon;

CREATE OR REPLACE FUNCTION private._derive_lease_boundary_from_pads(p_lease_id uuid) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,private,auth,extensions AS $$
DECLARE v_count integer; v_boundary geometry; v_acreage numeric; v_role text;
BEGIN
 v_role:=private.current_company_role();
 IF v_role NOT IN ('owner','admin','analyst') THEN RAISE EXCEPTION 'Only owner, admin, or analyst roles may derive lease boundaries.'; END IF;
 SELECT count(DISTINCT p.pad_id) INTO v_count FROM public.pads p WHERE p.lease_id=p_lease_id AND p.lat IS NOT NULL AND p.lon IS NOT NULL;
 IF v_count<2 THEN RAISE EXCEPTION 'At least two linked pad locations are required.'; END IF;
 SELECT ST_Multi(ST_Buffer(ST_ConvexHull(ST_Collect(ST_SetSRID(ST_MakePoint(p.lon::double precision,p.lat::double precision),4326)))::geography,500)::geometry)
 INTO v_boundary FROM public.pads p WHERE p.lease_id=p_lease_id AND p.lat IS NOT NULL AND p.lon IS NOT NULL;
 IF v_boundary IS NULL OR NOT ST_IsValid(v_boundary) THEN RAISE EXCEPTION 'Derived boundary is not valid geometry.'; END IF;
 v_acreage:=round((ST_Area(v_boundary::geography)/4046.8564224)::numeric,2);
 UPDATE public.leases SET boundary=v_boundary,acreage=v_acreage,updated_at=now() WHERE lease_id=p_lease_id;
 IF NOT FOUND THEN RAISE EXCEPTION 'Lease not found.'; END IF;
 RETURN jsonb_build_object('lease_id',p_lease_id,'linked_pad_count',v_count,'acreage',v_acreage,'boundary',ST_AsGeoJSON(v_boundary)::jsonb);
END; $$;
CREATE OR REPLACE FUNCTION public.derive_lease_boundary_from_pads(p_lease_id uuid) RETURNS jsonb
LANGUAGE sql SECURITY INVOKER SET search_path=public,private AS $$ SELECT private._derive_lease_boundary_from_pads(p_lease_id) $$;
GRANT EXECUTE ON FUNCTION private._derive_lease_boundary_from_pads(uuid) TO authenticated;
REVOKE ALL ON FUNCTION private._derive_lease_boundary_from_pads(uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.derive_lease_boundary_from_pads(uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.derive_lease_boundary_from_pads(uuid) FROM PUBLIC,anon;
