"""Sillage S04 / reference-sheet rebuild. Rigid fictional avatar accessory, dimensions in metres.
The visible layer topology is modeled: curved pauldron with bevels, split forearm socket,
short straight four-point link, shield and relief emblem. Run under Python 3 + NumPy.
"""
import json, struct, math
from pathlib import Path
import numpy as np
from collections import defaultdict
OUT=Path(__file__).resolve().parents[1]/'assets'/'characters'/'equipment'/'jean'/'sillage_s04.glb'
matdef=[('S04_Porcelain','efe9e6',.14,.35),('S04_Marine','353a5a',.23,.32),('S04_Ink','252539',.25,.43),('S04_Satin','7e87a8',.56,.34),('S04_Champagne','bb9168',.59,.33),('S04_TideLine','42bfd9',.09,.30),('S04_SkyWindow','72dff4',.04,.30),('S04_PearlCore','bceaf5',.05,.30),('S04_SteelBlue','525a80',.33,.38)]
P,A,C,T,G,V,E,R,B=range(9)
def conv(v):
 s=int(v,16)/255;return s/12.92 if s<.04045 else ((s+.055)/1.055)**2.4
mats=[]
for name,h,met,rough in matdef:
 rgb=[conv(h[i:i+2]) for i in (0,2,4)]
 m={'name':name,'pbrMetallicRoughness':{'baseColorFactor':rgb+[1],'metallicFactor':met,'roughnessFactor':rough}}
 if name in ['S04_TideLine','S04_SkyWindow','S04_PearlCore']:
  m['emissiveFactor']=rgb
 mats.append(m)
nodes=[]; geo=defaultdict(lambda:defaultdict(lambda:[[],[],[]])); root=None
def node(name,p=None,at=(0,0,0),quat=None):
 i=len(nodes);nodes.append({'name':name,'translation':list(at)})
 if p is not None:nodes[p].setdefault('children',[]).append(i)
 if quat:nodes[i]['rotation']=quat
 return i
def v(x):return np.asarray(x,dtype=float)
def norm(x):return x/max(1e-10,np.linalg.norm(x))
def face(n,m,pts,reference,smooth=None):
 pts=list(map(v,pts)); normal=norm(np.cross(pts[1]-pts[0],pts[2]-pts[0]))
 if np.dot(normal,reference)<0:
  pts.reverse();normal=-normal
  if smooth is not None:smooth=list(reversed(smooth))
 pos,nor,idx=geo[n][m];i=len(pos);pos.extend(pts);nor.extend([normal]*len(pts) if smooth is None else smooth)
 for k in range(1,len(pts)-1):idx.extend([i,i+k,i+k+1])
def skin(n,m,rings,mode='facet'):
 rings=np.array(rings); nc=len(rings[0])
 centers=np.mean(rings,axis=1)
 for j in range(len(rings)-1):
  for i in range(nc):
   k=(i+1)%nc
   q=[rings[j,i],rings[j,k],rings[j+1,k],rings[j+1,i]]
   ref=np.mean(q,axis=0)-(centers[j]+centers[j+1])*.5
   sm=None
   if mode=='round':
    # Circumferentially smooth, with individually bevelled/hard axial steps.
    axial=norm(centers[j+1]-centers[j]); prof=norm(np.cross(q[1]-q[0],q[2]-q[0]))
    if np.dot(prof,ref)<0:prof=-prof
    sm=[]
    for pt,o in zip(q,[centers[j],centers[j],centers[j+1],centers[j+1]]):
     radial=norm(pt-o);kax=np.dot(prof,axial);sm.append(norm(radial*math.sqrt(max(0,1-kax*kax))+axial*kax))
   face(n,m,q,ref,sm)
 face(n,m,rings[0],centers[0]-centers[1]);face(n,m,rings[-1],centers[-1]-centers[-2])
# Designed cross sections rather than scaled sphere/capsule proxies. Dimensions = half-width.
def blade(n,m,sections):
 h=[(-.73,-1),(.66,-1),(1,-.57),(1,.56),(.62,1),(-.69,1),(-1,.60),(-1,-.50)]
 base=h;h=[]
 for k in range(len(base)):
  now=v(base[k]);prev=v(base[(k-1)%len(base)]);nxt=v(base[(k+1)%len(base)])
  h.extend([now*.87+prev*.13,now*.87+nxt*.13])
 rings=[]
 for d,x,z,w,b in sections:rings.append([(x+u*w,-d,z+k*b) for u,k in h])
 skin(n,m,rings)
