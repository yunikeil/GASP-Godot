"""Run with the UE 5.7 PythonScript commandlet to refresh the ground scuff cues."""
import json
from pathlib import Path
import unreal as ue

base = "/Game/Characters/UEFN_Mannequin/Animations"
reg = ue.AssetRegistryHelpers.get_asset_registry()
reg.scan_paths_synchronous([base], True)
sides = {"BP_AnimNotify_FoleyEvent_Scuff_L_C": 0, "BP_AnimNotify_FoleyEvent_Scuff_R_C": 1}
cues = {}
for asset in reg.get_assets_by_path(base, recursive=True):
    name = str(asset.asset_name)
    if not name.startswith(("M_Neutral_Stand_", "M_Neutral_Walk_", "M_Neutral_Run_",
                            "M_Neutral_Sprint_", "M_Neutral_Crouch_", "M_Neutral_Transition_")):
        continue
    if str(asset.asset_class_path.asset_name) != "AnimSequence":
        continue
    for event in ue.AnimationLibrary.get_animation_notify_events(asset.get_asset()):
        obj = event.get_editor_property("notify")
        kind = obj.get_class().get_name() if obj else ""
        if kind in sides:
            time = ue.AnimationLibrary.get_anim_notify_event_trigger_time(event)
            cues.setdefault(name[10:], []).append([round(time, 6), sides[kind]])
if not cues:
    raise RuntimeError("Missing GASP Foley events")
out = Path(__file__).resolve().parents[2] / "assets/audio/gasp_scuffs.json"
lines = [f"  {json.dumps(key)}: {json.dumps(sorted(cues[key]))}" for key in sorted(cues)]
out.write_bytes(("{\n" + ",\n".join(lines) + "\n}\n").encode("utf-8"))
