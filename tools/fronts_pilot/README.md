# Fronts model pilot

One GPT-OSS-20B test on the normal fronts start: model controls Blue against the
balanced scripted Red. The first pilot is authorized by the user's November 29
request, with a persistent $1 maximum and 40 outbound attempts, including startup
probe/retries. This does not authorize formal collection or a second allowance.

```powershell
# Free transport/recording check (mock; not part of the regression suite).
python tools/fronts_pilot/run.py --dry-run --cleanup

# Authorized pilot. Refuses an existing output or recording; no automatic restart.
python tools/fronts_pilot/run.py --paid
```

The paid run uses `openai/gpt-oss-20b`, pinned to Darkbloom with fallback disabled,
low reasoning effort, at most 8192 output tokens per response, and the existing
180-second request timeout and bounded retry. Live endpoint prices and structured
output support are verified before model requests. The existing helper reserves
the worst-case request cost in a persistent ledger before each attempt; uncertain
failed requests retain that reservation.

The pilot plays 300 simulated seconds or an outpost victory. Both commanders make
fixed decisions every 10 seconds; normal world physics steps at 0.05 s and pauses
while the model answers. There are no added units, resources or pilot grants.
The pilot stops on a model error. A free mock test verifies the cadence, faction
observations, initial execution feedback and final outcome before paid launch.

Evidence is under `outputs/fronts-pilot-gptoss-20261129/` and
`data/matches/fronts-pilot-gptoss-20261129/`: frozen source/workbook manifest,
preflight prices, budget ledger, actual model prompts/responses with usage and
latency, decisions, executions, inputs, periodic/final outcomes and capture events.
`recording-status.json` is written atomically. An interrupted or failed run is
kept; it is not automatically retried as a fresh match. The manifest marks this
pilot ineligible for training.

The pilot uses its own world/commander subclass. Live event-driven fronts
decisions and ordinary save/checkpoint serialization remain on their existing
scripted path; this runner records synchronous model decisions separately.
The $1 figure is a maximum, not a spend target. Assess actual gameplay separately
from transport success, and do not treat a five-minute timeout as a balance result.
