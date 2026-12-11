# Experiment 2 main launch

User approved the $75 maximum main launch and lifted the checkout gameplay
freeze on 2026-12-11. The release is recorded in [AGENTS.md](../../AGENTS.md) and
[the freeze lock](../../planning/experiment-2-gameplay-freeze.json).

The experiment uses the previously approved v19 pilot build: 2,138 exact source
hashes, revision `82fac8a+experiment2-pilot-snapshot`. Later checkout edits are
preserved and excluded. Development may resume in the checkout; do not alter
the isolated experiment sources, plans, recordings or budget ledgers.

## Fixed collection

- 256 main matches: GPT-OSS, GLM, DeepSeek and Gemma; both sides of 32 groups.
- Original and Two-site: 900 seconds. Fronts: 1,800 seconds. Decisions every 10 seconds.
- Matched groups: 20 train, six development, six test; 50/50 Playbook OFF/ON.
- Up to 30,496 scheduled model decisions if every match reaches its time limit.
- Nemotron (US) and Kimi (China) remain outside training. Their final 24-match
  generalization collection follows classifier/preprocessing/threshold freeze;
  compatibility diagnostics stay excluded and disclosed.

## Approved spending limits — 2026-12-11

| Model | API maximum |
|---|---:|
| GPT-OSS | $5 |
| GLM | $13 |
| DeepSeek | $15 |
| Gemma | $22 |
| **Main API total** | **$55** |

The pilot-scaled forecast is $38.67, using each map/side/model's observed request
cost through every scheduled main decision. Longer states and retries can raise
costs; early match endings can lower them. This forecast is not a completion
guarantee. The read-only backup-key check found $55.56 remaining; no key limit
was changed.

Approved EC2 allowance: **$20**, using the existing `c7i.2xlarge` in `us-east-1`,
eight jobs and a **48-hour shutdown deadline**. At the checked $0.357/hour rate,
48 hours of instance compute is $17.136; the allowance leaves room for setup,
public IPv4 and incremental result transfer. Existing EBS is retained and remains
billed normally. Pilot-scaled aggregate reply time is about 22.7 hours at eight
jobs, before simulation/setup overhead and service variability.

The user explicitly approved these numerical limits: "Approve $75 maximum and
lift gameplay freeze". The exact main-plan hash is bound to the approval in
`outputs/experiment2-main-20261211/authorization.json`. The earlier $15 API/$5
EC2 authorization covered the pilot and remains separate.

## Readiness and operation

Artifacts are under `outputs/experiment2-main-20261211/`: `main-plan.json`,
`launch-proposal.json`, `pilot-scaled-forecast.json`, `read-only-pricing.json`,
the verified `tree/`, and `deploy.tar.gz`. `free_check.py` checks the real helper
CLI/settings and all 256 cells at ten simulated seconds using free mock helpers.
`review_check.py` checks every deployment-bundle member against its expected hash.

After approval, `authorization.json` must bind the approved numerical limits to
the exact main-plan hash. `control.py launch` refuses a missing approval or an
existing launch receipt. The server repeats all 256 free opening checks on Linux
before starting paid models. It never automatically reruns paid failures or
resets budgets. Eight helper allowances sum to the approved API ceiling and
persist across process failures.

The hidden local monitor retrieves completed recordings incrementally and stops
EC2 after final evidence retrieval. The server also schedules its own shutdown,
independent of the monitor. If the local computer is offline, raw evidence and a
backup archive remain on the instance's retained EBS; a retrieval-only restart
may be needed. No automatic chat completion notification is configured.

Use `control.py status` for operational status. Operational monitoring reports
counts, cost, source integrity and technical failures; no classifier training,
checkpoint selection or behavior-based candidate selection is launched here.

## Launch receipt

Main job launched on 2026-12-11 at 10:06 EST. Remote source verification,
.NET build and Godot import passed; Linux free checks precede paid calls.
See [launch-record.json](launch-record.json) for authorization and startup
receipts. The free-space guard initially blocked launch before any API calls;
the user approved expanding retained gp3 storage from 30 to 60 GiB. Prior
evidence is preserved; EBS charges continue while the instance is stopped.
