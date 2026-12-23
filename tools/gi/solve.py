import sys,json,numpy as np
from PIL import Image
D,mid,photo=sys.argv[1:4]; J=json.load(open(f"{D}/{mid}.json"))
N=np.fromfile(f"{D}/{mid}_n.bin",np.float32).reshape(-1,3); C=np.fromfile(f"{D}/{mid}_c.bin",np.float32).reshape(-1,3)
EM=np.where(C>9,(C-10)*J.get("glow",0),0).astype(np.float32); C=np.clip(np.where(C>9,.02,C),.02,.8)
sx,sy,sz=J["size"]; nx,ny,nz=int(sx),int(round(sy/0.8)),int(sz); T=nx*ny*nz
z=[np.load(f"{D}/{mid}_{p}.npz") for p in (0,1)]
order=np.argsort(np.concatenate([a["idx"] for a in z]))
g=lambda k:np.concatenate([a[k] for a in z])[order]
hit,hp,dirs,sv,lam=g("hit"),g("hp"),g("dirs"),g("sv"),g("lam"); R=hit.shape[1]
valid=hit[:,0]!=-2; print("valid",valid.mean())
im=(np.asarray(Image.open(photo).resize((1024,512))).astype(np.float32)/255)**2*J["cap"]*J["gain"]*np.array(J["tint"])
def sky(d):
    y=d[...,1]; u=(np.arctan2(d[...,0],-d[...,2])/(2*np.pi)+J["yaw"])%1; v=np.arccos(np.clip(np.maximum(y,.004),-1,1))/np.pi
    c=im[(v*511.99).astype(int),(u*1023.99).astype(int)]
    k=np.clip(y/.22,0,1); k=J["haze_k"]*(1-k*k*(3-2*k)); c=c*(1-k[...,None])+np.array(J["haze"])*k[...,None]
    return np.where((y<-.01)[...,None],np.array(J["ground"])*.6,c)
S=sky(dirs); miss=hit<0; f=np.maximum(hit,0); n=N[f]; alb=C[f]; sun=np.array(J["sun"])
em=EM[f]; direct=(np.maximum(n@sun,0)*sv)[...,None]*np.array(J["sunc"])+lam
vol=np.zeros((T,3,4),np.float32)
def dilate(vol):
    v=vol.reshape(nx,ny,nz,12).copy(); ok=valid.reshape(nx,ny,nz).copy()
    for it in range(6):
        acc=np.zeros_like(v); w=np.zeros(ok.shape)
        for ax in ((0,2) if it<3 else (0,1,2)):
            for s in (1,-1):
                a=np.roll(v,s,ax); o=np.roll(ok,s,ax).copy(); sl=[slice(None)]*3; sl[ax]=0 if s==1 else -1; o[tuple(sl)]=False
                acc+=a*o[...,None]; w+=o
        new=(~ok)&(w>0); v[new]=acc[new]/w[new][:,None]; ok|=new
    v[~ok]=0
    return v
def samp(v,p,nn):
    q=(p+nn*.55); x=np.clip(q[...,0]-.5,0,nx-1.001); y=np.clip(q[...,1]/.8-.5,0,ny-1.001); zz=np.clip(q[...,2]-.5,0,nz-1.001)
    i,j,k=x.astype(int),y.astype(int),zz.astype(int); a,b,c=x-i,y-j,zz-k; out=0
    for di in (0,1):
        for dj in (0,1):
            for dk in (0,1):
                w=(a if di else 1-a)*(b if dj else 1-b)*(c if dk else 1-c); out=out+v[i+di,j+dj,k+dk]*w[...,None]
    return out
for b in range(4):
    v=dilate(vol); L=np.empty_like(S)
    for s in range(0,T,8000):
        e=slice(s,s+8000); q=samp(v,hp[e],n[e]).reshape(-1,R,3,4)
        E=np.maximum(q[...,0]+(q[...,1:]*n[e][:,:,None,:]).sum(-1),q[...,0]*.12)
        L[e]=np.where(miss[e][...,None],S[e],alb[e]*(direct[e]+E)+em[e])
    vol[...,0]=L.mean(1); vol[...,1:]=2*np.einsum("prc,prk->pck",L,dirs)/R
    print(b,vol[valid][:,:,0].mean(0))
v=dilate(vol).reshape(nx,ny,nz,3,4)
# 轻度平滑去噪（只在有效点之间）
ok=valid.reshape(nx,ny,nz)
for it in range(1):
    acc=v*2; w=np.full(ok.shape,2.)
    for ax in (0,2):
        for s in (1,-1):
            o=np.roll(ok,s,ax)&ok; sl=[slice(None)]*3; sl[ax]=0 if s==1 else -1; o[tuple(sl)]=False; acc+=np.roll(v,s,ax)*o[...,None,None]; w+=o
    v=np.where(ok[...,None,None],acc/w[...,None,None],v)
v=dilate(v.reshape(T,3,4)).reshape(nx,ny,nz,3,4)
for c,l in enumerate("rgb"): v[:,:,:,c].transpose(2,1,0,3).astype(np.float16).tofile(f"{D}/{mid}_{l}.f16")
