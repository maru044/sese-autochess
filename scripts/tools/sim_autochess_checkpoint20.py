"""CP20 offline policy experiment. Python RNG matches tier/copy distributions, not Godot PCG streams.
Run: python scripts/tools/sim_autochess_checkpoint20.py <project-root> [seed-count] [days] [output.csv]
Outcome/bounty schedule is held constant across policies, not simulated combat.
Reported proxy excludes difficulty multipliers; a separate column applies them. No game files are written.
"""
import csv,itertools,json,math,random,sys,statistics
from collections import Counter,defaultdict
from pathlib import Path
P=Path(sys.argv[1]); D=P/"data"/"autochess"
read=lambda name: json.loads((D/(name+".json")).read_text(encoding="utf-8-sig"))
E=read("economy_rules"); S=read("synergies")
U={x["char_id"]:x for x in read("units_48")["units"]}
tiers={x["id"]:[t["count"] for t in x["tiers"]] for x in S["classes"]+S["factions"]}
ids={i:[k for k,v in U.items() if v["cost"]==i] for i in range(1,6)}
A=[("bastion",["defender","sniper","support"],.85,1,10),("arcane",["caster","defender","support"],1.08,.95,10),("vanguard",["warrior","striker"],1.22,.83,5),("fast_eight",[],.65,1.4,15),("flex",[],1.,1.,10)]
B=[("casual",0,0,0,.88,0),("standard",0,0,0,1,10),("hard",2,1,0,1.10,15),("nightmare",4,2,2,1.22,18)]
C=[1,1.15,1.32,1.52,1.78]; H=[1,1.68,2.75]; T=[1,1.75,2.95]
def base(k,star):
 u=U[k]; return C[u["cost"]-1]*math.sqrt((u["base_hp"]+u["base_shield"])*H[star-1]*u["base_atk"]*T[star-1]/(1-u["dmg_reduction"])/(1-u["dodge"]))/340
def keys(k):return (U[k]["class_id"],U[k]["faction_id"])
def count(board):return Counter(x for k,s in board for x in keys(k))
def active(c):return sum(1 for x,n in c.items() if n>=tiers[x][0])
def tier(c):return sum(sum(n>=t for t in tiers[x]) for x,n in c.items())
def line_score(k,s,c,i,pref,casual,front):
 cl,fac=keys(k)
 return (base(k,s)+(.14 if cl in pref else 0)+sum((.04 if casual else .12)*min(2,c[x])+(.10 if casual else .49)*(c[x]+1 in tiers[x]) for x in [cl,fac])+
 (.42 if i>=1 and not front and cl in ["warrior","defender"] else .0))
def team(roster,lv,pref,easy):
 r=roster.copy(); out=[]; c=Counter();front=False
 while r and len(out)<lv:
  i=max(range(len(r)),key=lambda i:line_score(*r[i],c,len(out),pref,easy,front))
  k,s=r.pop(i);out.append((k,s));c.update(keys(k));front|=keys(k)[0] in ["defender","warrior"]
 return out
def evaluate(b):
 c=count(b); ts=tier(c)
 # A neutral sum of effective attack and health, not the shop's unit or position scores.
 hp=atk=0
 for k,s in b:
  u=U[k];g=C[u["cost"]-1];hp+=g*H[s-1]*(u["base_hp"]+u["base_shield"])/(1-u["dmg_reduction"])/(1-u["dodge"])
  atk+=g*T[s-1]*u["base_atk"]
 return math.sqrt(hp*atk)/340*(1+.055*ts)
