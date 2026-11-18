"""Capture the Mover pawn for run, walk and sprint in a disposable UE 5.7 project at 60 Hz."""
import unreal as ue
import math
import csv
from pathlib import Path
import traceback

out = Path(__file__).resolve().parents[2] / ".godot/gasp_audit"
levels = ue.get_editor_subsystem(ue.LevelEditorSubsystem)
editor = ue.get_editor_subsystem(ue.UnrealEditorSubsystem)
levels.load_level("/Game/Levels/DefaultLevel")
stream = (out / "mover.csv").open("w", newline="")
writer = csv.writer(stream)
frame = 0


def stop():
    ue.unregister_slate_post_tick_callback(handle)
    stream.close()
    levels.editor_request_end_play()
    ue.EditorPythonScripting.set_keep_python_script_alive(False)


def tick(dt):
    global frame
    try:
        world = editor.get_game_world()
        if not world:
            return
        actor = ue.GameplayStatics.get_player_character(world, 0)
        if not actor:
            return
        if frame==60:
            ue.SystemLibrary.execute_console_command(world, "Input.+key N")
        if frame==62:
            ue.SystemLibrary.execute_console_command(world, "Input.-key N")
        anim = actor.mesh.get_anim_instance()
        seq = anim.get_editor_property("CurrentSelectedAnim")
        if not seq:
            return
        frame += 1
        if frame < 130:
            return
        n = frame - 130
        if n>610:
            stop()
            return
        if n==0:
            actor.set_actor_location_and_rotation(ue.Vector(-3600, 0, 89), ue.Rotator(yaw=0), False, True)
            actor.get_controller().set_control_rotation(ue.Rotator(yaw=0))
        if n in [30,200,370]:
            ue.SystemLibrary.execute_console_command(world, "Input.+key W")
        if n in [140,310,540]:
            ue.SystemLibrary.execute_console_command(world, "Input.-key W")
        if n in [170,178,340,348]:
            ue.SystemLibrary.execute_console_command(world, "Input."+("+" if n%170==0 else "-")+"key LeftControl")
        if n==350:
            ue.SystemLibrary.execute_console_command(world,"Input.+key LeftShift")
        if n==550:
            ue.SystemLibrary.execute_console_command(world,"Input.-key LeftShift")
        vel = actor.get_velocity()
        i = actor.get_class().get_name()
        writer.writerow([i,n,round(vel.x,3),round(vel.y,3),round(actor.get_actor_rotation().yaw,2),
                         actor.get_actor_location().x, seq.get_name(), actor.get_actor_location().z])
    except Exception:
        (out / "mover-error.txt").write_text(traceback.format_exc())
        stop()


handle = ue.register_slate_post_tick_callback(tick)
ue.EditorPythonScripting.set_keep_python_script_alive(True)
levels.editor_request_begin_play()
