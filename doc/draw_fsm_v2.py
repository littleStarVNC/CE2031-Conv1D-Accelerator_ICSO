import matplotlib; matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.patches import Ellipse, FancyArrowPatch
SX=1.55
fig,ax=plt.subplots(figsize=(10.5,6.4)); ax.set_xlim(-1.25,8.2); ax.set_ylim(-1.1,3.5); ax.axis('off')
S=[("S_IDLE","(0) wait for start"),("S_BIAS_WAIT","(1) bias ROM latency"),("S_INIT_OC","(2) acc ← bias"),
("S_MAC_SET","(3) drive addresses"),("S_MAC_WAIT","(4) ROM latency"),("S_MAC_DO","(5) acc += x·w"),
("S_REQ_SET","(6) M0/shift address"),("S_REQ_MEM_WAIT","(7) ROM latency"),("S_REQ_DO","(8) ReLU, requant"),
("S_REQ_WAIT","(9) wait valid_o"),("S_WRITE","(10) write result"),("S_NEXT","(11) next t / oc"),("S_DONE","(12) done ← 1")]
R1,R2,R3=2.4,1.3,0.2
X=lambda c:c*SX
pos={}
for i in range(5): pos[i]=(X(i),R1)
for j,i in enumerate(range(5,10)): pos[i]=(X(4-j),R2)
for j,i in enumerate(range(10,13)): pos[i]=(X(j),R3)
W,H=1.34,0.66
for i,(a,b) in enumerate(S):
    x,y=pos[i]
    ax.add_patch(Ellipse((x,y),W,H,fc='white',ec='black',lw=1.8))
    if i==12: ax.add_patch(Ellipse((x,y),W-0.09,H-0.09,fc='none',ec='black',lw=1.2))
    ax.text(x,y+0.09,a,ha='center',va='center',fontsize=9.8,fontweight='bold')
    ax.text(x,y-0.12,b,ha='center',va='center',fontsize=8.6)
def A(p,q): ax.add_patch(FancyArrowPatch(p,q,arrowstyle='-|>',mutation_scale=15,lw=1.6,color='black',shrinkA=0,shrinkB=0))
def L(pts):
    xs,ys=zip(*pts); ax.plot(xs,ys,color='black',lw=1.6,solid_capstyle='butt')
def T(x,y,s,fs=9.5): ax.text(x,y,s,ha='center',va='center',fontsize=fs,bbox=dict(fc='white',ec='none',pad=1.2))
for i in range(4): A((X(i)+W/2,R1),(X(i+1)-W/2,R1))
T(X(0.5),R1+0.17,"start",9)
A((X(4),R1-H/2),(X(4),R2+H/2)); T(X(4)+0.45,(R1+R2)/2,"last tap (k = 6)",9)
for i in range(5,9): A((pos[i][0]-W/2,R2),(pos[i+1][0]+W/2,R2))
T(0.55,(R2+R3)/2,"valid_o = 1",9)
xr=X(4)+W/2+0.35
L([(X(4)+W/2,R2),(xr,R2),(xr,R1+0.6),(X(3),R1+0.6)]); A((X(3),R1+0.6),(X(3),R1+H/2)); T((X(3)+xr)/2,R1+0.6,"not last tap (k++)",9)
L([(-0.25,R2+H/2),(-0.25,R2+0.52),(0.25,R2+0.52)]); A((0.25,R2+0.52),(0.25,R2+H/2)); T(1.05,R2+0.5,"valid_o = 0 (wait)",9)
A((0,R2-H/2),(0,R3+H/2))
A((X(0)+W/2,R3),(X(1)-W/2,R3)); A((X(1)+W/2,R3),(X(2)-W/2,R3)); T(X(1.5),R3+0.42,"t = 624, oc = 7",9)
yb=-0.5; xr2=xr+0.35
L([(X(1),R3-H/2),(X(1),yb),(xr2,yb),(xr2,R1+0.92),(X(1),R1+0.92)]); A((X(1),R1+0.92),(X(1),R1+H/2)); T(X(3),yb,"next output: t++ (or oc++, t = 0)",9)
yc=-0.85; xl=-W/2-0.4
L([(X(2),R3-H/2),(X(2),yc),(xl,yc),(xl,R1),(-W/2-0.0,R1)]); ax.add_patch(FancyArrowPatch((xl,R1),(-W/2,R1),arrowstyle='-|>',mutation_scale=15,lw=1.6,color='black',shrinkA=0,shrinkB=0))
T(X(0.5),yc,"done pulse, return to idle",9)
plt.tight_layout(pad=0.3); plt.savefig("fsm_v2.png",dpi=170,facecolor='white')
