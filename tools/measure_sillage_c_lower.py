"""Exact sampled triangle surface checks for the Sillage C native-FK lab (NumPy + SciPy).
Run python tools/measure_sillage_c_lower.py <audit.jsonl> [--gate] [--out <report.json>].
There is no swept-volume test, triangle solid containment or foot lock.
"""
from pathlib import Path
import argparse, json, numpy as np
from scipy.spatial import cKDTree
from measure_sillage_folded_graybox import mask_ranges, normalize
from collections import defaultdict

def setup(tri):
    lo=tri.min(1); hi=tri.max(1); mid=(lo+hi)*.5
    rad=np.linalg.norm((hi-lo)*.5,axis=-1)
    return tri,lo,hi,mid,rad

def intersect(a,b):
    ta,alo,ahi,am,ar=a; tb,blo,bhi,bm,br=b
    if not len(ta) or not len(tb):return 0
    ka=np.flatnonzero(((ahi+3e-7>=blo.min(0))&(alo-3e-7<=bhi.max(0))).all(1))
    if not len(ka):return 0
    kb=np.flatnonzero(((bhi+3e-7>=alo[ka].min(0))&(blo-3e-7<=ahi[ka].max(0))).all(1))
    if not len(kb):return 0
    # Limit each radius band to actual triangle bound sizes; long narrow clothing triangles don't widen every query.
    total=0; maxb=br[kb].max()
    for br0,br1 in zip([0,.005,.015,.035],[.005,.015,.035,max(.035001,maxb+1e-6)]):
        bk=kb[(br[kb]>=br0)&(br[kb]<br1)]
        if not len(bk):continue
        raw=cKDTree(bm[bk]).query_ball_point(am[ka],ar[ka]+br[bk].max()+1e-6)
        nums=np.fromiter((len(v) for v in raw),int,len(ka))
        ii=np.repeat(ka,nums); jj=bk[np.fromiter((t for v in raw for t in v),int,int(nums.sum()))]
        keep=((ahi[ii]+3e-7>=blo[jj])&(alo[ii]-3e-7<=bhi[jj])).all(1)
        ii=ii[keep]; jj=jj[keep]
        for off in range(0,len(ii),1024):
            ids=ii[off:off+1024]; jds=jj[off:off+1024]; x=ta[ids]; y=tb[jds]
            ex=np.roll(x,-1,1)-x; ey=np.roll(y,-1,1)-y
            nx=normalize(np.cross(ex[:,0],ex[:,1]))[:,None,:]
            ny=normalize(np.cross(ey[:,0],ey[:,1]))[:,None,:]
            cross=np.cross(ex[:,:,None,:],ey[:,None,:,:]).reshape(-1,9,3)
            ax=normalize(np.concatenate([nx,ny,cross,np.cross(nx,ex),np.cross(ny,ey)],1))
            xp=np.einsum('nvc,nqc->nvq',x,ax); yp=np.einsum('nvc,nqc->nvq',y,ax)
            sep=np.maximum(xp.min(1)-yp.max(1),yp.min(1)-xp.max(1)).max(1)
            total+=np.count_nonzero(sep<=3e-7)
    return int(total)

