-- Secure RPCs for manually linking existing RRC pad records to a Security lease.
CREATE OR REPLACE FUNCTION private._list_unlinked_pads_for_lease(p_lease_id uuid)
RETURNS TABLE(pad_id uuid,spatial_key text,lat double precision,lon double precision,pad_type text,operator text,lease_name text,lease_number text)
LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,private,auth AS $$
DECLARE v_role text;
BEGIN
 v_role:=private.current_company_role();
 IF v_role NOT IN ('owner','admin','analyst') THEN RAISE EXCEPTION 'Insufficient role to inspect RRC pad candidates.'; END IF;
 RETURN QUERY SELECT p.pad_id,p.spatial_key,p.lat::double precision,p.lon::double precision,p.pad_type::text,p.operator,p.lease_name,p.lease_number
 FROM public.pads p WHERE p.lease_id IS NULL AND p.lat IS NOT NULL AND p.lon IS NOT NULL
 ORDER BY p.lease_name NULLS LAST,p.spatial_key NULLS LAST LIMIT 500;
END; $$;
CREATE OR REPLACE FUNCTION public.list_unlinked_pads_for_lease(p_lease_id uuid)
RETURNS TABLE(pad_id uuid,spatial_key text,lat double precision,lon double precision,pad_type text,operator text,lease_name text,lease_number text)
LANGUAGE sql SECURITY INVOKER SET search_path=public,private AS $$ SELECT * FROM private._list_unlinked_pads_for_lease(p_lease_id) $$;
GRANT EXECUTE ON FUNCTION private._list_unlinked_pads_for_lease(uuid) TO authenticated;
REVOKE ALL ON FUNCTION private._list_unlinked_pads_for_lease(uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.list_unlinked_pads_for_lease(uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.list_unlinked_pads_for_lease(uuid) FROM PUBLIC,anon;

CREATE OR REPLACE FUNCTION private._link_pad_to_lease(p_pad_id uuid,p_lease_id uuid) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,private,auth AS $$
DECLARE v_role text; v_existing uuid; v_key text;
BEGIN
 v_role:=private.current_company_role();
 IF v_role NOT IN ('owner','admin','analyst') THEN RAISE EXCEPTION 'Only owner, admin, or analyst roles may link RRC pads.'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.leases WHERE lease_id=p_lease_id) THEN RAISE EXCEPTION 'Lease not found.'; END IF;
 SELECT lease_id,spatial_key INTO v_existing,v_key FROM public.pads WHERE pad_id=p_pad_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Pad record not found.'; END IF;
 IF v_existing IS NOT NULL AND v_existing<>p_lease_id THEN RAISE EXCEPTION 'This pad is already linked to another lease.'; END IF;
 UPDATE public.pads SET lease_id=p_lease_id WHERE pad_id=p_pad_id;
 RETURN jsonb_build_object('pad_id',p_pad_id,'lease_id',p_lease_id,'spatial_key',v_key,'linked',true);
END; $$;
CREATE OR REPLACE FUNCTION public.link_pad_to_lease(p_pad_id uuid,p_lease_id uuid) RETURNS jsonb
LANGUAGE sql SECURITY INVOKER SET search_path=public,private AS $$ SELECT private._link_pad_to_lease(p_pad_id,p_lease_id) $$;
GRANT EXECUTE ON FUNCTION private._link_pad_to_lease(uuid,uuid) TO authenticated;
REVOKE ALL ON FUNCTION private._link_pad_to_lease(uuid,uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.link_pad_to_lease(uuid,uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.link_pad_to_lease(uuid,uuid) FROM PUBLIC,anon;
