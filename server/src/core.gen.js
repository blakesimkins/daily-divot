// GENERATED from tools/core.js by server/scripts/make-core.cjs. Do not edit.
const cl=(v,a,b)=>v<a?a:v>b?b:v;
const sstep=(a,b,x)=>{const t=cl((x-a)/(b-a),0,1);return t*t*(3-2*t)};
const lerp=(a,b,t)=>a+(b-a)*t;
/* ---------- portable sin, cos, atan2 ----------
   fdlibm, as V8 has it (Chrome, Node and the server's Workers), with atan2's |y/x| > 2^60 case as in FreeBSD and V8, so the game gets the same bits on every engine and on iOS.
   Math.sin, Math.cos and Math.atan2 are each engine's own, and differ in the last bit now and then; the physics
   is chaotic, so one bit can move a ball. DivotCore has the same port (Sources/DivotCore/Trig.swift). */
const TRIG=(()=>{
 const F=new Float64Array(1),U=new Int32Array(F.buffer),L=new Uint8Array(F.buffer);F[0]=1;const HI=L[7]===0x3f?1:0,LO=1-HI;
 const hi=x=>{F[0]=x;return U[HI]},lo=x=>{F[0]=x;return U[LO]>>>0},mk=(h,l)=>{U[HI]=h;U[LO]=l;return F[0]};
 const S1=mk(0xBFC55555,0x55555549),S2=mk(0x3F811111,0x1110F8A6),S3=mk(0xBF2A01A0,0x19C161D5),S4=mk(0x3EC71DE3,0x57B1FE7D),
  S5=mk(0xBE5AE5E6,0x8A2B9CEB),S6=mk(0x3DE5D93A,0x5ACFD57C);
 const C1=mk(0x3FA55555,0x5555554C),C2=mk(0xBF56C16C,0x16C15177),C3=mk(0x3EFA01A0,0x19CB1590),C4=mk(0xBE927E4F,0x809C52AD),
  C5=mk(0x3E21EE9E,0xBDB4B1C4),C6=mk(0xBDA8FAE9,0xBE8838D4);
 const ksin=(x,y,iy)=>{
  if((hi(x)&0x7fffffff)<0x3e400000&&(x|0)===0)return x;
  const z=x*x,v=z*x,r=S2+z*(S3+z*(S4+z*(S5+z*S6)));
  return iy===0?x+v*(S1+z*r):x-((z*(0.5*y-v*r)-y)-v*S1);
 };
 const kcos=(x,y)=>{
  const ix=hi(x)&0x7fffffff;
  if(ix<0x3e400000&&(x|0)===0)return 1;
  const z=x*x,r=z*(C1+z*(C2+z*(C3+z*(C4+z*(C5+z*C6)))));
  if(ix<0x3FD33333)return 1-(0.5*z-(z*r-x*y));
  const qx=ix>0x3fe90000?0.28125:mk(ix-0x00200000,0);
  return (1-qx)-((0.5*z-qx)-(z*r-x*y));
 };
 const IPIO2=[0xA2F983,0x6E4E44,0x1529FC,0x2757D1,0xF534DD,0xC0DB62,0x95993C,0x439041,0xFE5163,0xABDEBB,0xC561B7,0x246E3A,
  0x424DD2,0xE00649,0x2EEA09,0xD1921C,0xFE1DEB,0x1CB129,0xA73EE8,0x8235F5,0x2EBB44,0x84E99C,0x7026B4,0x5F7E41,0x3991D6,0x398353,
  0x39F49C,0x845F8B,0xBDF928,0x3B1FF8,0x97FFDE,0x05980F,0xEF2F11,0x8B5A0A,0x6D1F6D,0x367ECF,0x27CB09,0xB74F46,0x3F669E,0x5FEA2D,
  0x7527BA,0xC7EBE5,0xF17B3D,0x0739F7,0x8A5292,0xEA6BFB,0x5FB11F,0x8D5D08,0x560330,0x46FC7B,0x6BABF0,0xCFBC20,0x9AF436,0x1DA9E3,
  0x91615E,0xE61B08,0x659985,0x5F14A0,0x68408D,0xFFD880,0x4D7327,0x310606,0x1556CA,0x73A8C9,0x60E27B,0xC08C6B];
 const NPIO2HW=[0x3FF921FB,0x400921FB,0x4012D97C,0x401921FB,0x401F6A7A,0x4022D97C,0x4025FDBB,0x402921FB,0x402C463A,0x402F6A7A,
  0x4031475C,0x4032D97C,0x40346B9C,0x4035FDBB,0x40378FDB,0x403921FB,0x403AB41B,0x403C463A,0x403DD85A,0x403F6A7A,0x40407E4C,
  0x4041475C,0x4042106C,0x4042D97C,0x4043A28C,0x40446B9C,0x404534AC,0x4045FDBB,0x4046C6CB,0x40478FDB,0x404858EB,0x404921FB];
 const PIO2=[mk(0x3FF921FB,0x40000000),mk(0x3E74442D,0),mk(0x3CF84698,0x80000000),mk(0x3B78CC51,0x60000000),
  mk(0x39F01B83,0x80000000),mk(0x387A2520,0x40000000),mk(0x36E38222,0x80000000),mk(0x3569F31D,0)];
 const two24=16777216,twon24=1/16777216,sc=(x,n)=>x*2**n;
 const invpio2=mk(0x3FE45F30,0x6DC9C883),pio2_1=mk(0x3FF921FB,0x54400000),pio2_1t=mk(0x3DD0B461,0x1A626331),
  pio2_2=mk(0x3DD0B461,0x1A600000),pio2_2t=mk(0x3BA3198A,0x2E037073),pio2_3=mk(0x3BA3198A,0x2E000000),pio2_3t=mk(0x397B839A,0x252049C1);
 // __kernel_rem_pio2 for prec 2 (53 bits), the only precision sin and cos use.
 function kremPio2(x,y,e0,nx){
  const jk=4,jp=jk,jx=nx-1,jv=Math.max(0,((e0-3)/24)|0),f=[],q=[],fq=[],iq=[];
  let q0=e0-24*(jv+1),j=jv-jx,m=jx+jk,i,k,z,fw,n,ih,jz=jk,carry;
  for(i=0;i<=m;i++,j++)f[i]=j<0?0:IPIO2[j];
  for(i=0;i<=jk;i++){fw=0;for(j=0;j<=jx;j++)fw+=x[j]*f[jx+i-j];q[i]=fw}
  for(;;){
   for(i=0,j=jz,z=q[jz];j>0;i++,j--){fw=(twon24*z)|0;iq[i]=(z-two24*fw)|0;z=q[j-1]+fw}
   z=sc(z,q0);z-=8*Math.floor(z*0.125);n=z|0;z-=n;ih=0;
   if(q0>0){i=iq[jz-1]>>(24-q0);n+=i;iq[jz-1]-=i<<(24-q0);ih=iq[jz-1]>>(23-q0)}
   else if(q0===0)ih=iq[jz-1]>>23;
   else if(z>=0.5)ih=2;
   if(ih>0){
    n+=1;carry=0;
    for(i=0;i<jz;i++){j=iq[i];if(carry===0){if(j!==0){carry=1;iq[i]=0x1000000-j}}else iq[i]=0xffffff-j}
    if(q0===1)iq[jz-1]&=0x7fffff;else if(q0===2)iq[jz-1]&=0x3fffff;
    if(ih===2){z=1-z;if(carry!==0)z-=sc(1,q0)}
   }
   if(z===0){
    j=0;for(i=jz-1;i>=jk;i--)j|=iq[i];
    if(j===0){
     for(k=1;iq[jk-k]===0;k++);
     for(i=jz+1;i<=jz+k;i++){f[jx+i]=IPIO2[jv+i];fw=0;for(j=0;j<=jx;j++)fw+=x[j]*f[jx+i-j];q[i]=fw}
     jz+=k;continue;
    }
   }
   break;
  }
  if(z===0){jz-=1;q0-=24;while(iq[jz]===0){jz--;q0-=24}}
  else{z=sc(z,-q0);if(z>=two24){fw=(twon24*z)|0;iq[jz]=(z-two24*fw)|0;jz+=1;q0+=24;iq[jz]=fw}else iq[jz]=z|0}
  fw=sc(1,q0);
  for(i=jz;i>=0;i--){q[i]=fw*iq[i];fw*=twon24}
  for(i=jz;i>=0;i--){fw=0;for(k=0;k<=jp&&k<=jz-i;k++)fw+=PIO2[k]*q[i+k];fq[jz-i]=fw}
  fw=0;for(i=jz;i>=0;i--)fw+=fq[i];
  y[0]=ih===0?fw:-fw;
  fw=fq[0]-fw;for(i=1;i<=jz;i++)fw+=fq[i];
  y[1]=ih===0?fw:-fw;
  return n&7;
 }
 // __ieee754_rem_pio2: x - n*pi/2 as y[0]+y[1], returns n.
 function remPio2(x,y){
  const hx=hi(x),ix=hx&0x7fffffff;let z,w,t,r,fn,n,i,j;
  if(ix<0x4002d97c){
   if(hx>0){z=x-pio2_1;if(ix!==0x3ff921fb){y[0]=z-pio2_1t;y[1]=(z-y[0])-pio2_1t}else{z-=pio2_2;y[0]=z-pio2_2t;y[1]=(z-y[0])-pio2_2t}return 1}
   z=x+pio2_1;if(ix!==0x3ff921fb){y[0]=z+pio2_1t;y[1]=(z-y[0])+pio2_1t}else{z+=pio2_2;y[0]=z+pio2_2t;y[1]=(z-y[0])+pio2_2t}return -1;
  }
  if(ix<=0x413921fb){
   t=Math.abs(x);n=(t*invpio2+0.5)|0;fn=n;r=t-fn*pio2_1;w=fn*pio2_1t;
   if(n<32&&ix!==NPIO2HW[n-1])y[0]=r-w;
   else{
    j=ix>>20;y[0]=r-w;i=j-((hi(y[0])>>20)&0x7ff);
    if(i>16){
     t=r;w=fn*pio2_2;r=t-w;w=fn*pio2_2t-((t-r)-w);y[0]=r-w;i=j-((hi(y[0])>>20)&0x7ff);
     if(i>49){t=r;w=fn*pio2_3;r=t-w;w=fn*pio2_3t-((t-r)-w);y[0]=r-w}
    }
   }
   y[1]=(r-y[0])-w;
   if(hx<0){y[0]=-y[0];y[1]=-y[1];return -n}
   return n;
  }
  const e0=(ix>>20)-1046;z=mk(ix-(e0<<20),lo(x));
  const tx=[0,0,0];for(i=0;i<2;i++){tx[i]=z|0;z=(z-tx[i])*two24}tx[2]=z;
  let nx=3;while(tx[nx-1]===0)nx--;
  n=kremPio2(tx,y,e0,nx);
  if(hx<0){y[0]=-y[0];y[1]=-y[1];return -n}
  return n;
 }
 const Y=[0,0];
 function sin(x){
  const ix=hi(x)&0x7fffffff;
  if(ix<=0x3fe921fb)return ksin(x,0,0);
  if(ix>=0x7ff00000)return x-x;
  switch(remPio2(x,Y)&3){case 0:return ksin(Y[0],Y[1],1);case 1:return kcos(Y[0],Y[1]);case 2:return -ksin(Y[0],Y[1],1);default:return -kcos(Y[0],Y[1])}
 }
 function cos(x){
  const ix=hi(x)&0x7fffffff;
  if(ix<=0x3fe921fb)return kcos(x,0);
  if(ix>=0x7ff00000)return x-x;
  switch(remPio2(x,Y)&3){case 0:return kcos(Y[0],Y[1]);case 1:return -ksin(Y[0],Y[1],1);case 2:return -kcos(Y[0],Y[1]);default:return ksin(Y[0],Y[1],1)}
 }
 const ATHI=[mk(0x3FDDAC67,0x0561BB4F),mk(0x3FE921FB,0x54442D18),mk(0x3FEF730B,0xD281F69B),mk(0x3FF921FB,0x54442D18)],
  ATLO=[mk(0x3C7A2B7F,0x222F65E2),mk(0x3C81A626,0x33145C07),mk(0x3C700788,0x7AF0CBBD),mk(0x3C91A626,0x33145C07)],
  AT=[mk(0x3FD55555,0x5555550D),mk(0xBFC99999,0x9998EBC4),mk(0x3FC24924,0x920083FF),mk(0xBFBC71C6,0xFE231671),
   mk(0x3FB745CD,0xC54C206E),mk(0xBFB3B0F2,0xAF749A6D),mk(0x3FB10D66,0xA0D03D51),mk(0xBFADDE2D,0x52DEFD9A),
   mk(0x3FA97B4B,0x24760DEB),mk(0xBFA2B444,0x2C6A6C2F),mk(0x3F90AD3A,0xE322DA11)];
 function atan(x){
  const hx=hi(x),ix=hx&0x7fffffff;let id;
  if(ix>=0x44100000){if(x!==x)return x+x;return hx>0?ATHI[3]+ATLO[3]:-ATHI[3]-ATLO[3]}
  if(ix<0x3fdc0000){if(ix<0x3e200000)return x;id=-1}
  else{
   x=Math.abs(x);
   if(ix<0x3ff30000){if(ix<0x3fe60000){id=0;x=(2*x-1)/(2+x)}else{id=1;x=(x-1)/(x+1)}}
   else if(ix<0x40038000){id=2;x=(x-1.5)/(1+1.5*x)}
   else{id=3;x=-1/x}
  }
  const z=x*x,w=z*z,
   s1=z*(AT[0]+w*(AT[2]+w*(AT[4]+w*(AT[6]+w*(AT[8]+w*AT[10]))))),
   s2=w*(AT[1]+w*(AT[3]+w*(AT[5]+w*(AT[7]+w*AT[9]))));
  if(id<0)return x-x*(s1+s2);
  const r=ATHI[id]-((x*(s1+s2)-ATLO[id])-x);
  return hx<0?-r:r;
 }
 const PI=mk(0x400921FB,0x54442D18),PI_LO=mk(0x3CA1A626,0x33145C07),PI_2=mk(0x3FF921FB,0x54442D18),PI_4=mk(0x3FE921FB,0x54442D18);
 function atan2(y,x){
  if(x!==x||y!==y)return x+y;
  if(x===1)return atan(y);
  const hx=hi(x),hy=hi(y),ix=hx&0x7fffffff,iy=hy&0x7fffffff;let m=((hy>>>31)&1)|((hx>>>30)&2);
  if(y===0){if(m<2)return y;return m===2?PI:-PI}
  if(x===0)return hy<0?-PI_2:PI_2;
  if(ix===0x7ff00000){
   if(iy===0x7ff00000)return [PI_4,-PI_4,3*PI_4,-3*PI_4][m];
   return [0,-0,PI,-PI][m];
  }
  if(iy===0x7ff00000)return hy<0?-PI_2:PI_2;
  const k=(iy-ix)>>20;let z;
  if(k>60){z=PI_2+0.5*PI_LO;m&=1}
  else if(hx<0&&k<-60)z=0;
  else z=atan(Math.abs(y/x));
  switch(m){case 0:return z;case 1:return -z;case 2:return PI-(z-PI_LO);default:return (z-PI_LO)-PI}
 }
 return {sin,cos,atan2};
})();
const {sin:psin,cos:pcos,atan2:patan2}=TRIG;
/* ---------- random + dates ---------- */
function hash(s){let h=1779033703;for(const c of s){h=Math.imul(h^c.charCodeAt(0),3432918353);h=h<<13|h>>>19}return h>>>0}
function rng(a){return()=>{a|=0;a=a+0x6D2B79F5|0;let t=Math.imul(a^a>>>15,1|a);t=t+Math.imul(t^t>>>7,61|t)^t;return((t^t>>>14)>>>0)/4294967296}}
const pad=n=>String(n).padStart(2,'0');
const dstr=d=>d.getFullYear()+'-'+pad(d.getMonth()+1)+'-'+pad(d.getDate());
const today=()=>dstr(new Date());
function shiftDay(s,n){const[y,m,d]=s.split('-').map(Number);return dstr(new Date(y,m-1,d+n))}
function dayNum(s){const[y,m,d]=s.split('-').map(Number);return Math.round((Date.UTC(y,m-1,d)-Date.UTC(2026,11,1))/864e5)+1}
function niceDate(s){const[y,m,d]=s.split('-').map(Number);return new Date(y,m-1,d).toLocaleDateString(undefined,{weekday:'short',month:'short',day:'numeric'})}