def data(p):
    fh=p.open(encoding='utf-8-sig')
    h=json.loads(next(fh)); names={int(k):o['name'] for k,o in h['binds'].items()}
    order=list(names); bind_index={k:i for i,k in enumerate(order)}
    specs=[]
    for sid,s in h['surfaces'].items():
        v=np.array(s['v']); b=np.array(s['b']).reshape(len(v),-1); w=np.array(s['w']).reshape(b.shape)
        i=np.array(s['i']).reshape(-1,3); group=mask_ranges(v,i,int(sid),names,b,w)
        if not group:continue
        if int(sid)==7:
            q=v[i,:3].mean(1)
            group={'original_boot_L':(q[:,0]>0)&(q[:,1]<.515),'original_boot_R':(q[:,0]<0)&(q[:,1]<.515),
                'original_trouser_L':(q[:,0]>0)&(q[:,1]>=.515),'original_trouser_R':(q[:,0]<0)&(q[:,1]>=.515)}
        bm=np.vectorize(lambda k:bind_index.get(k,0))(b)
        specs.append((v,bm,w,{k:i[j] for k,j in group.items()}))
    mesh=[(s['name'],np.array(s['v']).reshape(-1,3,3)) for s in h['equipment']]
    print('GEO',[(k,len(v)) for k,v in mesh], 'ground', h['ground'],flush=True)
    print('AABB_mm', {n:np.round((t.max((0,1))-t.min((0,1)))*1000,2).tolist() for n,t in mesh},flush=True)
    groups=('A01','A05','A06','blend')
    qids=[i for i,n in enumerate(names.values()) if n.startswith('q_')]
    for line in fh:
        f=json.loads(line)
        group=groups[f['mode']]
        mat=np.array([f['bone'][str(j)] for j in order])
        cloth={}
        source_bone=np.array([f['native_bone'][str(j)] for j in order]) if f.get('native_bone') else None
        source_y=None
        for v,b,w,ranges in specs:
            xyz=np.einsum('vbzc,vc,vb->vz',mat[b],v,w)
            for k,ix in ranges.items():cloth[k]=setup(xyz[ix])
            if source_bone is not None and 'original_boot_L' in ranges:
                p=np.einsum('vbc,vc,vb->v',source_bone[b,1],v,w)
                source_y=[float(p[ranges['original_boot_'+s]].min()-h['ground']) for s in ('L','R')]
        dims={}
        for (n,t),rm in zip(mesh,f['rig']):
            rm=np.array(rm)
            dims[n]=t@rm[:,:3].T+rm[:,3]
        yield f,group,cloth,dims,h['ground'],mat[qids,:,3],source_y

def run(p,out,gate):
    hist=defaultdict(list); prev_q=None
    for f,g,cloth,dims,ground,q,source_y in data(p):
        k=f['k']; tm=float(f['source'])
        if gate and not (k%24==0 or (g=='A05' and k in [54,55,57]) or (g=='A06' and k in [9,11,12,21,22,24])):
            continue
        coll={}
        fitted={n:setup(x) for n,x in dims.items()}
        for n,m in fitted.items():
            for c,s in cloth.items():
                x=intersect(m,s)
                if x:coll[c+' : '+n]=x
        gear_self={}
        for ul,ur in [(n,q) for n in fitted for q in fitted if n.endswith('_L') and q.endswith('_R')]:
            hit=intersect(fitted[ul],fitted[ur])
            if hit:gear_self[ul+' : '+ur]=hit
        y=[min(float(dims[n][Ellipsis,1].min()) for n in dims if n.endswith('_'+s) and ('Ankle' in n or 'Toe' in n))-ground for s in ('L','R')]
        hist[g].append({'k':k,'t':tm,'hit':coll,'other_gear':gear_self,'altitudes_m':y,
                'native_altitudes_m':source_y,'spring':f['spring_steps'],'drape_change_m':float(np.linalg.norm(q-prev_q,axis=1).max()) if prev_q is not None and len(q) else 0.})
        prev_q=q
        if sum(len(r) for r in hist.values())%30==0:print('progress',sum(len(r) for r in hist.values()),flush=True)
    out.write_text(json.dumps(hist,ensure_ascii=False,separators=(',',':')),encoding='utf-8')
    for g,rows in hist.items():
        result={}
        for r in rows:
            for field in ('hit','other_gear'):
                for name,count in r[field].items():result.setdefault(name,[]).append((count,r['k'],r['t']))
        print(g,'frames',len(rows),'any',sum(bool(r['hit'] or r['other_gear']) for r in rows),'ground_minmax_mm',
           np.round(np.array([min(min(r['altitudes_m']) for r in rows),max(min(r['altitudes_m']) for r in rows)])*1000,2),
           'drape_max_mm',round(max(r['drape_change_m'] for r in rows)*1000,2), flush=True)
        print('hits (sampled frames, worst pair count / frame / source sec):',sorted([(n,len(ls),max(ls)) for n,ls in result.items()],key=lambda x:(-x[1],-x[2][0])),flush=True)
if __name__=='__main__':
    a=argparse.ArgumentParser()
    a.add_argument('source',type=Path); a.add_argument('--out',type=Path); a.add_argument('--gate',action='store_true')
    args=a.parse_args()
    run(args.source,args.out or args.source.with_suffix('.geometry.json'),args.gate)
