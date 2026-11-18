"""Index the supplied UEFN archive and the independently built Godot banks."""
import csv
import json
import os
from pathlib import Path

def build():
    index = {}
    for bank, prefix in (("neutral","M_Neutral_"),("traversal","M_Neutral_Traversal_"),("interactions","M_interaction_")):
        path = Path(".godot", "native" if bank=="neutral" else bank, "catalog.json")
        for full in json.loads(path.read_text()):
            key = full.removeprefix(prefix)
            if bank=="interactions":
                key = key.removeprefix("M_Neutral_")
            index[full] = [bank, key]
    with (Path(os.environ["GASP_ARCHIVE"])/"manifest.csv").open(encoding="utf-8-sig") as src:
        names = [row[0].split("/")[-1] for row in list(csv.reader(src,delimiter=";"))[1:] if row]
    extras = [name for name in names if name not in index]
    for name in extras:
        index[name] = ["library", name]
    if set(names)!=set(index) or len(index)!=1374 or len(extras)!=491:
        raise ValueError("Unexpected archive or duplicate names")
    Path(".godot/extras.json").write_text(json.dumps(extras))
    Path("mechanics/character/full_body/library.json").write_text(json.dumps(index,sort_keys=True,indent=1)+"\n")

if __name__=="__main__":
    build()

