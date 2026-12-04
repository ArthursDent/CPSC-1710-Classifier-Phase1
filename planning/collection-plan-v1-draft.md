# DRAFT: Four-model, three-map research collection plan (v1)

Updated 2026-11-29. **Planning only: formal collection and additional paid calls are not authorized.** This corrects the earlier matrix and cost draft and adapts [the original research plan](research-run-plan-20261127.md). See [readiness evidence and implementation gaps](collection-readiness-20261129.md).

The separately authorized Fronts GPT-OSS pilot is complete: 31 model decisions, $0.00329868 including probe, 6/7 orders accepted (85.7%), no purchases or captures. Transport/recording passed; the 95% order-legality target failed. Its prompt predates factual interface v5. Exclude this historical development pilot from the matrix below and do not reset its allowance.

## Frozen factual comparison contract

Compare four models against scripted opponents using identical factual interfaces within a matched group. Preserve [interface v5](archive/model-interface-v5-freeze.json): shared schema/primer/compaction, five recent decisions, 1,500 retained note characters and 20 events per decision. The [audit](model-interface-audit-20261129.md) explains the baseline. No model-specific coaching or automatic tactical repair. Version further interface changes; never treat older prompts as v5.

Freeze gameplay/workbook, layout, initial state, scenario rules, opponent, inference settings, scheduling seed and partitions separately. Interface hashes are not a complete collection freeze. Gameplay fixes require a fresh collection fingerprint even when interface hashes stay identical.

| Model ID | Developer country | Proposed single host | Historical input / output USD per million tokens |
| --- | --- | --- | --- |
| `openai/gpt-oss-20b` | OpenAI, US | Darkbloom | 0.0153 / 0.0765 |
| `qwen/qwen3.6-35b-a3b` | Alibaba, China | Darkbloom | 0.05 / 0.70 |
| `meta-llama/llama-4-scout` | Meta, US | DeepInfra standard | 0.10 / 0.30 |
| `deepseek/deepseek-v4.1-flash-1017` | DeepSeek, China | Pearl Research FP8 candidate | 0.15 / 0.60 |

**Historical planning prices, unverified for this revision.** Nov 27 supplied the price assumptions; Two-site review later selected Pearl after the direct DeepSeek host failed schema compatibility. A host change does not establish identical pricing. Verify endpoint/precision/schema/effective settings and reprice before paid-pilot approval. CoreWeave reasoning-off Qwen remains a separate historical candidate. No fallback or silent model replacement. Country describes developer organization; two developers per country do not identify a causal country effect.

## Maps and fixtures to finish

| Map | Candidate base and objective | Current limit |
| --- | --- | --- |
| Original | `tools/strategy_maps/original.gd`, `original_mirrored_west_v1`; destroy enemy Construction Center | Equal accelerated starts and connected oil chains exist. Scripted adapter sets `record:false` and scripted providers; old research runner does not automatically use it. |
| Two-site | `tools/strategy_maps/two_site.gd`, opposing southern bases, `two_site_hub_resources_v1`; destroy enemy Construction Center | Scripted adapter adds Red's missing Bulldozer. Paid review runner is a different Blue-only path; separate economies, hauling and layouts need explicit acceptance. |
| Fronts | Normal Fronts physics, rear hubs and two forward outposts/side; hold both enemy outposts | Both scripted sides exist. Existing model pilot is Blue-only versus balanced Red; Blue Export Hub/hauling versus Red instant production remain differences. Current scripted batch accepts only seed 1. |

Use exact adapter/layout/grant/initial-state hashes, not map labels alone. Exclude the superseded unmirrored Original sweep. Preserve map identity and faction-private sight; explicitly define model/opponent role swaps and all parity differences.

Development, Pressure, Opportunity and Recovery retain the choice/acceptance definitions in the original plan. Exact per-map realizations are **unimplemented**, not aliases for six strategies or old conditions. Specify stocks, legal ISR/fire support, contacts, independent terrain/combat seeds, routes and event timings. Adapt objectives for Fronts. Both sides must have the intended legal opening choices without privileged contacts or unavoidable defeat.

## One matrix: 16 main groups / 128 runs + 4 pilot groups / 32 runs

