"""Run with UE 5.7 PythonScript commandlet against a private GASP project copy.
Only derived joint locations and foot contacts enter the local offline bake.
"""
import json
import os
import re
from pathlib import Path
import unreal as ue

LIB = ue.AnimationLibrary
BASE = "/Game/Characters/UEFN_Mannequin/Animations"
OUT = Path(os.environ["GASP_CACHE"])
OUT.mkdir(exist_ok=True, parents=True)
# Include both support sides. Avoid strafe/aim takes in the forward search.
WANTED = re.compile(
    r"(Walk|Run|Sprint|Crouch)_(Loop_(F|B|RR|RL)|((Start|Stop)_F|Pivot_F_B|Turn_[LR]_(045|090|135|180))_[LR]foot)"
    r"|Transition_.*|Slide_.*|Jump_F_(Start|Land)_(Stand|Sprint)(_Light)?_[LR]foot"
    r"|Stand_(Idle_Loop|Turn_(045|090|135|180)_L)|Crouch_Idle_(Loop|Turn_(045|090)_L)"
)
reg = ue.AssetRegistryHelpers.get_asset_registry()
reg.scan_paths_synchronous([BASE], True)
count = 0
for asset in reg.get_assets_by_path(BASE, recursive=True):
    name = str(asset.asset_name)
    if not name.startswith("M_Neutral_") or not WANTED.fullmatch(name[10:]):
        continue
    if str(asset.asset_class_path.asset_name) != "AnimSequence":
        continue
    clip = asset.get_asset()
    tracks = set(map(str, LIB.get_animation_track_names(clip)))
    parents = {}
    def chain(parent, *children):
        for child in children:
            if child in tracks:
                parents[child] = parent
                parent = child
        return parent

    neck = chain(None, "root", "pelvis", "spine_01", "spine_02", "spine_03", "spine_04", "spine_05")
    chain(neck, "neck_01", "neck_02", "head")
    for side in ("_l", "_r"):
        chain("pelvis", *(b + side for b in ("thigh", "calf", "foot", "ball")))
        chain(neck, *(b + side for b in ("clavicle", "upperarm", "lowerarm", "hand", "middle_01")))
    bones = list(parents)
    if not count:
        (OUT / "bones.txt").write_text(str(sorted(tracks)) + "\n" + str(parents))
    assert {"root", "pelvis", "ball_l", "ball_r", "hand_r", "hand_l"} <= tracks
    frames = LIB.get_num_frames(clip)
    assert abs(frames / clip.get_play_length() - 30.) < .01
    rows = []
    for frame in range(frames + 1):
        poses = LIB.get_bone_poses_for_frame(clip, bones, frame, False)
        world, row = {}, []
        for bone, pose in zip(bones, poses):
            parent = parents[bone]
            world[bone] = pose * world[parent] if parent else pose
            v = world[bone].translation
            row.append([round(x * .01, 6) for x in (v.y, v.z, -v.x)])
        rows.append(row)
    events = [list(map(list, LIB.get_float_keys(clip, "contact_" + side))) for side in "lr"]
    (OUT / (name[10:] + ".json")).write_text(json.dumps(dict(bones=bones, positions=rows, contacts=events)))
    count += 1
ue.log("Neutral samples saved: " + str(count))