/* ---------- surfaces, clubs, themes ---------- */
const SURF={
 fair:{e:.25,mu:.62,c:'#7ad86a'},rough:{e:.2,mu:1.3,c:'#2f8a3a'},sand:{e:.04,mu:4,c:'#f3d68c'},green:{e:.25,mu:.2,c:'#a4ec86'},
 wood:{e:.42,mu:.5,c:'#c4874e'},bounce:{e:.72,mu:.4,c:'#ff6b8b'},ice:{e:.3,mu:.08,c:'#e2f8ff'},snow:{e:.08,mu:1.9,c:'#ffffff'},
 roof:{e:.36,mu:.55,c:'#8a8ea3'},turf:{e:.25,mu:.22,c:'#7be06a'},carpet:{e:.2,mu:.55,c:'#e0734f'},counter:{e:.4,mu:.22,c:'#f4f1ea'},
 rock:{e:.45,mu:.6,c:'#6a5866'},ash:{e:.28,mu:.55,c:'#9a8183'},moon:{e:.3,mu:.65,c:'#d8d5e4'},dust:{e:.05,mu:3,c:'#aaa5bd'},
 metal:{e:.5,mu:.4,c:'#b4bccc'},rug:{e:.22,mu:.22,c:'#6fd0a8'},floor:{e:.4,mu:.5,c:'#b77a4b'},oob:{e:.2,mu:1.5,c:'#2f7a3a'}
};
const ROUGHISH={rough:.9,snow:.88,oob:.8,sand:.65,dust:.65};
const G0=22;
const CLUBS=[{name:'Driver',v:84,loft:18,carry:'~180'},{name:'Iron',v:56,loft:33,carry:'~130'},{name:'Wedge',v:41,loft:50,carry:'~75'},{name:'Putter',v:26,loft:0,carry:'roll'}];
const THEMES=[
 {id:'links',name:'Pinecrest Links',blurb:'A proper course. Ponds, bunkers and a breeze off the hills.',kind:'terrain',A:2.6,fw:13,fair:'fair',rough:'rough',bunker:'sand',green:'green',oob:'oob',g:G0,wind:1,
  sky:['#5cc2ff','#dff6ff'],far:'#7cc98a',flag:'#ff4d4d',band:'#3fa34d',props:'tree',feat:{ponds:[1,2],bunkers:[3,6]}},
 {id:'city',name:'Downtown Rooftops',blurb:'Hop the gaps between skyscrapers. Miss, and it is a long way down.',kind:'platform',fw:14,fair:'roof',rough:'roof',green:'turf',floorY:-70,floorC:'#3b3550',g:G0,wind:1.4,
  sky:['#ff8f6b','#ffe0a6'],far:'#7a5a8f',flag:'#2ec4b6',band:'#f06a4f',gap:[12,26],seg:[45,90],step:7,props:'roof'},
 {id:'house',name:'The Living Room',blurb:'You are tiny. Carpet rough, couch cushions that launch you, and a coffee table to sneak under.',kind:'terrain',A:0,fw:12,fair:'carpet',rough:'floor',bunker:null,green:'rug',oob:'floor',g:G0,wind:0,
  sky:['#ffe2a6','#ffd27e'],far:'#f3c46b',flag:'#7a4dff',band:'#e0a94a',props:'furniture',feat:{}},
 {id:'kitchen',name:'Kitchen Counter',blurb:'Slick marble countertops, toasters in the way, and a long fall to the floor.',kind:'platform',fw:11,fair:'counter',rough:'counter',green:'rug',floorY:-45,floorC:'#e9e2d0',g:G0,wind:0,
  sky:['#d6f2ea','#bfe7da'],far:'#7fb7a8',flag:'#ff7a00',band:'#4f9a8a',gap:[9,18],seg:[50,95],step:0,props:'kitchen'},
 {id:'glacier',name:'Glacier Pass',blurb:'Ice runs forever, snow stops you dead, and crevasses swallow balls whole.',kind:'terrain',A:3,fw:13,fair:'ice',rough:'snow',bunker:'snow',green:'green',oob:'snow',g:G0,wind:1.2,
  sky:['#8fd0ff','#f2fbff'],far:'#cfe7f7',flag:'#ff4d6d',band:'#4aa3d8',props:'pine',feat:{bands:['void',1,2,[4,8]],bunkers:[2,4]}},
 {id:'lava',name:'Lava Lands',blurb:'Ash fairways over rivers of lava. Bring spare balls.',kind:'terrain',A:2.2,fw:12,fair:'ash',rough:'rock',bunker:'ash',green:'green',oob:'rock',g:G0,wind:.8,
  sky:['#3a1232','#ff7a45'],far:'#4a1d35',flag:'#ffd23f',band:'#d9452b',props:'rocks',feat:{bands:['lava',1,2,[6,12]]}},
 {id:'moon',name:'Moon Base',blurb:'One-third gravity, zero wind, and craters everywhere.',kind:'terrain',A:2,fw:14,fair:'moon',rough:'moon',bunker:'dust',green:'turf',oob:'dust',g:8,wind:0,
  sky:['#05030f','#1f1846'],far:'#4b466a',flag:'#3a86ff',band:'#5b4fbf',props:'moon',feat:{craters:[3,6],bands:['void',0,1,[6,10]]}},
 {id:'cove',name:'Pirate Cove',blurb:'Island hopping over open sea, with beach sand and creaky docks.',kind:'terrain',A:1.4,fw:12,fair:'fair',rough:'rough',bunker:'sand',green:'green',oob:'sand',g:G0,wind:1.5,sea:-1.2,
  sky:['#4fcbff','#d2f4ff'],far:'#5aa36a',flag:'#111111',band:'#1fa3c6',props:'cove',feat:{bands:['water',1,2,[8,16]],bunkers:[1,3]}}
];
const PARS=[4,3,5,4,4,3,4,5,4];
// From course day WEEK_DAY (2026-12-28, a Monday) each weekday has its own world (same as DivotCore Themes.forDate):
// Mon links, Tue house/kitchen and Wed moon/glacier on alternate weeks, Thu city, Fri cove, Sat links, Sun lava.
const WEEK_DAY=28;
function weekTheme(n){const k=n-WEEK_DAY,odd=Math.floor(k/7)%2===1;const id=['links',odd?'kitchen':'house',odd?'glacier':'moon','city','cove','links','lava'][k%7];return THEMES.find(t=>t.id===id)}
const themeFor=date=>{const n=dayNum(date);return n>=WEEK_DAY?weekTheme(n):THEMES[((n%THEMES.length)+THEMES.length)%THEMES.length]};

