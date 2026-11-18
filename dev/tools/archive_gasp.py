"""Private FBX archive with original folders and float curves for each AnimSequence.
Use UnrealEditor-Cmd -run=pythonscript on a copy of the user's Game Animation Sample.
"""
import csv
import json
import os
from pathlib import Path
import unreal as ue

dest = Path(os.environ["GASP_ARCHIVE"])
base = "/Game/Characters/UEFN_Mannequin/Animations"
reg = ue.AssetRegistryHelpers.get_asset_registry()
reg.scan_paths_synchronous([base], True)
assets = sorted((i for i in reg.get_assets_by_path(base, recursive=True)
                 if str(i.asset_class_path.asset_name) == "AnimSequence"), key=lambda i:str(i.package_name))
assert len(assets) == 1374, len(assets)
dest.mkdir(exist_ok=True,parents=True)
lib = ue.AnimationLibrary
opts = ue.FbxExportOption()
opts.set_editor_property("ascii",False)
opts.set_editor_property("export_preview_mesh",False)
opts.set_editor_property("map_skeletal_motion_to_root",False)
opts.set_editor_property("export_morph_targets",False)
opts.set_editor_property("level_of_detail",False)
opts.set_editor_property("collision",False)
with (dest / "manifest.csv").open("w",newline="",encoding="utf-8-sig") as file:
    writer = csv.writer(file,delimiter=";")
    writer.writerow(["path","frames","duration_s","root_motion","curves","bytes"])
    for i,entry in enumerate(assets):
        key = str(entry.package_name)[len(base)+1:]
        path = (dest / key).with_suffix(".fbx")
        extra = path.with_suffix(".json")
        if not (path.exists() and extra.exists()):
            path.parent.mkdir(parents=True,exist_ok=True)
            clip = entry.get_asset()
            task = ue.AssetExportTask()
            task.object = clip
            task.filename = str(path)
            task.automated = True
            task.prompt = False
            task.replace_identical = True
            task.options = opts
            task.exporter = ue.AnimSequenceExporterFBX()
            if not ue.Exporter.run_asset_export_task(task):
                raise RuntimeError((key,task.errors))
            curves = {}
            for name in lib.get_animation_curve_names(clip,ue.RawCurveTrackTypes.RCT_FLOAT):
                curves[str(name)] = list(map(list,lib.get_float_keys(clip,name)))
            info = dict(source=str(entry.package_name), frames=lib.get_num_frames(clip),
                        duration=clip.get_play_length(),root_motion=clip.get_editor_property("enable_root_motion"),
                        curves=curves)
            extra.write_text(json.dumps(info),encoding="utf-8")
        else:
            info = json.loads(extra.read_text(encoding="utf-8"))
        writer.writerow([key,info["frames"],info["duration"],info["root_motion"],len(info["curves"]),path.stat().st_size])
        file.flush()
        if i%80==79:
            ue.SystemLibrary.collect_garbage()
ue.log("GASP private archive complete")
