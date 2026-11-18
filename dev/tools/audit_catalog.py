"""Link every package from gasp_inventory.py to the evidence available in Godot."""
from pathlib import Path
import csv
import json

root = Path(__file__).resolve().parents[2]
inventory = json.loads((root / ".godot/gasp_audit/inventory.json").read_text())
clips = json.loads((root / "mechanics/character/full_body/library.json").read_text())
mapped = {
    "DefaultLevel":"scenes/demos/default_level.tscn",
    "NPCLevel":"scenes/demos/npc_level.tscn",
    "SandboxCharacter_CMC":"mechanics/character/full_body/motor.gd",
    "SandboxCharacter_Mover":"mechanics/character/full_body/mover.gd",
    "SandboxCharacter_CMC_ABP":"mechanics/character/full_body/controller.gd",
    "SandboxCharacter_Mover_ABP":"mechanics/character/full_body/controller.gd",
    "CR_Biped_FootPlacement":"mechanics/character/full_body/foot_rig.gd",
    "BP_SmartBench":"scenes/demos/npc_level.gd",
    "SKM_Manny_Simple":"integrations/gasp_visuals.gd",
    "SKM_Quinn_Simple":"integrations/gasp_visuals.gd",
    "SKM_UEFN_Mannequin":"mechanics/character/full_body/performer.scn",
}
def status(pkg, kind):
    name = pkg.split("/")[-1]
    if kind=="AnimSequence" and name in clips:
        bank, key = clips[name]
        return ("viewer only" if bank=="library" else "runtime bank", bank+".res",key)
    if kind=="SoundWave" and "sneaker_concrete_" in name:
        return ("sound bank","integrations/gasp_foley.gd",name)
    if name in mapped:
        return ("adaptation",mapped[name],"")
    if kind=="CameraRigAsset" and name.startswith(("CameraRig_Close_","CameraRig_Medium_","CameraRig_Far_")):
        return ("adaptation","integrations/gasp_camera.gd","")
    if kind=="InputAction" and name!="IA_TwinStick_AimDirection":
        return ("adaptation","scenes/demos/default_level.gd","")
    return ("reference","","")

with (root/"docs/inventory.csv").open("w",encoding="utf-8-sig",newline="") as stream:
    writer = csv.writer(stream,lineterminator="\n")
    writer.writerow(["package","class","evidence","target","key"])
    for pkg,kind in sorted(inventory):
        writer.writerow([pkg,kind,*status(pkg,kind)])

