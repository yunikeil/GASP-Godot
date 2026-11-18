"""Run in the user's Unreal 5.7 sample via PythonScriptPlugin, on a disposable copy."""
from pathlib import Path
import json
import unreal as ue

dest = Path(__file__).parent
ue.get_editor_subsystem(ue.LevelEditorSubsystem).load_level("/Game/Levels/DefaultLevel")
world = ue.get_editor_subsystem(ue.UnrealEditorSubsystem).get_editor_world()
actors = ue.get_editor_subsystem(ue.EditorActorSubsystem).get_all_level_actors()
land = next(a for a in actors if a.get_class().get_name()=="Landscape")
start = next(a for a in actors if a.get_class().get_name()=="PlayerStart").get_actor_location()
center, extent = land.get_actor_bounds(False)
pitch = land.get_actor_scale3d()
ignore = [a for a in actors if a!=land]
def hit(x,y):
    return ue.SystemLibrary.line_trace_single(world,ue.Vector(x,y,10000),ue.Vector(x,y,-10000),ue.TraceTypeQuery.TRACE_TYPE_QUERY1,False,ignore,ue.DrawDebugTrace.NONE,True)
# Sample the collision surface at the original 25 cm lattice. UE X maps
# to -Z in Godot, UE Y maps to X. The PlayerStart height is capsule space.
dx,dy = float(pitch.x),float(pitch.y)
cols,rows = round(2*extent.y/dy)+1,round(2*extent.x/dx)+1
assert cols==rows==249 and dx==dy==25.0
samples, missing = [], 0
for r in range(rows):
    x = round(center.x+extent.x-r*dx,4)
    for c in range(cols):
        y = round(center.y-extent.y+c*dy,4)
        h = hit(x,y)
        if not h:
            h = hit(x+(.01 if r==rows-1 else -.01),y+(.01 if c==0 else -.01))
        if not h:
            missing += 1
            samples.append(0)
            continue
        result = h.to_tuple()
        assert result[9] == land, str(result[9])
        samples.append(round(result[5].z*10))
if missing:
    raise RuntimeError(f"Missed {missing} height samples")
data = dict(columns=cols, rows=rows, step=dx/100, x=round((center.y-start.y)/100,4),
            z=round((start.x-center.x)/100,4), millimeters=samples)
(dest/"parkour_height.json").write_text(json.dumps(data,separators=(",",":")))
ue.log("Terrain sample count "+str(len(samples)))
