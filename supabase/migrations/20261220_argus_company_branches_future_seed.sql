-- Pre-seed future branches while keeping them inactive.
-- Future activation will require the corresponding application and
-- branch_type / membership-scope updates.

ALTER TABLE public.company_branches
  DROP CONSTRAINT IF EXISTS company_branches_branch_key_check;

ALTER TABLE public.company_branches
  ADD CONSTRAINT company_branches_branch_key_check
  CHECK (
    branch_key IN (
      'security',
      'lead_gen',
      'lease_dog',
      'staffing'
    )
  );

INSERT INTO public.company_branches (
  branch_key,
  branch_name,
  is_active
)
VALUES
  ('security', 'Argus Security', true),
  ('lead_gen', 'Argus Data Lead Gen', true),
  ('lease_dog', 'Argus Lease Dog', false),
  ('staffing', 'Argus Staffing', false)
ON CONFLICT (branch_key)
DO UPDATE SET
  branch_name = EXCLUDED.branch_name,
  is_active = EXCLUDED.is_active;
