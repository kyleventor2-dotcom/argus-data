# Argus Data LLC — portable cloud workspace

Private source workspace for Argus Data LLC's shared geospatial processing and report-generation scripts. The repository is intended to support both Argus Security and Argus Data — Lead Gen while keeping Supabase as the shared operational source of truth.

## Current implementation boundary

- The Base44 applications and Supabase project are the operational UI/database. Both apps use the same Supabase Auth project and user identities; because they run on separate Base44 origins, a user may need to sign in separately in each app until a shared auth-domain/SSO handoff is configured.
- `scan_worker.py` claims a queued scan using the `claim_next_scan_run` RPC and requires licensed imagery already uploaded to the private `argus-private` bucket.
- YOLO inference is implemented as an adapter using a locally available approved model file. It records image-pixel boxes only; it does **not** invent geographic coordinates. A georeferencing adapter is still required before detections can be mapped.
- `report_worker.py` creates internal QA-draft audit JSON/PDF deliverables. It does not approve or email reports to clients.
- Provider-specific imagery acquisition, full georeferencing, automated client delivery, and actual Colab/Kaggle training remain integration work.
- The GitHub workflows run scheduled workers; they do not themselves supply model weights or imagery provider credentials.

## New laptop setup — five commands

```bash
git clone https://github.com/YOUR_USERNAME/argus-data.git
cd argus-data
cp .env.example .env
python -m venv .venv && source .venv/bin/activate && pip install -r requirements.txt
python scripts/sync_files.py --full
```

Fill `.env` before the last command. On Windows, activate the virtual environment with `.venv\\Scripts\\activate`.

## Required configuration

- `SUPABASE_URL`
- `SUPABASE_SERVICE_KEY` (service-role key; never commit or expose it)
- `YOLO_MODEL_STORAGE_KEY` (optional private Storage object key for the approved model weights)
- `YOLO_MODEL_SHA256` (optional expected checksum for model verification)
- `ARGUS_DEVICE_OWNER_EMAIL`
- `YOLO_MODEL_PATH` for scan inference
- `GITHUB_TOKEN` and `GITHUB_REPOSITORY` as **Supabase Edge Function secrets** for the Base44 Run Worker button

For GitHub Actions, configure repository secrets: `SUPABASE_URL`, `SUPABASE_SERVICE_KEY`, `GOOGLE_API_KEY`, and `YOLO_MODEL_PATH` (or change the workflow to download weights from an approved private source).

For Supabase Edge Function `trigger_scan_worker`, set function secrets:

```bash
supabase secrets set GITHUB_TOKEN=... GITHUB_REPOSITORY=YOUR_USERNAME/argus-data
```

The Edge Function is deployed with JWT verification and checks active company owner/admin membership before dispatching GitHub Actions.

## Local worker commands

```bash
python scripts/scan_worker.py --once
python scripts/report_worker.py
python scripts/build_audit_json.py SCAN_RUN_UUID --out build/audit.json
python scripts/build_report.py build/audit.json --out build/report.pdf
python scripts/sync_files.py --full --snapshot
```

## Device sync

`devices`, `device_files`, and `device_snapshots` track registered devices, per-file sync state, and point-in-time manifests. `sync_files.py` supports Supabase Storage as the primary source. GitHub is used for code; Google Drive, R2, and Modal values are schema placeholders until their adapters are built. A snapshot manifest records paths and checksums; it does not itself back up arbitrary local files.

## Security and data handling

- Never commit `.env`, service-role keys, model weights, client imagery, or client exports.
- Only process imagery and geographic scope covered by the client's authorization and imagery license.
- Preserve source references, acquisition dates, model versions, weights hashes, thresholds, and analyst review state.
- Model confidence is a detection score, not threat probability.
- Pixel-space detections are not geographic features until a validated georeferencing step exists.
- PDF outputs are `qa_review` drafts. Require analyst sign-off before client distribution.
- Do not generate or publish intrusion routes, exploitable access details, patrol schedules, response timing, or security-response gaps.

## GitHub Actions

- `scan_worker.yml`: every 15 minutes and manual dispatch.
- `report_worker.yml`: every 30 minutes and manual dispatch.
- `yolo_training.yml`: manual Colab/Kaggle handoff manifest preparation only.

## Database migrations

The shared Supabase project already has the branch architecture and device tables applied. The SQL files under `supabase/migrations/` document the device-sync additions for source history; review before applying to another environment.
