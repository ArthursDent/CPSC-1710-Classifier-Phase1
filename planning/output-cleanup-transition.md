# Output cleanup and commercial transition preparation

## Preservation complete — December 13

The private [Drive archive](https://drive.google.com/drive/folders/1bMLY7bmhvvGqYDuiwMpzs6yJOPWqZVk1)
is sealed and verified: **537,297 / 537,297 candidates, 93.92 GiB logical,
18 compressed batches / 24.25 GiB, 210 provider-verified storage components,
zero unresolved read errors**. Completion marker and metadata uploads were read
back by file ID with matching SHA-256, size and parent. Local metadata and upload
receipts: `outputs/preservation-drive-20261213-v2/`. Never resume this sealed run.

Identical contents are stored once as SHA-256 tar members; `manifest.sqlite.gz`
and `files.csv.gz` retain each original path, size, timestamp, mode, hash and
batch. New batches use ordered 96 MiB volumes to fit the connector limit. The
standalone `restore_preservation.py` reads compressed or plain SQLite and checks
metadata, component and whole-batch hashes before creating a new destination,
then checks each restored object. The 154 original shader-cache errors were
Windows path-length failures, recovered using extended paths; one transient
receipt-lock omission was also retried. Resolution history is archived.

All 278 original frozen experiment hashes and four v19 artifacts pass. Source
restoration, two checkpoint reloads (without fitting/scoring), raw match manifest
and paper PNG restoration pass. A second normal restoration using the finalized
compressed index restored both original-source samples and both checkpoint
samples byte-for-byte. Focused fixtures cover long paths, duplicate paths,
spaces, compressed indexes, volumes, existing-target rejection and corrupt-input
rejection before writes. No claim is made that every file was restored remotely;
every stored object was extracted/hash-checked locally, every uploaded component
was checked against Drive's hash, and the stated samples exercised restoration.

Final evidence: `outputs/preservation-drive-validation-20261213-final/audit.json`
and `final-index-restoration.json`; earlier samples/checkpoint reloads and visual
check: `outputs/preservation-drive-validation-20261213-v2/`. Generated verification
downloads and interrupted staging files (4.54 GiB of unique generated data,
including both sample hard links) were removed after checks; reports remain.
At archive completion no original files had been removed. The subsequently
approved duplicate-player removal is recorded below. No upload worker is active.

Coverage is a per-file snapshot during concurrent development, not an atomic
checkout. Links are recorded without traversing targets. Private configuration,
the entire credential-bearing upload bootstrap, and top-level .venv/.godot are
excluded. The initial incomplete archive run is historical evidence only.

## First removal scope — approved and completed December 13

These four player copies duplicate original build packages according to their
original manifests. The user approved this exact four-folder scope. A fresh
pre-deletion audit rehashed all **770 files** against the completed preservation
index, with no differences. All four directories below were then removed:

| Folder | Files | Bytes |
| --- | ---: | ---: |
| `outputs/commercial-smoke/20261212T050213Z/player/` | 191 | 1,521,712,613 |
| `outputs/commercial-smoke/20261212T114751Z/player/` | 193 | 1,521,784,310 |
| `outputs/commercial-smoke/20261212T115358Z/player/` | 193 | 1,521,784,310 |
| `outputs/commercial-smoke/20261212T120848Z/player/` | 193 | 1,521,787,426 |
| **Total** | **770** | **6,087,068,659 (5.67 GiB)** |

Removed **6,087,068,659 bytes (5.67 GiB)** of approved duplicate copies. Before
recursive removal, resolved absolute paths were checked against this literal
scope and all ancestors/descendants were checked for links or junctions. All four
target folders are now absent. The 20 parent logs/screenshots/check files were
hashed before and after and remain identical. Original build packages, the last
verified Phase 0 release and all other research/output folders remain.

Fresh pre-deletion proof:
`outputs/preservation-drive-validation-20261213-predelete/audit.json`.
Removal and retained-evidence records:
`outputs/cleanup-commercial-removal-20261213/removal.json` and
`preserved-evidence.json`. The first command stopped on a PowerShell parameter
error during preflight, before any removal; the corrected command completed.
The subsequent [comprehensive assessment](comprehensive-commercial-assessment-20261213.md)
reviews remaining outputs, runtime dependencies, test reductions and a private
code-only review setup. User selected only paper, figures and final summaries
for local research retention; the proposed 61-file bundle is 5.74 MiB. About
83.25 GiB of noncommercial files are candidates, subject to the listed changed/new
file and active-work gates. No further original deletion has been approved.
The verified raw-tree exclusion and disposable-copy cleanup are now in the
commercial build workflow. The hosted private-review setup is unpublished.

## First bulk offload — approved and completed December 13

The [batch 1 manifest](../outputs/commercial-offload-batch1-20261213/README.md)
lists 11,116 current files in 11 directories, totaling 20.16 GiB. Each matched
the sealed archive by SHA-256, and all required shard components have recorded
provider verification. The scope is older Windows packages, staging copies
and duplicate smoke players. After approval, a fresh scan matched every file,
checked exclusive access and found no referencing processes. All 11 listed
directories were removed, totaling 21,642,099,086 logical bytes. A post-check
rehashed 101 protected files, including the packs of both verified releases,
archive receipts, all 61 paper copies, and retained parent logs and reports.
[Removal receipt](../outputs/commercial-offload-batch1-20261213/removal.json).

## Second bulk offload — approved and completed December 13

The [batch 2 manifest](../outputs/research-offload-batch2-20261213/README.md)
contains 71,875 archive-matched files totaling 4.56 GiB. It covers only the
historical scripted pretraining sample directory and the Experiment 1 retrieval
tarball. Fresh checks matched every approved file and confirmed exclusive access.
No running process referenced either candidate path. Both targets were removed,
freeing 4,900,205,435 logical bytes. The post-check matched 584 retained hashes,
including all 256 extracted E1 match manifests, all 61 paper copies, and the
live classifier's development Python executable. The model-labelled exports
and Experiment 2 originals were outside the batch.
[Removal receipt](../outputs/research-offload-batch2-20261213/removal.json).

## Third bulk offload — approved and completed December 13

The [batch 3 manifest](../outputs/research-offload-batch3-20261213/README.md)
contains three archive-matched files totaling 1.85 GiB. It covers a December 4
Experiment 1 retrieval tarball, the balance-sweep deployment tarball, and the
older copy of the Git history bundle. The extracted evidence, result archives,
current Git history, and byte-identical final-preservation bundle remain local.
Fresh checks matched all three approved files, confirmed one local hard link
per file and exclusive access, and found no processes using the candidate
paths. All three files were removed, totaling 1,990,667,910 logical bytes.
The post-check matched 149 retained hashes, including the final Git bundle,
80 extracted Experiment 1 match manifests, the balance results tarball, and
all 61 paper copies. The sampled pine import in four pilot copies has five
links, and those caches stay local.
[Removal receipt](../outputs/research-offload-batch3-20261213/removal.json).

## Remaining cache allocation — December 13

The [allocation audit](../outputs/remaining-storage-audit-20261213/README.md)
measured 134,284 files on Windows. Four historical pilot import caches total
4.86 GiB logically and would release only 25.6 MiB of file allocation within
the measured scope. The largest import shares its file ID with the main cache.
Fourteen historical workbook dependency folders have 5.12 GiB of measured
allocation across 123,564 single-link files, all matching indexed archive size
and verified shard receipts. The next proposed manifest needs fresh hashes.
No files were moved or removed.

## Fourth bulk offload — approved and completed December 13

The [batch 4 manifest](../outputs/workbook-offload-batch4-20261213/README.md)
lists all 123,564 files in 14 historical workbook dependency folders. Every
file matched the archive by SHA-256 and had one hard link. The batch totals
4.93 GiB in logical file sizes and 5.12 GiB of measured file allocation. A
fresh preflight matched all hashes and verified exclusive access before removal.
All 14 approved folders were removed. Windows free space increased by 5.13 GiB
during the operation. Post-removal hashes matched 400 retained files, including
the live balance workbook, all 42 workbook backups, and the 61 paper copies.
[Removal receipt](../outputs/workbook-offload-batch4-20261213/removal.json).

The sections below retain the preparation and interruption history; this current
result supersedes earlier incomplete-transfer statements.

## Initial preparation — December 12

Prepared December 12, 2026. User requested substantial output cleanup while
preserving data, visual outputs and original neural-network code. Archive
destination was initially undecided; the user subsequently selected the Google
Drive folder recorded below. No cleanup,
relocation, retraining or research evaluation is authorized by this preparation.

Acceptance: inventory existing output and research files, identify preservation
requirements and cleanup candidates, and record the next action without removing
inputs. Inventory evidence: `outputs/cleanup-prep-20261212/files.csv` and
`summary.json`, generated by `tools/inventory_outputs.py`.

## Measured inventory

The scan inventoried **534,958 files / 90.30 GiB** across the listed scopes;
this is not the size of the entire checkout. Logical sizes may count identical
copies more than once. Ten links/junctions were deliberately not traversed.
There were **154 read errors, all under shader-cache paths** (Windows reported
path-not-found); sizes for those paths are excluded. Thus this is a useful
preparation inventory, not a complete archive-verification pass. No research-file
read errors were reported. File changes during scanning are still possible.

| First folders to review | GiB | Treatment |
| --- | ---: | --- |
| `outputs/commercial-builds/` | 17.40 | Seven dated exports; retain current usable build and evidence |
| `outputs/commercial-smoke/` | 8.51 | Six dated checks; review exported copies and keep useful logs/images |
| `outputs/commercial-phase0/` | 2.66 | Retain report evidence; inspect large build artifacts |
| `outputs/experiment2-continuation-20261211/` | 8.25 | Preserve collection/receipts; archive before considering working copies |
| `outputs/helper-main-final-20261205/` | 7.24 | Research data: preserve, then inspect redundant packaging |
| Three `comparison-v13-*` folders | 14.19 | Preserve research; review repeated dependencies and working copies |

The three commercial folders total **28.57 GiB**. This is a review opportunity,
not an approved removal amount. Dependency-classified files across all scopes
total another **5.77 GiB**, overlapping the folder totals above. Only **4.19 MiB**
was classified as bytecode/cache candidates; shader caches and other scratch
remain in the review category. Do not add category and folder totals together.

Acceptance passed for preparation with the recorded shader-cache coverage gap:
file-level inventory, original project source hashes, sizes, preservation scope
and ordered next steps are saved. No archive, duplicate proof or deletion list
has been verified. `git diff --check` passed for the current tracked changes.

## Preserve before cleanup

- **Raw data and receipts:** `data/matches/` (913 directories observed), original
  E1/E2 recording archives, manifests, decisions, retrieval receipts, checksums,
  technical termination records, group assignments, split definitions and budget
  ledgers. Preserve all other collected research until separately reviewed.
  Cleaned datasets omit failed/provider/schema rows and cannot replace raw data.
- **Frozen research:** all experiment plans and source snapshots, especially
  `outputs/experiment2-freeze-20261210/`, the sealed E2 models and protocol under
  `outputs/increase-n-execution-20261212/`, and `experiments/experiment-2-v19/`.
  Keep immutable originals and the rejected-audit history with its superseding v2
  record. Never rerun or overwrite a sealed output directory.
- **Neural-network originals:** `experiments/neural_network_practice.py`,
  `experiments/neural-network-practice/`, and the distinct original/adapted files
  in `outputs/neural-practice-adaptation-20261205/` (`original.py`,
  `neural_network_practice.py`, installer and verification scripts). Preserve
  `tools/classifier_data/`, `tools/experiments/`, and output-local training,
  plotting, analysis and audit scripts. Keep versions separate, with original paths.
- **Reproducibility:** all fitted checkpoints, preprocessing/scalers/vocabularies,
  tensors, predictions, training histories, configuration, metrics, audits and
  provenance. Preserve `assets/commander_networks/` and its provenance. Retain
  the E1/E2 Colab notebooks and ZIP packages as convenient portable copies.
- **Visual work:** E1/E2 paper figures, captions, plot data, PDF/SVG/PNG originals,
  slides, videos, screenshots, Blender sources and art previews. Initially keep
  all visual files; choose final versus intermediate renders only in a later review.
- **Commercial development:** current source, assets, `art_source/`, balance
  workbook, license records, build configuration, planning and current verification
  evidence. Save the current working tree as well as Git history in the eventual
  archive. Git alone does not preserve ignored outputs or uncommitted files.

## Cleanup order

1. Review the inventory by size. Treat unknown files as retained until inspected.
   A category is a review aid, never a deletion allowlist.
2. Choose an archive destination. Preserve original relative paths in a private
   research archive, with an index pointing to data, neural sources, models and
   figures. Keep raw provider logs/private machine configuration out of any public
   or commercial distribution package.
3. Capture dependency versions and install instructions before removing any
   environments. The live classifier currently defaults to
   `outputs/neural-practice-adaptation-20261205/venv/Scripts/python.exe` in
   `campaign/commander/live_classifier.gd`. Replace and check that runtime first.
   The present project `.venv` also needs its installed base Python accessible.
4. Copy retained material to the selected archive, generate SHA-256 manifests for
   every retained file, verify destination bytes and hashes, and check existing
   sealed manifests. Check archive extraction and checkpoint loading without
   training or evaluating held-out data. Inventory source hashes alone are not
   archive verification.
5. Prepare an exact path-and-size removal list. Start with disposable bytecode,
   then verified replaceable dependencies and superseded builds/test scratch.
   Review logs, duplicate recordings, extracted archives and intermediate renders
   individually. Never infer duplicates from filenames or equal sizes.
6. After explicit cleanup scope is agreed and the archive verifies, remove only
   listed paths. Retain the manifest and archive index in the project. Run affected
   runtime checks and the existing commercial export exclusion/startup check.

## Commercial working layout

Keep active game sources, production assets, workbook and licenses in their current
locations. Keep a small set of current screenshots, checks and the current export
under `outputs/`. Put historical research and old development evidence in the
verified archive. Do not reorganize research paths in place: existing scripts and
reports depend on them. A preserved path layout makes the archive usable with
minimal reconstruction.

Moving files elsewhere on the same volume reduces project clutter but does not
free drive capacity. No archive has been created or verified yet. Original frozen
E2 country-policy analysis remains pending; this cleanup does not complete it.

## Commercial folder review, December 12 follow-up

Acceptance passed for this read-only review: fresh exact path/size inventory,
package SHA-256 comparisons against original build manifests, and explicit
retention decisions. Evidence: `outputs/cleanup-commercial-review-20261212/`
(`files.csv`, `review.json`); script: `tools/review_commercial_cleanup.py`.
The scan covers **12,157 files / 30,676,036,451 bytes (28.57 GiB)** with no
scan errors. These totals are a subset of the original inventory, not additional
space. No archive, move or deletion occurred.

| Reviewed content | GiB | Decision |
| --- | ---: | --- |
| Last verified Phase 0 release | 1.42 | Retain complete `commercial-builds/20261212T120531Z/windows/` |
| Older exported packages | 7.09 | Review after archive; some lack manifests |
| Private staging project snapshots | 8.89 | Archive first; may contain distinct historical sources/assets |
| Smoke player copies | 8.50 | Four verified copies (5.67 GiB); two remain unverified |
| Templates and early Phase 0 package | 2.66 | Review after archive; not proven duplicates |
| Evidence and other files | 0.009 | Retain all logs, images, scripts, reports and unknown files |

The retained release has **193 files**, all matching its original build hashes.
The historical passing startup/render evidence remains at
`outputs/commercial-smoke/20261212T120848Z/`; hash checking does not constitute a
fresh startup check or establish that this older build includes today's gameplay.

Four **player subdirectories only** are byte-identical to their corresponding
original build manifests; those original packages also passed the same check:

- `outputs/commercial-smoke/20261212T050213Z/player/`
- `outputs/commercial-smoke/20261212T114751Z/player/`
- `outputs/commercial-smoke/20261212T115358Z/player/`
- `outputs/commercial-smoke/20261212T120848Z/player/`

Together these contain **6,087,068,659 bytes (5.67 GiB)**. They are the first
concrete redundant-copy candidates for a future agreed removal scope. Retain
their parent folders and all check logs, screenshots, audio and `checks.json`.
Earlier failures are useful evidence. Preserve the corresponding original
packages and manifests in a verified archive before removing any copies.

Seven package directories matched manifests in total (three originals plus four
copies), with no missing, extra or mismatched files. Five other package directories
could not be verified: build timestamps `045540Z`, `115631Z`, `120202Z` lack
`build-report.json`; smoke `050144Z` lacks `checks.json`; smoke `115754Z` points to
the `115631Z` build without its manifest (all timestamps are on 20261212).
Missing metadata is reported separately from scan errors. These paths stay in
review; no duplicate claim is made for them. `git diff --check` passed.

The user selected [this Google Drive folder](https://drive.google.com/drive/folders/1hAuHNV5szuSRPIDEc8bzmiOTvXgmzy5N)
as the archive destination. Access/capacity remain unverified: no connected Drive
upload tool is available, the browser access host was unavailable, and native
Chrome access failed with `unknown or expired node_repl continuation`. `rclone`
was not found on PATH. No upload was started, and no cloud permissions changed.

Follow-up: user prefers online upload without sync and has connected Google Drive.
Connection inspection confirms recorded Drive read/write scopes, but the current
session exposes no Drive listing, download or upload tools. This is a tool
availability blocker, not a request for broader permissions. No upload started.

Direct-upload fallback prepared: official portable rclone v1.76.1 ZIP verified
against official SHA256SUMS (`dd427474e0cdb8bf1461c742340c893f153ec7bede92e5c1c80659248ec1dfa8`),
extracted under `outputs/cleanup-upload-bootstrap-20261212/`, version check passes.
Authorization started with `authorize drive --auth-no-open-browser` and is waiting
for the user to sign in (superseded by the failure below). No upload started. **Exclude the entire bootstrap folder
from preservation copies/uploads**, especially `private-auth-DO-NOT-UPLOAD/`,
which holds token output, local auth logs and eventual rclone credentials. Never
print credential contents. `tools/connect_cleanup_drive.ps1` documents Start,
Status and Complete, but local .ps1 execution is disabled; the equivalent inline
PowerShell Start succeeded without changing execution policy.

Sign-in follow-up: user reported that the link did not work. No token was received.
A subsequent diagnostic GET to the listener root returned 400 and ended the flow
with `No code returned by remote server`; do not probe the callback root again.
The earlier sign-in link is now invalid. User was asked which failure appeared
(unreachable page, Google rejection, or completion without callback). Preserve the
failed attempt's logs; a retry must use a new private attempt directory.

User clarified the error: **"too many attempts"**. No retries started. Do not
infer whether this is account sign-in throttling or application OAuth throttling
from that phrase alone, or invent a cooldown period. Honor the provider's displayed
wait period if any. Also, current [rclone Drive guidance](https://rclone.org/drive/#making-your-own-client-id)
states that its shared OAuth client is retiring and a user-owned client is now
required; the earlier default-client bootstrap must not be repeated unchanged.
Creating a new OAuth client has not been authorized/performed. No tokens received.

Explicit user-requested retry: started one fresh `authorize drive` process with
automatic browser opening (PID 31980), preserving the prior failure. New private
logs/token output live at
`outputs/cleanup-upload-bootstrap-20261212/private-auth-DO-NOT-UPLOAD-retry-20261213T035659Z/`.
Last check: process running, token output empty, waiting for code. No upload or
callback probes. User was asked whether authorization completed or the error
returned. No automated retry loop. This explicit retry does not establish that the
shared-client retirement issue is resolved.

Local capacity check: C: has **63.99 GiB free**, less than the measured 90.30 GiB
inventory. Use bounded archive/upload batches with verification; do not stage an
entire second uncompressed copy. All originals remain intact until preservation
verifies and an exact removal scope is agreed.

**Next action:** after user sign-in check the pending token output without printing
credentials, then save any received token privately with the selected
folder ID as the remote root, then check destination capacity/access and prepare the preservation copy
with original relative paths and source/destination SHA-256 verification. Archive
scope still includes the research, neural sources and visual work listed above;
this build review does not narrow it. Exact removal approval follows verified
preservation. Existing Ridge Pass playtest remains pending.

## Preservation execution, December 13

The user reports sign-in completed. The retry produced a token without an error;
credentials were saved privately under the excluded retry directory. Actual Drive
API checks confirm the selected folder is **Backup for Phase 1 RTS Project**,
writable (`canAddChildren=true`) and owner-only in its current permission list.
No sharing changes were made. Drive reports **5,462,610,326,806 bytes free**
(about 4.97 TiB). The initial metadata request returned 403; a follow-up request
and actual directory listing succeeded. This replaces the earlier access blocker.
The installed uploader reports its shared client remains usable now, with heavy
rate limiting planned from April 1, 2027; actual current access checks succeeded.

Authorized deliverable: create a new private preservation archive, preserving
research, neural sources, visuals, game source/assets and Git history; no original
file removal. Acceptance: indexed source paths and hashes, every shard extracted
and hashed locally, remote SHA-256 agreement for shards and metadata, original
278 frozen E2 hashes and four v19 artifact hashes unchanged, a restoration check
through the supplied restorer, and a checkpoint reload without training/scoring.

Scripts: `tools/preserve_to_drive.py` and `tools/restore_preservation.py`.
The archive uses SHA-256 named objects inside bounded tar shards and a path index
(`manifest.sqlite`, readable `files.csv.gz`) to restore every original relative
path; identical bytes are stored once. Git bundle plus working diff/status are
included. Only newly generated staging shards are removed after verified upload;
source files are never removed. Existing archives are never overwritten.
Top-level `.venv`/`.godot`, private machine/auth configuration and the entire upload
bootstrap/new archive directory are excluded; output-local environments are
included. Links/junctions are recorded but not followed. Read errors remain explicit
and prevent a claim of complete coverage for the affected paths. The snapshot is
per file, not an atomic snapshot of an actively edited checkout.

Restorer preflight passes: two paths sharing identical content, a path containing
spaces, byte equality, refusal to overwrite an existing destination and rejection
of a corrupt shard before writing restored output. Evidence is under the excluded
bootstrap's `roundtrip-n_s7rle5/`. Transfer destination will be a new subfolder of
the user-selected Drive folder, indexed locally at
`outputs/preservation-drive-20261213/`. No original deletion is authorized.

Throughput follow-up: the first run inventoried 537,202 candidates with no scan
errors and 13 excluded/skipped entries, but serial hashing of small files was
slow. It was interrupted during the first batch upload. Its local staging/index
and any remote partial contents remain **incomplete, not approved preservation**.
No source file was deleted. Restarted into the distinct
`outputs/preservation-drive-20261213-v2/` with 16 concurrent hash readers and gzip
compression (tar/index writes remain serial). Git bundle reuse required every
current ref tip to match; bundle verification and 278+4 frozen checks pass again.
All `outputs/preservation-drive-*` directories are excluded from source scanning
to avoid recursive backups. The gzip restorer preflight also passes, evidence in
the excluded bootstrap's `roundtrip-z5wuff0m/`.

Transfer recovery: three v2 batches passed extraction and remote SHA-256 checks
(1,562,297,451 distinct source bytes). The fourth batch uploaded but the fresh
rclone pathname-based hash lookup returned `directory not found`. The unsealed
archive is being resumed rather than replacing verified work. `drive_archive_api.py`
anchors uploads to the observed folder IDs and independently verifies each
returned file ID/checksum; same-name different bytes are refused. The new
`--resume` path verifies existing batches and recovers fully written staging
batches before source processing. New batches target 4 GiB uncompressed, reducing
per-batch network overhead. Completed archives (`COMPLETE.json`) cannot resume.
All source snapshots already indexed remain unchanged; newly discovered files
are included, consistent with the documented per-file snapshot limitation.

The provisional restoration check was attempted before the experimental neural
source was indexed; it stopped without a download or checkpoint load. The file
exists on disk and was in the preservation scope. Resume now prioritizes the
original experimental neural sources; rerun the normal restorer/checkpoint check
after those batches verify. The failed check evidence remains separately at
`outputs/preservation-drive-validation-20261213/`. All archive/validation folders
are excluded from recursive source preservation. No original removal occurred.

## Verified samples and shared-client quota, December 13 continuation

Six batches have passed local extraction and remote SHA-256 verification. The
Google Drive connector is now exposed and independently lists those six files
in the expected private archive folder. Its upload action rejected the pending
2,648,519,904-byte batch because the input limit is 536,870,912 bytes; no completed
duplicate was created through the connector.

Sample validation **passes** at
`outputs/preservation-drive-validation-20261213-v2/verification.json`: two
downloaded batches, original `experiments/neural_network_practice.py`, the
distinct adaptation `original.py`, a raw recording manifest, live E1 identity
checkpoint and frozen E2 seed-0 country checkpoint restored with matching bytes.
Both checkpoints load with `weights_only=True`, CPU only, no training/scoring.
`visual-history-verification.json` additionally verifies restoration of final
`fig01-model-identification.png`. The Git bundle was not in these downloaded
sample batches; its original bundle verification and local tar-object hash checks
remain the evidence so far, not a remotely restored Git-bundle verification.

The pending seventh batch stopped at 2,642,411,520 / 2,648,519,904 confirmed
bytes. A status-only diagnostic reports HTTP 403 `rateLimitExceeded` for the
shared rclone client project's **Queries / Previous quota: Requests per minute**
metric. This does not establish an account sign-in or folder-access failure.
The uploader now uses private persisted Google resumable session URLs, confirming
the acknowledged position before retrying, and waits 60 seconds on an explicit
rate-limit response. Non-rate permission rejection stops without retry.
Recovery helper: excluded bootstrap `finish_pending_batch.py`; its logs/report
are separate from original research. Only the remaining bytes should be sent.

Dependency report `python-environment.json` records Python 3.13.15 and 29 project
packages; it was uploaded and independently file-ID/SHA-256 verified. All
authorization/session files remain excluded from every archive. Original sources,
paid recordings, freezes and ledgers have not been moved, deleted or overwritten.

## Removal line of effort, batches 1–10 and map/test cleanup (moved from M1.md, 2026-12-13)

Receipts: `outputs/*-offload-batch<N>-20261213/removal.json` (batches 9–10 also keep `removal.log`).
Every batch re-hashed its files against the sealed Drive archive and re-verified the retained evidence afterward.

| Batch | Removed | Notes |
| --- | --- | --- |
| 1 | 11,116 files / 20.16 GiB | 11 older Windows build, staging and smoke dirs; both retained packs, paper bundle and receipts reverified |
| 2 | 71,875 files / 4.56 GiB | scripted-pretraining samples, one E1 retrieval tarball; 584 retained files matched |
| 3 | 1.85 GiB | two archived tarballs and an earlier Git bundle; 149 retained files matched |
| 4 | 123,564 files / 4.93 GiB | 14 historical workbook dependency folders; 400 retained files matched (live workbook and 42 backups). [Allocation audit](../outputs/remaining-storage-audit-20261213/README.md) |
| 5 | 124,709 files / 10.25 GiB | 203 folders; 71 retained verified. Holds reviewed first: [holds review](cleanup-holds-review-20261213.md); new E2 files, screenshots and LFS dataset archived ([increment](preservation-increment-20261213.md)) |
| 6 | 25,043 files / 15.93 GiB | 18 folders incl. four E2 recording folders; four gemma pilots held |
| 7 | 21,034 files / 7.85 GiB | four pilots, sealed E2 protocol/models; live classifier Python kept (hard links: free space rose ~0.9 GiB) |
| 8 | 27,098 files / 0.83 GiB | live classifier venv; classifier is now inert in development ("Local classifier runtime unavailable"), never in the commercial export. Code, `assets/commander_networks/`, `tools/classifier_data/live_inference.py` kept |
| 9 | 109,199 files / 14.19 GiB | nine research folders (volume free 137.5 → 152.9 GB). README header text is garbled; receipt is the JSON line at the end of `removal.log` |
| 10 | 4,308 files / 0.22 GiB | `outputs/strategy-batch`; `data/matches` emptied (7,899 archive-verified + 57 post-archive test files, recorded in `matches-exceptions.json`; 623 empty dirs remain, access denied); `datasets/` removed by `git rm` after hashes matched the increment manifest (staged, uncommitted; `.gitattributes` LFS line remains). Volume free ≈155.6 GB |

**Map removal (original + two-site): deferred ("keep for now").** Making Fronts the default start broke 65/205 suites;
172 test files run on the original coordinate frame and `shared/world.gd` has ~70 `Map.enabled` branches. Trial edit reverted.

**Two-site template cleanup (done 2026-12-13).** Removed the `prepared`/`prepared_pair` templates, `PlayTwoSite.cmd`,
`tools/two_site_review/`, `tools/strategy_maps/two_site.gd`, `tools/model_runner/recorded_two_site.gd`. `normal` stays only for
the combat playtest arena. `world/two_site_start.gd` accepts `normal`, `fronts`, `ridge_pass` and rejects `red*` sites.
Shared test helpers now live in `tests/world_two_site_base.gd`.
- Suites deleted: `strategy_batch`, `strategy_maps`, `commander_async/budget/duel`, `two_site_commander_review`, `two_site_review_fixes`,
  `two_site_scripted_construction`, `world_two_site_{map,access,chains,pair,capture,center_loss,services,embassy,unlocks,trade}`,
  `two_site_defenses`, `helicopter_two_site`, `commander_trenches`, `export_hub`, `export_rail`, `logistics_center`, `logistics_step3`.
- Re-pointed to Fronts: `action_bars`, `hud_compact`, `open_issues_nov26`, `train`, `playtest_slice4`, `start_parity`, `helicopter_opening`.
  `cargo_truck` and `rail` keep rule slices only.
- **Coverage gap:** Export Hub, Logistics Center, embassy, services, unlocks, trade, capture, center-loss and cargo-truck/rail world
  behaviour on the Fronts hub/outposts have no world-level test.
- SOAK list in `tools/run_regression.py` trimmed to existing suites; soak not rerun.
- Data-loss note: uncommitted edits by another contributor in `tests/test_world_two_site_map.gd` were lost when the file was deleted with `git rm -f`.
- Nothing from this line is committed.