def pipe(n,m,pts,radii,sides=12):
 pts=np.array(pts); rs=[radii]*len(pts) if isinstance(radii,(int,float)) else radii
 axis=norm(pts[-1]-pts[0]);ref=v((0,0,1)) if abs(axis[2])<.85 else v((1,0,0))
 rings=[]
 for j,pt in enumerate(pts):
  ax=norm(pts[min(len(pts)-1,j+1)]-pts[max(0,j-1)])
  u=norm(np.cross(ax,ref));w=np.cross(ax,u)
  rings.append([pt+rs[j]*(u*math.cos(i*2*math.pi/sides)+w*math.sin(i*2*math.pi/sides)) for i in range(sides)])
 skin(n,m,rings,'round')
def lathe(n,m,center,axis,spec,sides=30):
 # shoulders/collars have actual stepped sections & bevels, not painted rings
 a=norm(v(axis));o=v(center);pipe(n,m,[o+a*d for d,r in spec],[r for d,r in spec],sides)
# Curved coiled wire/path; bevels on end fittings.
def hose(n,m,points,r):
 p=list(map(v,points));path=[]
 for i in range(len(p)-1):
  a=p[max(0,i-1)];b=p[i];c=p[i+1];d=p[min(len(p)-1,i+2)]
  for j in range(5):
   t=j/5;path.append(.5*((2*b)+(-a+c)*t+(2*a-5*b+4*c-d)*t*t+(-a+3*b-3*c+d)*t**3))
 path.append(p[-1]);pipe(n,m,path,r,9)
def seam(n,m,points,r=.00095):pipe(n,m,points,r,8)

# Anatomical outer envelope. The varying centre and 16-facet cross section avoid a revolved pipe.
# The panels below use inset skin fractions and individually chamfered edges.
def surface(sections,d,t):
 for a,b in zip(sections,sections[1:]):
  if a[0]<=d<=b[0]:break
 f=max(0,min(1,(d-a[0])/(b[0]-a[0])))
 _,cx,cz,w,h=v(a)*(1-f)+v(b)*f
 x=math.cos(t);z=math.sin(t)
 # Soft D profile: narrow dorsal face, flatter outer shell, compressed inner crease.
 # 4th harmonic remains within the width/depth budget.
 f=1+.039*math.sin(t*2)-.023*math.cos(t*4)
 return v((cx+w*x*f,-d,cz+h*z*f))
def body(n,m,rows):
 rings=[[surface(rows,d,t) for t in np.linspace(0,math.tau,40,endpoint=False)] for d,*_ in rows]
 skin(n,m,rings,'round')
def inlay(n,m,rows,stops,puff=.00045):
 # Match every longitudinal shape break and use sub-degree facets on the wrap.
 # Inset bands are never long floating quads intersecting a tapered core.
 dvals=np.array([x[0] for x in stops])
 for i,(a,b) in enumerate(zip(stops,stops[1:])):
  lo,hi=a[0],b[0]
  ds=sorted(set(np.linspace(lo,hi,max(2,int((hi-lo)/.004)+2)).tolist()+[r[0] for r in rows if lo<r[0]<hi]))
  for da,db in zip(ds,ds[1:]):
   if db-da<1e-7:continue
   for j in range(14):
    def at(d,k):
     f=(d-lo)/(hi-lo);t=(1-f)*a[1]+f*b[1];w=(1-f)*a[2]+f*b[2];ang=t+w*k
     return surface(rows,d,ang)+v((math.cos(ang),0,math.sin(ang)))*(puff+.00042)
    f=2*j/14-1;g=2*(j+1)/14-1
    q=[at(da,f),at(da,g),at(db,g),at(db,f)]
    face(n,m,q,(math.cos(a[1]),0,math.sin(a[1])))
def route(n,m,rows,pts,r=.0007):
 hose(n,m,[surface(rows,d,t)+v((math.cos(t),0,math.sin(t)))*.0009 for d,t in pts],r)

