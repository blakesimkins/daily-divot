// Pins the portable sin, cos and atan2 (TRIG in tools/core.js, Trig.swift in DivotCore) to exact bits, so a
// change to either port, or a platform that computes them differently, fails a test instead of moving balls.
// Every value is a hex bit pattern. Usage: node tools/make-trig-fixtures.js > Tests/DivotCoreTests/Fixtures/trig.json
const fs=require('fs'),path=require('path');
const {psin,pcos,patan2}=new Function(fs.readFileSync(path.join(__dirname,'core.js'),'utf8')+';return{psin,pcos,patan2};')();
const F=new Float64Array(1),B=new BigUint64Array(F.buffer);
const hex=v=>{F[0]=v;return B[0].toString(16).padStart(16,'0')};
let s=20261219;const r=()=>{s=Math.imul(s,1103515245)+12345>>>0;return s/4294967296};
const any=()=>{B[0]=BigInt(Math.floor(r()*4294967296))<<32n|BigInt(Math.floor(r()*4294967296));return F[0]};
// Game-sized arguments most, then the edges of each reduction path, huge and tiny ones, and specials.
const xs=[0,-0,1,-1,Infinity,-Infinity,NaN,Math.PI,-Math.PI,Math.PI/2,Math.PI/4,3*Math.PI/4,1e300,5e-324,2**-28,2**19*Math.PI/2,2**20*Math.PI/2];
for(let i=0;i<600;i++)xs.push((r()*2-1)*Math.PI*2);
for(let i=0;i<600;i++)xs.push((r()*2-1)*1200);
for(let i=0;i<100;i++){const n=Math.floor(r()*80)-40;xs.push(n*Math.PI/2+(r()*2-1)*1e-6)}
for(let i=0;i<100;i++)xs.push((r()*2-1)*2**(r()*1023));
for(let i=0;i<100;i++)xs.push(any());
const ps=[[0,0],[-0,0],[0,-0],[-0,-0],[0,-1],[-0,-1],[1,0],[-1,0],[1,1],[-1,-1],[Infinity,Infinity],[-Infinity,Infinity],[Infinity,-Infinity],
 [-Infinity,-Infinity],[1,Infinity],[1,-Infinity],[Infinity,1],[NaN,1],[1,NaN],[1e300,-1],[-1e300,-1],[1,1e300],[1,-1e300],[3,1],[2,1]];
for(let i=0;i<1000;i++)ps.push([(r()*2-1)*600,(r()*2-1)*600]);
for(let i=0;i<200;i++)ps.push([(r()*2-1)*2**(r()*200-100),(r()*2-1)*2**(r()*200-100)]);
for(let i=0;i<100;i++)ps.push([any(),any()]);
// Inputs where real maths libraries disagree with the port (tools/trig-hard-inputs.json): a platform's own
// sin, cos or atan2 slipping back in, or a change to the port's kernels, fails on these.
const hard=JSON.parse(fs.readFileSync(path.join(__dirname,'trig-hard-inputs.json'),'utf8'));
const dh=h=>{B[0]=BigInt('0x'+h);return F[0]};
for(const h of hard.trig)xs.push(dh(h));
for(const[y,x]of hard.atan2)ps.push([dh(y),dh(x)]);
// The port is fdlibm as V8 has it: say so loudly if this Node's Math disagrees.
const same=(a,b)=>Object.is(a,b)||(a!==a&&b!==b);
const off=xs.filter(x=>!same(psin(x),Math.sin(x))||!same(pcos(x),Math.cos(x))).length+ps.filter(([y,x])=>!same(patan2(y,x),Math.atan2(y,x))).length;
if(off)console.error(`note: this Node's Math differs from the port on ${off} inputs`);
process.stdout.write(JSON.stringify({
 trig:xs.map(x=>[hex(x),hex(psin(x)),hex(pcos(x))]),
 atan2:ps.map(([y,x])=>[hex(y),hex(x),hex(patan2(y,x))])})+'\n');