A matched group = four models x two model sides = **8 fresh runs** against the same scripted policy. Side swaps are separate model-versus-scripted runs. All models, sides, windows and reruns of a group stay in its partition. Clear history/notes between runs. Main runs stop at 900 simulated seconds or victory; pilots at 300 or victory. Retain early/failed/empty runs in coverage reports.

| Map | Pilot groups | Pilot runs | Train groups | Dev groups | Test groups | Main groups | Main runs | Total runs |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Original | 1 | 8 | 3 | 1 | 2 | 6 | 48 | 56 |
| Two-site | 1 | 8 | 3 | 1 | 1 | 5 | 40 | 48 |
| Fronts | 2 | 16 | 2 | 2 | 1 | 5 | 40 | 56 |
| **Total** | **4** | **32** | **8** | **4** | **4** | **16** | **128** | **160** |

Explicit proposed assignments follow. D/P/O/R = Development/Pressure/Opportunity/Recovery. These are specifications to implement, not executable arguments. Freeze authored terrain independently of combat seed; record an execution-order seed separately.

| Group | Map | Family | Partition | Combat seed |
| --- | --- | --- | --- | --- |
| O-01 | Original | D | train | 3101 |
| O-02 | Original | P | train | 3102 |
| O-03 | Original | O | train | 3103 |
| O-04 | Original | R | dev | 3104 |
| O-05 | Original | D | test | 3105 |
| O-06 | Original | P | test | 3106 |
| T-01 | Two-site | R | train | 3201 |
| T-02 | Two-site | D | train | 3202 |
| T-03 | Two-site | P | train | 3203 |
| T-04 | Two-site | O | dev | 3204 |
| T-05 | Two-site | R | test | 3205 |
| F-01 | Fronts | O | train | 3301 |
| F-02 | Fronts | R | train | 3302 |
| F-03 | Fronts | D | dev | 3303 |
| F-04 | Fronts | P | dev | 3304 |
| F-05 | Fronts | O | test | 3305 |
| pilot-O-D | Original | D | pilot only | 2190 |
| pilot-T-P | Two-site | P | pilot only | 2290 |
| pilot-F-O | Fronts | O | pilot only | 2390 |
| pilot-F-R | Fronts | R | pilot only | 2490 |

Each family has 2 train / 1 dev / 1 test groups overall. Every main partition includes all maps. This budget does **not** fully cross map x family; map/family/opponent effects remain confounded. The paid pilot covers one map/family combination per family, not every main combination. Free-check every listed combination. If broader paid coverage is required, revise counts/scope/budget before approval. Do not claim each map/family passed a paid gate.

Proposed new collection ID: `commander-comparison-v3-multimap-v5`. Never resume v2/old pilots. Pilot IDs/flags must force export exclusion even after folder renaming. This split tests new runs within known maps/families, not held-out-map generalization. Retain the original plan's aligned 1/3/6/12-decision analysis, training-only preprocessing, equal run weighting and matched-group uncertainty; report per-map coverage/results. Four test groups remain exploratory.

## Cadence, inference and recordings

Decide at t=0 and every 10 simulated seconds, paused for synchronous replies: at most 91 main / 31 pilot slots. Main = 128 x 91 = **11,648 requests**; pilot = 32 x 31 = **992**; total = **12,640**, or **3,160/model**, before retries. No event-driven extra calls or skipped tick-jump slots. A simulation time-limit outcome is distinct from a wall-clock hang/provider failure.

Propose temperature 0.7, top_p 1.0, max 8,192 total billed output tokens, timeout 180 s, low effort where supported; omit for Scout if unsupported and record the difference. These controls are not all wired through today's runners. Verify effective settings, schema, pinned host and disabled fallback. At most one transient transport/rate-limit retry; do not resample genuine empty decisions or undesirable actions. Every attempt and billed reasoning count; failed decisions break consecutive history.

Each slot needs complete/failed/interrupted status and collection/source hashes. Preserve exact prompts/raw responses, decisions, request-time validation, later execution, outcomes/captures, images, usage, latency and ledgers. Opponent hidden contacts/timers stay private. Atomic completion does not guarantee recovery during every row write. Resume completed slots only with matching hashes; interrupted matches restart as identified reruns, not from ordinary development saves.

