"""Build the searchable pose history without editing source transforms."""
from pathlib import Path
import os,json,sys
import numpy as np

ROOT = Path(".godot/traversal" if "--traversal" in sys.argv else ".godot/native")
if "--interactions" in sys.argv:
    ROOT = Path(".godot/interactions")
if "--library" in sys.argv:
    ROOT = Path(".godot/library")
ARCHIVE = Path(os.environ["GASP_ARCHIVE"])
BONES, PARENTS = json.loads((ROOT/"bones.json").read_text())
FPS = 30
HORIZONS = (-.05,.35,.70,1.)


def rotate(q, v):
    t = 2*np.cross(q[:,:3],v)
    return v+q[:,3:]*t+np.cross(q[:,:3],t)


def product(a,b):
    v = a[:,3:]*b[:,:3]+b[:,3:]*a[:,:3]+np.cross(a[:,:3],b[:,:3])
    return np.column_stack((v,a[:,3]*b[:,3]-(a[:,:3]*b[:,:3]).sum(axis=1)))


def features(data, curves):
    n=len(data)
    local=data[:,0,:3]
    face=rotate(data[:,0,3:],[0,-1.,0])
    yaw=np.unwrap(np.arctan2(face[:,0],face[:,2]))
    c,s=np.cos(yaw),np.sin(yaw)

    def relative(vector):
        x,y,z=vector.T
        return np.stack([-c*x+s*z,y,-s*x-c*z],axis=1)

    index=np.arange(n)
    velocity=np.gradient(local,axis=0)*FPS
    rows=[np.column_stack((yaw,np.linalg.norm(velocity[:,[0,2]],axis=1),local[:,1]))]
    for h in HORIZONS:
        t=np.clip(index+h*FPS,0,n-1)
        j=t.astype(int)
        k=np.minimum(j+1,n-1)
        path=relative(local[j]+(local[k]-local[j])*(t-j)[:,None]-local)
        path[:,1]=yaw[j]+(yaw[k]-yaw[j])*(t-j)-yaw
        rows.append(path)
    fk={0:(local,data[:,0,3:])}

    def global_pose(i):
        if i not in fk:
            p,q=global_pose(PARENTS[i])
            fk[i]=(p+rotate(q,data[:,i,:3]),product(q,data[:,i,3:]))
        return fk[i]

    for name in ("foot_l","foot_r","pelvis"):
        point=global_pose(BONES.index(name))[0]
        rows.extend([relative(point-local),relative(np.gradient(point,axis=0)*FPS)])
    values={name.lower(): keys for name,keys in curves.items()}
    def contact(side):
        t,v=values.get("contact_"+side,([],[]))
        return np.interp(index/FPS,t,v) if t else np.zeros(n)
    rows.append(np.column_stack((contact("l"),contact("r"),np.gradient(yaw)*FPS)))
    def curve(name,default=0.):
        t,v=values.get(name,([],[]))
        return np.interp(index/FPS,t,v) if t else np.full(n,default)
    rows.append(np.column_stack((curve("movedata_speed")*.01,curve("enable_warping"),curve("steeringtargettime"))))
    rows.append(np.column_stack((curve("mindynamicplayrate",.75),curve("maxdynamicplayrate",1.25),curve("disablepelvisadjustment"))))
    rows.append(np.column_stack((curve("disableleftfootik"),curve("disablerightfootik"),curve("phase"))))
    for h in (0.,.70,1.):
        rows.append(relative(velocity[np.minimum(n-1,index+round(h*FPS))]))
    result=np.stack(rows,axis=1)
    assert result.shape==(n,18,3) and np.isfinite(result).all()
    return result.astype("<f4")


def main():
    directory=ROOT/"search"
    directory.mkdir(exist_ok=True)
    metadata={p.stem:p for p in ARCHIVE.rglob("*.json")}
    total=0
    manifest={}
    for file in sorted((ROOT/"samples").glob("*.bin")):
        name=file.stem
        info=json.loads(metadata[name].read_text())
        data=np.fromfile(file,"<f4").reshape((-1,len(BONES),7))
        assert np.isfinite(data).all() and len(data)==info["frames"]+1
        features(data,info["curves"]).tofile(directory/file.name)
        manifest[name]=[info["source"].split("/Animations/")[1].split("/")[0],len(data)]
        total+=len(data)
    (ROOT/"catalog.json").write_text(json.dumps(manifest))
    print(len(manifest),"sequences",total,"frames",len(BONES),"bones")


if __name__=="__main__":
    main()
