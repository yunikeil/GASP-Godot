"""Unreal 5.7 editor entry point for the local installer."""
from pathlib import Path
import runpy
import traceback

import unreal


def export():
    tools = Path(__file__).resolve().parent
    work = tools.parents[1] / ".godot"
    for name in ("archive_gasp", "native_source", "export_gasp_scuffs",
                 "gasp_inventory", "gasp_sources", "gasp_course",
                 "export_traversal", "export_landscape"):
        unreal.log(f"GASP setup: {name}")
        (work / "step.txt").write_text(name, encoding="utf-8")
        runpy.run_path(str(tools / (name + ".py")), run_name="__main__")
        unreal.SystemLibrary.collect_garbage()
    (work / "export.ok").touch()


try:
    export()
except Exception:
    unreal.log_error(traceback.format_exc())
    raise