/* ---------- course generation ---------- */
function closestPath(path,x,z){let best={d:1e9,t:0,tx:0,tz:1},acc=0;
 for(let i=1;i<path.length;i++){const a=path[i-1],b=path[i],ex=b[0]-a[0],ez=b[1]-a[1],l=Math.hypot(ex,ez);let t=((x-a[0])*ex+(z-a[1])*ez)/(l*l);const tc=cl(t,0,1);const px=a[0]+ex*tc,pz=a[1]+ez*tc,d=Math.hypot(x-px,z-pz);if(d<best.d)best={d,t:acc+(i===1&&t<0?t:i===path.length-1&&t>1?t:tc)*l,tx:ex/l,tz:ez/l};acc+=l}
 return best}
function pointAt(path,t){let acc=0;for(let i=1;i<path.length;i++){const a=path[i-1],b=path[i],l=Math.hypot(b[0]-a[0],b[1]-a[1]);if(t<=acc+l||i===path.length-1){const k=cl((t-acc)/l,0,1);return{x:a[0]+(b[0]-a[0])*k,z:a[1]+(b[1]-a[1])*k,tx:(b[0]-a[0])/l,tz:(b[1]-a[1])/l}}acc+=l}}
function genHole(th,r,par){
 const L=par===3?115+r()*55:par===4?255+r()*75:390+r()*70;
 const nSeg=par===3?1:par===4?2:3;
 const path=[[0,0]];let yaw=(r()-.5)*.3,x=0,z=0;
 for(let i=0;i<nSeg;i++){const l=L/nSeg*(nSeg>1?.8+r()*.4:1);if(i>0)yaw+=(r()<.5?-1:1)*(.25+r()*.4);x+=psin(yaw)*l;z+=pcos(yaw)*l;path.push([x,z])}
 let len=0;for(let i=1;i<path.length;i++)len+=Math.hypot(path[i][0]-path[i-1][0],path[i][1]-path[i-1][1]);
 const cup={x,z,y:0},tee={x:0,z:0,y:0};
 const H={path,len,th,par,cup,tee,fw:th.fw+4,gr:12,boxes:[],cyls:[],bunkers:[],ponds:[],bands:[],craters:[],decor:[],g:th.g,
  ph:[r()*6.3,r()*6.3,r()*6.3,r()*6.3],fq:[.018+r()*.012,.02+r()*.012,.045+r()*.02]};
 const ws=(r()*2-1)*3.5*th.wind,wa=r()*Math.PI*2;H.wind={x:psin(wa)*ws,z:pcos(wa)*ws};
 const along=(t,off)=>{const p=pointAt(path,t);return{x:p.x-p.tz*off,z:p.z+p.tx*off,tx:p.tx,tz:p.tz}};
 const okT=t=>t>35&&t<len-28;
 const F=th.feat||{};
 const nIn=a=>a?a[0]+Math.floor(r()*(a[1]-a[0]+1)):0;
 if(th.kind==='terrain'){
  for(let i=0,n=nIn(F.bunkers);i<n;i++){const nearGreen=i===0||r()<.3;let p;if(nearGreen){const a=r()*Math.PI*2;p={x:cup.x+psin(a)*(H.gr+4),z:cup.z+pcos(a)*(H.gr+4)}}else{const t=60+r()*(len-110);p=along(t,(r()<.5?-1:1)*(H.fw*.5+r()*H.fw*.7))}H.bunkers.push({x:p.x,z:p.z,r:4+r()*3.5,dep:1.3})}
  for(let i=0,n=nIn(F.craters);i<n;i++){const t=40+r()*(len-80);const p=along(t,(r()-.5)*H.fw*1.6);H.craters.push({x:p.x,z:p.z,r:6+r()*8,dep:2+r()*1.5})}
  for(let i=0,n=nIn(F.ponds);i<n;i++){const t=par===3?len-H.gr-14-r()*20:50+r()*(len-100);if(!okT(t))continue;const p=along(t,(r()-.5)*H.fw*1.2);const rr=Math.min(9+r()*8,Math.hypot(p.x-cup.x,p.z-cup.z)-H.gr-5,Math.hypot(p.x,p.z)-14);if(rr>5)H.ponds.push({x:p.x,z:p.z,r:rr,base:0})}
  if(F.bands){const[kind,a,b,w]=F.bands;let n=a+Math.floor(r()*(b-a+1));if(par===3&&n===0)n=1;const used=[];for(let i=0;i<n;i++){let t=par===3?len*.4+r()*len*.2:45+r()*(len-95);if(!okT(t)||t>len-H.gr-26||used.some(u=>Math.abs(u-t)<40))continue;used.push(t);const p=pointAt(path,t);H.bands.push({x:p.x,z:p.z,tx:p.tx,tz:p.tz,w:(w[0]+r()*(w[1]-w[0]))/2,kind,base:0})}}
 }else{
  let t=-25,top=0;
  while(t<len+25){const seg=th.seg[0]+r()*(th.seg[1]-th.seg[0]);let t1=t+seg;if(t1>len-30||len+25-t1<40)t1=len+25;
   const last=t1>=len+25;addRun(H,t,t1,top,last);if(last)break;
   t=t1+th.gap[0]+r()*(th.gap[1]-th.gap[0]);top=cl(top+(r()-.5)*2*th.step,-12,12)}
 }
 if(th.kind==='terrain'){
  H.teeY=baseH(H,0,0);H.cupBase=baseH(H,cup.x,cup.z);
  for(const p of H.ponds)p.base=baseH(H,p.x,p.z);
  for(const b of H.bands)b.base=baseH(H,b.x,b.z);
  cup.y=hAt(H,cup.x,cup.z);tee.y=hAt(H,0,0);
 }else{cup.y=topAt(H,cup.x,cup.z)??0;tee.y=topAt(H,0,0)??0}
 placeProps(H,r,along,okT);
 return H;
}
function addRun(H,t0,t1,top,last){
 const th=H.th,path=H.path,w=H.fw+3;let acc=0;
 for(let i=1;i<path.length;i++){const a=path[i-1],b=path[i],l=Math.hypot(b[0]-a[0],b[1]-a[1]);
  const s0=Math.max(t0,i===1?-1e9:acc),s1=Math.min(t1,i===path.length-1?1e9:acc+l);
  if(s1>s0){const tx=(b[0]-a[0])/l,tz=(b[1]-a[1])/l,m=(s0+s1)/2-acc;const cx=a[0]+tx*m,cz=a[1]+tz*m;
   H.boxes.push({x:cx,y:top-40,z:cz,hx:w,hy:40,hz:(s1-s0)/2+(s1<t1?w*.4:0),yaw:patan2(tx,tz),s:th.fair,k:'bld',ground:true,green:last,col:th.id==='city'?['#6b5b95','#5a4a7a','#7c6aa8','#4f6d8f'][(Math.abs(cx*7+cz*3)|0)%4]:'#4f7898'})}
  acc+=l}
}
function baseH(H,x,z){const th=H.th;if(th.kind==='platform')return th.floorY;if(!th.A)return 0;const f=H.fq,p=H.ph;
 const v=th.A*(psin(x*f[0]+p[0])*pcos(z*f[1]+p[1])+.45*psin((x+z)*f[2]+p[2])+.3*pcos((x-z)*f[1]*.7+p[3]));return th.sea!=null?Math.max(v,th.sea+1):v}
