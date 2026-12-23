import bpy,sys,json,time,numpy as np
from mathutils.bvhtree import BVHTree
from mathutils import Vector
from PIL import Image
D,mid,part=sys.argv[1],sys.argv[2],int(sys.argv[3]); NP=2
J=json.load(open(f"{D}/{mid}.json"))
V=np.fromfile(f"{D}/{mid}_v.bin",np.float32).reshape(-1,3); N=np.fromfile(f"{D}/{mid}_n.bin",np.float32).reshape(-1,3); C=np.fromfile(f"{D}/{mid}_c.bin",np.float32).reshape(-1,3)
C=np.clip(C,0.02,0.8)
bvh=BVHTree.FromPolygons([tuple(v) for v in V.tolist()],[(i,i+1,i+2) for i in range(0,len(V),3)],all_triangles=True)
near=BVHTree.FromPolygons([tuple(v) for v in V[:J["near"]*3].tolist()],[(i,i+1,i+2) for i in range(0,J["near"]*3,3)],all_triangles=True)      # 会投实时阴影的部分
sx,sy,sz=J["size"]; nx,ny,nz=int(sx),int(round(sy/0.8)),int(sz)
P=np.stack(np.meshgrid((np.arange(nx)+.5),(np.arange(ny)+.5)*.8,(np.arange(nz)+.5),indexing="ij"),-1).reshape(-1,3)
idx=np.arange(len(P))[part::NP]; R=96
i=np.arange(R)+.5; ph=np.arccos(1-2*i/R); th=np.pi*(1+5**.5)*i
base=np.stack([np.cos(th)*np.sin(ph),np.cos(ph),np.sin(th)*np.sin(ph)],-1)
rng=np.random.default_rng(part)
sun=np.array(J["sun"]); sv=Vector(sun); lamps=J["lamps"]
rc=bvh.ray_cast; t0=time.time()
hit=np.full((len(idx),R),-1,np.int32); hp=np.zeros((len(idx),R,3),np.float32); dirs=np.zeros((len(idx),R,3),np.float32); sv_=np.zeros((len(idx),R),bool); lam=np.zeros((len(idx),R,3),np.float32)
for a,pi in enumerate(idx):
    y=rng.uniform(0,2*np.pi); c,s=np.cos(y),np.sin(y); d=base@np.array([[c,0,s],[0,1,0],[-s,0,c]]); dirs[a]=d
    o=Vector(P[pi]); dl=d.tolist(); back=0
    for r in range(R):
        h=rc(o,dl[r])
        if h[0] is None: continue
        f=h[2]; n=N[f]; hit[a,r]=f; hp[a,r]=h[0]
        if n@d[r]>0: back+=1
        elif r>20 and back>r*.4: break
    if back>R*.25: hit[a,0]=-2; continue
    for r in range(R):
        f=hit[a,r]
        if f<0: continue
        n=N[f]; q=hp[a,r]+n*0.02; cs=n@sun
        if cs>0 and near.ray_cast(Vector(q),sv)[0] is None: sv_[a,r]=True
        for L in lamps:
            w=np.array(L[:3])-q; dd=np.sqrt(w@w)
            if dd<L[6] and n@w>0 and rc(Vector(q),Vector(w/dd),dd-.3)[0] is None:
                at=max(1-(dd/L[6])**4,0)**2*max(dd,.1)**(-L[7]); lam[a,r]+=np.array(L[3:6])*at*(n@w)/dd
    if a%4000==0: print(a,len(idx),time.time()-t0,flush=True)
np.savez(f"{D}/{mid}_{part}.npz",idx=idx,hit=hit,hp=hp,dirs=dirs,sv=sv_,lam=lam)
