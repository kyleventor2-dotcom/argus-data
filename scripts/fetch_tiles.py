"""Fetch only imagery already uploaded to the private Argus bucket.
Provider-specific acquisition adapters can be added after licensing and credentials are configured.
"""
from pathlib import Path
from common import rest_get, storage_download

def fetch_scan_imagery(scan_run_id: str, output_dir: Path):
    sources=rest_get("imagery_sources",{"select":"imagery_id,provider,source_reference,license_reference,acquisition_time,storage_object_key,metadata","scan_run_id":f"eq.{scan_run_id}"})
    if not sources: raise RuntimeError("No imagery source records are attached to this scan run.")
    output_dir.mkdir(parents=True,exist_ok=True); downloaded=[]
    for source in sources:
        if not source.get("license_reference") or not source.get("source_reference"):
            raise RuntimeError(f"Imagery source {source['imagery_id']} is missing license or source provenance.")
        key=source.get("storage_object_key")
        if not key:
            raise RuntimeError(f"Imagery source {source['imagery_id']} has metadata only. Upload the authorized source imagery to argus-private first or implement a licensed provider adapter.")
        target=output_dir/f"{source['imagery_id']}_{Path(key).name}"
        storage_download(key,target)
        downloaded.append({"path":str(target),"imagery":source})
    return downloaded
