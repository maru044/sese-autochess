"""Generate Jean SILLAGE C lower-body rigid accessory (GLB, metres).
Axes follow the Jean rest rig: +Z forward; anchors map to live native FK.
Distinct porcelain armor shells, real recessed channels, articulated rearfoot/toes.
Run: python tools/make_sillage_c_lower.py [--out /absolute/path.glb]
No external models, textures or mutations of original VRM or S04 arms.
"""
import argparse,json,struct,math
from pathlib import Path
from collections import defaultdict
import numpy as np
D=math.tau
OUT=Path(__file__).resolve().parents[1]/'assets/characters/equipment/jean/sillage_c_lower.glb'
V=lambda t:np.asarray(t,dtype=float)
def nn(x):
 return x/max(1e-12,float(np.linalg.norm(x)))
material=[('C_Porcelain','eee8e3',.15,.35),('C_PorcelainShade','c8c2cc',.14,.38),
 ('C_Marine','323852',.26,.38),('C_Ink','21253b',.28,.43),('C_Champagne','bb9268',.61,.33),
 ('C_PaleAlloy','929ab7',.41,.36),('C_TideWindow','5ad9ef',.08,.32),('C_TideCore','a7eff6',.07,.28),('C_SteelBlue','525e7b',.37,.34)]
P,S,A,C,G,T,E,R,B=range(len(material))
def sRGB(h):
 rgb=[int(h[i:i+2],16)/255 for i in (0,2,4)]
 return [x/12.92 if x<=.04045 else ((x+.055)/1.055)**2.4 for x in rgb]
M=[]
for name,h,m,r in material:
 q=sRGB(h)
 mat={'name':name,'pbrMetallicRoughness':{'baseColorFactor':q+[1.],'metallicFactor':m,'roughnessFactor':r}}
 if name.endswith('Window') or name.endswith('Core'):mat['emissiveFactor']=[x*.75 for x in q]
 M.append(mat)
N=[];GEO=defaultdict(lambda:defaultdict(lambda:[[],[],[]]))
SIDE=1
def node(name,parent=None,at=(0,0,0),role=None):
 i=len(N); N.append({'name':name,'translation':[float(x) for x in at]})
 if parent is not None:N[parent].setdefault('children',[]).append(i)
 if role:N[i]['extras']={'role':role}
 return i
def face(out,mat,coords,ref,smooth=None):
 q=[V(a) for a in coords]
 # Model one isolated side; author a real mirrored mesh, not a negative-scale transform.
 if SIDE<0:
  def mx(v):return V((-v[0],v[1],v[2]))
  q=[mx(t) for t in q];ref=mx(ref)
  if smooth is not None:smooth=[mx(t) for t in smooth]
 for k in range(1,len(q)-1):
  ids=[0,k,k+1];p=[q[j] for j in ids];n=nn(np.cross(p[1]-p[0],p[2]-p[0]))
  if not np.any(n):continue
  if np.dot(n,ref)<0:p[1],p[2]=p[2],p[1];ids[1],ids[2]=ids[2],ids[1];n=-n
  a,b,c=GEO[out][mat];offset=len(a);a.extend(p)
  ns=[n]*3 if smooth is None else [smooth[j] for j in ids]
  b.extend(ns);c.extend([offset,offset+1,offset+2])
def skin(n,m,rings,round_n=False,closed=True):
 rings=np.asarray(rings);o=rings.mean(axis=1);num=len(rings[0])
 for j in range(len(rings)-1):
  for k in range(num):
   h=(k+1)%num
   a,b,c,d=[rings[j,k],rings[j,h],rings[j+1,h],rings[j+1,k]]
   nef=(a+b+c+d)*.25-(o[j]+o[j+1])*.5
   normals=None
   if round_n:
    t=nn(o[j+1]-o[j]);q=nn(np.cross(b-a,c-a))
    if np.dot(q,nef)<0:q=-q
    b1=np.dot(q,t)
    normals=[nn(nn(x-o[s])*math.sqrt(max(0.,1-b1*b1))+t*b1) for x,s in [(a,j),(b,j),(c,j+1),(d,j+1)]]
   face(n,m,[a,b,c,d],nef,normals)
 if not closed:return
 face(n,m,rings[0],o[0]-o[1]);face(n,m,rings[-1],o[-1]-o[-2])