function hAt(H,x,z){
 const th=H.th;if(th.kind==='platform')return th.floorY;
 let h=baseH(H,x,z);
 h=lerp(H.teeY??h,h,sstep(5,12,Math.hypot(x,z)));
 h=lerp((H.cupBase??h)+gBrk(H,x,z),h,sstep(H.gr,H.gr+8,Math.hypot(x-H.cup.x,z-H.cup.z)));
 for(const b of H.bunkers){const d=Math.hypot(x-b.x,z-b.z);if(d<b.r)h-=b.dep*(1-(d/b.r)**2)}
 if(H.brk&&th.sea!=null&&H.bunkers.some(b=>Math.hypot(x-b.x,z-b.z)<b.r))h=Math.max(h,th.sea+.35);
 for(const c of H.craters){const d=Math.hypot(x-c.x,z-c.z);if(d<c.r)h-=c.dep*(1-(d/c.r)**2);else if(d<c.r+3)h+=.6*psin((d-c.r)/3*Math.PI)}
 for(const p of H.ponds){const d=Math.hypot(x-p.x,z-p.z);if(d<p.r+4)h=lerp(h,p.base-4,1-sstep(p.r-2,p.r+4,d))}
 for(const b of H.bands){const a=Math.abs((x-b.x)*b.tx+(z-b.z)*b.tz);if(a<b.w+4){const k=1-sstep(b.w-1,b.w+3,a);h=lerp(h,b.kind==='void'?-60:b.base-4,k)}}
 if(th.sea!=null){const c=closestPath(H.path,x,z),land=H.fw+7,dc=Math.hypot(x-H.cup.x,z-H.cup.z);h=lerp(h,th.sea-4,Math.min(sstep(land,land+8,c.d),sstep(H.gr+20,H.gr+28,dc)))}
 return h;
}
function inBand(b,x,z){return Math.abs((x-b.x)*b.tx+(z-b.z)*b.tz)<b.w}
function surfAt(H,x,z){const th=H.th;if(Math.hypot(x-H.cup.x,z-H.cup.z)<H.gr)return th.green;
 for(const b of H.bunkers)if(Math.hypot(x-b.x,z-b.z)<b.r-.3)return th.bunker||th.rough;
 for(const c of H.craters)if(Math.hypot(x-c.x,z-c.z)<c.r*.75)return th.bunker||th.rough;
 const d=closestPath(H.path,x,z).d;if(d<H.fw)return th.fair;if(d<H.fw+10)return th.rough;return th.oob}
