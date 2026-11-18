"""Run in the UE 5.7 editor on a scratch copy of the user's Game Animation Sample."""
from pathlib import Path
import re
import unreal as ue

OUT = Path(__file__).resolve().parents[2] / ".godot/traversal_bp"
ANIMS = "/Game/Characters/UEFN_Mannequin/Animations"
BLUEPRINTS = [
    "/Game/Blueprints/AC_TraversalLogic",
    "/Game/Blueprints/SandboxCharacter_CMC",
    "/Game/Blueprints/SandboxCharacter_CMC_ABP",
    "/Game/Levels/LevelPrototyping/LevelBlock_Traversable",
    "/Game/Blueprints/AnimNotifies/BP_NotifyState_MontageBlendOut",
]


def dump(asset, name):
    task = ue.AssetExportTask()
    task.object = asset
    task.filename = str(OUT / (re.sub(r"[^a-zA-Z0-9_]+", "_", name) + ".t3d"))
    task.automated = True
    task.prompt = False
    task.replace_identical = True
    task.exporter = ue.ObjectExporterT3D()
    if not ue.Exporter.run_asset_export_task(task):
        raise RuntimeError(f"Cannot export {name}")


def export():
    OUT.mkdir(exist_ok=True, parents=True)
    names = []
    for path in BLUEPRINTS:
        bp = ue.load_asset(path)
        names.append(bp.get_name())
        dump(ue.get_default_object(bp.generated_class()), "default_" + bp.get_name())
    for graph in ue.ObjectIterator(ue.EdGraph):
        path = graph.get_path_name()
        for name in names:
            if name + ":" in path:
                dump(graph, name + "_" + path.split(":")[-1])
    paths = [ANIMS + "/Traversal/CHT_TraversalMontages_CMC",
             ANIMS + "/MotionMatchingData/Schemas/PSS_Traversal_Chooser"]
    paths.extend(path for path in ue.EditorAssetLibrary.list_assets(ANIMS + "/Traversal", recursive=True)
                 if "/AM_M_Neutral_" in path)
    for path in paths:
        asset = ue.load_asset(path)
        dump(asset, asset.get_name())


export()
