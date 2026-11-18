"""Export a local inventory and reference data from a disposable UE 5.7 project."""
import json
from pathlib import Path
import re
import unreal as ue

OUT = Path(__file__).resolve().parents[2] / ".godot/gasp_audit"
OUT.mkdir(exist_ok=True, parents=True)


def dump(obj, name):
    task = ue.AssetExportTask()
    task.object = obj
    task.filename = str(OUT / (re.sub(r"[^a-zA-Z0-9_]+", "_", name) + ".t3d"))
    task.automated = True
    task.prompt = False
    task.replace_identical = True
    task.exporter = ue.ObjectExporterT3D()
    return ue.Exporter.run_asset_export_task(task)


def export():
    registry = ue.AssetRegistryHelpers.get_asset_registry()
    registry.wait_for_completion()
    assets = sorted((str(a.package_name), str(a.asset_class_path.asset_name))
                    for a in registry.get_assets_by_path("/Game", recursive=True)
                    if str(a.package_name).split("/")[2] in {"Audio","Blueprints","Characters","Input","Levels","MetaHumans","Misc","Widgets"}
                    and (str(a.asset_class_path.asset_name)!="World" or str(a.package_name).split("/")[-1] in ("DefaultLevel","NPCLevel"))
                    and not str(a.package_name).endswith("/TargetDummy"))
    (OUT / "inventory.json").write_text(json.dumps(assets, indent=1))
    blueprints = []
    errors = []
    for path, kind in sorted(assets, key=lambda a: "CameraRig" not in a[0]):
        name = path.split("/")[-1]
        if (kind=="AnimMontage" and "bench" in name.lower()) or kind in ["InputMappingContext", "InputAction", "PoseSearchSchema", "ChooserTable", "CurveFloat",
                    "StateTree", "SmartObjectDefinition"] or name.startswith(("CameraRig", "CameraAsset_")):
            try:
                if not dump(ue.load_asset(path), name):
                    errors.append(path)
            except Exception:
                errors.append(path)
        if kind in ["Blueprint", "AnimBlueprint"] and path.startswith(("/Game/Blueprints/", "/Game/Levels/")):
            try:
                bp = ue.load_asset(path)
                blueprints.append(bp)
                dump(ue.get_default_object(bp.generated_class()), "default_" + name)
            except Exception:
                errors.append(path)
    names = {bp.get_name() for bp in blueprints if bp}
    for graph in ue.ObjectIterator(ue.EdGraph):
        path = graph.get_path_name()
        name = path.split(":")[0].split(".")[-1]
        if name in names:
            dump(graph, (name + "_" + path.split(":")[-1])[:165])
    (OUT / "failed.json").write_text(json.dumps(errors))
    for level in ("DefaultLevel", "NPCLevel"):
        export_level(level)


def vec(v):
    return [round(x,4) for x in (v.x,v.y,v.z)]

def angles(r):
    return [round(x,4) for x in (r.pitch,r.yaw,r.roll)]

def export_level(level):
    levels = ue.get_editor_subsystem(ue.LevelEditorSubsystem)
    levels.load_level("/Game/Levels/" + level)
    result = []
    for a in ue.get_editor_subsystem(ue.EditorActorSubsystem).get_all_level_actors():
        if a.get_class().get_name()=="TargetDummy_C":
            continue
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
    (OUT / (level + ".json")).write_text(json.dumps(result),encoding="utf8")


export()