function topAt(H,x,z,groundOnly){let best=null;for(const b of H.boxes){if(groundOnly&&!b.ground)continue;const lx=x-b.x,lz=z-b.z,c=pcos(b.yaw),s=psin(b.yaw);const u=lx*c-lz*s,v=lx*s+lz*c;if(Math.abs(u)<=b.hx&&Math.abs(v)<=b.hz){const y=b.y+b.hy;if(best==null||y>best)best=y}}return best}
function placeProps(H,r,along,okT){
 const th=H.th,P=th.props,len=H.len;
 const box=o=>H.boxes.push(Object.assign({yaw:0,s:'wood',col:'#c4874e'},o));
 const clearOfGreen=p=>Math.hypot(p.x-H.cup.x,p.z-H.cup.z)>H.gr+5&&Math.hypot(p.x,p.z)>16;
 const ground=p=>th.kind==='platform'?topAt(H,p.x,p.z,true):hAt(H,p.x,p.z);
 const edge=(fn,step)=>{for(let t=-10;t<len+30;t+=step*(.6+r()*.8))for(const sd of[-1,1]){if(r()<.35)continue;const p=along(t,sd*(H.fw+4+r()*14));if(!clearOfGreen(p))continue;const y=ground(p);if(y==null||y<-20)continue;if(H.bands.some(b=>Math.abs((p.x-b.x)*b.tx+(p.z-b.z)*b.tz)<b.w+4)||H.ponds.some(q=>Math.hypot(p.x-q.x,p.z-q.z)<q.r+4))continue;if(th.sea!=null&&y<th.sea+.3)continue;fn(p,y)}};
 const obst=(n,fn)=>{for(let i=0;i<n;i++){const t=40+r()*(len-90);if(!okT(t))continue;const p=along(t,(r()-.5)*H.fw*1.3);if(!clearOfGreen(p))continue;const y=ground(p);if(y==null)continue;if(H.bands.some(b=>Math.abs((p.x-b.x)*b.tx+(p.z-b.z)*b.tz)<b.w+6))continue;if(H.ponds.some(q=>Math.hypot(p.x-q.x,p.z-q.z)<q.r+6))continue;fn(p,y,patan2(p.tx,p.tz))}};
 if(P==='tree')edge((p,y)=>{const s=.8+r()*.6;H.cyls.push({x:p.x,z:p.z,r:.7*s,y0:y-1,y1:y+5*s,s:'wood'});H.decor.push({k:'tree',x:p.x,y,z:p.z,s})},26);
 if(P==='pine'){edge((p,y)=>{const s=.8+r()*.6;H.cyls.push({x:p.x,z:p.z,r:.6*s,y0:y-1,y1:y+6*s,s:'wood'});H.decor.push({k:'pine',x:p.x,y,z:p.z,s})},24);
  obst(1+r()*2|0,(p,y,a)=>box({x:p.x,y:y+1.6,z:p.z,hx:2.2,hy:2,hz:2.2,yaw:a+r(),s:'ice',k:'ice',col:'#bdefff'}))}
 if(P==='rocks'){obst(2+r()*3|0,(p,y)=>{const s=1.6+r()*1.6;box({x:p.x,y:y+s*.6,z:p.z,hx:s,hy:s,hz:s,yaw:r()*3,s:'rock',k:'rock',col:'#6e5864'})});edge((p,y)=>H.decor.push({k:'spire',x:p.x,y,z:p.z,s:.7+r()*.8}),40)}
 if(P==='moon'){obst(1+r()*2|0,(p,y,a)=>box({x:p.x,y:y+1.8,z:p.z,hx:3.5,hy:2,hz:2.4,yaw:a,s:'metal',k:'module',col:'#e8eaf2'}));edge((p,y)=>H.decor.push({k:'antenna',x:p.x,y,z:p.z,s:1}),70)}
 if(P==='cove'){edge((p,y)=>{const s=.8+r()*.5;H.cyls.push({x:p.x,z:p.z,r:.5,y0:y-1,y1:y+7*s,s:'wood'});H.decor.push({k:'palm',x:p.x,y,z:p.z,s})},28);
  obst(1+r()*3|0,(p,y,a)=>{if(r()<.5)box({x:p.x,y:y+1,z:p.z,hx:1.2,hy:1.2,hz:1.2,yaw:a+r(),s:'wood',k:'crate',col:'#a8743f'});else H.cyls.push({x:p.x,z:p.z,r:1,y0:y-.5,y1:y+2.2,s:'bounce',k:'barrel',col:'#8f5a33'})});
  for(const b of H.bands)if(r()<.75){const off=(r()-.5)*H.fw;box({x:b.x-b.tz*off,y:b.base-.6,z:b.z+b.tx*off,hx:1.6,hy:.35,hz:b.w+5,yaw:patan2(b.tx,b.tz),s:'wood',k:'dock',col:'#b98b57'})}}
 if(P==='furniture'){
  obst(3+r()*3|0,(p,y,a)=>{const k=r();
   if(k<.3)box({x:p.x,y:y+1.3,z:p.z,hx:9,hy:1.3,hz:3.5,yaw:a,s:'bounce',k:'couch',col:'#5b7cfa'});
   else if(k<.55){const yw=a+r()*.6;H.boxes.push({x:p.x,y:y+4.2,z:p.z,hx:6,hy:.4,hz:4,yaw:yw,s:'wood',k:'table',col:'#b97a44'});const c=pcos(yw),s=psin(yw);for(const[u,v]of[[-5.4,-3.4],[5.4,-3.4],[-5.4,3.4],[5.4,3.4]])H.cyls.push({x:p.x+u*c+v*s,z:p.z-u*s+v*c,r:.45,y0:y,y1:y+3.8,s:'wood',k:'leg',col:'#8a5630'})}
   else if(k<.75){const n=3+r()*4|0;for(let i=0;i<n;i++)box({x:p.x+(r()-.5)*.6,y:y+.6+i*1.2,z:p.z+(r()-.5)*.6,hx:2.2,hy:.6,hz:3,yaw:a+(r()-.5)*.4,s:'wood',k:'book',col:['#e45b5b','#5b7cfa','#ffd23f','#4cc35a','#b07cff'][i%5]})}
   else box({x:p.x,y:y+1.5,z:p.z,hx:1.5,hy:1.5,hz:1.5,yaw:r()*3,s:'wood',k:'block',col:['#ff5a5f','#3a86ff','#ffd23f','#4cc35a'][r()*4|0]})});
  edge((p,y)=>H.decor.push({k:'plant',x:p.x,y,z:p.z,s:.8+r()*.5}),55)}
 if(P==='roof'||P==='kitchen'){
  for(const b of H.boxes.filter(b=>b.ground&&!b.green)){if(r()<.35)continue;const off=(r()-.5)*b.hx*1.2,al=(r()-.5)*b.hz*1.2,c=pcos(b.yaw),s=psin(b.yaw);const px=b.x+off*c+al*s,pz=b.z-off*s+al*c,y=b.y+b.hy;if(Math.hypot(px,pz)<14)continue;const k=r();
   if(P==='roof'){if(k<.45)box({x:px,y:y+1.4,z:pz,hx:2.6,hy:1.4,hz:1.8,yaw:b.yaw,s:'metal',k:'ac',col:'#c3cad8'});else if(k<.75)H.cyls.push({x:px,z:pz,r:2.3,y0:y,y1:y+7,s:'wood',k:'tank',col:'#a8683c'});else box({x:px,y:y+4,z:pz,hx:5,hy:3,hz:.4,yaw:b.yaw+(r()<.5?0:Math.PI/2),s:'bounce',k:'sign',col:'#ff5d8f'})}
   else{if(k<.4)box({x:px,y:y+1.7,z:pz,hx:2.4,hy:1.7,hz:1.5,yaw:b.yaw+r()*.5,s:'metal',k:'toaster',col:'#dfe3ea'});else if(k<.7)box({x:px,y:y+3.5,z:pz,hx:1.8,hy:3.5,hz:.9,yaw:b.yaw+r(),s:'wood',k:'cereal',col:'#ffcf3f'});else H.cyls.push({x:px,z:pz,r:1.4,y0:y,y1:y+3,s:'bounce',k:'jar',col:'#9be3c3'})}}
 }
}
function makeCourse(date,seed,theme){const r=rng(seed);const th=theme||themeFor(date);const pars=PARS.slice();for(let i=pars.length-1;i>0;i--){const j=(r()*(i+1))|0;[pars[i],pars[j]]=[pars[j],pars[i]]}
 return{date,th,pars,holes:pars.map(p=>({p,seed:(r()*4e9)|0}))}}