def lip(n,m,rows,stops,rise):
 # a real fitted solid skin: form, bevel and dark reveal can be read with light off.
 zz=[];nn=18
 for i,(a,b) in enumerate(zip(stops,stops[1:])):
  lo,hi=a[0],b[0]
  for d in sorted(set(np.linspace(lo,hi,max(3,int((hi-lo)/.005))).tolist()+[s[0] for s in rows if lo<s[0]<hi])):
   if zz and abs(zz[-1][0]-d)<1.e-6:continue
   f=(d-lo)/(hi-lo);ang=a[1]*(1-f)+b[1]*f;w=a[2]*(1-f)+b[2]*f
   ha=math.sin(math.pi*min(1,(d-stops[0][0])/.008)*.5)*math.sin(math.pi*min(1,(stops[-1][0]-d)/.008)*.5)
   pts=[]
   for k in range(nn+1):
    u=k/nn*2-1;t=ang+w*u;off=(.00075+rise*ha*(.55+.45*(1-abs(u)**4)))
    pts.append(surface(rows,d,t)+v((math.cos(t),0,math.sin(t)))*off)
   zz.append((d,pts))
 for i in range(len(zz)-1):
  pa,pb=zz[i][1],zz[i+1][1]
  for k in range(nn):
   q=[pa[k],pa[k+1],pb[k+1],pb[k]]
   p=np.mean(q,axis=0);ref=v((p[0],0,p[2]))
   face(n,m,q,ref)
  for k in [0,nn]:
   pa0=pa[k]-norm(v((pa[k][0],0,pa[k][2])))*(.0012+rise*.7)
   pb0=pb[k]-norm(v((pb[k][0],0,pb[k][2])))*(.0012+rise*.7)
   u=norm(np.cross(pa[k]-pb[k],pa[k]-pa0))
   face(n,C,[pa[k],pa0,pb0,pb[k]],u if k==0 else -u)

def trow(rows,d):
 for a,b in zip(rows,rows[1:]):
  if a[0]<=d<=b[0]:break
 f=max(0,min(1,(d-a[0])/(b[0]-a[0])))
 return v(a)*(1-f)+v(b)*f
def formed(n,mat,profile,outline,raise_by=.004,edge=G):
 # Closed split armor: crossed bevel section into true open ends and inner thickness.
 # Full width/depth derives from the loft and the authored perimeter, not texture.
 nn=20; columns=[]
 for i,(a,b) in enumerate(zip(outline,outline[1:])):
  d0,d1=a[0],b[0]
  ds=sorted(set([z[0] for z in profile if d0<z[0]<d1]+np.linspace(d0,d1,max(3,int((d1-d0)/.005)+2)).tolist()))
  for d in ds:
   if columns and abs(d-columns[-1][0])<1e-7:continue
   _,t,w=v(a)*(1-(d-d0)/(d1-d0))+v(b)*((d-d0)/(d1-d0))
   column=[[],[],[]]
   ends=min(1.0,(d-outline[0][0])/.006,(outline[-1][0]-d)/.006)
   for k in range(nn+1):
    u=k/nn*2-1;theta=t+u*w
    raw=surface(profile,d,theta)
    normal=v((math.cos(theta),0,math.sin(theta)))
    chamfer=.38+.62*min(1,ends*2.3,(1-abs(u))*5.8)
    puff=.001+raise_by*chamfer+math.cos(u*math.pi*.5)*ends*.0011
    for off, arr in [(puff,column[0]),(puff-.0016,column[1]),(puff-.0046,column[2])]:
     arr.append(raw+off*normal)
   columns.append((d,*column))
 for j in range(len(columns)-1):
  for k in range(nn):
   d,a0,a1,a2=columns[j];e,b0,b1,b2=columns[j+1]
   ref=norm(v((sum(q[0] for q in (a0[k],a0[k+1],b0[k+1],b0[k])),0,sum(q[2] for q in (a0[k],a0[k+1],b0[k+1],b0[k])))))
   face(n,edge if (j in (0,len(columns)-2) or k in (0,nn-1)) else mat,[a0[k],a0[k+1],b0[k+1],b0[k]],ref)
  for k in [0,nn]:
   d,a0,a1,a2=columns[j];e,b0,b1,b2=columns[j+1]
   ref=norm(np.cross(b0[k]-a0[k],a1[k]-a0[k]))*(1 if k==0 else -1)
   face(n,edge,[a0[k],a1[k],b1[k],b0[k]],ref)
   face(n,C,[a1[k],a2[k],b2[k],b1[k]],ref)
 for j,side in [(0,1),(-1,-1)]:
  _,a0,a1,a2=columns[j]
  for k in range(nn):
   face(n,C,[a0[k],a0[k+1],a2[k+1],a2[k]],(0,side,0))

def band(n,mat,axis,loc,depth,r0,r1,start=-.45,end=1.0,N=30):
 axis=norm(v(axis));ref=(0,1,0) if abs(axis[1])<.8 else (1,0,0)
 u=norm(v(ref)-axis*np.dot(ref,axis));w=np.cross(axis,u);o=v(loc)
 for i in range(N):
  ta=start+(end-start)*i/N;tb=start+(end-start)*(i+1)/N
  q=lambda t,r,d:o+(u*math.cos(t)+w*math.sin(t))*r+axis*d
  for rad1,rad2,dep1,dep2,nrm in [(r0,r1,depth,depth,axis),(r0,r1,-depth,-depth,-axis),(r1,r1,depth,-depth,u*math.cos(ta)+w*math.sin(ta)),(r0,r0,depth,-depth,-u*math.cos(ta)-w*math.sin(ta))]:
   face(n,mat,[q(ta,rad1,dep1),q(tb,rad1,dep1),q(tb,rad2,dep2),q(ta,rad2,dep2)],nrm)
 if end-start<math.tau-.0001:
  for t,s in [(start,-1),(end,1)]:
   radial=u*math.cos(t)+w*math.sin(t)
   ref=np.cross(axis,radial)*s
   face(n,mat,[o+radial*r0-axis*depth,o+radial*r1-axis*depth,o+radial*r1+axis*depth,o+radial*r0+axis*depth],ref)

