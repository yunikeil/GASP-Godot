"""Capture the CMC route in a scratch GASP 5.7 project or convert a CSV offline.

UnrealEditor-Cmd -ExecutePythonScript=... -RenderOffscreen -NoMouse
-UseFixedTimeStep -FPS=60 -EnablePlugins=PythonScriptPlugin -unattended
The map gets an unsaved flat floor. Run on a disposable project copy.
Set GASP_TURN_REFERENCE=1 for the 816-frame, 15-joint camera/keyboard route.
Set GASP_ORBIT_REFERENCE=1 for the held-forward sprint and camera flicks.
Convert that capture with python dev/tools/gasp_reference.py --orbit orbit_reference.csv dev/tests/fixtures/orbit_57.txt
Set GASP_EXTENDED_JOINTS=1 for the same joints on the default CMC route.
Optionally set GASP_POSE_SKELETON to the absolute path of native/bones.json
to also save one world-space transform per joint for the Godot comparison.
Standalone Python for the default reference takes trace.csv and output.txt.
"""
from array import array
import csv
import json
from math import cos, degrees, radians, sin
import os
from pathlib import Path
import re
import sys
import traceback


def convert(source, dest):
    with open(source, encoding="utf8") as stream:
        samples = {int(row[0]): row for row in csv.reader(stream)
                   if len(row) in (33, 66) and row[0].isdigit()}
    if not samples.keys() >= set(range(145, 1152)):
        raise ValueError("Expected the complete default CMC route, frames 145 to 1151")
    lines = []
    for frame in range(146, 1152):
        row = samples[frame]
        if abs(float(row[1])-float(samples[frame-1][1])-1/60) > 0.00001:
            raise ValueError(f"Unexpected time step at {frame}")
        if not row[15].startswith("M_Neutral_"):
            raise ValueError(f"Uninitialized animation at {frame}")
        x, y, z, vx, vy, vz, yaw = map(float, row[2:9])
        # Floor at 4900 cm. Remove capsule half-height and CMC floor gap.
        standing = 4962.15 if frame >= 896 else 4988.15
        values = [y / 100, (z-standing) / 100, -x / 100,
                  vy / 100, vz / 100, -vx / 100, -yaw]
        result = [str(round(v, 6)) for v in values]
        for j in range(21, 33, 3):
            x, y, z = map(float, row[j:j+3])
            result.extend(f"{v:.5f}" for v in (y / 100, (z-4900) / 100, -x / 100))
        lines.append(",".join(result))
    Path(dest).write_bytes(("\n".join(lines)+"\n").encode())


