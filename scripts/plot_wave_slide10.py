# plot_wave_slide10.py - draws the slide-10 waveform (output t=102, slot 0, ch 0) from the VCD made by `make wave`.
# usage: python3 scripts/plot_wave_slide10.py reports/conv1_v2_wave.vcd reports/wave_slide10.png
import sys
VCD=sys.argv[1] if len(sys.argv)>1 else 'reports/conv1_v2_wave.vcd'
OUT=sys.argv[2] if len(sys.argv)>2 else 'reports/wave_slide10.png'
import matplotlib; matplotlib.use('Agg')
import matplotlib.pyplot as plt
from matplotlib.patches import Polygon
ST=['IDLE','BIAS','INIT','M_SET','M_WAIT','M_DO','R_SET','R_MEM','R_DO','R_WAIT','WRITE','NEXT','DONE']
want={'clk':'tb_wave.clk','rst_n':'tb_wave.rst_n','psel':'tb_wave.psel','penable':'tb_wave.penable','pwdata':'tb_wave.pwdata',
 'start':'tb_wave.dut.start','busy':'tb_wave.dut.busy','done':'tb_wave.dut.done',
 'state':'tb_wave.dut.u_engine.state','t_cnt':'tb_wave.dut.u_engine.t_cnt','oc_cnt':'tb_wave.dut.u_engine.oc_cnt','k_cnt':'tb_wave.dut.u_engine.k_cnt',
 'x_pe':'tb_wave.dut.u_engine.x_pe','w_pe':'tb_wave.dut.u_engine.w_pe','acc_pe':'tb_wave.dut.u_engine.acc_pe',
 'rq_valid_i':'tb_wave.dut.u_engine.u_requant.valid_i','rq_valid_o':'tb_wave.dut.u_engine.u_requant.valid_o','rq_result':'tb_wave.dut.u_engine.u_requant.result_o',
 'out_we':'tb_wave.dut.u_engine.out_we','out_data':'tb_wave.dut.u_engine.out_data'}
scope=[];code2={};width={}
f=open(VCD,errors='ignore')
for l in f:
    l=l.strip()
    if l.startswith('$scope'): scope.append(l.split()[2])
    elif l.startswith('$upscope'): scope.pop()
    elif l.startswith('$var'):
        p=l.split(); full='.'.join(scope[1:]+[p[4]])
        for k,v in want.items():
            if v==full: code2.setdefault(p[3],[]).append(k); width[k]=int(p[2])
    elif l.startswith('$enddefinitions'): break
tr={k:[] for k in want}; t=0
for l in f:
    l=l.strip()
    if not l: continue
    if l[0]=='#': t=int(l[1:]); continue
    if l[0]=='b':
        v,c=l[1:].split(); val=int(v,2) if set(v)<={'0','1'} else None
    elif l[0] in '01': val=int(l[0]); c=l[1:]
    else: continue
    for k in code2.get(c,[]): tr[k].append((t/1000.0,val))
def at(k,tt):
    r=None
    for t_,v in tr[k]:
        if t_<=tt: r=v
        else: break
    return r
def sgn(v,w): return v-(1<<w) if v is not None and v>=(1<<(w-1)) else v
clk_edges=[t_ for t_,v in tr['clk'] if v==1]

ST2=['IDLE','BIAS','INIT','set','wait','do','rset','rmem','rdo','rwait','WR','NXT','DONE']
def render3(c0,c1,path,rows,figsize,lm=1.25):
    fig,ax=plt.subplots(figsize=figsize,dpi=260)
    T0=clk_edges[c0]-1; T1=clk_edges[c1]-1
    span=T1-T0; px_per_ns=(figsize[0]-lm-0.1)/span
    ax.set_xlim(T0-lm/px_per_ns,T1); ax.set_ylim(-len(rows),0.05)
    for i,(name,key,kind) in enumerate(rows):
        y=-i-0.5; h=0.30
        ax.text(T0-0.08/px_per_ns,y,name,ha='right',va='center',fontsize=8.2,family='monospace')
        if kind=='bit':
            xs=[T0];ys=[at(key,T0)]
            for t_,v in tr[key]:
                if T0<t_<=T1: xs+=[t_,t_];ys+=[ys[-1],v]
            xs.append(T1);ys.append(ys[-1])
            ax.plot(xs,[y-h+2*h*(0 if q is None else q) for q in ys],color='#1a7f37',lw=1.3)
        else:
            ch=sorted(set([T0]+[t_ for t_,v in tr[key] if T0<t_<T1]+[T1]))
            segs=[]
            for a,b in zip(ch[:-1],ch[1:]):
                v=at(key,a+0.01)
                if segs and segs[-1][2]==v: segs[-1][1]=b
                else: segs.append([a,b,v])
            for a,b,v in segs:
                e=0.5
                ax.add_patch(Polygon([(a,y),(a+e,y+h),(b-e,y+h),(b,y),(b-e,y-h),(a+e,y-h)],closed=True,fill=False,ec='#1a7f37',lw=1.1))
                if kind=='state': s_=ST2[v] if v is not None and v<len(ST2) else '?'
                elif kind=='dec': s_='-' if v is None else str(v)
                else: s_='-' if v is None else str(sgn(v,width[key]))
                fs=7.4
                if (b-a)*px_per_ns*72 > len(s_)*fs*0.62+3: ax.text((a+b)/2,y,s_,ha='center',va='center',fontsize=fs,family='monospace')
    for i in range(len(rows)+1): ax.axhline(-i,color='#e2e2e2',lw=0.5)
    for k in range(c0,c1+1): ax.axvline(clk_edges[k]-1,color='#ececec',lw=0.4,zorder=0)
    ax.set_yticks([]); 
    ax.tick_params(axis='x',labelsize=8)
    ax.set_xlabel('time (ns)   |   50 MHz clock, 1 cycle = 20 ns',fontsize=8.5)
    for sp in ('top','right','left'): ax.spines[sp].set_visible(False)
    fig.subplots_adjust(left=0,right=1,top=0.995,bottom=0.12)
    fig.savefig(path); plt.close(fig)

rows=[('clk','clk','bit'),('state','state','state'),('k_cnt','k_cnt','dec'),('x_pe','x_pe','sdec'),('w_pe','w_pe','sdec'),('acc_pe','acc_pe','sdec'),
 ('requant_valid_o','rq_valid_o','bit'),('out_we','out_we','bit'),('out_data','out_data','sdec')]
ws=[t_ for t_,v in tr['out_we'] if v==1]
w=[x for x in ws if abs(at('t_cnt',x-1)-102)<0.5][0]
cw=min(range(len(clk_edges)),key=lambda i:abs(clk_edges[i]-w))
render3(cw-30,cw+3,OUT,rows,(11.53,3.55))
print('ok',w)
