
"""Build an evidence-first audit JSON document for one scan run."""
from datetime import datetime, timezone
from common import rest_get, write_json

def one(table, key, value):
    rows=rest_get(table,{"select":"*",key:f"eq.{value}","limit":"1"})
    return rows[0] if rows else None

def build_audit(scan_run_id: str):
    scan=one("scan_runs","scan_run_id",scan_run_id)
    if not scan: raise RuntimeError(f"Scan run not found: {scan_run_id}")
    project=one("projects","project_id",scan.get("project_id")) if scan.get("project_id") else None
    lease=one("leases","lease_id",scan.get("lease_id")) if scan.get("lease_id") else None
    detections=rest_get("scan_detections",{"select":"detection_id,class_label,model_confidence,bbox,geometry,evidence_object_key,source_image_object_key,review_status,analyst_notes,processing_metadata,adversarial_risk_flag,adversarial_risk_note,secondary_risk_level,suggested_action,adversarial_flagged_by,adversarial_flagged_at","scan_run_id":f"eq.{scan_run_id}"})
    findings=rest_get("findings",{"select":"finding_id,finding_code,title,summary,priority,status,evidence_detection_ids,recommendation,approved_by,approved_at","scan_run_id":f"eq.{scan_run_id}"})
    imagery=rest_get("imagery_sources",{"select":"imagery_id,provider,source_reference,license_reference,acquisition_time,resolution_m,geospatial_accuracy_m,cloud_haze_notes,storage_object_key","scan_run_id":f"eq.{scan_run_id}"})
    return {
      "schema_version":"1.1",
      "report_metadata":{"report_id":f"ARGUS-{scan_run_id}","generated_at":datetime.now(timezone.utc).isoformat(),"status":"internal_qa_draft","client_issue_approval_required":True},
      "project":project,
      "lease":lease,
      "scan_run":scan,
      "imagery_sources":imagery,
      "detections":detections,
      "findings":findings,
      "misidentified_target_exposure":[{
        "detection_id":d.get("detection_id"),
        "adversarial_risk_note":d.get("adversarial_risk_note"),
        "secondary_risk_level":d.get("secondary_risk_level"),
        "suggested_action":d.get("suggested_action"),
        "reviewed_by":d.get("adversarial_flagged_by"),
        "reviewed_at":d.get("adversarial_flagged_at"),
      } for d in detections if d.get("adversarial_risk_flag")],
      "limitations":["Model confidence is a detection score, not a probability of threat.","Image-pixel bounding boxes are not geographic coordinates unless a validated georeferencing step supplies geometry.","Imagery is a timestamped acquisition snapshot, not automatically live.","Analyst review and authorized scope are required before client issue."],
    }

if __name__=="__main__":
    import argparse
    p=argparse.ArgumentParser();p.add_argument("scan_run_id");p.add_argument("--out",default="build/audit.json");a=p.parse_args()
    write_json(__import__('pathlib').Path(a.out),build_audit(a.scan_run_id));print(a.out)