def housing(n,origin,half,r,shoulder=False):
 # Deep shoulder/elbow gimbal with real machined rings and offset cap.
 ax=norm(v((1,0,-.29) if shoulder else (1,0,0)));o=v(origin)
 lathe(n,C,o,ax,[(-half,.86*r),(-half+.004,.97*r),(-half+.007,r),(half-.008,r),(half-.004,.97*r),(half,.84*r)],56)
 lathe(n,A,o,ax,[(-half+.004,.992*r),(-half+.006,1.018*r),(-half+.011,1.018*r),(-half+.014,.993*r)],44)
 lathe(n,G,o,ax,[(-half+.014,.99*r),(-half+.015,1.04*r),(-half+.020,1.04*r),(-half+.022,1.002*r)],48)
 for s in [-1,1]:
  d=v(ax)*s;loc=o+d*half
  lathe(n,B,loc,d,[(0,.835*r),(.001,.88*r),(.003,.88*r),(.004,.83*r)],48)
  lathe(n,G,loc,d,[(.0042,.69*r),(.0054,.75*r),(.007,.75*r),(.008,.70*r)],48)
  lathe(n,A,loc,d,[(.0082,.50*r),(.0094,.59*r),(.011,.59*r),(.012,.52*r)],40)
  lathe(n,T,loc,d,[(.0122,.23*r),(.0133,.28*r),(.0143,.25*r)],36)
  for angle in [-.57,1.52,3.615]:
   y,z=math.cos(angle)*r*.60,math.sin(angle)*r*.60
   lathe(n,C,loc+v((0,y,z)),d,[(.0087,.0018),(.0092,.0019),(.0095,.0016)],8)
  # Cyan ticks sit behind a narrow face reveal, not on the gold rim.
  for a,b in ([(-2.10,-1.53),(-1.31,-.97)] if shoulder else [(-2.95,-2.22),(-1.94,-1.69)]):
   band(n,E,d,loc+d*.0015,.0013,r*.891,r*.998,a,b,13)

def prism_z(n,m,outline,front,back):
 # XY polygon with perpendicular, beveled edges; concave motif triangulated separately.
 q=[(x,y,front) for x,y in outline];r=[(x,y,back) for x,y in outline]
 face(n,m,q,(0,0,-1));face(n,m,r,(0,0,1))
 for j in range(len(q)):face(n,m,[q[j],q[(j+1)%len(q)],r[(j+1)%len(q)],r[j]],(q[j][0],q[j][1],0))

def rail(n,m,points,w,h):
 rings=[]
 for i,pp in enumerate(points):
  before=v(points[max(0,i-1)]);after=v(points[min(i+1,len(points)-1)])
  axis=norm(after-before);u=norm(np.cross(axis,(0,1,0)));j=np.cross(axis,u)
  rings.append([v(pp)+u*w*uu+j*h*vv for uu,vv in [(-.8,-1),(.8,-1),(1,-.7),(1,.7),(.8,1),(-.8,1),(-1,.7),(-1,-.7)]])
 skin(n,m,rings)

root=node('Sillage_S04')
dock=node('Dock',root)
# Fixed dark cradle engages the big end of the shoulder gimbal, carrying front/rear bevels.
blade(dock,C,[(-.023,-.018,-.026,.017,.015),(-.017,-.020,-.027,.023,.021),(-.004,-.026,-.033,.025,.024),(.016,-.034,-.050,.019,.020),(.026,-.046,-.066,.015,.014),(.035,-.046,-.072,.010,.009)])
blade(dock,B,[(-.017,-.021,-.035,.017,.015),(-.010,-.025,-.035,.021,.019),(.006,-.033,-.043,.022,.018),(.018,-.043,-.057,.015,.013),(.032,-.049,-.073,.011,.008)])
upper=node('Brachium',root)
U=[(-.020,0,.000,.021,.020),(-.005,0,.001,.031,.030),(.013,0,.005,.032,.032),
 (.028,.001,.007,.032,.031),(.043,.003,.004,.032,.029),(.062,.003,.000,.031,.028),
 (.080,.002,-.002,.029,.026),(.107,.001,-.004,.027,.025),(.130,-.001,-.003,.026,.023),
 (.150,-.002,-.002,.024,.023),(.166,-.001,-.001,.024,.023),(.186,0,0,.025,.024),(.200,0,0,.023,.021)]
