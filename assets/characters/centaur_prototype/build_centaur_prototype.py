#!/usr/bin/env python3
"""Build the isolated Amber centaur studies from local, unmodified GLB/VRM sources."""
import argparse, copy, io, json, math, os, struct
from pathlib import Path
import numpy as np
from PIL import Image, ImageFilter

FLOAT = 5126
USHORT = 5123
UINT = 5125
TYPES = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4, "MAT4": 16}
DT = {5120: 'i1', 5121:'u1', 5122:'<i2', 5123:'<u2', 5125:'<u4', 5126:'<f4'}
CHUNK_JSON=0x4E4F534A
CHUNK_BIN=0x004E4942
AMBER_WAIST_Y=0.812
HORSE_CENTER=(0.0,152.0,103.0)
HORSE_CUT_Y=153.
HORSE_CUT_SLOPE=.33

class Glb:
 def __init__(self, path=None):
  if path is None:
   self.j={'asset':{'version':'2.0','generator':'Centaur prototype'},'bufferViews':[],'accessors':[],'buffers':[{'byteLength':0}]}
   self.buf=bytearray()
   return
  with open(path,'rb') as f:
   magic,version,size=struct.unpack('<4sII',f.read(12))
   n,ty=struct.unpack('<II',f.read(8))
   assert magic==b'glTF' and version==2 and ty==CHUNK_JSON
   self.j=json.loads(f.read(n)); n,ty=struct.unpack('<II',f.read(8)); assert ty==CHUNK_BIN
   self.buf=bytearray(f.read(n))
 def view(self, v, c, t, off=0):
  view=self.j['bufferViews'][v]
  fmt=np.dtype(t)
  stride=view.get('byteStride',fmt.itemsize*c[1])
  if len(self.buf)==0:
   return np.zeros(c,dtype=fmt)
  return np.ndarray(c,dtype=fmt,buffer=self.buf,offset=view.get('byteOffset',0)+off,strides=(stride,fmt.itemsize)).copy()
 def acc(self, i):
  x=self.j['accessors'][i]; c=x['count'],TYPES[x['type']]; dt=DT[x['componentType']]
  a=self.view(x['bufferView'],c,dt,x.get('byteOffset',0)) if 'bufferView'in x else np.zeros(c,dtype=dt)
  s=x.get('sparse')
  if s:
   p=s['indices']; q=s['values']
   indexes=self.view(p['bufferView'],(s['count'],1),DT[p['componentType']],p.get('byteOffset',0)).ravel()
   a[indexes]=self.view(q['bufferView'],(s['count'],c[1]),dt,q.get('byteOffset',0))
  if x.get('normalized'):
   m=np.iinfo(a.dtype)
   a=np.clip(a.astype(np.float32)/m.max,-1 if m.min<0 else 0,1)
  return a
 def push(self,a,target=None):
  self.buf.extend(b'\0'*((-len(self.buf))%4))
  start=len(self.buf); self.buf.extend(a)
  v={'buffer':0,'byteOffset':start,'byteLength':len(a)}
  if target is not None:v['target']=target
  dst=self.j['bufferViews']; dst.append(v); return len(dst)-1
 def add(self,a,ty,ct=FLOAT,bounds=False,target=None,sparsify=False):
  a=np.ascontiguousarray(a,dtype=DT[ct]); a=a.reshape(-1,TYPES[ty])
  item={'componentType':ct,'count':len(a),'type':ty}
  if bounds:
   item['min']=a.min(axis=0).tolist()
   item['max']=a.max(axis=0).tolist()
  changes=np.flatnonzero(np.any(a!=0,axis=1)) if sparsify else np.arange(len(a))
  if sparsify and len(changes)<len(a)*.45 and len(changes)>0:
   it=USHORT if a.shape[0]<65536 else UINT
   item['sparse']={'count':int(len(changes)),
    'indices':{'componentType':it,'bufferView':self.push(changes.astype(DT[it]).tobytes())},
    'values':{'bufferView':self.push(a[changes].tobytes())}}
  elif len(changes)>0 or not sparsify:
   item['bufferView']=self.push(a.tobytes(),target)
  self.j['accessors'].append(item); return len(self.j['accessors'])-1
 def write(self,path):
  ja=self.j
  used=set()
  for m in ja.get('meshes',[]):
   for p in m.get('primitives',[]):
    used.update(p['attributes'].values())
    if 'indices'in p:used.add(p['indices'])
    for tar in p.get('targets',[]):used.update(tar.values())
  for s in ja.get('skins',[]):
   if 'inverseBindMatrices'in s:used.add(s['inverseBindMatrices'])
  for a in ja.get('animations',[]):
   for s in a['samplers']:used.update([s['input'],s['output']])
  remap={i:n for n,i in enumerate(sorted(used))}
  for m in ja.get('meshes',[]):
   for p in m['primitives']:
    p['attributes']={k:remap[v] for k,v in p['attributes'].items()}
    if 'indices'in p:p['indices']=remap[p['indices']]
    if 'targets'in p:p['targets']=[{k:remap[v] for k,v in x.items()} for x in p['targets']]
  for s in ja.get('skins',[]):
   if 'inverseBindMatrices'in s:s['inverseBindMatrices']=remap[s['inverseBindMatrices']]
  for a in ja.get('animations',[]):
   for s in a['samplers']:s['input']=remap[s['input']];s['output']=remap[s['output']]
  ja['accessors']=[ja['accessors'][i] for i in sorted(used)]
  refs=[(x,'bufferView') for x in ja.get('images',[]) if 'bufferView'in x]
  for a in ja['accessors']:
   if 'bufferView'in a:refs.append((a,'bufferView'))
   if 'sparse'in a:refs.extend([(a['sparse']['indices'],'bufferView'),(a['sparse']['values'],'bufferView')])
  bmap={}; vb=bytearray(); views=[]
  for r,key in refs:
   n=r[key]
   if n not in bmap:
    src=ja['bufferViews'][n]
    vb.extend(b'\0'*((-len(vb))%4))
    dst=src.copy(); begin=src.get('byteOffset',0)
    dst['byteOffset']=len(vb); views.append(dst)
    bmap[n]=len(views)-1
    vb.extend(self.buf[begin:begin+src['byteLength']])
   r[key]=bmap[n]
  ja['bufferViews']=views; ja['buffers']=[{'byteLength':len(vb)}]
  jb=json.dumps(ja,ensure_ascii=False,separators=(',',':')).encode('utf-8')
  jb+=b' '*((-len(jb))%4); vb.extend(b'\0'*((-len(vb))%4))
  with open(path,'wb') as f:
   f.write(struct.pack('<4sII',b'glTF',2,28+len(jb)+len(vb)))
   f.write(struct.pack('<II',len(jb),CHUNK_JSON)); f.write(jb)
   f.write(struct.pack('<II',len(vb),CHUNK_BIN)); f.write(vb)

