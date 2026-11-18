"""Bake UE CMC chooser rows, branch windows and notify times for the native bank."""
import json
import re
from pathlib import Path

import numpy as np
from native_features import ARCHIVE, rotate, product

bones, parents = json.loads(Path(".godot/traversal/bones.json").read_text())
attach = bones.index("attach")
assert parents[attach] == 0
bp = Path(".godot/traversal_bp")
output = Path("mechanics/character/full_body/traversal_cmc.json")
FPS = 30
VELOCITY_FPS = 60
# Feature channels in PSS_Traversal_Chooser, after component stripping.
# Unreal's distance and velocity channels use centimetres. The heading is unitless.
channels = ((2, .5, 100), (2, 1., 100), (3, 15., 100), (3, 15., 1),
            (3, 1., 100), (3, 1., 100), (1, .3, 100), (1, .3, 100))


def src(name):
    raw = (bp / (name + ".t3d")).read_bytes()
    return raw.decode("utf-16" if raw.startswith((b"\xff\xfe", b"\xfe\xff")) else "utf-8-sig")


def pose_features(samples, first, last):
    root = samples[:, 0, :3]
    root_rotation = samples[:, 0, 3:]
    forward = rotate(root_rotation, [0., -1., 0.])
    yaw = np.unwrap(np.arctan2(forward[:, 0], forward[:, 2]))

    def relative(vector):
        x, y, z = vector.T
        c, s = np.cos(yaw), np.sin(yaw)
        return np.stack((-c*x+s*z, y, -s*x-c*z), axis=1)

    fk = {0: (root, root_rotation)}

    def world(index):
        if index not in fk:
            p, q = world(parents[index])
            fk[index] = (p + rotate(q, samples[:, index, :3]), product(q, samples[:, index, 3:]))
        return fk[index]

    def sample(data, offset):
        time = np.clip(np.arange(len(data)) + offset, 0, len(data)-1)
        before = time.astype(int)
        after = np.minimum(before+1, len(data)-1)
        return data[before] + (data[after]-data[before]) * (time-before)[:, None]

    def derivative(data):
        half = FPS / VELOCITY_FPS
        result = (data-sample(data, -half))*VELOCITY_FPS
        result[0] = (sample(data, half)[0]-data[0])*VELOCITY_FPS
        return result

    left = relative(world(bones.index("foot_l"))[0]-root)
    right = relative(world(bones.index("foot_r"))[0]-root)
    attach_position, attach_orientation = world(attach)
    horizontal = [0, 2]
    # The attach's imported X axis and MakeRotFromZ(FrontLedgeNormal)'s
    # X axis both run along the lip when the character faces it squarely.
    heading = relative(rotate(attach_orientation, [1., 0., 0.]))
    rows = np.column_stack((relative(sample(root, -.4*FPS)-root)[:, horizontal],
                            relative(derivative(root))[:, horizontal],
                            relative(attach_position-root), heading,
                            left-right, derivative(left-right),
                            derivative(left)[:, 1], derivative(right)[:, 1]))
    return rows[first:last+1]


def normalize_database(rows):
    # UE computes the mean distance to each channel's centroid over the
    # entire database, including poses filtered out by the live chooser.
    index = np.concatenate([r["poses"] for r in rows])
    total_weight = sum(width*weight for width, weight, _ in channels)
    start = 0
    weights = []
    for width, weight, units in channels:
        values = index[:, start:start+width]
        deviation = np.linalg.norm(values-values.mean(axis=0), axis=1).mean()*units
        scale = units / (deviation if deviation > .1 else 1.)
        weights.extend([weight/total_weight*scale**2]*width)
        start += width
    for row in rows:
        row["poses"] = row["poses"].round(6).tolist()
    return {"weights": np.round(weights, 8).tolist(), "rows": rows}


