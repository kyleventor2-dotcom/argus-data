"""Upload a local file to the private Argus bucket and update an optional files row."""
from pathlib import Path
import argparse, mimetypes
from common import storage_upload, rest_patch, sha256_file

def upload(path: Path, object_key: str, file_id=None):
    content_type=mimetypes.guess_type(path.name)[0] or "application/octet-stream"
    storage_upload(path,object_key,content_type=content_type)
    if file_id:
        rest_patch("files",{"file_id":f"eq.{file_id}"},{"current_location":"supabase","current_path":object_key,"content_hash":sha256_file(path),"size_bytes":path.stat().st_size,"source_of_truth":"cloud-supabase","is_local_only":False,"status":"synced"})
    return object_key

if __name__=="__main__":
    p=argparse.ArgumentParser();p.add_argument("path");p.add_argument("object_key");p.add_argument("--file-id");a=p.parse_args();print(upload(Path(a.path),a.object_key,a.file_id))