def tube(n,m,ps,ws,count=12,oval=1.0):
 pts=np.array(ps);w=[ws]*len(ps) if isinstance(ws,(int,float)) else ws
 guess=nn(pts[-1]-pts[0]);ref=V((0,0,1)) if abs(guess[2])<.8 else V((1,0,0))
 rings=[]
 for i,pos in enumerate(pts):
  ax=nn(pts[min(i+1,len(pts)-1)]-pts[max(0,i-1)])
  uu=nn(np.cross(ax,ref));vv=nn(np.cross(ax,uu))
  rings.append([pos+w[i]*(uu*math.cos(D*k/count)+vv*oval*math.sin(D*k/count)) for k in range(count)])
 skin(n,m,rings,True)
def lathe_x(n,m,base,rows,count=28):
 x,y,z=base;tube(n,m,[(x+d,y,z) for d,r in rows],[r for d,r in rows],count)
def sleeve_x(n,m,o,rows,angle0,angle1,steps=30):
 # x-oriented true annular sector: radius, axial edges and inner wall.
 o=V(o)
 def p(t,r,x):return o+V((x,math.cos(t)*r,math.sin(t)*r))
 for i in range(steps):
  l=angle0+(angle1-angle0)*i/steps;r=angle0+(angle1-angle0)*(i+1)/steps;s=(l+r)*.5
  for ax1,ax2,r1,r2,normal in rows:
   ref=V((0,math.cos(s),math.sin(s))) if normal==0 else V((normal,0,0))
   face(n,m,[p(l,r1,ax1),p(r,r1,ax1),p(r,r2,ax2),p(l,r2,ax2)],ref)
def washer(n,m,o,r0,r1,x0,x1,start=0,end=D):
 sleeve_x(n,m,o,[(x0,x0,r0,r1,-1),(x1,x1,r0,r1,1),(x0,x1,r1,r1,0)],start,end)
def yprofile(rows,d):
 for a,b in zip(rows[:-1],rows[1:]):
  if d<=b[0]:break
 u=np.clip((d-a[0])/(b[0]-a[0]),0,1)
 series=np.asarray(rows); i=next(i for i,r in enumerate(rows) if r==a); step=b[0]-a[0]
 before=series[max(i-1,0)]; after=series[min(i+2,len(rows)-1)]
 sa=(V(b)-before)/(b[0]-before[0]); sb=(after-V(a))/(after[0]-a[0])
 xd=(2*u**3-3*u*u+1)*V(a)+(u**3-2*u*u+u)*step*sa+(-2*u**3+3*u*u)*V(b)+(u**3-u*u)*step*sb
 xd[0]=d;return np.clip(xd,np.minimum(a,b),np.maximum(a,b))
def shellpt(rows,d,t,rise):
 _,x,z,w,h=yprofile(rows,d)
 # Flatten protected medial upper facing; soften curves and keep an intentional asymmetric spine.
 f=1.0 + .055*math.sin(t*2)-.034*math.cos(t*4)
 return V((x+(w*f+rise)*math.cos(t),-d,z+(h*f+rise)*math.sin(t)))