body(upper,C,U)
housing(upper,(0,.001,0),.025,.032,True)
# Short return collar is left visibly dark between the porcelain crown and gimbal.
# Inner champagne hoop shows through the pauldron recess without becoming another solid sleeve.
band(upper,G,(1,0,0),(-.023,.002,0),.0030,.0307,.0363,-1.72,1.65,40)
band(upper,E,(1,0,0),(-.019,.001,0),.0017,.0310,.0336,-1.26,-.91,12)
# Real flared two-piece pauldron. High crown plus lip; the navy break is negative space.
S=[(-.035,0,0,.016,.014),(-.026,0,0,.031,.033),(-.012,.004,0,.041,.045),
 (.010,.005,.002,.043,.047),(.026,.007,.003,.043,.045),(.049,.008,.004,.039,.037),
 (.069,.010,.004,.034,.030),(.088,.010,.002,.026,.028),(.098,.009,.0,.020,.020)]
formed(upper,P,S,[(-.033,.0,.02),(-.027,.10,.69),(-.012,.08,1.37),(.014,.10,1.55),(.037,.13,1.41),(.057,.19,1.01),(.080,.18,.69),(.093,.22,.025)],.0061,G)
formed(upper,P,S,[(-.021,-1.43,.03),(-.015,-1.42,.36),(-.003,-1.53,.51),(.025,-1.55,.43),(.041,-1.66,.25),(.055,-1.81,.03)],.0045,G)
formed(upper,T,U,[(.040,2.01,.04),(.054,1.84,.55),(.082,1.82,.69),(.111,1.84,.48),(.130,2.0,.12)],.0029,C)
formed(upper,P,U,[(.071,.30,.04),(.082,.19,.75),(.104,.28,1.03),(.129,.34,.93),(.150,.43,.60),(.171,.48,.32),(.178,.53,.039)],.0043,G)
formed(upper,B,U,[(.088,-1.12,.04),(.107,-1.15,.62),(.138,-1.30,.61),(.165,-1.45,.31),(.181,-1.48,.06)],.0026,T)
route(upper,E,U,[(.156,-.52),(.168,-.46),(.176,-.43)],.0016)
for i in range(3):
 y=-.022-.009*i
 lathe(upper,T,(.040,y,.017),(1,0,0),[(0,.0014),(.0007,.0019),(.001,.0016)],8)
lower=node('Radius',upper,(0,-.198,0))
F=[(-.026,0,0,.020,.020),(-.016,0,0,.023,.023),(-.006,0,0,.026,.028),(.009,0,0,.027,.029),
 (.025,.001,-.001,.030,.033),(.045,.002,0,.031,.036),(.064,.003,-.001,.036,.041),(.084,.003,-.001,.038,.042),
 (.104,.003,.001,.037,.040),(.124,.002,.002,.033,.035),(.150,.001,.001,.024,.026),
 (.166,0,0,.020,.020),(.181,0,0,.019,.019),(.193,0,0,.016,.017)]
body(lower,C,F)
housing(lower,(0,0,0),.024,.032,False)
# An actual two-cheek opening: cut line slopes around the captured link and converges
# into the long white mid-forearm mantle, rather than painting the bar over a cover.
formed(lower,P,F,[(.024,.94,.045),(.030,1.09,.43),(.044,1.12,.71),(.063,1.01,.90),
 (.083,.82,.93),(.103,.49,1.09),(.126,.29,.84),(.147,.22,.49),(.161,.20,.05)],.0067,G)
formed(lower,P,F,[(.019,-1.08,.08),(.029,-1.12,.47),(.046,-1.06,.64),(.064,-.94,.73),
 (.086,-.77,.87),(.109,-.68,.78),(.129,-.63,.62),(.149,-.50,.39),(.159,-.41,.035)],.0061,G)
