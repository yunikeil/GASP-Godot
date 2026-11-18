"""Convert the user-supplied NPC level and Smart Bench notify ranges to Godot units."""
import json
import re
from pathlib import Path

src = Path(".godot/gasp_audit")
rows = json.loads((src/"NPCLevel.json").read_text())
scene = {"agents": [], "benches": [], "entries": {}}
for actor in rows:
    x, y, z = actor["p"]
    if actor["kind"].startswith("SandboxCharacter_"):
        group = "agents"
    elif actor["kind"] == "BP_SmartBench_C":
        group = "benches"
    else:
        continue
    scene[group].append([y/100, -(x+800)/100, -actor["r"][1]])
for file in sorted(src.glob("M_interaction_bench_into_*_Montage.t3d")):
    windows = []
    for line in file.read_text(encoding="utf-8-sig").splitlines():
        if line.strip().startswith("Notifies("):
            values = re.findall(r'(?:LinkValue|Duration)=([0-9.]+)', line)
            windows.append(round(float(values[-1])*30, 2))
    warp, searchable, complete = windows
    name = file.stem.removeprefix("M_interaction_").removesuffix("_Montage")
    key = "M_interaction_" + name
    # Candidate positions in the bench slot's local frame.
    import numpy as np
    raw = np.fromfile(Path(".godot/interactions/samples")/(key+".bin"), "<f4").reshape(-1,88,7)
    scene["entries"][name] = dict(warp=warp, complete=complete,
        path=(-raw[:int(searchable)+1,0,:3:2]).astype(float).round(4).tolist())
assert len(scene["entries"]) == 10 and len(scene["agents"]) == 5 and len(scene["benches"]) == 3
Path("scenes/demos/npc_level.json").write_text(json.dumps(scene,ensure_ascii=False))
