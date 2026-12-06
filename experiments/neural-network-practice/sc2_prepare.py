"""StarCraftMotion scenarios -> per-player step sequences for decision-predictor pretraining.

Each 145-frame scenario gives two sequences (one per player) of 9 steps (16 frames, about 1 s each).
x = observation at the end of the step; y = which of the 9 shared coarse classes the player newly
ordered during the step (agreed mapping in planning/M1.md). Run with python -I; inputs are untrusted downloads.
"""
import argparse
import json
from pathlib import Path

import numpy as np
import pyarrow.parquet as pq

CLASSES = ["MOVE", "ATTACK", "HARVEST", "TRAIN", "BUILD", "RESEARCH", "MORPH", "EFFECT", "TRANSPORT"]
NO_OP, BURROW, UNKNOWN = -1, -2, -3  # Unlabelled.
FRAMES_PER_STEP = 16
NO_TARGET = 4294967295
RETARGET_DISTANCE = 3.0  # Map cells; smaller ground re-targets are treated as noise.
COLUMNS = ["replay_hash", "map_name", "segment_idx", "n_timesteps", "n_units", "map_H", "map_W", "food_cap", "food_used",
           "minerals", "vespene", "unit_owner", "coordinate", "health", "health_max", "ability_id", "target_id", "target_pos", "is_alive"]


def coarse_class(ability):
    """Blizzard stableid ability record -> class index, by name prefix like sc2sensor's mapping."""
    name, button = ability.get("name", "").lower(), ability.get("buttonname", "").lower()
    friendly = ability.get("friendlyname", "").lower()
    text = f"{name} {button} {friendly}"
    if friendly.startswith("cancel") or button.startswith("cancel"):
        return UNKNOWN
    if "burrow" in text:
        return BURROW
    if ability.get("remapid") == 3674 or name == "attack" or friendly.startswith("attack"):
        return CLASSES.index("ATTACK")  # 3674 is the generic Attack, which includes attack-move (Scan Move).
    if name in ("move", "stop", "smart") or "rally" in text:
        return CLASSES.index("MOVE")
    if "harvest" in text:
        return CLASSES.index("HARVEST")
    if friendly.startswith("morph") or name.startswith(("morph", "upgradeto")) or "siege" in text:
        return CLASSES.index("MORPH")
    if any(k in text for k in ("load", "transport", "lift", "land")):
        return CLASSES.index("TRANSPORT")
    if "train" in name or friendly.startswith("train") or "warpgatetrain" in name:
        return CLASSES.index("TRAIN")
    if "build" in name or friendly.startswith("build") or "addon" in name:
        return CLASSES.index("BUILD")
    if "research" in name or friendly.startswith("research"):
        return CLASSES.index("RESEARCH")
    return CLASSES.index("EFFECT")


def class_table(stableid_path):
    table = np.full(1 << 16, UNKNOWN, dtype=np.int8)
    for ability in json.loads(Path(stableid_path).read_text(encoding="utf-8"))["Abilities"]:
        if 0 < ability.get("id", 0) < len(table):
            table[ability["id"]] = coarse_class(ability)
    table[0] = NO_OP
    return table


def decision_events(cls, target_id, target_pos, alive):
    """(T, N) classes -> (T, N) bool: a unit newly given a labelled order at frame t.
    Counts a change of class, or a ground MOVE/ATTACK target moved by more than RETARGET_DISTANCE.
    Same-class changes otherwise (worker gather<->return, attack re-acquiring a unit) are automatic, not decisions.
    Units not alive on the previous frame (just spawned: rally orders) never count."""
    events = np.zeros(cls.shape, dtype=bool)
    prev, cur = cls[:-1], cls[1:]
    labelled = cur >= 0
    moved = np.linalg.norm(target_pos[1:] - target_pos[:-1], axis=-1) > RETARGET_DISTANCE
    ground_retarget = (prev == cur) & np.isin(cur, [0, 1]) & (target_id[1:] == NO_TARGET) & moved
    events[1:] = labelled & alive[1:] & alive[:-1] & ((cur != prev) | ground_retarget)
    return events


