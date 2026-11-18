"""Run with UE 5.7 Python on a scratch copy of the user's Game Animation Sample."""
import json
from pathlib import Path
import unreal as ue

def vec(v):
    return [round(x,4) for x in (v.x,v.y,v.z)]

def angles(r):
    return [round(x,4) for x in (r.pitch,r.yaw,r.roll)]

def export():
    levels = ue.get_editor_subsystem(ue.LevelEditorSubsystem)
    levels.load_level("/Game/Levels/DefaultLevel")
    result = []
    for a in ue.get_editor_subsystem(ue.EditorActorSubsystem).get_all_level_actors():
        row = dict(name=a.get_actor_label(),kind=a.get_class().get_name(),
                   p=vec(a.get_actor_location()),r=angles(a.get_actor_rotation()),s=vec(a.get_actor_scale3d()),parts=[])
        for m in a.get_components_by_class(ue.StaticMeshComponent):
            asset = m.get_editor_property('static_mesh')
            if not asset:
                continue
            t = m.get_world_transform()
            bb = asset.get_bounds()
            part = dict(mesh=asset.get_name(),p=vec(t.translation),r=angles(t.rotation.rotator()),
                        s=vec(t.scale3d),center=vec(bb.origin),ext=vec(bb.box_extent),
                        collision=str(m.get_collision_enabled()),materials=[x.get_name() if x else '' for x in m.get_materials()])
            row["parts"].append(part)
        for key in ["Color","BlockColor","Size","Dimensions","Height","Style","Destination","BlockType","LevelStyle","Text","GridSize","DestinationActor","TeleporterDestination"]:
            try:
                row[key] = str(a.get_editor_property(key))
            except Exception:
                pass
        result.append(row)
    Path(__file__).with_name("layout.json").write_text(json.dumps(result),encoding="utf8")

export()