// Sloped greens from course day BRK_DAY on (same as DivotCore HoleGenerator.breaksFromDay).
const BRK_DAY=18;
// Touching ponds share one (the lowest) water level from course day POND_DAY on (DivotCore HoleGenerator.pondsFromDay).
const POND_DAY=20;
// Softer roll-out and mid-air swipe spin from course day SPIN_DAY on (DivotCore HoleGenerator.spinFromDay).
const SPIN_DAY=17;
// Under those rules: rough grabs the ball, and each club's natural spin (driver, iron, wedge, putter).
const ROUGH2={rough:{e:.12,mu:2.2},oob:{e:.12,mu:2.4}};
const SPIN2=[.27,.4,.6,0];
const surf=(H,s)=>(H.spn&&ROUGH2[s])||SURF[s]||SURF.rock;
const clubSpin=(H,c)=>(H.spn?SPIN2:[.08,.3,.6,0])[c];
// A swipe while the ball is in the air: dir 1 = backspin (swipe down), -1 = topspin (swipe up).
// Full strength while the ball is still climbing, half on the way down, none once it has landed.
// Returns the strength applied (0 if the swipe doesn't count). Same as DivotCore Physics.swipe.
// How hard a full swipe works for each club (driver, iron, wedge, putter). On the first landing it
// changes the ball's run the same on any surface: backspin takes speed off, and enough of it pulls the ball back.
const SWIPE=[24,8,3,0];
function spinKick(b,dec,f,tvx,tvy,tvz){const tl=Math.hypot(tvx,tvy,tvz)*f;if(tl<1e-6)return;const v2=tl*tl-b.sw*2*dec,m=(v2>=0?Math.sqrt(v2):-Math.sqrt(-v2))/tl-1;
 b.vx+=tvx*f*m;b.vy+=tvy*f*m;b.vz+=tvz*f*m}
