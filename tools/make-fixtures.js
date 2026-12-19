// Generates golden data from the web game's JavaScript core (tools/core.js)
// so the Swift port can be checked against it. Usage: node tools/make-fixtures.js > Tests/DivotCoreTests/Fixtures/golden.json
const fs=require('fs'),path=require('path');
const src=fs.readFileSync(path.join(__dirname,'core.js'),'utf8');
const api=new Function(src+';return{hash,rng,dayNum,themeFor,makeCourse,holeOf,hAt,surfAt,topAt,closestPath,pointAt,phys,ball,R,CLUBS,G0,ROUGHISH,THEMES,clubSpin,swipe,psin,pcos,patan2};')();
const {hash,rng,dayNum,themeFor,makeCourse,holeOf,hAt,surfAt,topAt,phys,ball,R,CLUBS,G0,ROUGHISH,clubSpin,swipe,psin,pcos}=api;
const r6=v=>v==null?null:Math.round(v*1e6)/1e6;
function shotVel(H,club,p,yaw){const c=CLUBS[club];let v=c.v*p*Math.sqrt(H.g/G0);
 if(club<3){const sandy=ball.lie==='sand'||ball.lie==='dust';v*=sandy?(club===2?.85:.55):(ROUGHISH[ball.lie]||1)}
 const dx=psin(yaw),dz=pcos(yaw);
 if(club===3){const dn=dx*ball.nx+dz*ball.nz;let tx=dx-dn*ball.nx,ty=-dn*ball.ny,tz=dz-dn*ball.nz;const l=Math.hypot(tx,ty,tz)||1;return[tx/l*v,ty/l*v,tz/l*v]}
 const a=c.loft*Math.PI/180;return[dx*v*pcos(a),v*psin(a),dz*v*pcos(a)]}
function settle(H){for(let i=0;i<240;i++){ball.vx=ball.vz=0;const r=phys(H,1/240);if(r&&r!=='rest')break}ball.vx=ball.vy=ball.vz=0}
function shoot(H,club,p,yaw,sd,ss){
 Object.assign(ball,{x:H.tee.x,y:H.tee.y+R,z:H.tee.z,vx:0,vy:0,vz:0,air:false,restT:0,flyT:0,spin:0,sw:0,land:false,lie:'fair',nx:0,ny:1,nz:0});settle(H);
 const v=shotVel(H,club,p,yaw);Object.assign(ball,{vx:v[0],vy:v[1],vz:v[2],restT:0,flyT:0,air:club!==3,spin:clubSpin(H,club),sw:0,land:false});ball.y+=.02;
 let res=null,n=0;while(!res&&n<240*40){if(sd&&n===ss)swipe(H,club,sd);res=phys(H,1/240);n++}
 return{club,p,yaw,...(sd?{sd,ss}:{}),result:res,steps:n,x:ball.x,y:ball.y,z:ball.z,lie:ball.lie}}
const out={hashes:{},rng:[],days:{},courses:[]};
for(const s of['divot3:2026-12-14','divot3:2027-01-01','abc',''])out.hashes[s]=hash(s);
{const r=rng(12345);for(let i=0;i<8;i++)out.rng.push(r());}
{const r=rng(-123456789);for(let i=0;i<4;i++)out.rng.push(r());}
for(const d of['2026-12-01','2026-12-14','2027-03-09','2025-06-30','2026-12-27','2026-12-28','2026-12-29','2026-12-30','2027-01-02','2027-01-03','2027-01-05','2027-01-06'])out.days[d]={n:dayNum(d),theme:themeFor(d).id};
const dates=['2026-12-14','2026-12-15','2026-12-16','2026-12-17','2026-12-18','2026-12-19','2026-12-20','2026-12-21','2026-12-22','2026-12-23','2026-12-29','2027-01-03'];
for(const date of dates){const co=makeCourse(date,hash('divot3:'+date));const holes=[];
 for(let i=0;i<9;i++){const H=holeOf(co,i);const samples=[];
  for(let k=0;k<24;k++){const ang=k*1.7;const x=r6(Math.sin(ang)*(k%5)*7+H.path[0][0]+(H.cup.x)*(k/23)),z=r6(Math.cos(ang)*(k%5)*7+(H.cup.z)*(k/23));
   samples.push({x,z,h:r6(hAt(H,x,z)),s:surfAt(H,x,z),top:r6(topAt(H,x,z))})}
  const yaw=r6(Math.atan2(H.cup.x-H.tee.x,H.cup.z-H.tee.z));
  const shots=[shoot(H,0,1,yaw),shoot(H,1,.8,r6(yaw+.05)),shoot(H,2,.6,r6(yaw-.08)),shoot(H,3,.4,yaw),shoot(H,0,1,yaw,1,60),shoot(H,1,.9,r6(yaw+.03),-1,200),shoot(H,2,.7,r6(yaw-.04),1,30)];
  holes.push({par:H.par,len:r6(H.len),path:H.path.map(p=>p.map(r6)),cup:{x:r6(H.cup.x),y:r6(H.cup.y),z:r6(H.cup.z)},tee:{y:r6(H.tee.y)},wind:{x:r6(H.wind.x),z:r6(H.wind.z)},
   counts:{boxes:H.boxes.length,cyls:H.cyls.length,bunkers:H.bunkers.length,ponds:H.ponds.length,bands:H.bands.length,craters:H.craters.length,decor:H.decor.length},
   boxes:H.boxes.map(b=>[r6(b.x),r6(b.y),r6(b.z),r6(b.hx),r6(b.hy),r6(b.hz),r6(b.yaw),b.s]),cyls:H.cyls.map(c=>[r6(c.x),r6(c.z),r6(c.r),r6(c.y0),r6(c.y1),c.s]),
   samples,shots})}
 out.courses.push({date,theme:co.th.id,pars:co.pars,holes})}
process.stdout.write(JSON.stringify(out));
