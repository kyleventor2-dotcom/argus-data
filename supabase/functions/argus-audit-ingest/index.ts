
import "jsr:@supabase/functions-js/edge-runtime.d.ts";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...corsHeaders, "Content-Type": "application/json" } });

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);

  const authHeader = req.headers.get("Authorization") || "";
  const accessToken = authHeader.startsWith("Bearer ") ? authHeader.slice(7) : "";
  if (!accessToken) return json({ error: "Authentication required" }, 401);

  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!supabaseUrl || !anonKey || !serviceKey) return json({ error: "Server configuration incomplete" }, 500);

  try {
    const userResponse = await fetch(`${supabaseUrl}/auth/v1/user`, {
      headers: { apikey: anonKey, Authorization: `Bearer ${accessToken}` },
    });
    if (!userResponse.ok) return json({ error: "Invalid or expired session" }, 401);
    const user = await userResponse.json();

    const adminHeaders = { apikey: serviceKey, Authorization: `Bearer ${serviceKey}`, "Content-Type": "application/json" };
    const memberResponse = await fetch(
      `${supabaseUrl}/rest/v1/company_users?user_id=eq.${encodeURIComponent(user.id)}&select=role,is_active`,
      { headers: adminHeaders },
    );
    if (!memberResponse.ok) return json({ error: "Could not verify company access" }, 403);
    const memberships = await memberResponse.json();
    const membership = memberships?.[0];
    if (!membership?.is_active || !["owner", "admin", "analyst"].includes(membership.role)) {
      return json({ error: "Analyst or administrator access required" }, 403);
    }

    const raw = await req.text();
    if (raw.length > 5_000_000) return json({ error: "Audit file exceeds the 5 MB limit" }, 413);
    let input: any;
    try { input = JSON.parse(raw); } catch { return json({ error: "Request body must be valid JSON" }, 400); }

    const { scan_run_id, report_id, schema_version, audit_json } = input || {};
    if (typeof scan_run_id !== "string" || scan_run_id.length > 64) return json({ error: "A valid scan_run_id is required" }, 400);
    if (typeof report_id !== "string" || !report_id.trim() || report_id.length > 120) return json({ error: "A valid report_id is required" }, 400);
    if (typeof schema_version !== "string" || schema_version.length > 32) return json({ error: "A schema_version is required" }, 400);
    if (!audit_json || typeof audit_json !== "object" || Array.isArray(audit_json)) return json({ error: "audit_json must be a JSON object" }, 400);

    const required = ["report_metadata", "operator", "lease", "scan_run", "imagery_sources", "model_metadata", "executive_summary", "disclaimers"];
    const missing = required.filter((key) => !(key in audit_json));
    if (missing.length) return json({ error: "Audit JSON is missing required sections", missing }, 422);

    const embeddedReportId = audit_json.report_metadata?.report_id || audit_json.report_id;
    if (embeddedReportId !== report_id) return json({ error: "report_id does not match the audit JSON" }, 422);
    if (audit_json.schema_version && audit_json.schema_version !== schema_version) return json({ error: "schema_version does not match the audit JSON" }, 422);

    const scanResponse = await fetch(
      `${supabaseUrl}/rest/v1/scan_runs?scan_run_id=eq.${encodeURIComponent(scan_run_id)}&select=scan_run_id,lease_id`,
      { headers: adminHeaders },
    );
    if (!scanResponse.ok) return json({ error: "Could not verify scan run" }, 400);
    const scans = await scanResponse.json();
    const scan = scans?.[0];
    if (!scan) return json({ error: "Scan run not found" }, 404);

    const embeddedScanId = audit_json.scan_run?.scan_run_id || audit_json.scan_run?.id;
    if (embeddedScanId && embeddedScanId !== scan_run_id) return json({ error: "scan_run_id does not match the audit JSON" }, 422);
    const embeddedLeaseId = audit_json.lease?.lease_id || audit_json.lease?.id;
    if (embeddedLeaseId && embeddedLeaseId !== scan.lease_id) return json({ error: "Lease does not match the selected scan run" }, 422);

    const serialized = JSON.stringify(audit_json);
    const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(serialized));
    const checksum = Array.from(new Uint8Array(digest)).map((b) => b.toString(16).padStart(2, "0")).join("");

    const insertResponse = await fetch(`${supabaseUrl}/rest/v1/audit_snapshots`, {
      method: "POST",
      headers: { ...adminHeaders, Prefer: "return=representation" },
      body: JSON.stringify({
        scan_run_id,
        report_id,
        schema_version,
        audit_json,
        sha256_checksum: checksum,
        created_by: user.id,
      }),
    });
    const insertBody = await insertResponse.text();
    if (!insertResponse.ok) {
      if (insertResponse.status === 409) return json({ error: "This report version is already archived for that scan run. Use a new report_id for a new version." }, 409);
      return json({ error: "Could not archive audit snapshot", detail: insertBody.slice(0, 500) }, insertResponse.status);
    }
    const rows = insertBody ? JSON.parse(insertBody) : [];
    return json({ success: true, snapshot: rows[0] || null, sha256_checksum: checksum });
  } catch {
    return json({ error: "Unexpected audit-ingestion failure" }, 500);
  }
});
