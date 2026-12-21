
"""Build QA-draft audit JSON/PDF deliverables for completed scan runs."""
from pathlib import Path
from common import rest_get, rest_post, storage_upload, sha256_file, write_json
from build_audit_json import build_audit
from build_report import render_report
import hashlib, json

def process_completed(limit=5):
    runs=rest_get("scan_runs",{"select":"scan_run_id,project_id,lease_id,branch,run_code,status","status":"eq.complete","order":"completed_at.asc","limit":str(limit)})
    processed=0
    for run in runs:
        scan_id=run["scan_run_id"]
        existing=rest_get("deliverables",{"select":"deliverable_id","scan_run_id":f"eq.{scan_id}","deliverable_type":"eq.pdf_report","limit":"1"})
        if existing: continue
        audit=build_audit(scan_id); base=Path("build")/scan_id; audit_path=write_json(base/"audit.json",audit)
        pdf_path=render_report(audit_path,base/"report.pdf")
        audit_text=audit_path.read_text(encoding="utf-8"); checksum=hashlib.sha256(audit_text.encode()).hexdigest()
        audit_key=f"reports/{scan_id}/audit.json"; pdf_key=f"reports/{scan_id}/report.pdf"
        storage_upload(audit_path,audit_key,"application/json");storage_upload(pdf_path,pdf_key,"application/pdf")
        rest_post("audit_snapshots",{"scan_run_id":scan_id,"report_id":audit["report_metadata"]["report_id"],"schema_version":audit["schema_version"],"audit_json":audit,"sha256_checksum":checksum})
        rest_post("deliverables",{"project_id":run.get("project_id"),"scan_run_id":scan_id,"lease_id":run.get("lease_id"),"branch":run.get("branch") or "security","deliverable_type":"pdf_report","title":f"Argus Intelligence Report — {run.get('run_code') or scan_id[:8]}","storage_object_key":pdf_key,"version":1,"status":"qa_review"})
        processed+=1
    print(json.dumps({"completed_runs_seen":len(runs),"qa_reports_created":processed}))

if __name__=="__main__": process_completed()