function swipe(H,club,dir){const b=ball;if(!H.spn||!SWIPE[club]||!b.air||b.land||b.sw||(dir!==1&&dir!==-1))return 0;const k=b.vy>0?1:.5;b.sw=dir*k*SWIPE[club];return k}
function joinPonds(H){let ch=true;while(ch){ch=false;const P=H.ponds;for(let i=0;i<P.length;i++)for(let j=i+1;j<P.length;j++){const a=P[i],b=P[j];if(Math.hypot(a.x-b.x,a.z-b.z)<a.r+b.r+8&&a.base!==b.base){const m=Math.min(a.base,b.base);a.base=m;b.base=m;ch=true}}}}
function holeOf(co,i){const h=co.holes[i];if(!h.built){h.built=genHole(co.th,rng(h.seed),h.p);h.built.brk=co.th.kind==='terrain'&&dayNum(co.date)>=BRK_DAY;if(co.th.kind==='terrain'&&dayNum(co.date)>=POND_DAY)joinPonds(h.built);h.built.spn=dayNum(co.date)>=SPIN_DAY}return h.built}
// The green's gentle tilt and roll, flat right around the cup (DivotCore Hole.greenBreak).
function gBrk(H,x,z){if(!H.brk)return 0;const dx=x-H.cup.x,dz=z-H.cup.z,p=H.ph,a=p[0]+p[3];
 return(.06*(dx*psin(a)+dz*pcos(a))+.32*psin(dx*.3+p[1])*pcos(dz*.26+p[2]))*sstep(1.2,3.5,Math.hypot(dx,dz))}