def sim(seed,di,ar,policy,days):
 rng=random.Random(430013+seed);name,pref,roll,lev,af=A[ar];bn,bg,bf,bx,mul,df=B[di]
 lv=E["starting_level"];xp=0;gold=E["starting_gold"];roster=[];board=[];off=[];sales=paid=interest=0
 pool={k:E["pool_copies_by_cost"][v["cost"]-1] for k,v in U.items()}
 def exp(n):
  nonlocal lv,xp
  xp+=n
  while lv<9 and xp>=E["exp_to_next"][lv-3]:xp-=E["exp_to_next"][lv-3];lv+=1
  if lv==9:xp=0
 def draw():
  nonlocal off
  for k in off:
   if k:pool[k]+=1
  off=[]
  for i in range(5):
   avail=[c for c in ids if E["odds_by_level"][str(lv)][c-1] and sum(pool[k] for k in ids[c])]
   if not avail:off.append(None);continue
   c=rng.choices(avail,[E["odds_by_level"][str(lv)][n-1] for n in avail])[0]
   k=rng.choices(ids[c],[pool[k] for k in ids[c]])[0];off.append(k);pool[k]-=1
 def buy_score(k):
  cl,fac=keys(k);copies=sum(1 for a,s in roster if a==k and s==1);c=count(board);pr=(max(0,3-pref.index(cl))*.32 if cl in pref and di else 0)
  return (4.7 if copies>=2 else 1.35 if copies else 0)+pr+(base(k,1)-.72)*1.15+sum(.13*min(c[x],2)+(.9 if c[x]+1 in tiers[x] else 0) for x in (cl,fac))*(.4 if not di else 1)+(.3 if U[k]["cost"]>=4 and name=="fast_eight" else 0)
 def sell(i):
  nonlocal gold,sales
  k,s=roster.pop(i);p=U[k]["cost"];n=3**(s-1);pool[k]+=n;gold+=p*n-(s-1 if p>1 else 0);sales+=1
 streak=0;last=None
 for day in range(1,days+1):
  if day>1:
   it=min(5,gold//10);interest+=it;gold+=5+it+min(3,max(0,streak-1));exp(2)
  draw();gold+=bg if day>1 else 0;exp(bx if day>1 else 0);free=1+(bf if day>1 else 0)
  reserve=0 if not di else min(df,af)*min(1,max(0,(day-1)/3))
  if policy=="adaptive":reserve*= .50 if day<=4 and di==1 else .85
  if policy=="hoard":reserve=50 if day>1 else 0
  if policy in ("roll_all","churn"):reserve=0
  if policy=="rush":reserve=0
  while lv<9:
   cost=math.ceil((E["exp_to_next"][lv-3]-xp)/4)*4
   ready=len(roster)>=lv or (day==1 and (di>=2 or name=="fast_eight"))
   if policy=="rush":ready=True
   mincash= max(4,lv) if day==1 else (1.5 if len(roster)>lv else 2.8)
   if policy=="roll_all" or not ready or gold-cost<mincash+reserve*.45 or (lev<.9 and gold-cost<reserve+3):break
   for n in range(cost//4):gold-=4;exp(4)
   if policy!="rush":break
  board=team(roster,lv,pref,di==0)
  refresh_max=(1 if di==0 else 1+bf+round(roll*(1 if di==1 else 2)))
  if policy in ("roll_all","churn"):refresh_max=14
  for rnd in range(refresh_max+1):
   for it in range(5):
    candidates=[]
    for i,k in enumerate(off):
     if not k:continue
     price=U[k]["cost"];score=buy_score(k);need=len(roster)<lv;merge=roster.count((k,1))>=2
     if gold<price:continue
     if not need and not merge:
      threshold=(.9 if gold>=reserve+price+2 else 1.65) if di else 1
      if score<threshold or (not di and len(roster)>=lv+3):continue
      if gold-price<reserve and score<2.45:continue
     if not merge and len(roster)>=lv+8:
      spare=roster.copy()
      for u in board:spare.remove(u)
      if not spare:continue
      worst=min(spare,key=lambda v:base(*v)+buy_score(v[0])*.28)
      if worst[1]>1 or worst[0]==k or score<buy_score(worst[0])+1.3:continue
     candidates.append((score+.7*(need and price<=2),-price,-i))
    if not candidates:break
    idx=-max(candidates)[2];k=off[idx];off[idx]=None
    if roster.count((k,1))<2 and len(roster)>=lv+8:
     spare=roster.copy()
     for u in board:spare.remove(u)
     worst=min(spare,key=lambda v:base(*v)+buy_score(v[0])*.28);sell(roster.index(worst))
    gold-=U[k]["cost"];s=1
    while s<3 and roster.count((k,s))>=2:
     roster.remove((k,s));roster.remove((k,s));s+=1
    roster.append((k,s));board=team(roster,lv,pref,di==0)
   if rnd==refresh_max:break
   if not free and (gold<2 or (policy not in ("roll_all","churn") and gold<reserve+5)):break
   if free:free-=1
   else:gold-=2;paid+=1
   draw()
  board=team(roster,lv,pref,di==0)
  if policy=="adaptive" and di and len(roster)>len(board):
   spare=roster.copy()
   for u in board:spare.remove(u)
   choices=[u for u in spare if u[1]==1 and roster.count(u)==1 and u[0] not in [v[0] for v in board] and U[u[0]]["class_id"] not in pref[:1]]
   if choices:
    weak=min(choices,key=lambda u:buy_score(u[0]))
    # Only release a low-value single to make an interest bracket, never dismantle a pair.
    if gold//10 < (gold+U[weak[0]]["cost"])//10 and gold<50:sell(roster.index(weak))
  if policy in ("churn","sell_all"):
   spare=roster.copy()
   for u in board:spare.remove(u)
   for u in spare:sell(roster.index(u))
  neutral=evaluate(board);cc=count(board)
  yield (seed,bn,name,policy,day,lv,len(board),sum(s>=2 for k,s in board),active(cc),gold,interest,sales,paid,neutral,neutral*mul)
  won=(seed+day//2)%5<3
  streak=streak+1 if won==last else 1;last=won
  gold+=min(4,(2+(seed+day)%6)//2)
if __name__=="__main__":
 n=int(sys.argv[2]) if len(sys.argv)>2 else 12;days=int(sys.argv[3]) if len(sys.argv)>3 else 7
 cols="seed difficulty archetype policy day level pop star2 synergies gold interest sells paid proxy scaled".split()
 policy_names="adaptive balanced rush roll_all hoard churn sell_all".split()
 rows=[r for s in range(n) for d in range(4) for a in range(5) for policy in policy_names for r in sim(s,d,a,policy,days)]
 if len(sys.argv)>4:
  with open(sys.argv[4],"w",newline="",encoding="utf-8") as f:
   w=csv.writer(f);w.writerow(cols);w.writerows(rows)
 for day in sorted({1,3,5,days}):
  for key in policy_names+[x[0] for x in B]:
   rr=[r for r in rows if r[4]==day and (r[3]==key or (r[3]=="adaptive" and r[1]==key))]
   print(day,key, " ".join("%s=%.2f"%(cols[i],statistics.mean(r[i] for r in rr)) for i in range(5,15)))
