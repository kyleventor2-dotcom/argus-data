# Argus Data LLC — Engineering Workspace

This repository contains the shared worker code, report/map templates, GitHub Actions workflows, Supabase Edge Function source, and tracked SQL migrations used by Argus Data LLC. It is the code and operational-support repository — **it is not either live Base44 application**.

## 1. Company and operating branches

**Argus Data LLC** is the parent company. It currently operates two branches:

1. **Argus Data · Geospatial Lead Gen** — satellite-based lead lists and client-specific map views.
2. **Argus Security** — authorized, evidence-based physical OSINT and security assessment reporting.

“Lease Dog” is an internal Security product name, not a separate company branch.

### Base44 applications

| Application | Status | URL |
| --- | --- | --- |
| Argus Security | Published | [https://argussecurity.base44.app](https://argussecurity.base44.app) |
| Argus Data — Lead Gen | Base44 app exists; not published yet | No public URL has been issued |

The Lead Gen app is present in the Base44 workspace, but Base44 currently reports that it is unpublished. Add its public URL here after it is published.

## 2. What this repository contains

The repository is the shared code workspace for both branches. It contains:

- `scripts/` — Python workers and utilities for scan processing, YOLO inference, audit JSON, PDF/map/route generation, storage, and device sync.
- `templates/` — reusable HTML/CSS templates for reports, authorization confirmations, and map views.
- `.github/workflows/` — GitHub Actions entry points for scan processing, report generation, and the YOLO training handoff.
- `supabase/functions/` — source for the three deployed Supabase Edge Functions.
- `supabase/migrations/` — the SQL migration files currently tracked in this repository.
- `.env.example` and `requirements.txt` — local configuration template and Python dependencies.

The Base44 apps contain the branch user interfaces. Supabase hosts the operational database, Storage, authentication, RPCs, and Edge Functions. Those services are not recreated by cloning this repository.

## 3. Current implementation state

### Present in the repository

- **Python scripts:** scan worker, report worker, YOLO inference adapter, authorized-imagery download from private Storage, audit JSON builder, PDF renderer, map and route builders, pad enrichment, upload/storage helpers, device/file sync, and training-handoff manifest generation.
- **Templates:** report, authorization confirmation, map, and shared report styles.
- **GitHub Actions:** scan worker, report worker, and YOLO training-handoff workflows.
- **Supabase Edge Functions:** source for `trigger_scan_worker`, `argus-written-authorization`, and `argus-audit-ingest`.
- **Tracked migrations:** 10 SQL files are currently present under `supabase/migrations/`.

The three Edge Functions are deployed and reported ACTIVE in the connected Supabase project. The workflows are currently **manual-dispatch workflows**; the cron schedule lines in the scan and report workflow files are commented out. The training workflow prepares a handoff manifest only — it does not train a model.

### Missing or not yet implemented

- **19 baseline migration files are missing from the repository.** The live Supabase project contains the applied schema and migration history needed to reconstruct the missing baseline. The repository is therefore not yet a complete, independently replayable migration history. Recover and reconcile the missing migrations against the live database before using this repository to initialize another environment. Reconstructed SQL should not be assumed to be byte-for-byte identical to the original historical files.
- **Imagery acquisition adapters:** the current scan path downloads authorized imagery that has already been uploaded to the private `argus-private` Storage bucket. It does not acquire imagery from an external provider.
- **Validated georeferencing:** YOLO detections currently contain image-pixel bounding boxes. They are not geographic features until a validated georeferencing step supplies geographic geometry.
- **Automated client delivery:** the report worker creates and stores internal QA-review deliverables. It does not email, publish, or otherwise automatically deliver reports to clients.
- **Model training:** the training workflow creates a handoff manifest; actual Colab/Kaggle training and model promotion remain external work.
- **Lead Gen public URL:** the Base44 app exists but has not yet been published.

### In progress / known follow-up

- **Fix source-image matching in `scripts/scan_worker.py`.** The current code indexes imagery sources by the full local path, then looks up a detection's `source_image` value. Normalize both sides to the filename/basename so the source Storage object key is reliably attached to each detection.
- **Recover the 19 missing baseline migrations** and reconcile the complete migration sequence against the live Supabase schema and migration history.
- **Keep pad assignment manual for v1.** The scan worker does not write a `pad_id` from an imagery-source row. Analysts assign the relevant pad in Analyst Review; do not infer a pad link from fields that are not present on that row.

The audit JSON builder currently includes the adversarial-risk review fields and emits a flat `misidentified_target_exposure` list. The report worker records the scan branch on the deliverable. The scan workflow passes the model storage key and checksum settings.

## 4. New laptop setup — five commands

Run these commands from a terminal:

```bash
git clone https://github.com/kyleventor2-dotcom/argus-data.git
cd argus-data
cp .env.example .env
python -m venv .venv && source .venv/bin/activate
pip install -r requirements.txt
```

Then edit `.env` and enter the required values. On Windows, activate the environment with:

```powershell
.venv\Scripts\Activate.ps1
```

For device registration and file sync, also set `ARGUS_DEVICE_OWNER_EMAIL` (or `OWNER_EMAIL`) before running:

```bash
python scripts/sync_files.py --full
```

A scan worker also needs approved model weights and authorized imagery already stored in `argus-private`.

## 5. Environment variables and where they live

Never put real secret values in this README or commit them to GitHub. `.env` is ignored by Git.

### GitHub Actions repository secrets

These are read by the workflows from GitHub repository Actions secrets:

| Secret | Used by | Purpose |
| --- | --- | --- |
| `SUPABASE_URL` | Scan and report workflows | Supabase project URL |
| `SUPABASE_SERVICE_KEY` | Scan and report workflows | Service-role key used by the Python workers |
| `GOOGLE_API_KEY` | Scan and report workflows | Passed into the worker environment; current Python worker code does not directly consume it |
| `YOLO_MODEL_PATH` | Scan workflow | Path to approved model weights on the runner |
| `YOLO_MODEL_STORAGE_KEY` | Scan workflow | Optional private Storage object key from which to download model weights |
| `YOLO_MODEL_SHA256` | Scan workflow | Optional expected SHA-256 checksum for model weights |

The report workflow currently uses `SUPABASE_URL`, `SUPABASE_SERVICE_KEY`, and `GOOGLE_API_KEY`. The scan workflow uses all six entries.

### Supabase Edge Function secrets

These are custom secrets configured for the deployed Edge Functions:

| Secret | Used by | Purpose |
| --- | --- | --- |
| `GITHUB_TOKEN` | `trigger_scan_worker` | GitHub credential used to dispatch the scan workflow |
| `GITHUB_REPOSITORY` | `trigger_scan_worker` | Target repository in `owner/repo` form; currently `kyleventor2-dotcom/argus-data` |
| `ARGUS_AUTH_HMAC_SECRET` | `argus-written-authorization` | Secret used to sign and verify authorization-request tokens |

`argus-audit-ingest` has no additional custom secret in its current source.

### Standard Supabase Edge Function environment

Supabase supplies these values to Edge Functions at runtime; they are not custom secrets to duplicate manually:

| Variable | Purpose |
| --- | --- |
| `SUPABASE_URL` | Project URL |
| `SUPABASE_ANON_KEY` | Public/anon API key used when validating the caller's session |
| `SUPABASE_SERVICE_ROLE_KEY` | Service-role key used for privileged server-side database and Storage requests |

**Important naming difference:** the Python workers and GitHub Actions use the custom variable name `SUPABASE_SERVICE_KEY`. Set its value to the Supabase service-role key. The Edge Functions use Supabase's auto-provided name, `SUPABASE_SERVICE_ROLE_KEY`.

### Local `.env`

The checked-in `.env.example` currently lists these placeholders:

| Variable | Local use |
| --- | --- |
| `SUPABASE_URL` | Required by Python workers |
| `SUPABASE_SERVICE_KEY` | Required by Python workers; use the service-role key |
| `SUPABASE_ANON_KEY` | Present in the example for reference; current Python workers do not use it |
| `GOOGLE_API_KEY` | Present in the example; current Python worker code does not directly consume it |
| `YOLO_MODEL_PATH` | Local path to approved YOLO weights |
| `ARGUS_AUTH_HMAC_SECRET` | Present in the example for local function testing; production value belongs in Supabase Edge Function secrets |

Additional local variables supported by the code:

| Variable | Requirement / default |
| --- | --- |
| `YOLO_MODEL_STORAGE_KEY` | Optional alternative to `YOLO_MODEL_PATH`; private Storage object key for model weights |
| `YOLO_MODEL_SHA256` | Optional model checksum verification |
| `ARGUS_DEVICE_OWNER_EMAIL` or `OWNER_EMAIL` | Required by `sync_files.py` to register the device owner |
| `ARGUS_DEVICE_NAME` | Optional device name; defaults to the computer hostname |
| `ARGUS_DEVICE_TYPE` | Optional device type; defaults to `laptop` |
| `ARGUS_DEVICE_ROOT` | Optional device sync root |
| `SUPABASE_BUCKET` | Optional Storage bucket; defaults to `argus-private` |
| `HTTP_TIMEOUT_SECONDS` | Optional request timeout; defaults to `60` |

## 6. Deployed Supabase Edge Functions

| Function | Responsibility |
| --- | --- |
| `trigger_scan_worker` | Authenticates the caller, checks active owner/admin membership, and dispatches the GitHub scan-worker workflow. |
| `argus-written-authorization` | Manages Security written-authorization requests, secure approval links, approval/revocation actions, and authorization PDFs. |
| `argus-audit-ingest` | Authenticates company members, validates an audit JSON payload against its scan and lease, computes a SHA-256 checksum, and stores an audit snapshot. |

Source is tracked under `supabase/functions/<function-name>/index.ts`. The deployed functions are hosted by Supabase, not by GitHub Actions.

## 7. System architecture

| System | Responsibility |
| --- | --- |
| **Notion** | Human-readable command center for company/project context, operating notes, and reference documentation. |
| **Supabase** | Operational database, authentication, RPCs, private Storage, audit snapshots, and deployed Edge Functions. |
| **Base44** | Operational UI for both branches: Argus Security and Argus Data — Lead Gen. |
| **GitHub** | Version-controlled Python scripts, templates, workflow definitions, Edge Function source, and migration history. |

Notion is not in the worker execution path. The Python workers call Supabase directly. Base44 is the user-facing operational layer; GitHub Actions runs the scheduled/manual worker jobs.

## 8. Processing flow

1. **Scan run created:** a branch user creates a scan run in the Base44 UI. Security scans must be within the written authorization scope. The required authorized imagery records and image objects must already exist in Supabase.
2. **Worker dispatched:** `trigger_scan_worker` validates the signed-in user and active owner/admin membership, then dispatches the GitHub Actions scan workflow.
3. **Scan worker claims the run:** `scripts/scan_worker.py` calls `claim_next_scan_run`, downloads the run's authorized imagery from private Storage, and invokes the YOLO inference adapter.
4. **Detections stored:** detection evidence JSON is uploaded and detection rows are written to `scan_detections`. The run moves to `analyst_review`; detections are candidates, not approved findings.
5. **Analyst review:** an analyst reviews detections, assigns pad context where appropriate, and completes the required review. A run must reach `complete` before the report worker will process it.
6. **Report generated:** `scripts/report_worker.py` selects completed runs, builds audit JSON, renders the reusable HTML report to PDF, uploads both files to private Storage, writes an audit snapshot, and creates a deliverable with status `qa_review`.
7. **Human QA and client delivery:** an authorized person reviews and approves the QA draft before client issue. Client delivery is currently a manual step; automated delivery is not implemented.

In short:

`scan_run → trigger_scan_worker → scan_worker → scan_detections → analyst_review → complete → report_worker → audit JSON + PDF → qa_review → human approval → client delivery`

## 9. Operational guardrails

- Never commit `.env`, service-role keys, model weights, client imagery, or client exports.
- Only process imagery and geographic scope covered by the client's authorization and imagery license.
- Preserve source references, acquisition dates, model versions, weights hashes, thresholds, and analyst review state.
- Model confidence is a detection score, not threat probability.
- Pixel-space detections are not geographic features until a validated georeferencing step exists.
- PDF outputs are `qa_review` drafts. Require analyst sign-off before client distribution.
- Do not generate or publish intrusion routes, exploitable access details, patrol schedules, response timing, or security-response gaps.

Additional interpretation limits apply to all Security outputs: do not imply satellite imagery is live when it is an acquisition-time snapshot; do not infer ownership, contents, identity, intent, or unauthorized activity from appearance alone; and do not present model confidence as a probability of threat, intent, or malicious activity.

## 10. GitHub Actions workflows

| Workflow | Trigger | Current behavior |
| --- | --- | --- |
| `scan_worker.yml` | Manual dispatch | Processes one queued scan run. The former 15-minute cron line is commented out. |
| `report_worker.yml` | Manual dispatch | Builds QA reports for completed scan runs. The former 30-minute cron line is commented out. |
| `yolo_training.yml` | Manual dispatch | Generates and uploads a training handoff manifest; it does not run model training. |

## 11. Useful local commands

Run these from the repository root with the virtual environment activated:

```bash
python scripts/scan_worker.py --once
python scripts/report_worker.py
python scripts/build_audit_json.py SCAN_RUN_UUID --out build/audit.json
python scripts/build_report.py build/audit.json --out build/report.pdf
python scripts/sync_files.py --full --snapshot
```

The report and map builders render from supplied data. They do not acquire licensed imagery or georeference pixel detections by themselves.
