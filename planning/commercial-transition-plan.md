# Modern Drone RTS — Commercial Transition Plan

Agreed 2026-12-11. Transitions the project from a research-coupled prototype into a commercial single- and multiplayer game on Steam while preserving offline/dev-mode classification and prediction.

## Locked Decisions

- **Distribution:** Steam (Windows x64 .NET first; Steam Lobbies + Steam Networking Sockets / SDR).
- **Single-player v1.0:** Skirmish + interactive Tutorial + 4–6 handcrafted Scenarios.
- **Multiplayer v1.0:** 1v1, 1v2, and 2v2 on Fronts (with 3-slot cycling per [three-projects.md](three-projects.md)) using **host-authoritative** networking (host runs the 30 Hz simulation, validates commands, and sends fog-filtered 10–15 Hz state snapshots/deltas to clients).
- **Steamworks integration:** **Facepunch.Steamworks** (official GitHub release DLL + Valve's `steam_api64.dll`) via one long-lived singleton `csharp/SteamBridge.cs` Node (`net8.0`, Godot 4.7.2 .NET). Avoids custom engine builds and GDExtension ABI lag; honors the single-instance C# lifetime rule in [M1.md](M1.md).
- **Classification & prediction:** **Dev/research-only** (not shipped in the commercial Steam build). Preserved via the shared Command Router + `Recorder` JSONL contract.

## Core Architecture: One Command Stream

Route all gameplay actions—human UI, scripted AI, remote multiplayer peers, and dev LLM commanders—through one typed `Command Router` (`tick`, `side`, `type`, `payload`):

- Single-player, multiplayer, replays, spectator mode, and ML recording all share the same seam.
- `campaign/commander/recorder.gd` stays gated behind a dev/research flag (writing to `user://replays/` in exported builds instead of `res://data/matches/`) and adds a `schema_version` field in `manifest.json` whenever unit or order types change.
- `campaign/commander/live_classifier.gd` remains dev-only (`DRONE_CLASSIFIER_PYTHON`), never bundled in Steam exports.

## Phased Roadmap

### Phase 0 — Export & Repo Hygiene (1–2 weeks)

Implementation and export exit gate verified 2026-12-12: [Phase 0 report](commercial-phase0.md).
Repo consolidation, commercial licenses/notices, export exclusions and the listed
stat parity work are implemented. The Fronts combat regression's false failure
is corrected. Experiment 2 is complete (user confirmed 2026-12-13); its freeze and records
stay immutable.

- **Commercial repository (pending user approval, 2026-12-13):** the reduced-size commercial
  version will live at https://github.com/ArthursDent/Modern-RTS-Commercial-Steam. Research,
  experiment and private output material stays in the current repo.
- Experiment 2 is complete; leave its isolated freeze (`outputs/experiment2-freeze-20261210/`) untouched; merge/retire stale branches (`combined-arms-perf-and-dotnet` -> `master`, retire `econ-v2-minigame`).
- Add Windows x64 `.NET` `export_presets.cfg` excluding `experiments/`, `outputs/`, `tools/`, `data/matches/`, `art_source/`, and `.venv/`.
- Complete commercial license audit: record Unity Asset Store order # in `assets/third_party/military_pack/LICENSE.txt`, verify Mixamo `run_rifle` runtime-only packaging, and confirm all bundled assets in [assets.md](assets.md) are cleared for commercial distribution.
- Unify workbook vs. built-in stat drift listed in [cleanup-audit-2026-12-04.md](cleanup-audit-2026-12-04.md) (S-300 damage, drone strike damage, speeds, observation ranges).
- **Exit gate:** Standalone exported `.exe` launches and runs a skirmish cleanly with no Python, Godot editor, or research folders present.

### Phase 1 — Single-Player Core & 60 FPS (4–6 weeks)
- Hit the 60 FPS gate (`<= 16.67 ms` tick frames at 150 units / 60 buildings; [backlog.md](backlog.md#performance-open)): fix Hub Cargo Truck route spikes (8–13 ms) and finish C# hot-loop ports.
- Fix open Fronts AI and skirmish bugs in [M1.md](M1.md) (Medium saving for planned buildings, Hard ranking above Medium, Chips/Abrams chain, Helicopter Flank stranding infantry, headless FPV launch stall).
- Add minimum viable audio (UI clicks/orders, gunfire, artillery/mortars, FPVs, vehicles, contact alerts) with volume controls.
- Replace dev-only saves with versioned player saves in `user://saves/` that handle incompatible older versions gracefully.
- **Exit gate:** Full 20–30 minute Fronts skirmish at >= 60 FPS with sound, working save/load, and balanced Easy/Medium/Hard AI.

### Phase 2 — Product Shell, Tutorial, Scenarios & Steamworks (4–6 weeks)
- Add Main Menu, Skirmish Lobby (map, starting mode, faction/color, AI difficulty/personality), Settings (video/audio/controls), Pause, and Post-Match summary screens.
- Build one guided interactive Tutorial + 4–6 authored Scenarios reusing Fronts/Two-Site rules with scripted objectives.
- Wire in `Facepunch.Steamworks` via `csharp/SteamBridge.cs` (test with App ID `480` / Spacewar, then the registered Steam App ID).
- **Exit gate:** A new tester installs the exported build, completes the tutorial, and finishes a skirmish and scenario without external instructions.

### Phase 3 — Host-Authoritative Multiplayer (6–10 weeks)
- Extract player order issuance out of `world/world.gd` into the shared `Command Router`.
- Implement Steam Lobbies (1v1, 1v2, 2v2) and Steam Networking Sockets transport (`SocketManager` / `ConnectionManager`).
- Implement Host fog-filtered state snapshots/deltas (10–15 Hz) and Client interpolation + compact VFX/SFX events.
- Add 2v2 three-slot cycling with permission checks, pause/disconnect handling, and automatic replay saving.
- **Exit gate:** Remote Steam accounts complete stable 1v1 and 2v2 Fronts matches over the internet with working replay playback.

### Phase 4 — Map Pool, Closed Beta & Steam Launch (4–8 weeks)
- Ship 3–5 balanced skirmish/multiplayer maps and 3–4 distinct AI personalities.
- Prepare Steam store assets (capsules, trailer, screenshots), run closed Steam Playtest for balance/UX polish, freeze save/replay schemas, and pass full regression + `--soak` as the release gate.