def norm(v):
 n=float(np.linalg.norm(v))
 return v/n if n>1e-14 else v

def boneset(model, roots):
 j=model.j['nodes']; result=set()
 def collect(i):
  result.add(i)
  for n in j[i].get('children',[]):collect(n)
 for r in roots:collect(r)
 return result

def combine_weights(j0,w0,j1=None,w1=None,t=0.,transfer=0.,neck=None,withers=0):
 table={}
 for j,w in zip(j0,w0):
  if w>1e-8:table[int(j)]=table.get(int(j),0.)+float(w)*(1.-t)
 if j1 is not None:
  for j,w in zip(j1,w1):
   if w>1e-8:table[int(j)]=table.get(int(j),0.)+float(w)*t
 if transfer>0. and neck is not None:
  moved=0.
  for k in tuple(table):
   if k in neck:
    q=table[k]*transfer; table[k]-=q; moved+=q
  if moved>0.:table[withers]=table.get(withers,0.)+moved
 best=sorted(table,key=lambda k:(-table[k],k))[:4]
 ws=[table[k] for k in best]; total=sum(ws)
 if total<1e-10:best=[withers];ws=[1.];total=1.
 return np.array(best+[0]*(4-len(best)),dtype=np.uint16),np.array([w/total for w in ws]+[0.]*(4-len(best)),dtype=np.float32)