/* ---------- physics ---------- */
function groundInfo(H,x,z){const h=hAt(H,x,z),e=.4;const nx=hAt(H,x-e,z)-hAt(H,x+e,z),nz=hAt(H,x,z-e)-hAt(H,x,z+e),ny=2*e;const l=Math.hypot(nx,ny,nz);return{h,nx:nx/l,ny:ny/l,nz:nz/l}}
const R=.35;
const ball={spin:0,sw:0,land:false,x:0,y:0,z:0,vx:0,vy:0,vz:0,moving:false,air:false,lie:'fair',restT:0,flyT:0,nx:0,ny:1,nz:0,trail:[]};
function phys(H,dt){
 const b=ball,G=H.g,th=H.th;
 b.vy-=G*dt;if(b.air){b.vx+=H.wind.x*dt;b.vz+=H.wind.z*dt}
 b.x+=b.vx*dt;b.y+=b.vy*dt;b.z+=b.vz*dt;
 let floor=null,fn=null,any=false;
 const contact=(nx,ny,nz,pen,s)=>{b.x+=nx*pen;b.y+=ny*pen;b.z+=nz*pen;any=true;const S=surf(H,s);const vn=b.vx*nx+b.vy*ny+b.vz*nz;
  if(vn<0){const hard=-vn>2.5,e=hard?S.e:0;b.vx-=(1+e)*vn*nx;b.vy-=(1+e)*vn*ny;b.vz-=(1+e)*vn*nz;
   if(hard){const vn2=b.vx*nx+b.vy*ny+b.vz*nz,tvx=b.vx-vn2*nx,tvy=b.vy-vn2*ny,tvz=b.vz-vn2*nz,k=Math.min(.9,S.mu*.18+b.spin);b.spin*=.35;b.vx-=tvx*k;b.vy-=tvy*k;b.vz-=tvz*k;if(b.sw){if(ny>.55)spinKick(b,S.mu*H.g,1-k,tvx,tvy,tvz);b.sw=0}b.land=true}}
  if(ny>.55){floor=s;fn=[nx,ny,nz]}};
 if(th.kind==='terrain'||b.y<th.floorY+5){const g=groundInfo(H,b.x,b.z);const gap=(b.y-g.h)*g.ny;if(gap<R)contact(g.nx,g.ny,g.nz,R-gap,th.kind==='platform'?'floor':surfAt(H,b.x,b.z))}
 for(const o of H.boxes){const lx=b.x-o.x,ly=b.y-o.y,lz=b.z-o.z;if(Math.abs(ly)>o.hy+R||lx*lx+lz*lz>(o.hx+o.hz+R)**2)continue;const c=pcos(o.yaw),s=psin(o.yaw);const u=lx*c-lz*s,v=lx*s+lz*c;
  const cu=cl(u,-o.hx,o.hx),cy=cl(ly,-o.hy,o.hy),cv=cl(v,-o.hz,o.hz);const du=u-cu,dy=ly-cy,dv=v-cv,d=Math.hypot(du,dy,dv);
  if(d<R){let nu,ny,nv,pen;if(d>1e-6){nu=du/d;ny=dy/d;nv=dv/d;pen=R-d}else{const ex=[o.hx-Math.abs(u),o.hy-Math.abs(ly),o.hz-Math.abs(v)];const m=Math.min(...ex);nu=ny=nv=0;if(m===ex[1])ny=Math.sign(ly)||1;else if(m===ex[0])nu=Math.sign(u)||1;else nv=Math.sign(v)||1;pen=m+R}
   const nx=nu*c+nv*s,nz=-nu*s+nv*c;
   let sf=o.s;if(o.ground&&ny>.5)sf=o.green&&Math.hypot(b.x-H.cup.x,b.z-H.cup.z)<H.gr?th.green:th.fair;
   contact(nx,ny,nz,pen,sf)}}
 for(const o of H.cyls){const dx=b.x-o.x,dz=b.z-o.z,d=Math.hypot(dx,dz);if(d>o.r+R||b.y<o.y0-R||b.y>o.y1+R)continue;
  if(b.y>o.y1){if(d<o.r)contact(0,1,0,o.y1+R-b.y,o.s);else{const ex=b.x-(o.x+dx/d*o.r),ez=b.z-(o.z+dz/d*o.r),ey=b.y-o.y1,dd=Math.hypot(ex,ey,ez);if(dd<R&&dd>1e-6)contact(ex/dd,ey/dd,ez/dd,R-dd,o.s)}}
  else if(d>1e-6)contact(dx/d,0,dz/d,o.r+R-d,o.s)}
 // The flagstick: a thin pole a flying ball can clank off. It loses most of its speed and drops near the hole.
 if(b.air){const dx=b.x-H.cup.x,dz=b.z-H.cup.z,d=Math.hypot(dx,dz),pr=.15;
  if(d<pr+R&&d>1e-6&&b.y>H.cup.y+R&&b.y<H.cup.y+9){const nx=dx/d,nz=dz/d,vn=b.vx*nx+b.vz*nz;b.x+=nx*(pr+R-d);b.z+=nz*(pr+R-d);
   if(vn<0){b.vx-=1.3*vn*nx;b.vz-=1.3*vn*nz;b.vx*=.35;b.vz*=.35;b.spin=0;b.sw=0;b.land=true;b.pinHits=(b.pinHits||0)+1}}}
 b.air=!any;
 if(floor){b.land=true;const S=surf(H,floor),[nx,ny,nz]=fn,vn=b.vx*nx+b.vy*ny+b.vz*nz;const tx=b.vx-vn*nx,ty=b.vy-vn*ny,tz=b.vz-vn*nz;const tl=Math.hypot(tx,ty,tz),dec=S.mu*G*dt;const k=tl<=dec?0:(tl-dec)/tl;b.vx=vn*nx+tx*k;b.vy=vn*ny+ty*k;b.vz=vn*nz+tz*k;b.lie=floor;b.nx=nx;b.ny=ny;b.nz=nz}
 const sp=Math.hypot(b.vx,b.vy,b.vz);
 if(floor&&Math.hypot(b.x-H.cup.x,b.z-H.cup.z)<1.5&&sp<16&&Math.abs(b.y-R-H.cup.y)<.6)return'holed';
 if(th.sea!=null&&b.y<th.sea)return'water';
 for(const p of H.ponds)if(b.y<p.base-1&&Math.hypot(b.x-p.x,b.z-p.z)<p.r+2)return'water';
 for(const bd of H.bands)if(bd.kind!=='void'&&b.y<bd.base-1.2&&inBand(bd,b.x,b.z))return bd.kind;
 if(b.y<(th.kind==='platform'?th.floorY+R+.5:-25))return'out';
 const cp=closestPath(H.path,b.x,b.z);
 if(cp.d>H.fw+70||(floor&&cp.d>H.fw+30)||cp.t<-80||cp.t>H.len+90)return'out';
 if(floor&&sp<.35){b.restT+=dt;if(b.restT>.35)return'rest'}else b.restT=0;
 b.flyT+=dt;if(b.flyT>30)return'rest';
 return null;
}

export { hash, THEMES, makeCourse, holeOf, hAt, topAt, closestPath, pointAt, phys, ball, R, CLUBS, G0, ROUGHISH, clubSpin, swipe, psin, pcos, patan2 };
