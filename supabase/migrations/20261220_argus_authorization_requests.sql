-- Restore the Written Authorization request table and its live database behavior.
-- Requires the baseline leases, operators, and company_users tables.

CREATE SCHEMA IF NOT EXISTS private;

DO $$
BEGIN
  CREATE TYPE public.branch_type AS ENUM ('security', 'lead_gen', 'corporate');
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$$;

CREATE SEQUENCE IF NOT EXISTS public.authorization_request_code_seq
  AS bigint
  START WITH 1
  INCREMENT BY 1
  MINVALUE 1
  NO MAXVALUE
  CACHE 1
  NO CYCLE;

CREATE TABLE IF NOT EXISTS public.authorization_requests (
  request_id uuid NOT NULL DEFAULT gen_random_uuid(),
  request_code text NOT NULL,
  lease_id uuid NOT NULL,
  operator_id uuid NOT NULL,
  contact_name text,
  contact_email text NOT NULL,
  contact_phone text,
  scope_summary text,
  authorization_start date NOT NULL,
  authorization_end date NOT NULL,
  status text NOT NULL DEFAULT 'pending',
  token_hash text NOT NULL,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  sent_at timestamptz,
  opened_at timestamptz,
  approved_at timestamptz,
  approved_by_email text,
  approval_ip text,
  rejected_at timestamptz,
  rejection_reason text,
  changes_requested_at timestamptz,
  changes_note text,
  revoked_at timestamptz,
  revoked_by text,
  revocation_note text,
  notes text,
  branch public.branch_type NOT NULL DEFAULT 'security',

  CONSTRAINT authorization_requests_pkey
    PRIMARY KEY (request_id),

  CONSTRAINT authorization_requests_request_code_key
    UNIQUE (request_code),

  CONSTRAINT authorization_requests_token_hash_key
    UNIQUE (token_hash),

  CONSTRAINT authorization_requests_created_by_fkey
    FOREIGN KEY (created_by)
    REFERENCES public.company_users(user_id)
    ON DELETE RESTRICT,

  CONSTRAINT authorization_requests_lease_id_fkey
    FOREIGN KEY (lease_id)
    REFERENCES public.leases(lease_id)
    ON DELETE RESTRICT,

  CONSTRAINT authorization_requests_operator_id_fkey
    FOREIGN KEY (operator_id)
    REFERENCES public.operators(operator_id)
    ON DELETE RESTRICT,

  CONSTRAINT authorization_requests_date_order
    CHECK (authorization_end >= authorization_start),

  CONSTRAINT authorization_requests_security_branch
    CHECK (branch = 'security'::public.branch_type),

  CONSTRAINT authorization_requests_status_check
    CHECK (
      status IN (
        'pending',
        'approved',
        'rejected',
        'changes_requested',
        'expired',
        'revoked'
      )
    )
);

CREATE INDEX IF NOT EXISTS authorization_requests_created_by_idx
  ON public.authorization_requests (created_by);

CREATE INDEX IF NOT EXISTS authorization_requests_lease_created_idx
  ON public.authorization_requests (lease_id, created_at DESC);

CREATE INDEX IF NOT EXISTS authorization_requests_operator_idx
  ON public.authorization_requests (operator_id);

CREATE INDEX IF NOT EXISTS authorization_requests_status_idx
  ON public.authorization_requests (status);

-- Generate AUTH-REQ-YYYY-NNNN codes when the caller does not provide one.
CREATE OR REPLACE FUNCTION private.set_authorization_request_code()
RETURNS trigger
LANGUAGE plpgsql
SET search_path TO ''
AS $function$
BEGIN
  IF NEW.request_code IS NULL OR btrim(NEW.request_code) = '' THEN
    NEW.request_code :=
      'AUTH-REQ-' || to_char(current_date, 'YYYY') || '-' ||
      lpad(
        nextval('public.authorization_request_code_seq'::regclass)::text,
        4,
        '0'
      );
  END IF;

  RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS authorization_requests_set_code
  ON public.authorization_requests;

CREATE TRIGGER authorization_requests_set_code
BEFORE INSERT ON public.authorization_requests
FOR EACH ROW
EXECUTE FUNCTION private.set_authorization_request_code();

ALTER TABLE public.authorization_requests ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS analyst_insert
  ON public.authorization_requests;

CREATE POLICY analyst_insert
ON public.authorization_requests
FOR INSERT
TO authenticated
WITH CHECK (
  (SELECT private.has_company_role(
    ARRAY['owner', 'admin', 'analyst']::text[]
  ))
);

DROP POLICY IF EXISTS analyst_update
  ON public.authorization_requests;

CREATE POLICY analyst_update
ON public.authorization_requests
FOR UPDATE
TO authenticated
USING (
  (SELECT private.has_company_role(
    ARRAY['owner', 'admin', 'analyst']::text[]
  ))
)
WITH CHECK (
  (SELECT private.has_company_role(
    ARRAY['owner', 'admin', 'analyst']::text[]
  ))
);

DROP POLICY IF EXISTS branch_scope_guard
  ON public.authorization_requests;

CREATE POLICY branch_scope_guard
ON public.authorization_requests
AS RESTRICTIVE
FOR ALL
TO authenticated
USING (private.can_access_branch(branch::text))
WITH CHECK (private.can_access_branch(branch::text));

DROP POLICY IF EXISTS company_member_read
  ON public.authorization_requests;

CREATE POLICY company_member_read
ON public.authorization_requests
FOR SELECT
TO authenticated
USING (
  (SELECT private.is_company_member())
); by
