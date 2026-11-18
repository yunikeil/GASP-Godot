"""Export original UEFN skin and Pose Search database membership via UE 5.7."""
from pathlib import Path
import json
import os
import unreal as ue

dest = Path(os.environ["NATIVE_MOTION"])
dest.mkdir(parents=True,exist_ok=True)
base = "/Game/Characters/UEFN_Mannequin"
skin = ue.load_asset(base + "/Meshes/SKM_UEFN_Mannequin")
options = ue.FbxExportOption()
options.set_editor_property("level_of_detail",False)
options.set_editor_property("export_morph_targets",False)
options.set_editor_property("collision",False)
task = ue.AssetExportTask()
task.object = skin
task.filename = str(dest / "skin.fbx")
task.automated = True
task.prompt = False
task.replace_identical = True
task.options = options
assert ue.Exporter.run_asset_export_task(task),task.errors

reg = ue.AssetRegistryHelpers.get_asset_registry()
reg.scan_paths_synchronous([base],True)
data = {}
for item in reg.get_assets_by_path(base+"/Animations",recursive=True):
    name = str(item.asset_name)
    if not name.startswith("PSD_Dense_"):
        continue
    database = item.get_asset()
    data[name]=[]
    for i in range(database.get_num_animation_assets()):
        seq = database.get_animation_asset(i)
        if seq:
            data[name].append(seq.get_name())
    (dest/"dense.json").write_text(json.dumps(data,indent=2))
ue.log("Database count "+str(len(data)))

for channel in ("D","N"):
    task = ue.AssetExportTask()
    task.object = ue.load_asset(base + "/Textures/T_UEFN_Mannequin_" + channel)
    task.filename = str(dest / (channel+".png"))
    task.automated = True
    task.prompt = False
    task.replace_identical = True
    assert ue.Exporter.run_asset_export_task(task),task.errors