## Gates and authorization

1. **Free gate:** complete the readiness checklist on every listed map/family and both sides. Finish execution/balance work and freeze the comparison. Free mock checks include no network pricing check or paid schema probe.
2. **Paid-pilot approval:** present free evidence, verified endpoint/settings and cumulative pilot/model caps for explicit authorization. Schema probes may spend money and belong in caps. No existing allowance authorizes this matrix.
3. **Pilot gate:** assess each model/designated pilot group and summarize per map: >=95% of due slots schema-valid; no output-limit truncation; >=95% of issued orders request-time legal; >=1 uninterrupted 12-decision segment/model/group across its two side runs; no unrecoverable script errors/hangs or missing provenance. Zero issued orders gives undefined legality, requiring activity-coverage review. Report later execution failures separately. Inspect contacts/actions, images/state timing, token distributions, billed reasoning and median/p95 latency.
4. **Main approval:** require all three maps' designated pilots, revised cost/time forecast and explicit authorization for the frozen 128-run plan. A passed map may proceed only to its separately authorized pilots. Scope reduction requires a revised matrix and explicit decision.

Retain failures and rerun only affected pilot cells within approved cumulative caps. Interface/fixture changes require refreshed fingerprints and comparability review. Do not hide failed variants, coach one model, or require a desired behavior to pass.

## Historical-price budget: proposed, not configured spending permission

Planning = 8,000 input + 1,000 billed output tokens/attempt. Stress = 24,000 input + 8,192 output. No cache savings/retries. Cost = calls x `(input_tokens * input_price + output_tokens * output_price) / 1,000,000`.

Per model: Original = 2 x 31 + 12 x 91 = **1,154 calls**; Two-site = 2 x 31 + 10 x 91 = **972**; Fronts = 4 x 31 + 10 x 91 = **1,034**. Across four models: 4,616 + 3,888 + 4,136 = 12,640.

| Model | Original planning | Two-site planning | Fronts planning | Combined planning | Combined stress | Proposed ceiling |
| --- | --- | --- | --- | --- | --- | --- |
| GPT-OSS | $0.23 | $0.19 | $0.21 | $0.63 | $3.14 | $5 |
| Qwen | $1.27 | $1.07 | $1.14 | $3.48 | $21.91 | $30 |
| Scout | $1.27 | $1.07 | $1.14 | $3.48 | $15.35 | $25 |
| DeepSeek | $2.08 | $1.75 | $1.86 | $5.69 | $26.91 | $40 |
| **Total from unrounded values** | **$4.85** | **$4.08** | **$4.34** | **$13.27** | **$67.31** | **$100** |

25% contingency = **$16.59 planning / $84.14 stress**. It does not fund a retry at every slot. 6,320 attempts/model with one retry/slot is a call ceiling, not a funded promise. Probes and uncertain/interrupted attempts also count. Fees/taxes and hardware/electricity excluded.

| Model | Proposed pilot allocation | Proposed main allocation | Combined |
| --- | --- | --- | --- |
| GPT-OSS | $1 | $4 | $5 |
| Qwen | $4 | $26 | $30 |
| Scout | $3 | $22 | $25 |
| DeepSeek | $4 | $36 | $40 |
| **Total** | **$12** | **$88** | **$100** |

The historical completed $1-cap pilot is separate development expenditure, excluded from these proposed 160 runs/$100. Its actual charge remains recorded. This creates no allowance. Implement cumulative model AND stage AND combined guards across restarts/reruns, reserving worst-case cost before attempts; stop at the first cap. Never increase/reset automatically.

Measure largest free prompt conservatively for every map/family and both sides. Do not truncate facts to hit estimates. Rebudget above 8,000 planning / 24,000 stress input tokens. v5 paid usage/latency remain unmeasured; old Fronts prompts cannot establish them. Sequential API waiting alone is 17.6/35.1/70.2 h at 5/10/20 s per response, before simulation/probes/retries. Use measured pilot forecasts, not the old 4-6 h guess.

Planning acceptance: matrix/count/cost arithmetic checked locally; evidence and gaps identified on all three maps. This deliverable creates no executable plan, gameplay/interface edit, paid call or new allowance.
