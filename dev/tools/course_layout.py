"""Convert the DefaultLevel actor dump from gasp_course.py to lab metres."""
import json
import sys
from pathlib import Path


def position(p):
    x, y, z = p
    return [round(y/100, 5), round(z/100, 5), round(-8-x/100, 5)]


def bake(rows):
    blocks, destinations, pads = [], {}, []
    for row in rows:
        kind, name = row["kind"], row["name"]
        if kind.startswith("LevelBlock") and name != "Floor":
            m = row["parts"][0]
            assert m["mesh"] in ("SM_Cube", "SM_Cylinder") and not any(m["r"][1:])
            x, y, z = m["s"]
            entry = [position(m["p"]), [y, z, x], m["r"][0], "Traversable" in kind, m["mesh"] == "SM_Cylinder"]
            if entry not in blocks:
                blocks.append(entry)
        elif kind == "Teleporter_Destination_C":
            destinations[int(name.removeprefix("Teleporter_Destination") or 1)] = position(row["p"])
        elif kind == "Teleporter_Sender_C":
            # The internal object numbers in the 5.7 level differ from the display labels.
            target = int(row["Destination"].split("Destination_C_")[-1].split("'")[0])
            pads.append([position(row["p"]), {4:1, 5:2, 6:3, 7:4, 8:5, 0:6, 1:7}[target]])
    assert len(pads) == 15 and sum(b[3] for b in blocks) == 28 and len(destinations) == 7
    return {"blocks":blocks, "destinations":destinations, "pads":pads}


if __name__ == "__main__":
    layout = bake(json.loads(Path(sys.argv[1]).read_text()))
    out = Path("scenes/demos/course_layout.json")
    out.write_text(json.dumps(layout, separators=(",",":")).replace("]],[[","]],\n[[").replace("],[[", "],\n[["), encoding="utf8")