def scenario_sequences(row, table):
    T, N = row["n_timesteps"], row["n_units"]
    owner = np.asarray(row["unit_owner"])
    alive = np.asarray(row["is_alive"], dtype=bool).reshape(T, N)
    ability = np.minimum(np.asarray(row["ability_id"], dtype=np.int64), len(table) - 1).reshape(T, N)
    cls = table[ability]
    target_id = np.asarray(row["target_id"], dtype=np.int64).reshape(T, N)
    target_pos = np.asarray(row["target_pos"], dtype=np.float32).reshape(T, N, 2)
    xy = np.asarray(row["coordinate"], dtype=np.float32).reshape(T, N, 3)[..., :2]
    health = np.asarray(row["health"], dtype=np.float32).reshape(T, N)
    health_max = np.maximum(np.asarray(row["health_max"], dtype=np.float32).reshape(T, N), 1.0)
    economy = {k: np.asarray(row[k], dtype=np.float32).reshape(T, 2) for k in ("minerals", "vespene", "food_used", "food_cap")}
    events = decision_events(cls, target_id, target_pos, alive)
    steps = (T - 1) // FRAMES_PER_STEP
    scale = float(max(row["map_H"], row["map_W"], 1))
    out = []
    for player in (1, 2):
        own, enemy = owner == player, owner == 3 - player
        x = np.zeros((steps, 9 + len(CLASSES) + 1), dtype=np.float32)
        y = np.zeros((steps, len(CLASSES)), dtype=np.float32)
        for s in range(steps):
            frames = slice(1 + s * FRAMES_PER_STEP, 1 + (s + 1) * FRAMES_PER_STEP)
            t = frames.stop - 1
            fired = events[frames][:, own] & True
            for c in np.unique(cls[frames][:, own][fired]):
                y[s, c] = 1.0
            mine, theirs = own & alive[t], enemy & alive[t]
            centroid = lambda m: xy[t, m].mean(0) if m.any() else np.zeros(2, np.float32)
            busy = np.bincount(cls[t, mine][cls[t, mine] >= 0], minlength=len(CLASSES))
            x[s] = np.concatenate([
                np.log1p([economy[k][t, player - 1] for k in ("minerals", "vespene", "food_used", "food_cap")]),
                np.log1p([mine.sum(), theirs.sum()]),
                [(health[t, mine] / health_max[t, mine]).mean() if mine.any() else 0.0,
                 np.linalg.norm(centroid(mine) - centroid(theirs)) / scale if mine.any() and theirs.any() else 1.0,
                 (s + 1) / steps],
                np.log1p(busy), [np.log1p(((cls[t, mine] < 0)).sum())]])
        out.append((player, x, y))
    return out


def batch_rows(batch):
    """Rows as dicts of numpy slices; to_pylist on these list columns is about 30x slower."""
    cols = {}
    for name in COLUMNS:
        col = batch.column(name)
        if hasattr(col, "offsets"):
            cols[name] = (col.offsets.to_numpy(), col.values.to_numpy(zero_copy_only=False))
        else:
            cols[name] = col.to_pylist()
    for i in range(batch.num_rows):
        yield {name: (v[1][v[0][i]:v[0][i + 1]] if isinstance(v, tuple) else v[i]) for name, v in cols.items()}


def self_check(table):
    # Two units, 4 frames: unit 0 is a worker cycling gather(HARVEST)->return(HARVEST) then ordered to MOVE;
    # unit 1 spawns at frame 2 with a rally MOVE and is then retargeted on the ground by 10 cells.
    H, M = CLASSES.index("HARVEST"), CLASSES.index("MOVE")
    cls = np.array([[H, NO_OP], [H, NO_OP], [M, M], [M, M]])
    alive = np.array([[1, 0], [1, 0], [1, 1], [1, 1]], dtype=bool)
    target_id = np.full(cls.shape, NO_TARGET)
    target_pos = np.zeros(cls.shape + (2,), np.float32)
    target_pos[1, 0] = 50.0  # gather -> return changes target but not class: automatic.
    target_pos[3, 1] = 10.0
    ev = decision_events(cls, target_id, target_pos, alive)
    assert ev.tolist() == [[False, False], [False, False], [True, False], [False, True]], ev
    assert CLASSES[table[16]] == "MOVE" and CLASSES[table[23]] == "ATTACK" and CLASSES[table[19]] == "ATTACK"
    assert CLASSES[table[295]] == "HARVEST" and CLASSES[table[296]] == "HARVEST" and CLASSES[table[560]] == "TRAIN"
    assert CLASSES[table[319]] == "BUILD" and CLASSES[table[422]] == "BUILD" and CLASSES[table[653]] == "RESEARCH"
    assert CLASSES[table[388]] == "MORPH" and CLASSES[table[407]] == "TRANSPORT" and CLASSES[table[520]] == "TRANSPORT"
    assert CLASSES[table[386]] == "EFFECT" and table[1374] == BURROW and table[451] == UNKNOWN and table[0] == NO_OP
    print("self-check passed")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("shards", nargs="+", type=Path)
    parser.add_argument("--stableid", type=Path, required=True)
    parser.add_argument("--limit", type=int, default=20000, help="Scenarios to use")
    parser.add_argument("--out", type=Path, required=True, help=".npz output")
    args = parser.parse_args()
    table = class_table(args.stableid)
    self_check(table)
    xs, ys, meta, used = [], [], [], 0
    for shard in args.shards:
        for batch in pq.ParquetFile(shard).iter_batches(batch_size=64, columns=COLUMNS):
            for row in batch_rows(batch):
                if used >= args.limit:
                    break
                used += 1
                for player, x, y in scenario_sequences(row, table):
                    xs.append(x), ys.append(y), meta.append((row["replay_hash"], row["map_name"], row["segment_idx"], player))
        print(f"{shard.name}: {used} scenarios")
        if used >= args.limit:
            break
    x, y = np.stack(xs), np.stack(ys)
    np.savez_compressed(args.out, x=x, y=y, replay=np.array([m[0] for m in meta]), map=np.array([m[1] for m in meta]),
                        segment=np.array([m[2] for m in meta]), player=np.array([m[3] for m in meta]), classes=np.array(CLASSES))
    rate = y.reshape(-1, len(CLASSES)).mean(0)
    print(f"Saved {args.out}: {len(x)} sequences x {x.shape[1]} steps x {x.shape[2]} features from {used} scenarios"
          f" ({len(set(m[0] for m in meta))} replays)")
    print("Share of steps with each class:", {c: round(float(r), 3) for c, r in zip(CLASSES, rate)})
    print(f"Steps with no decision: {float((y.sum(-1) == 0).mean()):.3f}")


if __name__ == "__main__":
    main()
