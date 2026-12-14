#!/usr/bin/env python3
"""Build a separate 55%-scale short-trunk study from the existing stylized horse.

Foreleg and Amber harness poses stay anchored. Only trunk Z, the rear base's
placement, and the four axial joints' position channels change. Source
rotations, leg chain translations, materials, topology and skin weights stay.
"""
import argparse
from pathlib import Path

import numpy as np

from build_centaur_prototype import FLOAT, Glb


AXIAL = ('Hips_01', 'Spine_02', 'Spine1_03', 'Spine2_04')
WITHERS = 'Spine3_05'
CUT_CM = 14.3  # Raw authoring centimetres: 7.865 cm at preview scale .0055.
BLEND_START = 2.0
BLEND_END = 72.0


def shift_profile(z):
    t = np.clip((z - BLEND_START) / (BLEND_END - BLEND_START), 0., 1.)
    return 1. - t*t*(3.-2.*t)


def quat_matrices(q):
    q = np.asarray(q, dtype=np.float64)
    q = q / np.linalg.norm(q, axis=-1, keepdims=True)
    x,y,z,w = np.moveaxis(q, -1, 0)
    return np.stack([
        1.-2.*(y*y+z*z),2.*(x*y-z*w),2.*(x*z+y*w),
        2.*(x*y+z*w),1.-2.*(x*x+z*z),2.*(y*z-x*w),
        2.*(x*z-y*w),2.*(y*z+x*w),1.-2.*(x*x+y*y)
    ], axis=-1).reshape(q.shape[:-1]+(3,3))


def sample(g, channel, kind, times):
    source_t = g.acc(channel['input']).ravel()
    v = g.acc(channel['output']).astype(np.float64)
    if kind == 'translation':
        return np.column_stack([np.interp(times,source_t,u) for u in v.T])
    assert channel.get('interpolation','LINEAR')=='LINEAR'
    i = np.clip(np.searchsorted(source_t,times,side='right')-1,0,len(source_t)-2)
    f = (np.clip(times,source_t[0],source_t[-1])-source_t[i])/(source_t[i+1]-source_t[i])
    q1,q2 = v[i],v[i+1]
    dot = np.einsum('ni,ni->n',q1,q2)
    q2 = np.where(dot[:,None]<0,-q2,q2)
    theta = np.arccos(np.clip(np.abs(dot),0.,1.))
    weight = np.sin(theta)
    near = weight < 1e-5
    w1 = np.where(near,1.-f,np.sin((1.-f)*theta)/np.where(near,1.,weight))
    w2 = np.where(near,f,np.sin(f*theta)/np.where(near,1.,weight))
    return w1[:,None]*q1+w2[:,None]*q2


class PoseReader:
    def __init__(self,g,clip=None,times=None):
        self.g=g
        self.times=times
        self.nodes=g.j['nodes']
        self.parent={c:p for p,n in enumerate(self.nodes) for c in n.get('children',[])}
        self.tracks={} if clip is None else {(c['target']['node'],c['target']['path']):
            clip['samplers'][c['sampler']] for c in clip['channels']}
        self.cache={}

    def local(self,i):
        node=self.nodes[i]
        if 'matrix'in node:
            return np.array(node['matrix']).reshape(4,4).T
        q=np.array(node.get('rotation',[0.,0.,0.,1.]))
        t=np.array(node.get('translation',[0.,0.,0.]))
        scale=np.array(node.get('scale',[1.,1.,1.]))
        for kind in ('rotation','translation'):
            track=self.tracks.get((i,kind))
            if track is None:continue
            v=sample(self.g,track,kind,self.times)
            if kind=='rotation':q=v
            else:t=v
        count=() if self.times is None else (len(self.times),)
        out=np.broadcast_to(np.eye(4),count+(4,4)).copy()
        out[...,:3,:3]=quat_matrices(q)*scale
        out[...,:3,3]=t
        return out

    def global_pose(self,i):
        if i not in self.cache:
            local=self.local(i)
            p=self.parent.get(i)
            self.cache[i]=local if p is None else self.global_pose(p)@local
        return self.cache[i]


def transform_mesh(g,cut):
    for mesh in g.j['meshes']:
        for p in mesh['primitives']:
            attrs=p['attributes']
            v=g.acc(attrs['POSITION']); z=v[:,2].copy()
            s=shift_profile(z)
            if not np.any(s):continue
            param=np.clip((z-BLEND_START)/(BLEND_END-BLEND_START),0.,1.)
            dz=1.-cut*6.*param*(1.-param)/(BLEND_END-BLEND_START)
            assert np.min(dz)>.35,'axial warp must stay monotone'
            v[:,2]+=cut*s
            attrs['POSITION']=g.add(v,'VEC3',bounds=True,target=34962)
            changed=dz!=1.
            if not np.any(changed):continue
            for k in ('NORMAL','TANGENT'):
                if k not in attrs:continue
                n=g.acc(attrs[k]); r=n[changed,:3].copy()
                r[:,2]*=(1./dz[changed]) if k=='NORMAL' else dz[changed]
                n[changed,:3]=r/np.linalg.norm(r,axis=1,keepdims=True)
                attrs[k]=g.add(n,'VEC3' if k=='NORMAL' else 'VEC4',target=34962)