formed(lower,B,F,[(.019,2.32,.03),(.044,2.48,.36),(.075,2.48,.39),(.102,2.50,.32),(.126,2.54,.26),(.141,2.50,.03)],.0024,C)
# The aft shell completes the shell silhouette in rear view; it does not cap the U-shaped link slot.
formed(lower,P,F,[(.038,2.42,.031),(.054,2.39,.53),(.076,2.43,.73),(.095,2.48,.64),(.117,2.53,.44),(.139,2.57,.29),(.154,2.61,.04)],.0039,G)
formed(lower,P,F,[(.133,-.80,.025),(.148,-.83,.66),(.166,-.83,.76),(.178,-.72,.74),(.186,-.61,.58),(.192,-.59,.041)],.0040,G)
formed(lower,P,F,[(.150,1.02,.044),(.161,1.15,.77),(.177,1.06,.80),(.188,.93,.43),(.193,.92,.06)],.0035,G)
# Tiny three-piece indicator and dormant illuminated aperture above the wrist.
route(lower,E,F,[(.111,-1.62),(.117,-1.61),(.125,-1.63)],.00145)
route(lower,V,F,[(.127,1.03),(.134,1.02),(.143,1.015)],.0010)
route(lower,E,F,[(.163,2.15),(.170,2.08),(.174,2.04)],.0016)
# Wrist's outer armor collar and two recessed mechanical rings.
lathe(lower,C,(0,-.184,0),(0,-1,0),[(-.006,.022),(-.004,.025),(.002,.025),(.006,.021)],40)
lathe(lower,G,(0,-.184,0),(0,-1,0),[(-.002,.0251),(-.001,.0262),(.003,.0262),(.004,.025)],44)
lathe(lower,A,(0,-.183,0),(0,-1,0),[(.006,.0194),(.007,.0210),(.010,.0205),(.012,.0190)],40)
hand=node('Carpus',lower,(0,-.186,0))
H=[(-.007,0,0,.015,.017),(0,0,0,.018,.020),(.009,0,0,.018,.021),(.018,0,.001,.018,.024),
 (.028,.001,.001,.018,.030),(.040,.001,0,.016,.033),(.052,.001,-.001,.014,.034),(.063,0,0,.012,.031),(.068,0,0,.010,.028)]
body(hand,A,H)
lathe(hand,C,(0,.001,0),(0,-1,0),[(-.006,.0182),(-.003,.0214),(.005,.0214),(.007,.0196)],40)
band(hand,E,(0,-1,0),(0,-.005,0),.0012,.0215,.0222,-.1,.75,14)
band(hand,V,(0,-1,0),(0,-.005,0),.0011,.0215,.0221,2.62,3.16,10)
formed(hand,P,H,[(.009,.05,.05),(.018,.06,.65),(.029,.04,1.13),(.044,.12,1.08),(.058,.10,.65),(.064,.14,.17)],.0042,G)
formed(hand,P,H,[(.014,2.56,.08),(.024,2.60,.59),(.038,2.68,.80),(.049,2.69,.65),(.055,2.67,.12)],.0031,C)
formed(hand,P,H,[(.020,4.09,.035),(.028,4.22,.56),(.038,4.23,.66),(.048,4.17,.54),(.055,4.13,.38),(.067,4.10,.032)],.0032,G)
formed(hand,B,H,[(.018,3.08,.02),(.024,3.12,.30),(.040,3.14,.42),(.052,3.10,.29),(.061,3.12,.03)],.0017,C)
formed(hand,P,H,[(.035,3.101,.02),(.046,3.10,.26),(.056,3.03,.29),(.064,3.0,.05)],.0021,G)
route(hand,E,H,[(.019,3.07),(.024,3.10),(.028,3.11)],.00134)
route(hand,E,H,[(.021,-.33),(.025,-.36),(.029,-.40)],.0012)
fingers=[(.024,.060,.029),(.008,.067,.032),(-.009,.065,.028),(-.025,.057,.024)]
for i,(z,y,l) in enumerate(fingers):
 parent=hand
 for j,length in enumerate([l,l*.71,l*.60]):
  at=(.001,-y,z) if not j else (0,-prev,0)
  part=node('Digit%d_%d'%(i,j),parent,at)
  w=.0066-i*.00025-j*.0005
  rr=[(-.0038,0,0,w*.78,w*.83),(.002,0,0,w,w*1.03),(.008,0,0,w*.97,w*.99),(.57*length,0,0,w*.88,w*.94),(.84*length,0,0,w*.84,w*.85),(length,0,0,w*.58,w*.65)]
  body(part,C,rr)
  # Individual cuff, wraparound porcelain, and new flexion break with dark knuckle visible.
  lathe(part,B,(0,0,0),(0,0,1),[(-w,w*.58),(-w*.76,w*.78),(w*.76,w*.78),(w,w*.57)],18)
  pcs=[(.22*length,0,0,w*.98,w*1.02),(.34*length,0,0,w*1.13,w*1.14),(.52*length,0,0,w*1.10,w*1.16),(.74*length,0,0,w*1.02,w*1.04),(.96*length,0,0,w*.75,w*.79),(1.04*length,0,0,w*.52,w*.56)]
  body(part,P,pcs)
  if j==0:
   lathe(part,G,(0,-.27*length,0),(0,-1,0),[(-.0008,w*1.03),(-.0001,w*1.11),(.0007,w*1.12),(.0011,w*1.08)],22)
  parent=part;prev=length
