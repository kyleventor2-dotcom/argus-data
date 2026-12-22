-- Bring the scan authorization guard in the repository up to the live version.
-- This migration must run after authorization_requests exists.

CREATE OR REPLACE FUNCTION private.require_authorized_scan_scope()
RETURNS trigger
LANGUAGE plpgsql
SET search_path TO ''
AS $function$
DECLARE
  v_scope_status text;
  v_authorization_reference text;
  v_authorization_start date;
  v_authorization_end date;
  v_operator_id uuid;
  v_project_operator_id uuid;
  v_project_lease_id uuid;
  v_project_branch text;
  v_approved_request_count integer;
BEGIN
  IF NEW.branch = 'lead_gen' THEN
    IF NEW.project_id IS NULL THEN
      RAISE EXCEPTION 'Lead Gen detection run requires a project.';
    END IF;

    SELECT p.operator_id, p.lease_id, p.branch::text
      INTO v_project_operator_id, v_project_lease_id, v_project_branch
      FROM public.projects p
     WHERE p.project_id = NEW.project_id;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'Detection run references a project that does not exist.';
    END IF;

    IF v_project_branch <> 'lead_gen' THEN
      RAISE EXCEPTION 'Lead Gen detection run must reference a Lead Gen project.';
    END IF;

    IF NEW.lease_id IS NOT NULL THEN
      RAISE EXCEPTION 'Lead Gen detection runs do not use Security lease authorization; leave lease_id empty.';
    END IF;

    RETURN NEW;
  END IF;

  SELECT l.scope_status, l.authorization_reference, l.authorization_start,
         l.authorization_end, l.operator_id
    INTO v_scope_status, v_authorization_reference, v_authorization_start,
         v_authorization_end, v_operator_id
    FROM public.leases l
   WHERE l.lease_id = NEW.lease_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Security scan run requires an existing lease.';
  END IF;

  IF v_scope_status <> 'authorized'
     OR nullif(btrim(v_authorization_reference), '') IS NULL THEN
    RAISE EXCEPTION 'Scan run blocked: lease scope is not authorized or has no authorization reference. Review the linked authorization request.';
  END IF;

  IF v_authorization_start IS NULL OR v_authorization_end IS NULL
     OR v_authorization_start > current_date
     OR v_authorization_end < current_date THEN
    RAISE EXCEPTION 'Scan run blocked: lease authorization date window is missing, pending, or expired. Review or renew the linked authorization request.';
  END IF;

  SELECT count(*) INTO v_approved_request_count
    FROM public.authorization_requests ar
   WHERE ar.lease_id = NEW.lease_id
     AND ar.operator_id = v_operator_id
     AND ar.status = 'approved'
     AND ar.request_code = v_authorization_reference
     AND ar.authorization_start = v_authorization_start
     AND ar.authorization_end = v_authorization_end
     AND current_date BETWEEN ar.authorization_start AND ar.authorization_end;

  IF v_approved_request_count = 0 THEN
    RAISE EXCEPTION 'Scan run blocked: no matching approved written authorization request is currently valid for this lease. Open the lease authorization panel to review, approve, or renew a request.';
  END IF;

  IF NEW.project_id IS NOT NULL THEN
    SELECT p.operator_id, p.lease_id, p.branch::text
      INTO v_project_operator_id, v_project_lease_id, v_project_branch
      FROM public.projects p
     WHERE p.project_id = NEW.project_id;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'Scan run references a project that does not exist.';
    END IF;

    IF v_project_branch <> 'security' THEN
      RAISE EXCEPTION 'Security scan run must reference a Security project.';
    END IF;

    IF v_project_operator_id IS NOT NULL
       AND v_project_operator_id <> v_operator_id THEN
      RAISE EXCEPTION 'Scan run project and lease belong to different operators.';
    END IF;

    IF v_project_lease_id IS NOT NULL
       AND v_project_lease_id <> NEW.lease_id THEN
      RAISE EXCEPTION 'Scan run project is already assigned to a different lease.';
    END IF;
  END IF;

  RETURN NEW;
END;
$function$;
