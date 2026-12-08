"""CPU skin and collision verification for the isolated Folded Graybox Godot lab.

pip: numpy. Usage: python measure_sillage_folded_graybox.py path-to-audit.jsonl
SAT checks original indexed skinned triangles, the actual rigid hand triangle mesh,
and the exact oriented mechanical-leg boxes. Near tests are conservative SAT envelopes.
"""
from collections import defaultdict
from pathlib import Path
import json, sys, numpy as np

MARGIN=.015
EPS=3e-7
STD=np.eye(3)
BOX_NAMES=['hip','thigh','knee','shin','ankle','tread','mount']

def normalize(x):
    l=np.linalg.norm(x,axis=-1,keepdims=True)
    return np.divide(x,l,out=np.zeros_like(x),where=l>1e-13)

def exact_tally(a,b,margin=MARGIN):
    # Cross groups only; shared-neighbor surfaces must be split by rest-space seam bands upstream.
    if not len(a) or not len(b):return [0,0]
    alo=a.min(axis=1); ahi=a.max(axis=1); blo=b.min(axis=1); bhi=b.max(axis=1)
    keepa=((ahi+margin >= blo.min(axis=0)) & (alo-margin <= bhi.max(axis=0))).all(1)
    keepb=((bhi+margin >= alo.min(axis=0)) & (blo-margin <= ahi.max(axis=0))).all(1)
    a,alo,ahi=a[keepa],alo[keepa],ahi[keepa]
    b,blo,bhi=b[keepb],blo[keepb],bhi[keepb]
    if not len(a) or not len(b):return [0,0]
    c0=c1=0
    for low in range(0,len(a),128):
        sl=slice(low,low+128)
        ids,jds=np.nonzero(((ahi[sl,None,:]+margin >= blo[None,:,:]) & (alo[sl,None,:]-margin <= bhi[None,:,:])).all(2))
        if not len(ids):continue
        x=a[ids+low]; y=b[jds]
        ex=np.roll(x,-1,axis=1)-x; ey=np.roll(y,-1,axis=1)-y
        nx=normalize(np.cross(ex[:,0],ex[:,1]))[:,None,:]
        ny=normalize(np.cross(ey[:,0],ey[:,1]))[:,None,:]
        # Face normals, edge cross-edge and in-plane edge normals for coplanar pairs.
        cross=np.cross(ex[:,:,None,:],ey[:,None,:,:]).reshape(-1,9,3)
        c=np.concatenate([nx,ny,cross,np.cross(nx,ex),np.cross(ny,ey)],axis=1)
        axes=normalize(c)
        xp=np.einsum('nvc,nqc->nvq',x,axes); yp=np.einsum('nvc,nqc->nvq',y,axes)
        sep=np.maximum(xp.min(1)-yp.max(1),yp.min(1)-xp.max(1)).max(1)
        c0+=np.count_nonzero(sep<=EPS)
        c1+=np.count_nonzero(sep<=margin+EPS)
    return [int(c0),int(c1)]

def check_box(t,mat,h):
    if not len(t):return [0,0]
    mid=mat[:,3]; axes=mat[:,:3]
    wide=np.abs(axes)@(h+MARGIN)
    mask=((t.max(1)>=mid-wide)&(t.min(1)<=mid+wide)).all(1)
    if not mask.any():return [0,0]
    t=(t[mask]-mid)@axes
    ext=normalize(np.roll(t,-1,axis=1)-t)
    normals=np.cross(ext[:,0],ext[:,1])
    cross=np.cross(ext[:,:,None,:],STD[None,None,:,:]).reshape(-1,9,3)
    p=np.concatenate([np.broadcast_to(STD,(len(t),3,3)),normals[:,None,:],cross],axis=1)
    p=normalize(p)
    pr=np.einsum('nvc,nqc->nvq',t,p)
    def hit(width):
        bound=np.abs(p)@width
        return np.count_nonzero(((pr.min(1)<=bound+EPS)&(pr.max(1)>=-bound-EPS)).all(1))
    return [int(hit(h)),int(hit(h+MARGIN))]