def panel(n,mat,rows,stops,depth=.004,rim=G,Nt=16):
 # Three-column edge with bevel/inner wall. Two shell panels can leave a true open channel.
 rings=[];theta=[];lf=stops[0][0];rt=stops[-1][0]
 for a,b in zip(stops[:-1],stops[1:]):
  lo,hi=a[0],b[0]
  ds=sorted(set([float(z) for z in np.linspace(lo,hi,max(3,int((hi-lo)/.010)+2))]+[x[0] for x in rows if lo<x[0]<hi]))
  for d in ds:
   if rings and d-rings[-1][0]<1e-7:continue
   u=(d-lo)/(hi-lo);ang=a[1]*(1-u)+b[1]*u;span=a[2]*(1-u)+b[2]*u
   end=min(1,(d-lf)/.007,(rt-d)/.007)
   rr=[[],[],[]]
   for j in range(Nt+1):
    v=(j/Nt)*2-1;ta=ang+span*v
    d0=.00065+depth*(.34+.66*min(1,(1-abs(v))*6,end*3))
    for k,off in enumerate([d0,d0-.0017,d0-.0049]):rr[k].append(shellpt(rows,d,ta,off))
   rings.append((d,*rr))
   theta.append([ang+span*(j/Nt*2-1) for j in range(Nt+1)])
 def norm(ind,j):
  d=rings[ind][0];t=theta[ind][j]
  du=shellpt(rows,d+.00032,t,0)-shellpt(rows,d-.00032,t,0)
  dv=shellpt(rows,d,t+.008,0)-shellpt(rows,d,t-.008,0)
  return nn(np.cross(du,dv))
 for i,(a,b) in enumerate(zip(rings[:-1],rings[1:])):
  for j in range(Nt):
   q=[a[1][j],a[1][j+1],b[1][j+1],b[1][j]]
   q0=np.mean(q,axis=0); _,x,z,*_=yprofile(rows,(a[0]+b[0])*.5)
   ref=nn(V((q0[0]-x,0,q0[2]-z)))
   edge=(j in (0,Nt-1) or i in (0,len(rings)-2))
   sn=None if edge else [norm(i,j),norm(i,j+1),norm(i+1,j+1),norm(i+1,j)]
   if sn is not None and np.dot(sn[0],ref)<0:sn=[-a for a in sn]
   face(n,rim if edge else mat,q,ref,sn)
  for j in (0,Nt):
   az=nn(np.cross(a[2][j]-a[1][j],b[1][j]-a[1][j]))*(1 if j==0 else -1)
   face(n,rim,[a[1][j],a[2][j],b[2][j],b[1][j]],az)
   face(n,C,[a[2][j],a[3][j],b[3][j],b[2][j]],az)
 for ri,s in ((rings[0],1),(rings[-1],-1)):
  for i in range(Nt):face(n,C,[ri[1][i],ri[3][i],ri[3][i+1],ri[1][i+1]],(0,s,0))

def prism_x(n,m,yz,x0,x1):
 seq=[(x0,y,z) for y,z in yz];rev=[(x1,y,z) for y,z in yz]
 face(n,m,seq,(-1,0,0));face(n,m,rev,(1,0,0))
 ctr=np.mean(seq,axis=0)
 for j in range(len(seq)):
  k=(j+1)%len(seq)
  ref=(V(seq[j])+V(seq[k]))*.5-ctr;face(n,m,[seq[j],seq[k],rev[k],rev[j]],ref)

def rail_z(n,m,rows):
 # Bevelled shoe sections evaluated from Z with x center, width, bottom and crown.
 s=[(-.82,0),(.82,0),(1,.20),(1,.62),(.73,1),(-.73,1),(-1,.62),(-1,.20)]
 rings=[[(x+w*a,y+h*b,z) for a,b in s] for z,x,w,y,h in rows];skin(n,m,rings,True)