def montage(name):
    text = src("AM_M_Neutral_Traversal_" + name)
    key = re.search(r'AnimReference=.*?\.M_Neutral_Traversal_(\w+)', text)[1]
    result = {"key": key}
    names = dict(re.findall(r'Begin Object Name="(AnimNotifyState_MotionWarping_\d+)".*?WarpTargetName="(.*?)"', text, re.S))
    curves = json.loads(next(ARCHIVE.rglob(f"M_Neutral_Traversal_{key}.json")).read_text())["curves"]
    back_distance = 0.
    for line in text.splitlines():
        if not line.strip().startswith("Notifies("):
            continue
        label = re.search(r'NotifyName="([^"]+)', line)[1]
        if label not in ("PoseSearchBranchIn", "MotionWarping", "BP_NotifyState_TraversalBlendOut_C"):
            continue
        duration, end = map(float, re.findall(r'(?:LinkValue|Duration)=([0-9.]+)', line)[:2])
        window = [round((end-duration)*30, 3), round(end*30, 3)]
        if label == "MotionWarping":
            target = names[re.search(r"AnimNotifyState_MotionWarping_\d+", line)[0]]
            result[target] = window
            if target == "BackLedge":
                back_distance = np.interp(end, *curves["distance_from_ledge"])
            if target == "BackFloor":
                distance = np.interp(end, *curves["distance_from_ledge"])
                result["step"] = round(abs(distance-back_distance)*.01, 4)
        elif label == "PoseSearchBranchIn":
            result["branch"] = window
        else:
            result["release"] = window[0]
    result["exit"] = round((float(re.search(r'SequenceLength=([\d.]+)', text)[1])-(0 if "BlendOutTriggerTime=0.000000" in text else .25))*30, 3)
    result["needs_input"] = "BlendOutCondition=NewEnumerator1" in text
    assert result["branch"][1] < result["FrontLedge"][1] < result["release"] <= result["exit"], name
    # The warp point is the attach bone at the end of the front warp.
    path = Path(".godot/traversal/samples") / f"M_Neutral_Traversal_{key}.bin"
    samples = np.fromfile(path, "<f4").reshape((-1, len(bones), 7))
    root = samples[:, 0, :3]
    target = root + rotate(samples[:, 0, 3:], samples[:, attach, :3])
    anchor = target[round(result["FrontLedge"][1])]
    result["anchor"] = anchor.astype(float).round(4).tolist()
    first = int(np.ceil(result["branch"][0]))
    last = int(result["branch"][1])
    result["first_pose"] = first
    result["poses"] = pose_features(samples, first, last)
    return result


def chooser():
    rows = []
    for line in src("CHT_TraversalMontages_CMC").splitlines():
        name = re.search(r'\.AM_M_Neutral_Traversal_(\w+)', line)
        if line.strip().startswith("ResultsStructs") and name:
            rows.append(montage(name[1]))
        if not rows or "RowValues=" not in line or "ColumnsStructs" not in line:
            continue
        label = re.findall(r'DisplayName="(\w+)"', line)
        if not label or label[-1] not in ("ObstacleDepth", "ObstacleHeight", "Speed", "MovementMode"):
            continue
        cells = re.findall(r'\(([^()]*)\)', line.split("RowValues=")[1].split(",bDisabled")[0])
        assert len(rows) == len(cells), (len(rows), len(cells), label)
        for row, cell in zip(rows, cells):
            fields = dict(re.findall(r'(\w+)=([\d.]+)', cell))
            if label[-1] == "MovementMode":
                row["air"] = fields["Value"] != "1"
            else:
                row[label[-1]] = [float(fields.get("Min", 0))/100, float(fields.get("Max", 100000))/100]
        if label[-1] == "MovementMode":
            yield rows
            rows = []


assert "MinLedgeWidth=60.000000" in src("default_LevelBlock_Traversable")
assert "HeavyLandSpeedThreshold=700.000000" in src("default_SandboxCharacter_CMC_ABP")
rows = dict(zip(("Hurdle", "Mantle", "Vault"), chooser(), strict=True))
assert sum(map(len, rows.values())) == 34
data = {kind: normalize_database(group) for kind, group in rows.items()}
with output.open("w", encoding="utf-8", newline="\n") as dest:
    dest.write("{\n" + ",\n".join(
        f'  "{kind}": {{\n    "weights": {json.dumps(group["weights"])},\n    "rows": [\n'
        + ",\n".join("      " + json.dumps(row) for row in group["rows"]) + "\n    ]\n  }"
        for kind, group in data.items()) + "\n}\n")