def area(x):return np.linalg.norm(np.cross(x[:,1]-x[:,0],x[:,2]-x[:,0]),axis=1)*.5

def mask_ranges(v,inds,surface,bind_names,b,w):
    q=v[inds,:3].mean(1); x=q[:,0]; y=q[:,1]
    out={}
    if surface==7:
        for s,side in [('L',x>0),('R',x<0)]:
            out['boot_'+s]=side & (y<.515)
            out['calf_'+s]=side & (y<.44)
            out['thigh_'+s]=side & (y>.57)
            out['knee_'+s]=side & (y>=.45) & (y<.60)
    if surface==5:
        # The 12 q_ chains bind the long trailing coat/back drape. PJ chains usually drive the smaller shoulder fabric.
        qt=np.isin(b,[k for k,n in bind_names.items() if n.startswith('q_')])
        p=(qt*w).sum(1)
        out['back_drape']=(p[inds].max(1)>.28)
        out['other_cloth']=~out['back_drape']
    elif surface==6:out['belt']=np.ones(len(inds),bool)
    elif surface==8:out['shoulder_cloth']=np.ones(len(inds),bool)
    return out

def position(source):
    fs=source.open(encoding="utf-8-sig"); h=json.loads(next(fs))
    bindex={int(k):i for i,k in enumerate(h["binds"])}
    bind_names={int(k):v['name'] for k,v in h['binds'].items()}
    specifications=[]
    for sid,m in h["surfaces"].items():
        v=np.array(m['v']); inv=np.array(m['b']).reshape(len(v),-1); w=np.array(m['w']).reshape(inv.shape)
        indices=np.array(m['i']).reshape(-1,3)
        compact=np.vectorize(lambda j:bindex.get(j,0))(inv)
        maps=mask_ranges(v,indices,int(sid),bind_names,inv,w)
        specifications.append((v,w,compact,indices,maps))
    hand_spec=[np.asarray(x['v']).reshape(-1,3,3) for x in h['hands']]
    half=np.array(h['half']); drape_bind_ids=[i for i,v in enumerate(h['binds'].values()) if v['name'].startswith('q_')]
    drape_basis=None
    for row in fs:
        f=json.loads(row); mat=np.asarray([f['bone'][str(j)] for j in bindex])
        faces={}
        kp={}
        for v,w,compact,indices,maps in specifications:
            if not maps:continue
            skin=np.einsum('vbzc,vc,vb->vz',mat[compact],v,w,optimize=False)
            for key in maps:
                ia=indices[maps[key]]
                faces[key]=skin[ia]
                if key.startswith('knee_'):
                    origin=area(v[ia,:3]); current=area(faces[key]); ok=origin>2e-8
                    kp[key]=np.percentile(current[ok]/origin[ok],[0,5,50]).round(5).tolist()
        pair={}
        for s in ['L','R']:
            boot=faces['boot_'+s]
            for c in ['back_drape','belt','other_cloth','shoulder_cloth']:
                pair[f'{s}.{c}']=exact_tally(boot,faces[c])
            pair[f'{s}.native_thigh']=exact_tally(faces['calf_'+s],faces['thigh_'+s])
        pair['L.R_boot']=exact_tally(faces['boot_L'],faces['boot_R'])
        for s in ['L','R']:
            for j,handmat in enumerate(f['hand']):
                if not hand_spec[j].size:continue
                m=np.array(handmat)
                x=hand_spec[j]@m[:,:3].T+m[:,3]
                n=exact_tally(faces['boot_'+s],x)
                if n[1]: pair[f'{s}.S04_hand_{j}']=n
        for s in ['L','R']:
            for k in range(2):
                for p in range(len(half)):
                    n=check_box(faces['boot_'+s],np.asarray(f['box'][k][p]),half[p])
                    if n[1]:pair[f'{s}.external_{k}.{BOX_NAMES[p]}']=n
        bootfloor=[float(faces['boot_'+s][Ellipsis,1].min()-h['ground']) for s in ['L','R']]
        f.update({'tests':pair,'knees':kp,'boot_floor':bootfloor})
        if int(f.get('springs',0))>0:
            q=mat[drape_bind_ids,:,3]
            if drape_basis is not None:
                f['drape_delta']=float(np.linalg.norm(q-drape_basis,axis=1).max())
            drape_basis=q
        for k in ['bone','box','hand']: del f[k]
        yield f