def cap(n,o,r,w):
 x,y,z=o
 lathe_x(n,C,o,[(-w,.78*r),(-w+.003,.94*r),(-w+.006,.95*r),(w-.007,.96*r),(w-.003,1.0*r),(w,.94*r)],44)
 lathe_x(n,B,o,[(w-.003,.95*r),(w+.0004,.93*r),(w+.003,.85*r)],36)
 # Gold ring reveal keeps the dark joint center physically recessed.
 washer(n,G,o,r*.76,r*1.015,w-.001,w+.004)
 washer(n,T,o,r*.70,r*.76,w+.0005,w+.0018)
 lathe_x(n,A,o,[(w+.0005,.63*r),(w+.0035,.63*r),(w+.005,.54*r)],36)
 lathe_x(n,B,o,[(w+.0051,.31*r),(w+.006,.40*r),(w+.009,.36*r)],28)
 washer(n,E,o,r*.905,r*.96,w-.002,w+.001,-.69,-.28)
 for angle in [.43,2.65,4.37]:
  lathe_x(n,S,(x+w+.0035,y+math.cos(angle)*r*.57,z+math.sin(angle)*r*.57),[(0,.00145),(.0009,.0017),(.0014,.0015)],10)

def cap_reverse(n,o,r,width):
 # Slim medial facing in contrast to the principal gold outer hub.
 washer(n,G,o,r*.78,r*.93,-width-.002,-width+.002)
 washer(n,B,o,r*.54,r*.76,-width-.003,-width+.001)
 lathe_x(n,B,o,[(-width-.004,r*.43),(-width-.002,r*.52),(-width,r*.56)],30)

def deform(n,fn):
 for _,(vertices,normals,_) in GEO[n].items():
  vertices[:]=[fn(v,np.asarray(q)) for v,q in zip(vertices,normals)]

def diamond(n,m,x,y,z,h,w):
 prism_x(n,m,[(y+h,z),(y+h*.22,z+w*.44),(y,z+w),(y-h*.22,z+w*.44),(y-h,z),(y-h*.22,z-w*.44),(y,z-w),(y+h*.22,z-w*.44)],x-.001,x)

root=node('Sillage_C_Lower')
waist=node('LumbarSaddle',root,(0,.906,.002707),'Avatar pelvis rest frame')
# A low carrier stays behind the belt and does not wrap across the white trousers.
SIDE=1
rail_z(waist,C,[(-.144,0,.032,.005,.038),(-.139,0,.045,.004,.042),(-.119,0,.051,.015,.025),(-.101,0,.037,.018,.015)])
for s in (-1,1):
 SIDE=s
 tube(waist,A,[(.012,.035,-.141),(.050,.040,-.142),(.083,.029,-.122),(.098,.018,-.092)], [.010,.0105,.0105,.008],12,.84)
 tube(waist,G,[(.028,.041,-.145),(.056,.042,-.142),(.078,.035,-.128)],[.0021,.0028,.0020],9,.75)
