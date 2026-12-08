"""C dynamic audit. Reuses the already-checked static geometry predicates without editing them.
usage: python tools/measure_sillage_folded_motion.py <C-60hz.jsonl> [group]
"""
import sys, json, itertools
sys.dont_write_bytecode=True
from pathlib import Path
from collections import defaultdict
import numpy as np
from measure_sillage_folded_graybox import mask_ranges, exact_tally, check_box, area, BOX_NAMES

def frames(path,only):
    stream=path.open(encoding="utf-8-sig")
    header=json.loads(next(stream))
    ids={int(k):i for i,k in enumerate(header['binds'])}
    names={int(k):z['name'] for k,z in header['binds'].items()}
    h=np.array(header['half'])
    surfaces=[]
    for s,m in header['surfaces'].items():
        v=np.asarray(m['v'])
        bone=np.asarray(m['b']).reshape(len(v),-1)
        weight=np.asarray(m['w']).reshape(bone.shape)
        face=np.asarray(m['i']).reshape(-1,3)
        buf=mask_ranges(v,face,int(s),names,bone,weight)
        comp=np.vectorize(lambda j:ids.get(j,0))(bone)
        if buf:surfaces.append((v,weight,comp,face,buf))
    hands=[np.asarray(x['v']).reshape(-1,3,3) for x in header['hands']]
    print("hands vertices/mesh_count/cape_binds",sum(len(a)*3 for a in hands),len(hands),sum(n.startswith('q_') for n in names.values()))
    for raw in stream:
        f=json.loads(raw)
        if only and f['group']!=only:continue
        m=np.asarray([f['bone'][str(j)] for j in ids])
        probe=f['legs'][0]['probe']
        before=m.copy()
        for k,vals in probe['pre'].items():before[ids[int(k)]]=vals
        cloth={}; freeze={}
        for v,w,i,j,g in surfaces:
            skin=np.einsum('vbzc,vc,vb->vz',m[i],v,w,optimize=False)
            frozen=None
            for key in g:
                ix=j[g[key]]
                cloth[key]=skin[ix]
                if key in ('back_drape','other_cloth','shoulder_cloth'):
                    if frozen is None:frozen=np.einsum('vbzc,vc,vb->vz',before[i],v,w,optimize=False)
                    freeze[key]=frozen[ix]
        hit={}; off={}
        def add(name,data,fr=None):
            if data[1]:hit[name]=data
            if fr is not None and fr[1]:off[name]=fr
        for s in ['L','R']:
            boot=cloth['boot_'+s]
            for c in ['back_drape','belt','other_cloth','shoulder_cloth']:
                diff=exact_tally(boot,freeze[c]) if c in freeze else None
                add(f'{s}_boot~{c}',exact_tally(boot,cloth[c]),diff)
            add(f'{s}_calf~own_thigh',exact_tally(cloth['calf_'+s],cloth['thigh_'+s]))
        add('L_boot~R_boot',exact_tally(cloth['boot_L'],cloth['boot_R']))
        for j,v in enumerate(f['hand']):
            if not hands[j].size:continue
            a=np.array(v)
            rigid=hands[j]@a[:,:3].T+a[:,3]
            for s in ['L','R']:
                add(f'{s}_boot~S04_hand_{j}',exact_tally(cloth['boot_'+s],rigid))
        both=[('L',cloth['boot_L']),('R',cloth['boot_R'])]
        for s in range(2):
            role='LR'[s]
            for j,b in enumerate(f['box'][s]):
                br=np.array(b)
                key=f'{role}_mech_{BOX_NAMES[j]}'
                for tag,t in both:
                    add(f'{tag}_boot~{key}',check_box(t,br,h[j]))
                for c in ['back_drape','other_cloth','shoulder_cloth']:
                    add(f'{key}~{c}',check_box(cloth[c],br,h[j]),check_box(freeze[c],br,h[j]))
        native=f['native']; knees=0
        floor=[min(v[Ellipsis,1].min() for s,v in both)-header['ground']]
        leg=f['legs']
        pose_z=f['t']
        roots=probe['world_root']
        if abs(roots[2]-leg[0]['travel'])>5e-6:raise ValueError("world skeleton travel differs from audit")
        act=np.asarray(probe['world_treads'])
        desired=np.asarray([l['sole'] for l in leg])+np.asarray(roots)
        planted=np.asarray([bool(l['plant']) for l in leg])
        travel_err=np.abs(act-desired).max()
        maybe=(act[:,1]-header['ground'])
        diag=probe['native']
        yield {'group':f['group'],'k':f['k'],'t':round(f['t'],6),'clip_t':round(f['clip_t'],6),'mode':f['mode'],'queued':f['queued'],
          'speed':f['world_speed'],'world_travel':float(roots[2]),'trace':hit,'offdiag':off,'boots_floor':float(floor[0]),
          'ankle_rise':min(x['rise'] for x in native),'flex':min(x['flex'] for x in native),
          'treads':act.tolist(),'planned_treads_error':float(travel_err),'sole_clearance':maybe.tolist(),'plant':planted.tolist(),
          'qdelta':diag['q_m'],'pjdelta':diag['pj_m'],'qname':diag['q_bone'],'pjname':diag['pj_bone'],'q_deg':diag['q_deg'],'pj_deg':diag['pj_deg'],'ticks':diag['callbacks'],
          'solver_error':max(o['err'] for o in leg),'q_tips':diag['tips']}

