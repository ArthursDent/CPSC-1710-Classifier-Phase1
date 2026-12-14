# Six strategies on three maps

Free scripted balance checks for Test Version 1: `infantry_rush`, `armor`, `air`,
`helicopter_flank`, `turtle`, and `drone_raid`. Both sides use the existing fronts
strategy implementation. This prepares scripted match fixtures; it does not
change `Play.cmd`, research collection, or development saves.

## Runs

From the repository root (use the bundled Python executable if Python is not on PATH):

```powershell
python tools/run_regression.py test_strategy_maps --workers 1 --timeout 600

# Every Red against every Blue on Original and Two-site: 72 matches.
python tools/strategy_batch.py --maps original --out outputs/strategy-batch/original-two-site-mirrored-20261129 --jobs 3

# All three maps: 108 matches. Avoid duplicating an existing fronts batch.
python tools/strategy_batch.py --out outputs/strategy-batch/all-three --jobs 3

# Gate 1 sweep across difficulties and starting points (defaults: --difficulties easy --starts start_1).
python tools/strategy_batch.py --maps original fronts --difficulties easy medium hard --starts start_1 start_2 start_3 start_4 --out outputs/strategy-batch/gate1 --jobs 3

# Resume only after the previous runner has stopped. Sources/settings must match.
python tools/strategy_batch.py --maps original --out outputs/strategy-batch/original-two-site-mirrored-20261129 --jobs 3 --resume
```

The default time limit is 1800 simulated seconds. Use `--limit 120 --mirrors-only`
for a short opening check, or `--red armor --blue air` for a selected pairing.
`--difficulties` (`easy`, `medium`, `hard`, default `easy`) sets both sides' commander
difficulty per slice, and `--starts` (`start_1`..`start_4`, default `start_1`) selects
cumulative symmetric starting presets from `campaign/commander/starting_points.gd`.
`--seed` controls Original and Two-site combat. Fronts uses its current fixed seed
1 and rejects other seeds in this runner. These maps have fixed authored layouts;
changing combat seed does not generate a new map.

Each run writes a source/workbook manifest, per-match JSON and logs, plus
`results.json` and `summary.md` updated as matches finish. Resume reuses successful
results from the same manifest and retries failed matches. Script errors and wall
timeouts stop the affected match and are reported as errors. No model/helper is used.

## Prepared starts and objectives

| Map | Entry point | Start | Win condition |
|---|---|---|---|
| Original | `strategy_maps/original.gd`, through `Match._step` | Mirrored western geography, bases, forces, deposits, oil and truck access (`original_mirrored_west_v1`). Uses the matched accelerated fixture: 1000g, CC/Barracks/Gold Mine/Vehicle Factory, two Bulldozers, Miner, two infantry and two Technicals per side. Adds a connected Oil Well/Refinery to each side, since scripted orders cannot lay pipes. Both sides earn the same passive income. | Destroy enemy Construction Center |
| Fronts | Existing `fronts_match.gd`, through normal world physics | Existing rear hubs and forward outposts; unchanged by this preparation. | Hold both enemy outposts |

The adapters expose faction-private sightings, queue/material limits, map-local
pickup/flank points and public works near objectives. Aircraft and UAV tactics
reuse `fronts_strategy.gd`; building, purchase, strike and transport orders still
go through the existing order validator. Barracks rally near home so the Chinook
can collect its infantry. Original includes normal fuel consumption and refining.

Original's prepared fixture fixes the old batch's passive-income and starting-unit
differences and mirrors its western half across x = 480. It retains the western
mountains, rivers, hills, woods and road shape in all three districts, with reflected
eastern geometry. Blue's home remains (212, 321); Red's becomes (748, 321). Both sides'
buildings, units, deposits, oil and trade-truck staging/entry are reflected. Terrain
and vehicle access are checked across the theatre; the map preview is
`outputs/strategy-batch/original-mirrored-preview.png`. Two-site
retains its existing prepared layouts and cargo handling. Fronts retains Blue's
Export Hub and hauled production versus Red's instant production. Do not treat
these fixtures as proof that the ordinary playable starts are balanced.

## Assessment

Check script errors, rejected-order reasons, actual unit production, fuel/UAV
timelines and captures before changing balance. Targets are 30-70% non-mirror
wins for each strategy and under 20% time limits. Each strategy has ten non-mirror
games per map in one complete six-by-six sweep. Mirrors test side advantage;
they do not enter strategy win rates. Short smoke checks establish that the
fixtures run, not that every tactic completes or that a strategy is viable.

Longer matches must verify actual Apache/F18 sorties, Chinook delivery,
Breacher/artillery use and UAV raids on the two adapted maps before calling those
maps tactically validated. There is no paid collection authorization here.

The superseded `outputs/strategy-batch/original-two-site-20261129` sweep was stopped
when mirroring was agreed. Do not resume it with the mirrored sources; its initial
layout differs. Use the new output folder shown above.
