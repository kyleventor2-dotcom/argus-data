"""Shared Argus Data API helpers. All credentials are read from environment variables."""
from __future__ import annotations
import hashlib, json, os, platform, socket
from pathlib import Path
from urllib.parse import quote
import requests
from dotenv import load_dotenv

load_dotenv()
SUPABASE_URL=os.getenv("SUPABASE_URL","").rstrip("/")
SUPABASE_SERVICE_KEY=os.getenv("SUPABASE_SERVICE_KEY","")
BUCKET=os.getenv("SUPABASE_BUCKET","argus-private")
TIMEOUT=int(os.getenv("HTTP_TIMEOUT_SECONDS","60"))

class ArgusConfigError(RuntimeError): pass

def require_config():
    if not SUPABASE_URL or not SUPABASE_SERVICE_KEY:
        raise ArgusConfigError("Set SUPABASE_URL and SUPABASE_SERVICE_KEY in the environment or .env file.")

def headers(extra=None):
    require_config()
    h={"apikey":SUPABASE_SERVICE_KEY,"Authorization":f"Bearer {SUPABASE_SERVICE_KEY}","Accept":"application/json"}
    if extra: h.update(extra)
    return h

def rest_get(table, params=None):
    r=requests.get(f"{SUPABASE_URL}/rest/v1/{table}",headers=headers(),params=params or {},timeout=TIMEOUT)
    r.raise_for_status(); return r.json()

def rest_post(table, payload, prefer="return=representation"):
    r=requests.post(f"{SUPABASE_URL}/rest/v1/{table}",headers=headers({"Content-Type":"application/json","Prefer":prefer}),json=payload,timeout=TIMEOUT)
    r.raise_for_status(); return r.json() if r.text else None

def rest_patch(table, filters, payload):
    r=requests.patch(f"{SUPABASE_URL}/rest/v1/{table}",headers=headers({"Content-Type":"application/json","Prefer":"return=representation"}),params=filters,json=payload,timeout=TIMEOUT)
    r.raise_for_status(); return r.json() if r.text else None

def rpc(name, payload):
    r=requests.post(f"{SUPABASE_URL}/rest/v1/rpc/{name}",headers=headers({"Content-Type":"application/json"}),json=payload,timeout=TIMEOUT)
    r.raise_for_status(); return r.json() if r.text else None

def storage_download(key: str, destination: Path, bucket: str=BUCKET):
    destination.parent.mkdir(parents=True,exist_ok=True)
    url=f"{SUPABASE_URL}/storage/v1/object/authenticated/{quote(bucket,safe='')}/{quote(key,safe='/')}"
    with requests.get(url,headers=headers(),stream=True,timeout=TIMEOUT) as r:
        r.raise_for_status()
        with destination.open('wb') as f:
            for chunk in r.iter_content(1024*1024):
                if chunk: f.write(chunk)
    return destination

def storage_upload(source: Path, key: str, bucket: str=BUCKET, content_type="application/octet-stream"):
    url=f"{SUPABASE_URL}/storage/v1/object/{quote(bucket,safe='')}/{quote(key,safe='/')}"
    with source.open('rb') as f:
        r=requests.post(url,headers=headers({"Content-Type":content_type,"x-upsert":"true"}),data=f,timeout=TIMEOUT)
    r.raise_for_status(); return r.json() if r.text else {"path":key}

def sha256_file(path: Path):
    h=hashlib.sha256()
    with path.open('rb') as f:
        for chunk in iter(lambda:f.read(1024*1024),b''): h.update(chunk)
    return h.hexdigest()

def git_version(root: Path|None=None):
    import subprocess
    try: return subprocess.check_output(["git","rev-parse","HEAD"],cwd=root,text=True,stderr=subprocess.DEVNULL).strip()
    except Exception: return os.getenv("GIT_COMMIT_SHA") or "unknown"

def device_identity():
    return {
      "device_name":os.getenv("ARGUS_DEVICE_NAME") or socket.gethostname(),
      "device_type":os.getenv("ARGUS_DEVICE_TYPE","laptop"),
      "owner_email":os.getenv("ARGUS_DEVICE_OWNER_EMAIL") or os.getenv("OWNER_EMAIL",""),
      "os_info":f"{platform.system()} {platform.release()} ({platform.machine()})",
      "repo_version":git_version(Path.cwd()),
    }

def write_json(path: Path, data):
    path.parent.mkdir(parents=True,exist_ok=True)
    path.write_text(json.dumps(data,indent=2,default=str),encoding='utf-8')
    return path