def turn_heading(i):
    """Heading in radians for the 60 Hz turn_support_check.gd route."""
    heading = radians((min(max(i-89, 0), 88)*145 - min(max(i-177, 0), 72)*215)/60)
    if 283 <= i < 439:
        turn, phase = divmod(i-283, 39)
        if phase < 23:
            heading += radians(45 if turn % 2 == 0 else -45)
    elif 439 <= i < 583:
        heading += radians(90 if (i-439)//36 % 2 == 0 else -90)
    elif i >= 583:
        heading += 2.48 + radians(155*max(i-647, 0)/60)
    return heading


def orbit_heading(i):
    """Held forward, including a nonuniform mouse swipe and a sustained pan."""
    yaw = 0.
    for start, degrees, ticks in ((100, 180, 1), (230, -180, 15), (360, 180, 17),
                                  (490, -90, 6), (615, 180, 60), (745, -360, 43)):
        t = min(max((i - start + 1) / ticks, 0.), 1.)
        if start == 360:
            t = t * t * (3 - 2 * t)
        yaw += degrees * t
    return radians(yaw)


def convert_orbit(source, dest):
    with open(source, encoding="utf8") as stream:
        rows = list(csv.reader(stream))
    if len(rows) != 1045:
        raise ValueError("Incomplete orbit capture")
    lines = []
    for i, row in enumerate(rows[145:]):
        if int(row[0]) != i + 146 or abs(float(row[1]) - float(rows[i+144][1]) - 1/60) > .00001:
            raise ValueError(f"Unexpected time step at {i}")
        if not row[15].startswith("M_Neutral_") or float(row[12]) != 700.:
            raise ValueError(f"Expected CMC sprint at {i}")
        x, y, _, vx, vy, _, yaw = map(float, row[2:9])
        turn = 180 if "_180_" in row[15] else 90 if "_090_" in row[15] else 0
        # Input yaw, measured horizontal position and velocity, capsule yaw, turn family.
        values = [degrees(orbit_heading(i)), y / 100, -x / 100, vy / 100, -vx / 100, -yaw, turn]
        lines.append(",".join(str(round(v, 6)) for v in values))
    Path(dest).write_bytes(("\n".join(lines)+"\n").encode())


def capture(ue):
    editor = ue.get_editor_subsystem(ue.UnrealEditorSubsystem)
    levels = ue.get_editor_subsystem(ue.LevelEditorSubsystem)
    scripting = ue.EditorPythonScripting
    output = Path(ue.Paths.convert_relative_path_to_full(ue.Paths.project_saved_dir()))
    orbit = os.environ.get("GASP_ORBIT_REFERENCE") == "1"
    turns = orbit or os.environ.get("GASP_TURN_REFERENCE") == "1"
    output_name = "turns_reference.csv" if turns else "cmc_reference.csv"
    if orbit:
        output_name = "orbit_reference.csv"
    bones = ("ball_l", "ball_r", "pelvis", "head")
    if turns or os.environ.get("GASP_EXTENDED_JOINTS") == "1":
        bones += ("thigh_l", "thigh_r", "calf_l", "calf_r", "foot_l", "foot_r",
                  "ik_foot_l", "ik_foot_r", "clavicle_l", "clavicle_r", "root")
    rig_path = os.environ.get("GASP_POSE_SKELETON")
    replay = None
    if rig_path:
        rig = json.loads(Path(rig_path).read_text(encoding="utf-8-sig"))[0]
        if not rig or rig[0] != "root" or len(set(rig)) != len(rig):
            raise ValueError("Invalid UEFN bone order in GASP_POSE_SKELETON")
        if array("f").itemsize != 4 or sys.byteorder != "little":
            raise ValueError("Pose capture requires little-endian 32-bit floats")
        path = output / ("orbit.pose" if orbit else "turn.pose" if turns else "cmc.pose")
        path.with_suffix(".pose.json").write_text(json.dumps(rig), encoding="utf8")
        replay = path.open("wb")
    stream = (output / output_name).open("w", encoding="utf8", newline="")
    writer = csv.writer(stream)
    frames = 0
    ticks = 0

    def stop():
        ue.unregister_slate_post_tick_callback(handle)
        stream.close()
        if replay:
            replay.close()
        levels.editor_request_end_play()
        scripting.set_keep_python_script_alive(False)

    def tick(_delta):
        nonlocal ticks, frames
        try:
            ticks += 1
            if ticks > 9000:
                raise TimeoutError("PIE did not initialize Pose Search")
            world = editor.get_game_world()
            if not world:
                return
            pawn = ue.GameplayStatics.get_player_character(world, 0)
            if not pawn:
                return
            anim = pawn.mesh.get_anim_instance()
            if not frames and not anim.get_editor_property("CurrentSelectedAnim"):
                return
            frames += 1
            n = frames
            if n == 25:
                ue.SystemLibrary.execute_console_command(world, "t.MaxFPS 60")
            if n == 50:
                pawn.set_actor_location(ue.Vector(0, 0, 5000), False, True)
            if n in ((115,) if orbit else (115, 793) if turns else (115, 255, 620, 740)):
                state = pawn.get_editor_property("CharacterInputState")
                text = state.export_text()
                for key, value in (("WantsToSprint", n == (115 if turns else 255)),
                                   ("WantsToWalk", n == (793 if turns else 115)),
                                   ("WantsToStrafe", False)):
                    text = re.sub("("+key+"[^=]*=)(True|False)", lambda m: m[1]+str(value), text)
                state.import_text(text)
                pawn.set_editor_property("CharacterInputState", state)
            if orbit:
                if 145 <= n < 1045:
                    angle = orbit_heading(n-145)
                    pawn.get_controller().set_control_rotation(ue.Rotator(yaw=-degrees(angle)))
                    pawn.add_movement_input(ue.Vector(cos(angle), -sin(angle), 0), 1., True)
            elif turns:
                if 145 <= n < 889:
                    angle = turn_heading(n-145)
                    pawn.add_movement_input(ue.Vector(cos(angle), -sin(angle), 0), 1., True)
            else:
                if 145 <= n < 380 or 655 <= n < 755 or 946 <= n < 1085:
                    pawn.add_movement_input(ue.Vector(1, 0, 0), 1., True)
                if 380 <= n < 450:
                    pawn.add_movement_input(ue.Vector(0, -1, 0), 1., True)
                if 450 <= n < 565:
                    pawn.add_movement_input(ue.Vector(0, 1, 0), 1., True)
                if n == 790:
                    pawn.jump()
                if n == 895:
                    pawn.crouch()
            m = pawn.character_movement
            pos = pawn.get_actor_location()
            v = pawn.get_velocity()
            sample = [pos.x, pos.y, pos.z, v.x, v.y, v.z, pawn.get_actor_rotation().yaw,
                      m.max_acceleration, m.ground_friction, m.braking_deceleration_walking,
                      m.max_walk_speed, m.max_walk_speed_crouched, m.rotation_rate.yaw]
            row = [n, round(ue.GameplayStatics.get_time_seconds(world), 6)]
            row.extend(round(x, 3) for x in sample)
            for key in ("CurrentSelectedAnim", "CurrentSelectedDatabase", "OffsetRootBoneEnabled",
                        "FootPlacementMode", "OffsetRootTranslationRadius", "MMDatabaseLOD"):
                value = anim.get_editor_property(key)
                row.append(value.get_name() if isinstance(value, ue.Object) else str(value))
            for bone in bones:
                v = pawn.mesh.get_socket_location(bone)
                row.extend(round(x, 3) for x in (v.x, v.y, v.z))
            writer.writerow(row)
            if replay and n >= 146:
                values = array("f")
                for name in rig:
                    transform = pawn.mesh.get_socket_transform(name)
                    p = transform.translation
                    q = transform.rotation
                    values.extend((p.x, p.y, p.z, q.x, q.y, q.z, q.w))
                values.tofile(replay)
            if n == (1045 if orbit else 961 if turns else 1151):
                stop()
        except Exception:
            ue.log_error(traceback.format_exc())
            stop()

    floor = ue.get_editor_subsystem(ue.EditorActorSubsystem).spawn_actor_from_object(
        ue.load_asset("/Engine/BasicShapes/Cube"), ue.Vector(0, 0, 4850))
    floor.set_actor_scale3d(ue.Vector(200, 200, 1))
    handle = ue.register_slate_post_tick_callback(tick)
    scripting.set_keep_python_script_alive(True)
    levels.editor_request_begin_play()


if __name__ == "__main__":
    try:
        import unreal
    except ImportError:
        if sys.argv[1:2] == ["--orbit"]:
            convert_orbit(*sys.argv[2:])
        else:
            convert(*sys.argv[1:])
    else:
        capture(unreal)