SIDE=1
diamond(waist,P,.0003,.022,-.148,.013,.005)
# Shallow stand-off for the named back carrier, not an override of the pelvis anchor.
deform(waist,lambda p,n:p+V((0,.014,-.028)))
# All humanoid joint coordinates are actual Jean rest values, not widened illustration positions.
HIP=(.077642,.884364,.032093)
L1=.369734; L2=.390465
for SIDE,q in [(1,'L'),(-1,'R')]:
 thigh=node('Hip_'+q,root,(SIDE*HIP[0],HIP[1],HIP[2]),'native UpperLeg pivot')
 shin=node('Knee_'+q,thigh,(0,-L1,0),'native LowerLeg pivot')
 heel=node('Ankle_'+q,shin,(0,-L2,0),'native Foot pivot')
 toe=node('Toe_'+q,heel,(SIDE*.00992,-.080869,.107552),'native Toes pivot')
 cover=node('HipCowl_'+q,thigh,(0,0,0),'detachable porcelain cap attaching to Hip')
 # Side shield/cowl spans an angular arc over the actual native bone pivot.
 H=[(-.081,.033,-.006,.004,.006),(-.067,.039,-.010,.018,.033),(-.055,.042,-.008,.028,.048),(-.032,.041,-.003,.035,.063),
 (-.004,.041,.005,.034,.062),(.021,.039,.012,.026,.058),(.045,.036,.019,.018,.041),(.065,.039,.016,.008,.023)]
 panel(cover,A,H,[(-.074,.24,1.14),(-.046,.27,1.47),(-.013,.23,1.52),(.031,.31,1.35),(.063,.48,.55)],.0031,C)
 panel(cover,P,H,[(-.077,.40,1.05),(-.056,.35,1.30),(-.020,.26,1.37),(.003,.37,1.26),(.024,.48,.96),(.054,.69,.45)],.0061,G)
 panel(cover,S,H,[(-.063,-.79,.10),(-.046,-.80,.18),(-.025,-.71,.17),(-.005,-.53,.11)],.0062,T)
 diamond(cover,G,.083,.042,.014,.022,.016)
 diamond(cover,T,.0841,.042,.014,.0155,.011)
 diamond(cover,G,.0854,.042,.014,.012,.009)
 diamond(cover,R,.0866,.042,.014,.0029,.0031)
 # Actual gilded sweep on the outside of the lower lip and a dark recessed articulation seat.
 washer(cover,G,(.050,.002,.004),.042,.047,.015,.024,-1.68,1.56)
 washer(cover,A,(.050,.002,.004),.038,.043,.013,.018,-1.82,1.70)
 cap(thigh,(.035,0,0),.046,.018)
 cap_reverse(thigh,(.035,0,0),.046,.012)
 tube(cover,E,[(.054,.052,.040),(.057,.050,.047),(.056,.046,.050)],[.0018,.0025,.0011],9)
 # Proximal volume and a visible paired truss at lower part of the thigh.
 U=[(.018,.015,.021,.019,.026),(.038,.017,.026,.030,.038),(.062,.018,.035,.037,.047),(.096,.021,.043,.040,.050),
 (.138,.017,.043,.035,.043),(.180,.013,.035,.030,.035),(.219,.008,.031,.026,.029),(.260,.008,.022,.020,.022),
 (.299,.011,.012,.015,.013),(.330,.010,.005,.010,.009)]
 tube(thigh,C,[(.012,-.012,.011),(.013,-.060,.027),(.014,-.119,.031),(.013,-.198,.026),(.009,-.267,.016),(.006,-.313,.006),(.003,-.365,0)],
  [.019,.027,.027,.026,.019,.015,.017],16,1.12)
 panel(thigh,P,U,[(.029,.78,.83),(.058,.87,1.11),(.110,.76,1.27),(.155,.57,1.10),(.199,.34,.81),(.234,.23,.59),(.267,.35,.49),(.306,.63,.10)],.0060,S)
 panel(thigh,S,U,[(.057,-.58,.45),(.103,-.65,.68),(.166,-.47,.65),(.214,-.38,.45),(.257,-.25,.19)],.0036,A)
 panel(thigh,B,U,[(.051,1.83,.09),(.101,1.81,.18),(.167,1.84,.14),(.208,1.82,.09)],.0030,C)
 for x,z in [(0,.003),(.030,.009)]:
  tube(thigh,A,[(x,-.222,z+.015),(x-.003,-.264,z+.014),(x-.003,-.303,z+.008),(x-.003,-.347,z-.002),(x-.001,-.368,z-.003)],
       [.007,.0084,.008,.010,.011],12,.77)
 tube(thigh,T,[(.035,-.255,.021),(.035,-.281,.024),(.029,-.299,.020)],[.0028,.0027,.0015],10)
 tube(thigh,E,[(.054,-.122,.032),(.053,-.139,.033),(.050,-.151,.036)],[.0015,.0021,.0012],9)
 # Fixed skin relief strong by the belt, vanishing by the knee. FK anchors never move.
 def hip_relief(p,n):
  d=-p[1]
  k=float(np.interp(d,[-.07,-.037,.028,.069,.128,.177,.232,.294,.345],[.053,.070,.071,.065,.045,.032,.022,.007,0]))
  f=float(np.interp(d,[-.07,-.022,.033,.076,.124,.188,.230,.280,.320,.367],[.015,.020,.039,.065,.075,.071,.059,.036,.022,0]))
  return p+V((SIDE*k,0,f))
 deform(thigh,hip_relief)
 deform(cover,lambda p,n:V((p[0]+SIDE*(.047+.11*max(0,p[1])),p[1]+.006+.24*max(0,-p[1]),p[2]+.019)))
 # Gold knee, a separate rigid satin brace following Knee rotation and seating in the shin recess.
 cap(shin,(.020,0,.008),.043,.020)
 cap_reverse(shin,(.020,0,.008),.043,.014)
 pin=node('KneeLink_'+q,shin,(0,0,0),'separate side link, rigid to native LowerLeg')
 yz=[(-.005,-.015),(.006,-.008),(.008,.006),(.001,.016),(-.044,.042),(-.062,.050),(-.070,.043),(-.068,.030),(-.052,.023)]
 prism_x(pin,C,yz,.036,.052)
 prism_x(pin,T,[(y*.94-.001,z*.93) for y,z in yz],.052,.055)
 tube(pin,E,[(.056,-.039,.023),(.057,-.049,.029),(.056,-.055,.033)],[.00125,.0016,.0011],9)
 for y,z in [(0,0),(-.058,.038)]:lathe_x(pin,G,(.055,y,z),[(0,.0028),(.0008,.00325),(.0013,.0028)],20)
 W=[(.031,.014,.012,.023,.032),(.052,.015,.020,.034,.042),(.080,.013,.026,.039,.049),(.115,.010,.035,.038,.049),
    (.150,.008,.031,.034,.043),(.186,.007,.027,.030,.036),(.217,.008,.021,.027,.032),(.251,.006,.016,.023,.027),
    (.284,.004,.011,.018,.023),(.318,.004,.008,.016,.020),(.346,.002,.003,.018,.019),(.378,.004,.001,.016,.017)]
 tube(shin,C,[(0,-.019,-.001),(0,-.067,.008),(.002,-.126,.008),(.003,-.197,.002),(.003,-.284,-.002),(.002,-.341,-.006),(0,-.385,-.004)],
        [.018,.023,.027,.020,.019,.017,.015],16,.82)
 # A true dark recess: rails sit below two shaped shell wings that curve around both ends of the eye.
 for x,z in [(.025,.011),(-.010,.013)]:
  tube(shin,A,[(x,-.065,z),(x,-.098,z+.006),(x+.004,-.160,z+.016),(x+.001,-.222,z+.016),(x-.003,-.281,z+.005),(x-.006,-.336,z-.005)],
       [.009,.013,.011,.008,.007,.008],13,1.10)
 panel(shin,P,W,[(.036,.20,.22),(.060,.00,.68),(.091,-.31,1.01),(.125,-.47,.92),(.162,-.52,.77),(.193,-.43,.58),(.230,-.32,.42),(.265,-.04,.49),(.300,.24,.66),(.327,.53,.59),(.348,.63,.48),(.365,.83,.30)],.0053,G)
 # Real side-facing eye, in a dark recess around the crossover of its swept armor wings.
 panel(shin,C,W,[(.098,.42,.08),(.123,.45,.25),(.154,.52,.28),(.183,.52,.34),(.209,.49,.28),(.239,.50,.24),(.268,.52,.14),(.287,.53,.065)],.0013,A)
 panel(shin,E,W,[(.143,.52,.046),(.158,.54,.070),(.180,.56,.078),(.204,.55,.078),(.228,.54,.068),(.251,.55,.042),(.266,.55,.014)],.0018,B)
 panel(shin,R,W,[(.165,.564,.012),(.181,.576,.020),(.200,.568,.019),(.224,.559,.013),(.239,.564,.008)],.0020,E)
 panel(shin,P,W,[(.055,1.54,.81),(.087,1.43,.89),(.119,1.44,.77),(.158,1.51,.64),(.194,1.48,.62),(.229,1.40,.58),(.271,1.30,.49),(.306,1.37,.43),(.344,1.57,.36),(.365,1.56,.19)],.0049,G)
 panel(shin,S,W,[(.061,-.93,.27),(.096,-1.03,.56),(.142,-1.11,.50),(.200,-1.03,.34),(.253,-1.06,.27),(.300,-.74,.25)],.0038,A)
 # The narrow lozenge is set deep inside the shell rather than a cyan decal.
 tube(shin,B,[(.028,-.133,.061),(.032,-.153,.066),(.030,-.183,.059),(.024,-.215,.049),(.019,-.249,.041)], [.004,.010,.012,.008,.003],16,.75)
 tube(shin,E,[(.036,-.155,.064),(.038,-.165,.063),(.036,-.190,.056),(.030,-.211,.051),(.027,-.219,.049)], [.0018,.0040,.0041,.0029,.0011],12,.65)
 tube(shin,R,[(.040,-.173,.062),(.039,-.182,.059),(.037,-.189,.056)], [.0013,.00155,.0010],8)
 panel(shin,P,W,[(.321,.84,.80),(.341,.87,1.07),(.361,.95,1.17),(.374,1.03,.62)],.0045,G)
 cap(heel,(.002,0,0),.028,.019)
 cap_reverse(heel,(.002,0,0),.028,.014)
 # Heel piston and compact detached ground heel; rearfoot follows the native ankle.
 rail_z(heel,C,[(-.042,0,.017,-.116,.013),(-.034,0,.021,-.120,.021),(-.014,0,.025,-.120,.028),(.008,0,.022,-.107,.047),(.020,0,.018,-.103,.049)])
 rail_z(heel,G,[(-.042,0,.017,-.116,.028),(-.033,0,.019,-.117,.049),(-.017,0,.015,-.116,.044),(.001,0,.012,-.099,.025)])
 rail_z(heel,A,[(-.034,0,.019,-.084,.037),(-.020,0,.024,-.087,.062),(.016,0,.028,-.100,.083),(.044,0,.029,-.113,.064),(.070,0,.029,-.120,.043),(.101,0,.029,-.120,.035),(.111,0,.027,-.117,.022)])
 rail_z(heel,P,[(-.017,0,.015,-.063,.041),(.000,0,.024,-.054,.045),(.024,0,.026,-.071,.055),(.051,0,.026,-.095,.050),(.078,0,.028,-.103,.036),(.098,0,.026,-.104,.021),(.106,0,.023,-.105,.014)])
 for w in [-1,1]:
  tube(heel,T,[(w*.014,-.102,-.020),(w*.022,-.085,.012),(w*.026,-.102,.055),(w*.027,-.107,.088)],[.002,.004,.0052,.0032],12,.75)
  tube(heel,E,[(w*.027,-.102,.037),(w*.029,-.105,.047),(w*.028,-.108,.054)],[.0008,.0017,.0011],9)
 # Foot split is physical, not a painted line: two individually plated toes and a rear hinge.
 rail_z(toe,A,[(-.013,-.009,.027,-.038,.021),(-.003,-.009,.031,-.040,.031),(.009,-.009,.034,-.039,.022),(.018,-.009,.033,-.039,.014)])
 for x,length,w in [(0.009,.064,.013),(-.023,.058,.014)]:
  n=node(('ToeOut_' if x>0 else 'ToeIn_')+q,toe,(0,0,0),'interchangeable toe shell; retains original Toes pivot')
  rail_z(n,C,[(-.006,x,w*.91,-.037,.017),(.004,x,w,-.041,.024),(.027,x,w*1.11,-.041,.021),(length-.012,x,w,-.040,.015),(length-.001,x,w*.77,-.039,.010),(length+.002,x,w*.55,-.036,.007)])
  rail_z(n,P,[(.005,x,w*.88,-.023,.017),(.019,x,w*1.04,-.023,.017),(.033,x,w*1.08,-.025,.018),(length-.014,x,w,-.028,.017),(length-.005,x,w*.86,-.029,.012),(length+.001,x,w*.59,-.032,.006)])
  rail_z(n,G,[(length-.012,x,w*.96,-.039,.006),(length-.006,x,w*.90,-.039,.009),(length+.001,x,w*.59,-.037,.006)])
  if x>0:tube(n,E,[(x+.011,-.024,.023),(x+.012,-.025,.035),(x+.011,-.026,.045)],[.0011,.0017,.0008],8)
  deform(n,lambda p,v:p+V((0,-.011*float(np.clip((-p[1]-.010)/.029,0,1)),0)))
 deform(heel,lambda p,v:p+V((0,-.012*float(np.clip((-p[1]-.078)/.040,0,1)),0)))
 deform(toe,lambda p,v:p+V((0,-.011*float(np.clip((-p[1]-.010)/.029,0,1)),0)))
 rail_z(heel,G,[(-.040,0,.016,-.127,.007),(-.030,0,.019,-.131,.010),(-.013,0,.017,-.131,.009),(.003,0,.015,-.119,.008)])

