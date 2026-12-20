"""Device registration, file sync queues, and reproducible device snapshots."""
from pathlib import Path
import argparse, json, os, time
from common import rest_get, rest_post, rest_patch, device_identity, git_version, sha256_file
from upload_to_storage import upload

EXCLUDE={".git","node_modules",".venv","venv","__pycache__","dist","build"}

def register_device(root: Path):
    ident=device_identity(); email=ident.get("owner_email")
    if not email: raise RuntimeError("Set ARGUS_DEVICE_OWNER_EMAIL (or OWNER_EMAIL) in .env before registering this device.")
    found=rest_get("devices",{"select":"device_id","device_name":f"eq.{ident['device_name']}","owner_email":f"eq.{email}","limit":"1"})
    patch={"last_seen_at":time.strftime("%Y-%m-%dT%H:%M:%SZ",time.gmtime()),"repo_version":ident["repo_version"],"os_info":ident["os_info"],"is_active":True}
    if found:
        rest_patch("devices",{"device_id":f"eq.{found[0]['device_id']}"},patch); return found[0]["device_id"]
    created=rest_post("devices",{**ident,**patch})
    return created[0]["device_id"]

def inventory(root: Path):
    result=[]
    for p in root.rglob("*"):
        if not p.is_file() or any(part in EXCLUDE for part in p.parts): continue
        try: result.append({"path":str(p.resolve()),"relative_path":str(p.relative_to(root)),"size_bytes":p.stat().st_size,"sha256":sha256_file(p)})
        except (OSError,PermissionError): continue
    return result

def upsert_device_file(device_id,file_id,local_path,status="present"):
    found=rest_get("device_files",{"select":"id","device_id":f"eq.{device_id}","file_id":f"eq.{file_id}","limit":"1"})
    payload={"device_id":device_id,"file_id":file_id,"local_path":str(local_path),"status":status,"last_verified_at":time.strftime("%Y-%m-%dT%H:%M:%SZ",time.gmtime())}
    if found: rest_patch("device_files",{"id":f"eq.{found[0]['id']}"},payload)
    else: rest_post("device_files",payload)

def run(full=False, make_snapshot=False):
    root=Path(os.getenv("ARGUS_DEVICE_ROOT",Path.cwd())).expanduser().resolve();root.mkdir(parents=True,exist_ok=True)
    device_id=register_device(root)
    records=rest_get("files",{"select":"file_id,logical_name,current_location,current_path,size_bytes,content_hash,source_of_truth,is_local_only,status","limit":"1000"})
    device_rows=rest_get("device_files",{"select":"id,file_id,local_path,status","device_id":f"eq.{device_id}","limit":"2000"})
    by_file={r["file_id"]:r for r in device_rows}; synced=0; manifest=[]
    for record in records:
        row=by_file.get(record["file_id"])
        local=Path(row.get("local_path")) if row and row.get("local_path") else root/record.get("logical_name",record["file_id"])
        status=(row or {}).get("status","missing")
        source=record.get("source_of_truth") or "cloud-supabase"
        if status=="queued_for_push":
            if source=="cloud-github":
                print(f"GitHub code sync is handled by git, not the file sync worker: {record.get('logical_name')}")
            elif source in ("cloud-google-drive","cloud-r2","cloud-modal"):
                print(f"Deferred push adapter for {source}: {record.get('logical_name')}")
            else:
                if not local.exists(): raise RuntimeError(f"Queued push file is missing locally: {local}")
                key=record.get("current_path") or f"device-sync/{device_id}/{record.get('logical_name') or local.name}"
                upload(local,key,record["file_id"]);upsert_device_file(device_id,record["file_id"],local,"present");synced+=1
        elif source=="device" or record.get("is_local_only"):
            if local.exists(): upsert_device_file(device_id,record["file_id"],local,"present")
            else: upsert_device_file(device_id,record["file_id"],local,"missing")
        elif status in ("missing","outdated","queued_for_pull") or full:
            if source=="cloud-supabase" and record.get("current_path"):
                from common import storage_download
                storage_download(record["current_path"],local)
                upsert_device_file(device_id,record["file_id"],local,"present");synced+=1
            elif source in ("cloud-google-drive","cloud-github","cloud-r2","cloud-modal"):
                print(f"Deferred non-Supabase source for {record.get('logical_name')}: {source}")
        elif local.exists():
            checksum=sha256_file(local)
            if record.get("content_hash") and checksum!=record["content_hash"]:
                upsert_device_file(device_id,record["file_id"],local,"outdated")
            else: upsert_device_file(device_id,record["file_id"],local,"present")
        else:
            upsert_device_file(device_id,record["file_id"],local,"missing")
        if local.exists():
            manifest.append({"file_id":record["file_id"],"logical_name":record.get("logical_name"),"local_path":str(local),"size_bytes":local.stat().st_size,"sha256":sha256_file(local),"source_of_truth":source})
    local_inventory=inventory(root)
    rest_patch("devices",{"device_id":f"eq.{device_id}"},{"last_seen_at":time.strftime("%Y-%m-%dT%H:%M:%SZ",time.gmtime()),"last_sync_at":time.strftime("%Y-%m-%dT%H:%M:%SZ",time.gmtime()),"repo_version":git_version(root)})
    if make_snapshot:
        rest_post("device_snapshots",{"device_id":device_id,"repo_version":git_version(root),"file_count":len(local_inventory),"total_size_bytes":sum(x["size_bytes"] for x in local_inventory),"manifest":local_inventory,"notes":"Created by scripts/sync_files.py --snapshot"})
    print(json.dumps({"device_id":device_id,"tracked_files_synced":synced,"tracked_manifest_entries":len(manifest),"all_local_files_in_snapshot":len(local_inventory),"snapshot_created":make_snapshot},indent=2))

if __name__=="__main__":
    p=argparse.ArgumentParser();p.add_argument("--full",action="store_true");p.add_argument("--snapshot",action="store_true");a=p.parse_args();run(a.full,a.snapshot)
