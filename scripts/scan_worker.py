"""Claim and process one queued scan run. Requires authorized imagery already in private storage."""
from pathlib import Path
import argparse, json, os, traceback
from common import rpc, rest_get, rest_post, rest_patch, storage_upload, write_json, sha256_file
from fetch_tiles import fetch_scan_imagery
from detect_materials import detect_images

ROOT=Path.cwd(); BUILD=ROOT/"build"

def process_one():
    worker=os.getenv("SCAN_WORKER_ID") or os.getenv("ARGUS_DEVICE_NAME") or "github-actions-worker"
    claimed=rpc("claim_next_scan_run",{"p_worker_id":worker})
    if not claimed: print("No queued scan runs."); return False
    scan=claimed[0] if isinstance(claimed,list) else claimed
    scan_id=scan["scan_run_id"]
    try:
        if scan.get("branch")=="security" and not scan.get("lease_id"): raise RuntimeError("Security scan has no lease reference.")
        if not scan.get("model_name") or not scan.get("model_version"): raise RuntimeError("Scan is missing model name/version.")
        confidence=float(scan.get("confidence_threshold") or 0.25)
        run_dir=BUILD/scan_id; imagery=fetch_scan_imagery(scan_id,run_dir/"imagery")
        paths=[Path(x["path"]) for x in imagery]
        detections=detect_images(paths,run_dir/"detections",confidence)
        source_by_path={str(Path(x["path"])):x["imagery"] for x in imagery}
        count=0
        for i,d in enumerate(detections):
            evidence=run_dir/"detections"/f"detection-{i+1:05d}.json"
            write_json(evidence,d)
            key=f"scan-runs/{scan_id}/detections/{evidence.name}"
            storage_upload(evidence,key,content_type="application/json")
            src=source_by_path.get(d["source_image"],{})
            rest_post("scan_detections",{
              "scan_run_id":scan_id,"class_label":d["class_label"],"model_confidence":d["model_confidence"],
              "bbox":d["bbox"],"geometry":None,"evidence_object_key":key,
              "source_image_object_key":src.get("storage_object_key"),"review_status":"candidate",
              "processing_metadata":d["processing_metadata"]
            })
            count+=1
        rest_patch("scan_runs",{"scan_run_id":f"eq.{scan_id}"},{"status":"analyst_review","total_detections":count,"total_tiles":len(paths),"completed_at":None,"error_message":None})
        print(json.dumps({"scan_run_id":scan_id,"status":"analyst_review","detections":count,"imagery_files":len(paths)}))
        return True
    except Exception as exc:
        rest_patch("scan_runs",{"scan_run_id":f"eq.{scan_id}"},{"status":"failed","error_message":str(exc)[:2000],"completed_at":None,"analyst_notes":(scan.get("analyst_notes") or "")+"\nWorker failure: "+str(exc)[:1000]})
        traceback.print_exc(); return False

if __name__=="__main__":
    p=argparse.ArgumentParser();p.add_argument("--once",action="store_true");a=p.parse_args()
    process_one()