def cut(g, prim, signed_fn, horse_neck=None, withers=0, seal=False, label=""):
 src={k:g.acc(i) for k,i in prim['attributes'].items()}
 pos=src['POSITION']; count=len(pos)
 tri=g.acc(prim['indices']).astype(int).reshape(-1,3)
 targets=[{k:g.acc(i) for k,i in t.items()} for t in prim.get('targets',[])]
 dist=np.array(signed_fn(src),float)
 inside=dist<=1e-7
 if inside.all() and horse_neck is None:return prim
 used=[]; index={}; edge_index={}; edges=set(); out=[]
 coeffs=[]; new_pos=[]
 def vertex(a,b=None,fac=0.):
  key=(a,b) if b is not None else (a,)
  if key in index:return index[key]
  n=len(used); index[key]=n; used.append(key)
  coeffs.append(fac)
  new_pos.append(pos[a].astype(float) if b is None else pos[a]*(1-fac)+pos[b]*fac)
  return n
 def crossing(a,b):
  if a>b:a,b=b,a
  key=(a,b)
  if key in edge_index:return edge_index[key]
  t=np.clip(float(dist[a]/(dist[a]-dist[b])),0.,1.)
  n=vertex(a,b,t); edge_index[key]=n; edges.add(n); return n
 for t in tri:
  polygon=[]; last=int(t[-1])
  for current in t:
   current=int(current)
   if bool(inside[current])!=bool(inside[last]):polygon.append(crossing(current,last))
   if inside[current]:polygon.append(vertex(current))
   last=current
  for i in range(1,len(polygon)-1):
   if len({polygon[0],polygon[i],polygon[i+1]})==3:
    out.extend((polygon[0],polygon[i],polygon[i+1]))
 if not out:return None
 attrs={k:[] for k in src}
 def blend(a,b,f,key,source):
  x=source[key][a].astype(float)
  if b is None:return x
  return x*(1.-f)+source[key][b]*f
 for n,key in enumerate(used):
  a=key[0]; b=key[1] if len(key)>1 else None; f=coeffs[n]
  for k in attrs:
   if k in ["WEIGHTS_0","JOINTS_0"]:continue
   p=blend(a,b,f,k,src)
   if b is not None and k=="NORMAL":p=norm(p)
   if b is not None and k=="TANGENT":p=np.r_[norm(p[:3]), 1. if p[3]>=0. else -1.]
   attrs[k].append(p)
  if "JOINTS_0"in src:
   if horse_neck is not None:
    v=new_pos[n]; sd=v[1]+HORSE_CUT_SLOPE*(v[2]-104.)-HORSE_CUT_Y
    fz=np.clip((v[2]-68.)/14.,0.,1.)
    t=np.clip((sd+13.)/13.,0.,1.)
    transfer=float(t*t*(3-2*t)*fz)
   else:transfer=0.
   j=src["JOINTS_0"]; w=src["WEIGHTS_0"]
   aa,bb=combine_weights(j[a],w[a],j[b] if b is not None else None,w[b] if b is not None else None,f,transfer,horse_neck,withers)
   attrs["JOINTS_0"].append(aa);attrs["WEIGHTS_0"].append(bb)
 if seal and edges:
  # Small, separately shaded cap across the real neck opening; the collar covers it.
  # Exact stitched ring points share the same transformed edge skin values as the visible body.
  edge=sorted(edges); inside_pos=np.array([new_pos[i] for i in edge]); center=(inside_pos.min(axis=0)+inside_pos.max(axis=0))*.5
  angle=np.arctan2(inside_pos[:,2]-center[2],inside_pos[:,0]-center[0]); each=[edge[i] for i in np.argsort(angle)][::-1]
  cap={'POSITION':[center], 'NORMAL':[norm(np.array([0.,1.,HORSE_CUT_SLOPE]))], 'TEXCOORD_0':[[.5,.5]],'JOINTS_0':[[withers,0,0,0]],'WEIGHTS_0':[[1.,0,0,0]]}
  for n in each:
   cap['POSITION'].append(attrs['POSITION'][n]); cap['NORMAL'].append(cap['NORMAL'][0])
   v=new_pos[n]; cap['TEXCOORD_0'].append([.5+(v[0]-center[0])*.04,.5+(v[2]-center[2])*.02])
   cap['JOINTS_0'].append(attrs['JOINTS_0'][n]); cap['WEIGHTS_0'].append(attrs['WEIGHTS_0'][n])
  ids=[]
  for i in range(1,len(each)+1):ids.extend([0,i,i+1 if i<len(each) else 1])
  cap_prim={'mode':4,'material':len(g.j['materials']),
    'attributes':{k:g.add(v,'VEC'+str(np.asarray(v).shape[1]),USHORT if k=="JOINTS_0" else FLOAT,k=="POSITION",34962) for k,v in cap.items()},
    'indices':g.add(ids,'SCALAR',USHORT,True,34963)}
 else:cap_prim=None
 result=prim.copy()
 result['indices']=g.add(out,'SCALAR',USHORT if len(used)<65536 else UINT,True,34963)
 result['attributes']={k:g.add(a,g.j['accessors'][prim['attributes'][k]]['type'],USHORT if k=="JOINTS_0" else FLOAT,k=="POSITION",34962) for k,a in attrs.items()}
 if targets:
  src_idx=np.array([key[0] for key in used]); other=np.array([key[-1] for key in used]); f=np.asarray(coeffs,dtype=np.float32)[:,None]
  result['targets']=[{k:g.add(v[src_idx]*(1-f)+v[other]*f,'VEC3',FLOAT,k=="POSITION",None,True) for k,v in row.items()} for row in targets]
 print(label,len(tri),'->',len(out)//3,'triangles',count,'->',len(used),'verts',len(edges),'actual seam-boundary points')
 if cap_prim:return [result,cap_prim]
 return result

def srgb(hexcolor):
 rgb=[int(hexcolor[i:i+2],16)/255 for i in (0,2,4)]
 return [c/12.92 if c<=.04045 else ((c+.055)/1.055)**2.4 for c in rgb]+[1.]

def material(name,color,rough=.75,metal=0.):
 return {'name':name,'pbrMetallicRoughness':{'baseColorFactor':srgb(color),'roughnessFactor':rough,'metallicFactor':metal}}

def tail_paint(g):
 # The original card image samples a nearly constant 41%-alpha hide texture.
 # Author a UV-specific diffuse/opacity layer from scratch, preserving the geometry and weighted tail.
 # Raw source glTF tail UV V=1 is rump attachment, V=0 is the hanging tip.
 n=512
 v,u=np.mgrid[0:1:complex(0,n),0:1:complex(0,n)]
 rng=np.random.default_rng(74)
 alpha=np.zeros((n,n),float)
 shade=np.zeros((n,n),float)
 aa=1.40/n
 center=.50+.018*np.sin(v*7.)
 widen=.16+.75*np.power(v,.54)
 for k in range(81):
  d=(k/80.-.5)*.94
  sway=rng.uniform(.004,.025)*np.sin((1-v)*(3.0+rng.uniform(.3,3.0))+rng.uniform(0,2*math.pi))
  s=center+d*widen+sway*(.36+.64*(1-v))
  tip=float(np.clip(.028 + 1.04*abs(d)**1.63 + rng.uniform(-.04,.095),.001,.45))
  if k%9==0 and abs(d)<.39:tip*=.40
  width=rng.uniform(.0045,.0125)*(.62+.38*v)
  narrow=np.clip((v-tip)/.14,0.,1.)**.63
  distance=width*narrow-np.abs(u-s)
  edge=np.clip(.5+distance/aa,0.,1.)*np.clip((v-tip)*n,0.,1.)
  alpha=np.maximum(alpha,edge)
  shade=np.maximum(shade,edge*rng.uniform(.10,1.))
 # Large topology is matte, warm and less contrasted than the original translucent cards.
 shade=.17+.63*shade+.11*np.sin(u*70.+v*2.)
 gray=(.83+.17*np.power(v,.48))
 rgb=np.stack([(32.+39.*shade)*gray,(21.+30.*shade)*gray,(19.+25.*shade)*gray],axis=-1)
 rgba=np.dstack([np.clip(rgb,0,255).astype(np.uint8),np.round(255*np.clip(alpha,0,1)).astype(np.uint8)])
 stream=io.BytesIO()
 Image.fromarray(rgba,'RGBA').save(stream,format='PNG',optimize=True)
 texture_id=g.j['materials'][1]['pbrMetallicRoughness']['baseColorTexture']['index']
 image_id=g.j['textures'][texture_id]['source']
 g.j['images'][image_id]={'name':'Centaur_Tail_Fibers','bufferView':g.push(stream.getvalue()),'mimeType':'image/png'}
 hair=g.j['materials'][1]
 hair['alphaMode']='MASK'; hair['alphaCutoff']=.43
 hair['pbrMetallicRoughness']['roughnessFactor']=.82
 hair['pbrMetallicRoughness']['metallicFactor']=0.
 hair.pop('normalTexture',None)




def smooth_band(lo,hi,v):
 t=np.clip((v-lo)/(hi-lo),0.,1.)
 return t*t*(3.-2.*t)


def cute_barrel(v):
 """Sculpt only the horse's trunk in original source centimetres, not the rig."""
 x,y,z=np.asarray(v,dtype=np.float64).T
 # The belly blends well behind the shoulder rather than creating a steep kink.
 mid=smooth_band(-6,25,z)*(1.-smooth_band(54,75,z))
 fore=smooth_band(43,68,z)*(1.-smooth_band(88,110,z))
 front_height=(1.-smooth_band(115,139,y))
 under=smooth_band(70,86,y)*(1.-smooth_band(91,147,y))
 barrel=smooth_band(-11,18,z)*(1.-smooth_band(54,79,z))
 rump=smooth_band(-53,-33,z)*(1.-smooth_band(-9,20,z))
 pin_tail=(1.-(1.-smooth_band(10,21,np.abs(x)))*(1.-smooth_band(-32,-16,z))*smooth_band(126,140,y))
 broad=smooth_band(75,121,y)
 high_haunch=smooth_band(104,135,y)
 high_withers=smooth_band(97,119,y)
 # Cut plane pins the cloth interface; central rump fill fades toward tail root.
 guard=(1.-smooth_band(-18,-4,y+HORSE_CUT_SLOPE*(z-104.)-HORSE_CUT_Y))
 shallow_chest=fore*(.36*broad+.64*high_withers)*front_height
 arch,front,waist,hip,crown=(19.5,9.1,.219,.192,4.0)
 flank=waist*barrel*broad+hip*rump*high_haunch+.122*shallow_chest
 rise=(arch*mid+front*fore*(1.-mid)**.8*front_height)*under
 fall=crown*rump*smooth_band(126,155,y)*pin_tail
 nose=smooth_band(92,116,z)*smooth_band(70,99,y)*(1.-smooth_band(112,137,y))
 flank+=.16*nose
 rise+=6.5*nose
 z=z-8.6*nose*guard
 return np.stack([x*(1.-flank*guard), y+(rise-fall)*guard, z],axis=1)


def sculpt_cute_horse(g,body):
 a=body['attributes']
 v=g.acc(a['POSITION']).astype(np.float64)
 p=cute_barrel(v)
 step=.020
 dv=step*np.eye(3)
 jac=np.stack([(cute_barrel(v+i)-cute_barrel(v-i))/(2*step) for i in dv],axis=-1)
 assert np.min(np.linalg.det(jac))>.29, ('barrel transform folded',np.min(np.linalg.det(jac)),v[np.argmin(np.linalg.det(jac))])
 moved=np.any(np.abs(v-p)>1e-7,axis=1)
 assert np.all((v[:,2]==p[:,2])|(v[:,2]>92.)), 'touched stride length outside chest'
 assert not np.any(moved & (v[:,1]<=70)), 'limb or hooves changed'
 cutdist=v[:,1]+HORSE_CUT_SLOPE*(v[:,2]-104.)-HORSE_CUT_Y
 assert not np.any(moved & (cutdist>=-4)), 'worked across the original seam'
 a['POSITION']=g.add(p,'VEC3',bounds=True,target=34962)
 def rows_norm(xs):
  return xs/np.maximum(np.linalg.norm(xs,axis=1,keepdims=True),1e-14)
 n=None
 if 'NORMAL'in a:
  n=g.acc(a['NORMAL'])
  n[moved]=rows_norm(np.einsum('nij,nj->ni',np.linalg.inv(jac[moved]).transpose(0,2,1),n[moved]))
  a['NORMAL']=g.add(n,'VEC3',target=34962)
 if 'TANGENT'in a:
  t=g.acc(a['TANGENT'])
  tt=np.einsum('nij,nj->ni',jac[moved],t[moved,:3])
  if n is not None:tt-=np.sum(tt*n[moved],axis=1)[:,None]*n[moved]
  t[moved,:3]=rows_norm(tt)
  a['TANGENT']=g.add(t,'VEC4',target=34962)
 print('Centaur coat silhouette:',np.count_nonzero(moved),'trunk vertices; minimal Jacobian det',np.min(np.linalg.det(jac)))


def velvet_coat(g,paint):
 """Remove small mottling while retaining the existing sock and hoof patterns."""
 tex=paint['pbrMetallicRoughness']['baseColorTexture']['index']
 image_id=g.j['textures'][tex]['source']
 image=g.j['images'][image_id]
 view=g.j['bufferViews'][image['bufferView']]
 start=view.get('byteOffset',0)
 im=Image.open(io.BytesIO(g.buf[start:start+view['byteLength']])).convert('RGB')
 # A color gate protects light markings and dark boundaries. Existing UVs stay fixed.
 p=np.asarray(im,dtype=np.float32)/255.
 softened=np.asarray(im.filter(ImageFilter.GaussianBlur(3.5)),dtype=np.float32)/255.
 broad=np.asarray(im.filter(ImageFilter.GaussianBlur(14.0)),dtype=np.float32)/255.
 r,gc,_b=p.transpose(2,0,1)
 lum=p @ np.array([.299,.587,.114],dtype=np.float32)
 broad_lum=broad @ np.array([.299,.587,.114],dtype=np.float32)
 fur=smooth_band(.022,.085,r-gc)*(1.-smooth_band(.51,.75,lum))
 filter_gate=1.-smooth_band(.075,.17,np.abs(lum-broad_lum))
 warm=np.stack([.488+.50*(broad_lum-.32),.285+.48*(broad_lum-.32),.217+.42*(broad_lum-.32)],axis=2)
 body=.65*warm+.27*broad+.08*softened
 result=p+(body-p)*(fur*filter_gate)[:,:,None]
 data=Image.fromarray(np.uint8(np.rint(255*np.clip(result,0,1))),'RGB')
 stream=io.BytesIO(); data.save(stream,format='JPEG',quality=94,subsampling=0)
 g.j['images'][image_id]={'name':'Centaur_Chestnut_Coat','bufferView':g.push(stream.getvalue()),'mimeType':'image/jpeg'}

def make_horse(src,dst, native_chest=False):
 g=Glb(src); pool=g.j['skins'][0]['joints']
 neck={i for i,k in enumerate(pool) if 12<=k<=29}
 withers=pool.index(11)
 body=g.j['meshes'][0]['primitives'][0]
 body,cap=cut(g,body,lambda a:a['POSITION'][:,1]+HORSE_CUT_SLOPE*(a['POSITION'][:,2]-104.)-HORSE_CUT_Y,neck,withers,True,"horse: chest and front four-leg rig")
 if not native_chest:sculpt_cute_horse(g,body)
 g.j['meshes'][0]['primitives']=[body,cap]
 paint=g.j['materials'][0]
 paint['pbrMetallicRoughness']['roughnessFactor']=.74
 paint['normalTexture']['scale']=.065
 velvet_coat(g,paint)
 paint['extensions']['KHR_materials_specular']['specularFactor']=.028
 g.j['materials'].append(material('Horse_Seam_Underlay','543023'))
 g.j['meshes'][1]['primitives'][0]=cut(g,g.j['meshes'][1]['primitives'][0],lambda a:a['POSITION'][:,2]-23.,label="horse: rear tail")
 assert len(g.j['animations'])==1 and g.j['animations'][0]['name']=='Take 001'
 tail_paint(g)
 g.j['asset'].setdefault('extras',{})['modifications']='Centaur prototype: head and upper neck removed, tail retained, chest seam cap and local adapted skin weights. Local stylized barrel and chestnut coat. Original pivot, hoof geometry, skeleton and Take 001 preserved. Godot preview imports the embedded textures directly; the tail uses a newly authored warm opacity texture.'
 g.write(dst)

def make_amber(src,dst):
 g=Glb(src); hu=g.j['extensions']['VRMC_vrm']['humanoid']['humanBones']
 picked=boneset(g,[hu[side+'Shoulder']['node'] for side in ('left','right')])
 indexes=np.array(g.j['skins'][0]['joints']); ptab=np.isin(indexes,list(picked))
 def keep_hands(a):
  d=AMBER_WAIST_Y-a['POSITION'][:,1]
  arm_w=np.where(ptab[a['JOINTS_0']],a['WEIGHTS_0'],0.).sum(axis=1)
  # In the bind rig some fingers sit below the torso cutting line.
  # Exclude the arm, hand and sleeve chain itself from clipping.
  return np.where(arm_w>=.28,-.02,d)
 for mesh in g.j['meshes']:
  mesh['primitives']=[cut(g,p,keep_hands,label="Amber material "+str(p.get('material'))) if p.get('material') in (3,4) else p for p in mesh['primitives']]
  assert all(p is not None for p in mesh['primitives'])
 g.j['asset'].setdefault('extras',{})['modifications']='Preview only: physically clipped lower clothing/body; original humanoid bones, material textures, morph expressions and spring data preserved.'
 g.write(dst)

class Sculpt:
 def __init__(self, g):
  self.b={}; self.g=g
 def p(self,mat,a,b,c,d=None):
  t=self.b.setdefault(mat,[])
  t.extend([a,b,c])
  if d is not None:t.extend([a,c,d])
 def loft(self,mat,rows,section=None,steps=72):
  patch=(0,math.tau) if section is None else section
  a=[patch[0]+i*(patch[1]-patch[0])/steps for i in range(steps+1)]
  for k in range(len(rows)-1):
   for n in range(steps):
    self.p(mat,rows[k](a[n+1]),rows[k](a[n]),rows[k+1](a[n]),rows[k+1](a[n+1]))
 def fabric(self,mat,center,left=True):
  side=1. if left else -1.
  xx,yy,zz=center
  def gear(x,y,z):return(xx+side*x,yy+y,zz+z)
  # Four staggered, softly folded sections, length limited to the horse shoulder.
  sec=[[gear(.000,.032,-.064),gear(.014,.032,-.022),gear(.012,.031,.030),gear(-.006,.026,.052)],
       [gear(.030,-.010,-.069),gear(.059,-.015,-.030),gear(.053,-.025,.026),gear(.029,-.017,.065)],
       [gear(.056,-.065,-.064),gear(.076,-.084,-.022),gear(.072,-.072,.025),gear(.041,-.048,.053)],
       [gear(.057,-.084,-.040),gear(.074,-.111,-.006),gear(.063,-.089,.028),gear(.042,-.059,.039)]]
  for i in range(3):
   for j in range(3):
    a,b,c,d=sec[i][j],sec[i+1][j],sec[i+1][j+1],sec[i][j+1]
    if left:self.p(mat,a,b,c,d)
    else:self.p(mat,d,c,b,a)
  for i in range(3):
   a,b=map(np.array,sec[-1][i:i+2]); rv=np.array([side*.006,.004,0])
   self.p(3,a,b,b+rv,a+rv)
 def stud(self,center,rx=.012,ry=.011,depth=.009,mat=3):
  x,y,z=center; a=(x,y+ry,z); b=(x+rx,y,z); c=(x,y-ry,z); d=(x-rx,y,z); m=(x,y,z+depth)
  for o,p in [(a,b),(b,c),(c,d),(d,a)]:self.p(mat,o,p,m)
 def write(self,path):
  mats=[]
  for i,items in sorted(self.b.items()):
   a=np.asarray(items,float).reshape(-1,3,3)
   cross=np.cross(a[:,1]-a[:,0],a[:,2]-a[:,0])
   mag=np.linalg.norm(cross,axis=-1,keepdims=True)
   n=np.repeat(cross/np.maximum(mag,1e-14),3,axis=0)
   a=a.reshape(-1,3)
   if i in (0,1):
    _,group=np.unique(np.round(a,6),axis=0,return_inverse=True)
    acc=np.zeros((group.max()+1,3),float)
    np.add.at(acc,group,n)
    n=acc[group]/np.maximum(np.linalg.norm(acc[group],axis=-1,keepdims=True),1e-14)
   mats.append({'material':i,'mode':4,'attributes':{'POSITION':self.g.add(a,'VEC3',bounds=True,target=34962),'NORMAL':self.g.add(n,'VEC3',target=34962)}})
  self.g.j.update({'scene':0,'scenes':[{'nodes':[0]}],
   'nodes':[{'name':'Amber_Folded_Centaur_Waist','mesh':0}],
   'meshes':[{'name':'Amber_Folded_Centaur_Waist','primitives':mats}]})
  self.g.write(path)


def mount_contour(v, strength=1.12):
 """Blend back the upper chest/neck stump toward the new rearward rider mount.

 Apply the exact same map to the skin and the separately shaded closure so the
 welded-at-position boundary remains closed. All legs and the hindbody are pinned.
 """
 x,y,z=np.asarray(v,dtype=np.float64).T
 upper=smooth_band(105.,143.,y)
 rim=smooth_band(73.,124.,z)
 shoulder=smooth_band(105.,119.,y)*(1.-smooth_band(132.,155.,y))
 neck_projection=21.8*rim*upper+2.6*shoulder*smooth_band(100.,124.,z)
 # A secondary small lift supports the rider under the newly compact forward curve.
 # It blends out well below the old cut and never changes a leg's height.
 lift=2.4*smooth_band(106.,135.,y)*(1.-smooth_band(148.,162.,y))*smooth_band(92.,122.,z)
 aft=z-strength*neck_projection
 # A small forward arc in the breast, not a regenerated stump or pointed appendage.
 # Fade before the old cut and into the original foreleg shoulders.
 rise=y+strength*lift
 shoulder_rise=smooth_band(106.,123.,rise)*(1.-smooth_band(131.,146.,rise))
 breast=smooth_band(81.,106.,aft)*shoulder_rise
 crown=smooth_band(129.,145.,rise)*(1.-smooth_band(145.,158.,rise))*smooth_band(53.,98.,aft)
 front=aft+5.8*breast-12.4*crown
 # Guide follows the belly under the corset, not the lower pectoral or either leg.
 # Blend the new hull back into the narrow withers seam; no separate panel.
 forward_guide=smooth_band(132.2,143.4,rise)*(1.-smooth_band(144.1,155.2,rise))*smooth_band(72.,91.,front)
 lower=1.40*smooth_band(120.,128.,rise)*(1.-smooth_band(128.,133.,rise))*smooth_band(80.,98.,front)
 return np.stack([x,rise,front+9.0*forward_guide+lower],axis=1)


def reprofile_mount(source, dest, strength=1.12):
 g=Glb(source)
 shoulder=g.j['meshes'][0]['primitives']
 assert len(shoulder)==2
 assert not any(p.get('targets') for p in shoulder)
 e=np.eye(3)*.025
 for prim in shoulder: # Body shell and exact same curve on the preserved end cap.
  a=prim['attributes']; v=g.acc(a['POSITION']); p=mount_contour(v,strength)
  moved=np.max(np.abs(p-v),axis=1)>1.e-7
  assert not np.any(moved & (v[:,1]<=105)), 'geometry touched the locomotion envelope'
  jac=np.stack([(mount_contour(v+i,strength)-mount_contour(v-i,strength))/.05 for i in e],axis=-1)
  assert np.linalg.det(jac).min()>.15,'upper contour fold'
  def rows_norm(z):
   return z/np.maximum(np.linalg.norm(z,axis=1,keepdims=True),1e-14)
  a['POSITION']=g.add(p,'VEC3',bounds=True,target=34962)
  if 'NORMAL'in a:
   n=g.acc(a['NORMAL'])
   n[moved]=rows_norm(np.einsum('nij,nj->ni',np.linalg.inv(jac[moved]).transpose(0,2,1),n[moved]))
   a['NORMAL']=g.add(n,'VEC3',target=34962)
  if 'TANGENT'in a:
   t=g.acc(a['TANGENT'])
   z=np.einsum('nij,nj->ni',jac[moved],t[moved,:3])
   if 'NORMAL'in a:z-=np.sum(z*n[moved],axis=1)[:,None]*n[moved]
   t[moved,:3]=rows_norm(z)
   a['TANGENT']=g.add(t,'VEC4',target=34962)
  print('Shoulder contour:',moved.sum(),'vertices; min Jacobian',np.linalg.det(jac).min(),
        'forward max raw cm',float(v[:,2].max()),'->',float(p[:,2].max()))
 g.j['asset'].setdefault('extras',{})['aft_rider_join']={
  'mount_relative_z_m':-.1115,'leg_corridor_mesh':'preserved',
  'method':'Refine the rearward torso join and the softly rounded breast in the same displacement field. Existing rig, skin weights, clips and coat are unchanged.'}
 g.write(dest)



def _unit_rows(v):
 return v/np.maximum(np.linalg.norm(v,axis=-1,keepdims=True),1e-15)


def _welded_geometric_normals(p, triangles, seam_lookup):
 """Area-weighted comparison normals across duplicated UV vertices."""
 q=p[triangles]
 n=np.cross(q[:,1]-q[:,0],q[:,2]-q[:,0])
 groups=np.zeros((int(seam_lookup.max())+1,3),dtype=np.float64)
 for c in range(3):
  np.add.at(groups,seam_lookup[triangles[:,c]],n)
 return _unit_rows(groups[seam_lookup])


def fair_source_field(old, source, triangles, groups, pin, recovery):
 """Minimal bending displacement from the donor with the aperture & body fixed."""
 count=int(groups.max())+1
 v=np.zeros((count,3),float)
 q=np.zeros((count,3),float)
 np.add.at(v,groups,source)
 np.add.at(q,groups,old)
 n=np.bincount(groups)[:,None]
 v/=n; q/=n
 pinned=np.zeros(count,bool)
 np.logical_or.at(pinned,groups,pin)
 f=np.flatnonzero(~pinned)
 free=np.full(count,-1,int);free[f]=np.arange(len(f))
 handoff=q-v
 topology=groups[triangles]
 edge=np.concatenate([topology[:,[0,1]],topology[:,[1,2]],topology[:,[2,0]]])
 edge=np.unique(np.sort(edge,axis=1),axis=0)
 ring=[[] for _ in range(count)]
 for a,b in edge:
  if a==b:continue
  w=1./max(.5,np.linalg.norm(v[a]-v[b]))
  ring[a].append((b,w));ring[b].append((a,w))
 block=[];rhs=[]
 for a in range(count):
  neighbors=ring[a]
  if not neighbors or (pinned[a] and all(pinned[b] for b,_ in neighbors)):continue
  sw=sum(w for _,w in neighbors)
  row=np.zeros(len(f),float)
  offset=np.zeros(3,float)
  for b,w in [(a,1.)]+[(b,-w/sw) for b,w in neighbors]:
   if pinned[b]:offset-=w*handoff[b]
   else:row[free[b]]+=w
  block.append(row)
  rhs.append(offset)
 B=np.asarray(block); r=np.asarray(rhs)
 # Fair the handoff whilst recovering the original in the center of the patch.
 # Two tested strengths change only the interior response, not anchors.
 desired=np.diag(recovery[0]+(recovery[1]-recovery[0])*smooth_band(5.,15.,np.abs(v[f,0])))
 solve=np.linalg.solve(B.T@B+desired,B.T@r)
 handoff[f]=solve
 out=source+handoff[groups]
 out[pin]=old[pin]
 return out


def fair_native_chest(styled,native,dest,recovery=(.0007,.0029)):
 g=Glb(styled); donor=Glb(native)
 a=g.j['meshes'][0]['primitives'][0]; b=donor.j['meshes'][0]['primitives'][0]
 triangles=g.acc(a['indices']).reshape(-1,3)
 assert np.array_equal(triangles,donor.acc(b['indices']).reshape(-1,3))
 x0={k:g.acc(v) for k,v in a['attributes'].items()}
 x1={k:donor.acc(v) for k,v in b['attributes'].items()}
 for k in ('TEXCOORD_0','WEIGHTS_0','JOINTS_0','COLOR_0'):
  assert np.array_equal(x0[k],x1[k]),k
 old=x0['POSITION'].astype(float); q=x1['POSITION'].astype(float)
 a0,y,z=q.T
 aperture=153.-y-.33*(z-104.)
 pin=(y<=101.5)|(z<=56.)|(aperture<=2.1)
 g0,ids=np.unique(np.round(q,5),axis=0,return_inverse=True)

 def face_table(v):
  u=v[triangles]
  n=np.cross(u[:,1]-u[:,0],u[:,2]-u[:,0])
  return _unit_rows(n),np.linalg.norm(n,axis=1)
 n_old,a_old=face_table(old); n_src,a_src=face_table(q)
 # Some tiny triangles at the existing cap become concave under a large
 # neighboring displacement. Hold those exact vertices instead of changing
 # the closure, and re-solve the surrounding patch with their values fixed.
 for _attempt in range(6):
  p=fair_source_field(old,q,triangles,ids,pin,recovery)
  n_trial,a_trial=face_table(p)
  changed=np.any((~pin)[triangles],axis=1)
  align0=np.sum(n_trial*n_old,axis=1); align1=np.sum(n_trial*n_src,axis=1)
  same=(np.maximum(align0,align1)>.08)|(a_old<1e-5)|(a_src<1e-5)
  healthy=(a_trial>np.minimum(a_old,a_src)*.12)|(a_old<1e-5)|(a_src<1e-5)
  bad=~(same&healthy)&changed
  if not np.any(bad):break
  group_pin=np.unique(ids[triangles[bad]])
  pin |= np.isin(ids,group_pin)
 else:
  raise ValueError('chest/waist handoff could not be preserved')
 print('Orientation-safe triangles in the edited zone:',int(changed.sum()))
 geo0=_welded_geometric_normals(old,triangles,ids)
 geo1=_welded_geometric_normals(q,triangles,ids)
 geom=_welded_geometric_normals(p,triangles,ids)
 wb=smooth_band(1.7,21.0,aperture)*smooth_band(57.,82.,z)*smooth_band(99.,125.,y)
 n0=x0['NORMAL'].astype(float); n1=x1['NORMAL'].astype(float)
 bias=(n0-geo0)*(1-wb[:,None])+(n1-geo1)*wb[:,None]
 nf=_unit_rows(geom+bias)
 nf[pin]=n0[pin]
 a['attributes']['POSITION']=g.add(p,'VEC3',bounds=True,target=34962)
 a['attributes']['NORMAL']=g.add(nf,'VEC3',target=34962)
 if 'TANGENT'in x0 and 'TANGENT'in x1:
  t=x0['TANGENT'].copy()
  m=~pin
  t[m,:3]=t[m,:3]*(1.-wb[m,None])+x1['TANGENT'][m,:3]*wb[m,None]
  t[m,:3]=_unit_rows(t[m,:3]-np.sum(t[m,:3]*nf[m],axis=1)[:,None]*nf[m])
  a['attributes']['TANGENT']=g.add(t,'VEC4',target=34962)
 print('Fair stock chest region: vertex ids',int((~pin).sum()),'preserved outside',int(pin.sum()),
       'max positional change cm',float(np.linalg.norm(p-old,axis=1).max()*.55),'fair weight',recovery)
 g.j['asset'].setdefault('extras',{})['native_chest']={
  'method':'Recovery from original chest positions and authored smooth normals through biharmonic transfer. Fixed waist aperture and surrounding styled body.',
  'source':'horse.glb','fairness':list(recovery)}
 g.write(dest)


def make_belt(dst):
 """Tailored, narrow matte binding to close the torso/horse cut; no front plate."""
 g=Glb()
 g.j['asset']['extras']={'theme':'Amber tailored seam binding with no tray or panels','mount_relative_z_m':-.1115}
 g.j['materials']=[material('Dark_Red_Twill','642622',.94),material('Shadowed_Seam','43201b',.94),material('Ochre_Thread','9e7147',.94)]
 s=Sculpt(g)
 for m in g.j['materials']:m['doubleSided']=True
 def ring(rx,rz,h,zmid,slope=0.,drape=0.):
  def profile(a):
   c=math.cos(a)
   z=zmid+rz*c
   return (math.sin(a)*rx,h+slope*z-drape*max(c,0.)**2,z)
  return profile
 # Only the lower edge is recessed into the horse, not a rigid accessory on top.
 bottom=ring(.086,.056,-.016,-.006,-.17,.035)
 fold=ring(.094,.068,.004,.003,-.17,.024)
 top=ring(.104,.080,.043,.006,-.02,.010)
 tucked=ring(.097,.075,.046,.006,-.02,.010)
 s.loft(1,[bottom,fold],steps=64)
 s.loft(0,[fold,top],steps=64)
 s.loft(1,[top,tucked],steps=64)
 s.loft(2,[ring(.105,.080,.038,.006,-.02,.010),ring(.105,.080,.040,.006,-.02,.010)],steps=64)
 s.write(dst)



def apply_centaur_chest_aperture_fit(source,dest):
 """Apply a frozen differential-geometry solution to the verified donor ancestry."""
 import hashlib
 patch_path=Path(__file__).with_name('centaur_chest_aperture_fit.json')
 data=json.loads(patch_path.read_text(encoding='utf-8'))
 if hashlib.sha256(source.read_bytes()).hexdigest()!=data['baseline_sha256']:
  raise ValueError('Centaur aperture fit was solved on a different source topology/pose; re-fit it, do not apply the old indices.')
 g=Glb(source)
 order={'POSITION':0,'NORMAL':1,'TANGENT':2}
 for r in sorted(data['patch'],key=lambda r:(r['surface'],order[r['attribute']])):
  label=r['attribute']
  p=g.j['meshes'][0]['primitives'][r['surface']]['attributes']
  a=g.acc(p[label])
  rows=np.array(r['rows'],dtype=np.float64)
  index=rows[:,0].astype(np.int64)
  if len(a)!=r['vertex_count'] or len(np.unique(index))!=len(index) or np.any(index<0) or np.any(index>=len(a)):
   raise ValueError('Chest patch vertex correspondence has changed.')
  a[index]=rows[:,1:]
  p[label]=g.add(a,'VEC4' if label=='TANGENT' else 'VEC3',bounds=label=='POSITION',target=34962)
 g.j['asset'].setdefault('extras',{})['aperture_sweep']={'front_open_cm':data['opening_cm'],'temporary':False,
  'source':'Same donor geometry. Signed sagittal/transverse fit with real leg/cloth/hand constraints. Fitted waist aperture preserved.'}
 g.write(dest)


def apply_centaur_manual_sculpt(source,dest):
 """Apply the authored Blender revision last, never silently overwrite it."""
 import hashlib
 manifest=Path(__file__).with_name('centaur_manual_sculpt.json')
 data=json.loads(manifest.read_text(encoding='utf-8'))
 if hashlib.sha256(source.read_bytes()).hexdigest()!=data['baseline_sha256']:
  raise ValueError('The authored Blender sculpt is locked to the last known baseline; transfer it explicitly onto this new geometry.')
 g=Glb(source)
 attrs=g.j['meshes'][data['mesh']]['primitives'][data['primitive']]['attributes']
 for label in ('POSITION','NORMAL','TANGENT'):
  before=g.acc(attrs[label])
  rows=np.asarray(data['attributes'][label],dtype=np.float64)
  indices=rows[:,0].astype(np.int64)
  if len(before)!=data['vcount'] or len(set(indices))!=len(indices) or np.any(indices<0) or np.any(indices>=len(before)):
   raise ValueError('Authored mesh correspondence changed.')
  before[indices]=rows[:,1:]
  attrs[label]=g.add(before,'VEC4' if label=='TANGENT' else 'VEC3',bounds=label=='POSITION',target=34962)
 g.j['asset'].setdefault('extras',{})['authored_sculpt']={k:data[k] for k in ('source_blend','source_blend_sha256','editable_copy','editable_copy_sha256','method')}
 g.write(dest)

def main():
 p=argparse.ArgumentParser(); p.add_argument('--horse',type=Path,required=True);p.add_argument('--amber',type=Path,required=True);p.add_argument('--out',type=Path,required=True)
 a=p.parse_args();a.out.mkdir(parents=True,exist_ok=True)
 from tempfile import TemporaryDirectory
 from build_short_centaur import CUT_CM, make_short
 with TemporaryDirectory(prefix='centaur-build-') as work:
  intermediate=Path(work)/'trunk.glb'
  make_horse(a.horse,intermediate)
  shorter=Path(work)/'shorter.glb'
  make_short(intermediate,shorter,CUT_CM)
  fitted=Path(work)/'fitted.glb'
  reprofile_mount(shorter,fitted)
  stock=Path(work)/'native.glb'
  stock_short=Path(work)/'native_short.glb'
  make_horse(a.horse,stock,native_chest=True)
  make_short(stock,stock_short,CUT_CM)
  repaired_base=Path(work)/'chest-base.glb'
  fair_native_chest(fitted,stock_short,repaired_base)
  manual_base=Path(work)/'manual-sculpt-base.glb'
  apply_centaur_chest_aperture_fit(repaired_base,manual_base)
  apply_centaur_manual_sculpt(manual_base,a.out/'centaur_horse_short.glb')
 make_amber(a.amber,a.out/'centaur_amber_upper.vrm')
 make_belt(a.out/'centaur_waist.glb')
 print("three generated derivatives:",a.out)

if __name__=='__main__':main()