def write(out):
 data=bytearray(); views=[]; acc=[]; meshes=[]; counts=defaultdict(int)
 def make(a,kind,component,target):
  a=np.ascontiguousarray(a);n=len(views);p=len(data);b=a.tobytes()
  data.extend(b);data.extend(b'\0'*((-len(data))%4))
  views.append({'buffer':0,'byteOffset':p,'byteLength':len(b),'target':target})
  spec={'bufferView':n,'componentType':component,'count':len(a),'type':kind}
  if kind=='VEC3':spec.update(min=a.min(0).tolist(),max=a.max(0).tolist())
  acc.append(spec);return len(acc)-1
 for ni,parts in sorted(GEO.items()):
  prim=[]
  for mat,(p,n,idx) in sorted(parts.items()):
   vs=np.round(np.hstack((p,n)),7).astype('<f4'); uniq,ii=np.unique(vs,axis=0,return_inverse=True)
   ix=ii[idx].astype('<u2' if len(uniq)<65535 else '<u4')
   prim.append({'attributes':{'POSITION':make(uniq[:,:3],'VEC3',5126,34962),'NORMAL':make(uniq[:,3:],'VEC3',5126,34962)},
    'indices':make(ix,'SCALAR',5123 if ix.itemsize==2 else 5125,34963),'material':mat})
   counts[N[ni]['name']]+=len(ix)//3
  N[ni]['mesh']=len(meshes);meshes.append({'name':N[ni]['name'],'primitives':prim})
 a={'asset':{'version':'2.0','generator':'Sillage C lower, Jean native FK anchors'},'scene':0,'scenes':[{'nodes':[root]}],
 'materials':M,'nodes':N,'meshes':meshes,'bufferViews':views,'accessors':acc,'buffers':[{'byteLength':len(data)}]}
 j=json.dumps(a,separators=(',',':')).encode();j+=b' '*((-len(j))%4)
 out.write_bytes(struct.pack('<4sII',b'glTF',2,28+len(j)+len(data))+struct.pack('<I4s',len(j),b'JSON')+j+struct.pack('<I4s',len(data),b'BIN\0')+data)
 print(out,len(N),'nodes',len(meshes),'meshes',sum(counts.values()),'triangles',dict(counts))
if __name__=='__main__':
 cli=argparse.ArgumentParser();cli.add_argument('--out',type=Path,default=OUT);write(cli.parse_args().out)
