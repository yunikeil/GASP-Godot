"""Export bench, skins, and foley sources from the local UE 5.7 sample."""
from pathlib import Path
import json
import unreal as ue

out = Path(__file__).resolve().parents[2] / ".godot/gasp_audit"
inventory = json.loads((out / "inventory.json").read_text())
ue.get_editor_subsystem(ue.LevelEditorSubsystem).load_level("/Game/Levels/NPCLevel")
with (out / "components.txt").open("w") as log:
    for actor in ue.get_editor_subsystem(ue.EditorActorSubsystem).get_all_level_actors():
        if "SandboxCharacter_CMC" in actor.get_class().get_name():
            for component in actor.get_components_by_class(ue.SceneComponent):
                print(component.get_name(), component.get_editor_property("relative_location"),
                      component.get_world_location(), component.get_attach_parent(), file=log)
            break
options = ue.FbxExportOption()
for prop in ("level_of_detail","export_morph_targets","collision"):
    options.set_editor_property(prop,False)
for path, kind in inventory:
    name = path.split("/")[-1]
    if name in ("bench","SKM_Manny_Simple","SKM_Quinn_Simple") and kind in ("StaticMesh","SkeletalMesh"):
        ext = ".fbx"
    elif kind == "SoundWave" and "sneaker_concrete_" in name:
        ext = ".wav"
    elif name == "CR_Biped_FootPlacement" and kind=="ControlRigBlueprint":
        ext = ".t3d"
    else:
        continue
    task = ue.AssetExportTask()
    task.object = ue.load_asset(path)
    task.filename = str(out / (name+ext))
    task.automated = True
    task.prompt = False
    task.replace_identical = True
    if ext == ".fbx":
        task.options = options
    if ext == ".t3d":
        task.exporter = ue.ObjectExporterT3D()
    if not ue.Exporter.run_asset_export_task(task):
        ue.log_warning("Failed to export "+path)