def heading(pose,withers):
    # Forward axis yaw turns with the horse; never tilt offsets up/down. With Y
    # locked, the contact heights and the lifts of the original gait are retained.
    f=pose.global_pose(withers)[...,:3,1].copy()
    f[...,1]=0.
    return f/np.linalg.norm(f,axis=-1,keepdims=True)


def local_offset(pose,k,desired):
    p=pose.parent[k]
    d=desired[k]-desired.get(p,0.)
    inv_parent=np.linalg.inv(pose.global_pose(p)[...,:3,:3])
    return (inv_parent@d[...,None])[...,0]


def make_short(source,dest,cut=CUT_CM):
    assert 0.<cut<=24.,'outside validated trunk length range'
    g=Glb(source)
    names={n.get('name'):i for i,n in enumerate(g.j['nodes'])}
    axial=[names[n] for n in AXIAL]; withers=names[WITHERS]
    skin=g.j['skins'][0]; joints=skin['joints']
    ibm=g.acc(skin['inverseBindMatrices']).astype(np.float64).reshape(-1,4,4).transpose(0,2,1)
    bind=np.linalg.inv(ibm)
    # Classify using the actual skin bind, not the source's first animation frame.
    length={k:cut*shift_profile(bind[joints.index(k),2,3]) for k in axial}
    length[withers]=0.
    rest=PoseReader(g)
    h=heading(rest,withers)
    assert h[2]>.98,'unexpected source bind heading'
    desired={k:h*d for k,d in length.items()}
    rest_delta={k:local_offset(rest,k,desired) for k in [*axial,withers]}
    # The final local step cancels its parent's shift; the world socket is fixed.
    # Moving a bone bind means offsetting all descendants unless they belong to a
    # separately placed axial branch (e.g. the entire front leg stays at 0).
    for j,k in enumerate(joints):
        p=k
        while p not in length and p in rest.parent:p=rest.parent[p]
        bind[j,2,3]+=length.get(p,0.)
    skin['inverseBindMatrices']=g.add(np.linalg.inv(bind).transpose(0,2,1).reshape(-1,16),'MAT4')
    transform_mesh(g,cut)
    animation=g.j['animations'][0]; assert animation['name']=='Take 001'
    input_key=next(animation['samplers'][c['sampler']]['input'] for c in animation['channels']
        if c['target']['node']==withers and c['target']['path']=='rotation')
    times=g.acc(input_key).ravel()
    pose=PoseReader(g,animation,times)
    direction=heading(pose,withers)
    intended={k:direction*d for k,d in length.items()}
    pending=[]
    for k in (*axial,withers):
        key=(k,'translation')
        offset=local_offset(pose,k,intended)
        if np.max(np.abs(offset))<1e-8:continue
        new_out=sample(g,pose.tracks[key],'translation',times)+offset
        pending.append((pose.tracks[key],new_out))
    for s,new_out in pending:
        s['input']=input_key
        s['output']=g.add(new_out,'VEC3',FLOAT)
    for k,d in rest_delta.items():
        if np.max(np.abs(d))>1e-8:
            node=g.j['nodes'][k]
            node['translation']=(np.asarray(node.get('translation',[0.,0.,0.]))+d).tolist()
    g.j['asset'].setdefault('extras',{})['short_length_study']={
        'authoring_z_shift_cm':cut,'preview_scale':.0055,
        'method':'Shorter axial trunk, front anchor held; rear offset follows horizontal heading and is applied to baked translations and inverse binds. No scale imposed on limbs.'}
    g.write(dest)
    print('Short version: rear translation cm',cut,'axial position tracks',len(pending),
          'skin joints',len(joints),'key times',len(times),'->',dest)


def main():
    args=argparse.ArgumentParser(description=__doc__)
    args.add_argument('--base',type=Path,required=True,help='Temporary unshortened build intermediate')
    args.add_argument('--out',type=Path,default=Path(__file__).with_name('centaur_horse_short.glb'))
    args.add_argument('--cut-cm',type=float,default=CUT_CM)
    t=args.parse_args()
    if t.base.resolve()==t.out.resolve():args.error('base and output must be different files')
    make_short(t.base,t.out,t.cut_cm)


if __name__=='__main__':
    main()