def analyze(rows,file):
    p=Path(file)
    result=p.with_name(p.stem+'-report.json')
    hist=defaultdict(list)
    for row in rows:hist[row['group']].append(row)
    result.write_text(json.dumps(hist,ensure_ascii=False,separators=(',',':')),encoding='utf-8')
    for g,r in hist.items():
        if g=='scan':
            ords=[]
            for n in r:
                t=n['tests']
                col=sum(q[0] for q in t.values()); near=sum(q[1] for q in t.values())
                ext=sum(x[0] for k,x in t.items() if 'external_' in k)
                caps=sum(x[0] for k,x in t.items() if k.endswith('back_drape'))
                fold=min(p['rise'] for p in n['native'])
                ords.append((col,near,ext,caps,-fold,n['k'],n['options'],{k:v for k,v in t.items() if v[0]}))
            print(f'{g}: {len(ords)} samples; true-clear {sum(x[0]==0 for x in ords)}, envelope-clear {sum(x[1]==0 for x in ords)}; cape-clear {sum(x[3]==0 for x in ords)}')
            for item in sorted(ords)[:18]:print(item)
            continue
        stat=defaultdict(lambda:[0,0,0,None,0,None])
        nants=[z for x in r for z in x['native']]
        print('\n'+g, len(r),'options',r[0]['options'],'fold range',np.round([min(t['flex'] for t in nants),max(t['flex'] for t in nants)],2),'min up/back mm',np.round([min(t['rise'] for t in nants)*1e3,min(t['back'] for t in nants)*1e3],2),'lowest boot mm',round(min(min(x['boot_floor']) for x in r)*1e3,2))
        sf=[x for x in r if x['springs']]
        if sf: print('spring tracked',len(sf),'max global cape translation step',max(x.get('drape_delta',0.0) for x in sf))
        knees=[v[:2] for x in r for v in x['knees'].values()]
        print('knee area ratio min and worst fifth percentile', np.round(np.min(knees,axis=0),4))
        prev=[None,None]
        maxslide=maxsole=0.0
        unsupported=0
        for x in r:
            floor_support=any(o['plant'] and abs(o['sole'][1]+.015)<.010 for o in x['legs'])
            if x['mode'] in (0,1) and not floor_support: unsupported+=1
            for i,l in enumerate(x['legs']):
                if l['plant']:
                    y=l['sole'][1]+.015; point=np.array([l['sole'][0],l['sole'][2]+l['travel']])
                    maxsole=max(maxsole,abs(y))
                    if prev[i] is None: prev[i]=point
                    maxslide=max(maxslide,float(np.linalg.norm(point-prev[i])))
                else: prev[i]=None
            for k,(hits,near) in x['tests'].items():
                a=stat[k]
                a[0]+=hits>0
                a[1]+=near>0
                if hits>a[2]: a[2:4]=[hits,(x['k'],round(x['t'],4),round(x['clip_t'],4))]
                if near>a[4]: a[4:6]=[near,(x['k'],round(x['t'],4),round(x['clip_t'],4))]
        print('actual-collision frames',sum(any(m[0] for m in x['tests'].values()) for x in r),
              'near-envelope frames',sum(any(m[1] for m in x['tests'].values()) for x in r),
              'support error mm',round(maxsole*1e3,5),'max slide mm',round(maxslide*1e3,5),'A01/A05 unsupported',unsupported)
        for k,a in sorted(stat.items(),key=lambda kv:(-kv[1][0],-kv[1][1],kv[0])):
            print(k,a) # [actual frames, near frames, worst intersecting pair count, point, worst near pair count, point]
if __name__=='__main__':
    p=Path(sys.argv[1])
    analyze(position(p),p)