parent=hand
for j,l in enumerate([.028,.022,.017]):
 at=(-.002,-.022,.025) if j==0 else (0,-prev,0)
 thumb=node('Pollex%d'%j,parent,at)
 w=.0077-j*.00095
 rr=[(-.0035,0,0,w*.77,w*.80),(.003,0,0,w,w),(.008,0,0,w*.96,w*.98),(l*.69,0,0,w*.88,w*.87),(l,0,0,w*.57,w*.58)]
 body(thumb,C,rr)
 pcs=[(.21*l,0,0,w*.94,w*.95),(.34*l,0,0,w*1.10,w*1.12),(.61*l,0,0,w*1.07,w*1.10),(.83*l,0,0,w*.89,w*.90),(.98*l,0,0,w*.61,w*.66),(1.03*l,0,0,w*.48,w*.53)]
 body(thumb,P,pcs)
 parent=thumb;prev=l

# Recessed outer link. The two rigid pieces remain distinct for the Godot articulation.
stay=node('StayBody',root)
blade(stay,C,[(-.003,0,0,.0033,.0055),(.003,0,0,.0048,.007),(.010,0,0,.0045,.0068),(.045,0,0,.0033,.0048),(.058,0,0,.0031,.0044)])
blade(stay,A,[(.004,.001,0,.0037,.0053),(.008,.001,0,.0038,.0058),(.038,.001,0,.0037,.0048),(.051,.001,0,.0033,.0044)])
shaft=node('StayRod',root)
blade(shaft,C,[(-.005,0,0,.0031,.0049),(-.002,0,0,.0042,.0067),(.005,0,0,.0049,.0080),(.016,0,0,.0046,.0068),(.067,0,0,.0042,.0068),(.082,0,0,.0044,.0070),(.088,0,0,.0037,.0050),(.091,0,0,.0028,.0043)])
blade(shaft,T,[(.005,.002,0,.0038,.0058),(.010,.0026,0,.0037,.0067),(.017,.0027,0,.0037,.0055),(.068,.0027,0,.0036,.0055),(.080,.0023,0,.00365,.0058),(.086,.0019,0,.0033,.0038)])
for y in [-.012,-.076]:
 lathe(shaft,A,(.0061,y,0),(1,0,0),[(0,.0019),(.0006,.00218),(.0009,.0019)],16)
 lathe(shaft,V,(.0069,y,0),(1,0,0),[(0,.00095),(.00028,.0011),(.00042,.00095)],14)

# Native wrist markers remain virtual preview-only; the base VRM hands are never hidden.
cuff=node('Brace',root)
lathe(cuff,A,(0,0,0),(0,1,0),[(-.010,.023),(-.007,.0248),(.007,.0248),(.010,.023)],32)
lathe(cuff,G,(0,0,0),(0,1,0),[(-.003,.025),(-.002,.0256),(.001,.0256),(.002,.025)],24)
back=node('Saddle',root)
# Beveled and rimmed tapered crest, not a backpack tube: rear face is -Z.
O=[(0,.079),(.033,.066),(.048,.044),(.043,-.010),(.028,-.078),(.012,-.105),(0,-.115),(-.012,-.105),(-.028,-.078),(-.043,-.010),(-.048,.044),(-.033,.066)]
for mat,fac,y,front,ret in [(C,1.,0,-.0125,.012),(C,.999,0,-.020,-.012),(P,.985,0,-.025,-.019),
 (G,.825,-.003,-.030,-.024),(B,.72,-.006,-.033,-.029),(A,.668,-.008,-.034,-.033)]:
 poly=[(x*fac,yy*fac*.93+y+.001) for x,yy in O]
 prism_z(back,mat,poly,front,ret)
# Golden dandelion/compass relief is built from overlapping tapered blades and a center boss.
for i in range(8):
 t=math.tau*i/8;s,c=math.sin(t),math.cos(t)
 ll=[.028,.020,.023,.018,.049,.018,.023,.020][i]
 poly=[(-.002,-.001),(-.0046,ll*.39),(-.0036,ll*.62),(0,ll),(.0020,ll*.64),(.0054,ll*.48),(.0031,ll*.23),(.002,-.001)]
 poly=[(x*c+y*s,-.011+y*c-x*s) for x,y in poly]
 # Split concave flare into explicit fan triangles centered at the blade root.
 for j in range(1,len(poly)-1):
  prism_z(back,G,[poly[0],poly[j],poly[j+1]],-.0362,-.034)