def family(a):
    if '~back_drape' in a:return 'ext/drape' if '_mech_' in a else 'native/drape'
    if 'boot~' in a and '_mech_' in a:return 'native/ext'
    if 'boot~R_boot' in a:return 'boot/boot'
    if '~own_thigh' in a:return 'boot/own thigh'
    if '~S04_hand_' in a:return 'boot/S04hand'
    if '_mech_' in a:return 'ext/other cloth'
    return 'boot/other cloth'
def where(x):
    return [x['k'],x['t'],x['mode'],x['clip_t']]
def describe(rows):
    trace=defaultdict(lambda:[])
    off=defaultdict(lambda:[])
    phase=defaultdict(lambda:[])
    budget={'slip':(0,None),'sole_error':(0,None),'lowest_swing':(999,None),'plant_geom':(0,None),'reach':(0,None),'last_support':(999,None)}
    prev=[None,None]
    stance=flights=flat_misses=walking=0
    dynamic_only=defaultdict(int); no_spring_only=defaultdict(int)
    support_frames=[]
    land_jump=(0,None)
    pair_at_max={}
    transient_air=0
    for index,x in enumerate(rows):
        a=x['trace']; b=x['offdiag']; families={family(s) for s in a}; other={family(s) for s in b}
        for f in set(families)|set(other):
            cur=[n for k,n in a.items() if family(k)==f]
            old=[n for k,n in b.items() if family(k)==f]
            ac=sum(n[0] for n in cur); near=sum(n[1] for n in cur)
            oc=sum(n[0] for n in old); on=sum(n[1] for n in old)
            if ac or near:trace[f].append((ac,near,where(x),[k for k,v in a.items() if v[0] and family(k)==f]))
            if oc or on:off[f].append((oc,on,where(x)))
            if f in ['ext/drape','native/drape','ext/other cloth','boot/other cloth']:
                if ac and not oc:dynamic_only[f]+=1
                if oc and not ac:no_spring_only[f]+=1
        delta=np.asarray(x['sole_clearance'])
        num_good=sum(v and abs(b)<=.010 for v,b in zip(x['plant'],delta))
        support_frames.append((x['mode'],num_good))
        walking+=x['mode'] in [0,1]
        if num_good:stance+=1
        elif x['mode'] in [0,1]:flat_misses+=1
        elif (delta>.010).all() and not any(x['plant']):flights+=1
        elif not any(x['plant']):transient_air+=1
        for j,fp in enumerate(x['treads']):
            dxz=np.asarray(fp)[[0,2]]
            if x['plant'][j]:
                if prev[j] is None:
                    if index:
                        a0=np.array(rows[index-1]['treads'][j])[[0,2]]
                        step=float(np.linalg.norm(dxz-a0))
                        if step>land_jump[0]:land_jump=(step,where(x))
                    prev[j]=dxz
                shift=float(np.linalg.norm(dxz-prev[j]))
                if shift>budget['slip'][0]: budget['slip']=(shift,where(x))
                if abs(delta[j])>budget['sole_error'][0]:budget['sole_error']=(abs(delta[j]),where(x))
            else:
                if delta[j]<budget['lowest_swing'][0]:budget['lowest_swing']=(delta[j],where(x))
                prev[j]=None
        for key,val in [('plant_geom',x['planned_treads_error']),('reach',x['solver_error'])]:
            if val>budget[key][0]:budget[key]=(val,where(x))
    print('ACTUAL / margin / dyn-only: frames')
    for f in sorted(trace):
        here=trace[f]
        prev=off[f]
        peak=sorted(here,key=lambda x:-x[0])[0]
        print(f,'actual',sum(x[0]>0 for x in here),'near',len(here),'bind-only actual',sum(x[0]>0 for x in prev),
          'dyn-only',dynamic_only[f],'bind-only/reversed',no_spring_only[f],'worst',peak)
    print('any true collision', sum(any(v[0] for v in x['trace'].values()) for x in rows),
      'any near',sum(bool(x['trace']) for x in rows),'actual walk/idle support',walking-flat_misses,'/',walking,
      'all support frames',stance,'flight visible >10 mm',flights,'no labelled support, near ground',transient_air)
    for n,(m,whereat) in budget.items():
        if whereat is not None:print(n,round(m*1e3,5),'mm',whereat)
    print('landing horiz one step',round(land_jump[0]*1e3,2),'mm',land_jump[1])
    print('source knees min flex',min(x['flex'] for x in rows),'min native calf rise mm',min(x['ankle_rise'] for x in rows)*1e3,
      'native min height mm',min(x['boots_floor'] for x in rows)*1e3)
    print('SPRING',len(rows),'sequential',all(b['ticks']==a['ticks']+1 for a,b in itertools.pairwise(rows)),
      'q mean/max mm',np.mean([x['qdelta'] for x in rows])*1e3,max(x['qdelta'] for x in rows)*1e3,
      'PJ mean/max mm',np.mean([x['pjdelta'] for x in rows])*1e3,max(x['pjdelta'] for x in rows)*1e3,
      'course m',rows[0]['world_travel'],rows[-1]['world_travel'])
    change=[]
    for a,b in itertools.pairwise(rows):
        if a['mode']!=b['mode']:change.append(where(b))
    if change:print('actual clip changes',change)
    return {}

p=Path(sys.argv[1]); only=sys.argv[2] if len(sys.argv)>2 else ''
allrows=defaultdict(list)
for x in frames(p,only): allrows[x['group']].append(x)
out=p.with_name(p.stem+'-event-data'+('-'+only if only else '')+'.json')
out.write_text(json.dumps(allrows,ensure_ascii=False,separators=(',',':')),encoding='utf-8')
for g,r in allrows.items():
    print('\n'+g,len(r),'first',where(r[0]),'last',where(r[-1]))
    describe(r)