lathe(back,G,(0,-.011,-.0364),(0,0,-1),[(-.001,.0035),(0,.0045),(.0007,.0035)],24)
for s in [-1,1]:
 # Twin bevel-section rails and angular porcelain bridge across each shoulder blade.
 top=[(s*.029,.051,-.001),(s*.061,.055,.004),(s*.090,.058,.014),(s*.119,.057,.031),(s*.143,.052,.063),(s*.162,.048,.097),(s*.175,.045,.135)]
 bottom=[(x,y-.018,z+.001) for x,y,z in top]
 rail(back,C,top,.010,.0077);rail(back,B,bottom,.0087,.0069)
 # Gold bridge collar curves over both rails, leaving their intervening slot open.
 # Three-quarter-visible rear clevis around the double rail; the gold lip is a curved band
 # around the dark seat, rather than a flat accent at the end of a rectangle.
 col=(s*.155,.042,.092);ax=(s*.67,.0,-.74)
 band(back,C,ax,col,.010,.0235,.0316,-1.67,1.88,34)
 band(back,G,ax,v(col)+norm(v(ax))*.0049,.0042,.025,.0340,-1.50,1.60,32)
 band(back,T,ax,v(col)-norm(v(ax))*.0083,.0018,.0252,.0324,-1.39,1.51,30)
 band(back,V,ax,v(col)+norm(v(ax))*.010,.0011,.0262,.02755,-1.12,-.74,11)
 rail(back,P,[(s*.029,.050,-.014),(s*.052,.061,-.009),(s*.079,.060,-.002),(s*.097,.054,.012)],.015,.011)
 rail(back,G,[(s*.067,.071,.001),(s*.078,.068,.004),(s*.092,.064,.009)],.003,.009)
 rail(back,P,[(s*.056,.055,-.006),(s*.059,.039,-.012),(s*.059,.020,-.012),(s*.073,.011,.000)],.008,.009)
 for x,y,z in bottom[1:4]:
  lathe(back,T,(x,y,z-.010),(0,0,-1),[(0,.0018),(.0007,.0024),(.0014,.0022)],10)
  lathe(back,E,(x,y,z-.012),(0,0,-1),[(0,.00105),(.0003,.00145),(.00045,.00122)],14)
 seam(back,R,[(s*.032,.036,-.030),(s*.035,.036,-.030)],.00104)
 seam(back,V,[(s*.022,-.029,-.035),(s*.023,-.021,-.035)],.0009)
mesh=[]; views=[]; access=[];data=bytearray()
def acc(a,component,kind,target):
 a=np.ascontiguousarray(a);idx=len(views);offset=len(data);raw=a.tobytes();data.extend(raw);data.extend(b'\0' *((-len(data))%4))
 views.append({'buffer':0,'byteOffset':offset,'byteLength':len(raw),'target':target})
 d={'bufferView':idx,'componentType':component,'count':len(a),'type':kind}
 if kind=='VEC3':d.update(min=a.min(axis=0).tolist(),max=a.max(axis=0).tolist())
 access.append(d);return len(access)-1
tri=0
for ni,groups in geo.items():
 primitives=[]
 for mi,(p,n,ix) in sorted(groups.items()):
  # deduplicate vertex/normal pairs for a real indexed reusable asset.
  verts=np.round(np.hstack((p,n)),7).astype('<f4');q,inv=np.unique(verts,axis=0,return_inverse=True)
  idx=inv.reshape(-1)[ix].astype('<u2' if len(q)<65535 else '<u4')
  primitives.append({'attributes':{'POSITION':acc(q[:,:3],5126,'VEC3',34962),'NORMAL':acc(q[:,3:],5126,'VEC3',34962)},'indices':acc(idx,5123 if idx.itemsize==2 else 5125,'SCALAR',34963),'material':mi});tri+=len(ix)//3
 nodes[ni]['mesh']=len(mesh);mesh.append({'name':nodes[ni]['name'],'primitives':primitives})
doc={'asset':{'version':'2.0','generator':'Sillage S04 reference-sheet reconstruction'},'scene':0,'scenes':[{'nodes':[root]}],'materials':mats,'nodes':nodes,'meshes':mesh,'bufferViews':views,'accessors':access,'buffers':[{'byteLength':len(data)}]}
jb=json.dumps(doc,separators=(',',':')).encode();jb+=b' '*((-len(jb))%4)
OUT.parent.mkdir(parents=True, exist_ok=True)
OUT.write_bytes(struct.pack('<4sII',b'glTF',2,28+len(jb)+len(data))+struct.pack('<I4s',len(jb),b'JSON')+jb+struct.pack('<I4s',len(data),b'BIN\0')+data)
print(OUT, len(nodes),'rig nodes;',len(mesh),'merged meshes;',tri,'source triangles')



