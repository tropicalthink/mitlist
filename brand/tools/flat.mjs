// The flat drawing: the same pieces without paper.
import * as D from './drawing.mjs';
const {C,place}=D; const n=x=>+x.toFixed(2);
export const path=(d,f,x='')=>'<path fill="'+f+'" d="'+d+'"'+x+'/>';
export const circle=(x,y,r,f)=>'<circle cx="'+n(x)+'" cy="'+n(y)+'" r="'+r+'" fill="'+f+'"/>';
export const at=(x,y,s='',inner='')=>'<g transform="translate('+n(x)+' '+n(y)+')'+(s?' '+s:'')+'">'+inner+'</g>';
export const acorn=(x,y,r,s=D.nutSize)=>'<g transform="translate('+n(x)+' '+n(y)+') rotate('+n(r)+') scale('+s+') translate(-214 -167)">'+path(D.acorn.nut,C.nut)+path(D.acorn.cap,C.cap)+'</g>';
export function head({yaw=18,pitch=8,roll=3,gaze=[.55,-.85],mouth='whistle'}={}){
  const p=(az,el,k)=>place(D.head,yaw,pitch,az,el,k);
  const ear=(side,s)=>{const [x,y,z]=p(side*76,46,1.02);return at(x,y,'rotate('+n(side*9+.15*yaw)+') scale('+n(s*(.9+.1*z))+' '+s+')',path(D.ear.leaf,C.fur)+path(D.ear.tuft,C.back)+path(D.ear.inner,C.back));};
  const eye=az=>{const [x,y,z]=p(az,4,1);const w=n(.38+.62*Math.max(.2,z));return at(x,y,'scale('+w+' 1)',circle(0,0,12.6,C.belly)+circle(gaze[0]*3.6,gaze[1]*3.6,8.8,C.ink)+circle(gaze[0]*3.6+2.6,gaze[1]*3.6-3,2.7,C.paper));};
  const front=(el,k,inner)=>{const [x,y,z]=p(0,el,k);return at(x,y,'scale('+n(.6+.4*Math.abs(z))+' 1)',inner);};
  return '<g transform="rotate('+roll+' 150 160)">'+ear(1,.8)+ear(-1,.86)+at(yaw*.2,-pitch*.12,'',path(D.skull,C.fur))+eye(35)+eye(-35)+front(-21,1.08,path(D.muzzle,C.belly))+front(-25,1.14,path(mouth==='whistle'?D.whistle:D.smile,mouth==='whistle'?C.cap:C.back))+front(-8,1.2,path(D.nose,C.ink))+'</g>';
}
export const tail=()=>path(D.tail.hollow,C.back)+path(D.tail.rim,C.fur)+path(D.tail.light,C.light);
export const torso=()=>path(D.body,C.fur)+path(D.belly,C.belly)+path(D.thighShade,C.back)+path(D.thigh,C.fur)+path(D.footNear,C.fur)+path(D.footFar,C.fur)+path(D.toes,C.back);
export function pose(u,o={}){
  const nut=acorn(...D.sample(D.nuts,u)),back=u>.74,uf=Math.max(0,(u-.2)/.8);
  return tail()+(back?nut:'')+torso()+head(o)+(back?'':nut)+path(D.contour(D.far,uf),C.fur)+(u===0?path(D.elbow,C.back):'')+(u>.98?path(D.nearShade,C.back):'')+path(D.contour(D.near,u),C.fur)+(u===0?path(D.foldN+D.foldF,C.back):'');
}
export const trick=o=>pose(1,o);
export const out=o=>pose(0,{yaw:12,pitch:-7,roll:0,gaze:[.2,.7],mouth:'smile',...o});
// The still mark, for the icon and beside the name: the smiling one, acorn in its paws (the owner's choice).
export const mark=o=>out(o);

// ---- one colour: every piece in front keeps the same gap round it, on the outside (GAP), and is drawn whole.
export const GAP=5;
// The trick pose, from contours of its own (D.one).
export function oneColourTrick(ink=C.ink,id='onet'){
  const w=d=>'<path fill="#fff" stroke="#000" stroke-width="'+2*GAP+'" stroke-linejoin="round" paint-order="stroke" d="'+d+'"/>';
  const cut=d=>'<path fill="#000" d="'+d+'"/>', add=d=>'<path fill="#fff" d="'+d+'"/>';
  const o=D.one, m='<mask id="'+id+'" maskUnits="userSpaceOnUse" x="0" y="0" width="256" height="256"><rect width="256" height="256" fill="#000"/>'
   +add(o.tail)+w(o.nut)+w(o.cap)+w(o.body)+cut(o.belly)+add(o.footNear)+add(o.footFar)+w(o.far)+w(o.near)+w(o.head)+cut(o.eyeN)+cut(o.eyeF)+cut(o.muzzle)+add(o.nose)+add(o.mouth)+add(o.pupilN)+add(o.pupilF)+'</mask>';
  return m+'<rect width="256" height="256" fill="'+ink+'" mask="url(#'+id+')"/>';
}
// A contour moved by a transform (a b c d e f). One colour needs this: a gap drawn as a stroke would change width with its piece's scale.
const mul=(A,B)=>[A[0]*B[0]+A[2]*B[1],A[1]*B[0]+A[3]*B[1],A[0]*B[2]+A[2]*B[3],A[1]*B[2]+A[3]*B[3],A[0]*B[4]+A[2]*B[5]+A[4],A[1]*B[4]+A[3]*B[5]+A[5]];
const shift=(x,y)=>[1,0,0,1,x,y], scaled=(x,y=x)=>[x,0,0,y,0,0], all=(...m)=>m.reduce(mul);
const turned=(deg,cx=0,cy=0)=>{const r=deg*Math.PI/180,c=Math.cos(r),s=Math.sin(r);return all(shift(cx,cy),[c,s,-s,c,0,0],shift(-cx,-cy));};
export function moved(d,m){
  if(/[^MLCQHVZ0-9\s.-]/.test(d))throw new Error('moved: a path command it does not know');
  let x=0,y=0;const P=(px,py)=>n(m[0]*px+m[2]*py+m[4])+' '+n(m[1]*px+m[3]*py+m[5]);
  return d.replace(/([MLCQHVZ])([^MLCQHVZ]*)/g,(_,k,rest)=>{const v=(rest.match(/-?\d*\.?\d+/g)||[]).map(Number);
    if(k==='Z')return 'Z';
    if(k==='H'||k==='V')return v.map(q=>{if(k==='H')x=q;else y=q;return 'L'+P(x,y);}).join('');
    const s=[];for(let i=0;i<v.length;i+=2)s.push(P(v[i],v[i+1]));x=v[v.length-2];y=v[v.length-1];return k+s.join(' ');});
}
// In one ink the acorn keeps a short upright stem, clear of both paws, and sits ONEDROP lower than in colour, so the gap round the stem never reaches the smile.
const ONECAP='M191 164Q191 149 209 147L208.5 143Q208.5 138 213 138Q217.5 138 217.5 143L218 147Q237 149 237 164Q237 166 234 166H194Q191 166 191 164Z', ONEDROP=7;
// The still mark in one colour: the same pieces as the flat one, back to front, each with its gap under it.
export function oneColour(ink=C.ink,id='one',o={yaw:12,pitch:-7,roll:0,gaze:[.2,.7]},cap=ONECAP,drop=ONEDROP){
  const st=' stroke="#000" stroke-width="'+2*GAP+'" stroke-linejoin="round"';
  const piece=(...ds)=>ds.map(d=>'<path fill="#000"'+st+' d="'+d+'"/>').join('')+ds.map(d=>'<path fill="#fff" d="'+d+'"/>').join('');
  const cut=(d,t)=>'<path fill="#000"'+(t?' transform="'+t+'"':'')+' d="'+d+'"/>', add=(d,t)=>'<path fill="#fff"'+(t?' transform="'+t+'"':'')+' d="'+d+'"/>';
  const p=(az,el,k)=>place(D.head,o.yaw,o.pitch,az,el,k), roll=turned(o.roll,150,160);
  const ear=(side,s)=>{const [x,y,z]=p(side*76,46,1.02),m=all(roll,shift(x,y),turned(side*9+.15*o.yaw),scaled(s*(.9+.1*z),s));return [moved(D.ear.leaf,m),moved(D.ear.tuft,m)];};
  const eye=az=>{const [x,y,z]=p(az,4,1),w=.38+.62*Math.max(.2,z),e=(r,dx,dy,f)=>'<ellipse cx="'+n(x+dx*w)+'" cy="'+n(y+dy)+'" rx="'+n(r*w)+'" ry="'+r+'" fill="'+f+'"/>';return e(13.6,0,0,'#000')+e(7.2,o.gaze[0]*1.4,o.gaze[1]*1.4,'#fff');};
  const front=(el,k)=>{const [x,y,z]=p(0,el,k);return 'translate('+n(x)+' '+n(y)+') scale('+n(.6+.4*Math.abs(z))+' 1)';};
  // Wider grip for a single ink. Leave room for both cuts and the nut between.
  const left='M104 172C103 156 124 153 130 166C134 177 138 185 146 186C157 182 163 187 163 196C162 204 157 208 147 207C133 206 120 202 112 194C107 188 104 181 104 172Z';
  const right='M196 160C206 156 214 166 214 176C214 193 201 203 190 203C178 203 177 183 190 182C194 182 197 182 197 178C197 172 185 164 196 160Z';
  const chest='M127 151H187C191 166 196 182 197 196C199 212 197 228 190 239V244H151V239C149 226 147 214 146 204Z';
  const [ax,ay,ar]=D.nuts[0], nutM=all(shift(ax,ay+drop),turned(ar),scaled(D.nutSize),shift(-214,-167));
  const m='<mask id="'+id+'" maskUnits="userSpaceOnUse" x="0" y="0" width="256" height="256"><rect width="256" height="256" fill="#000"/>'
   +add(D.one.tail)+piece(D.body,D.footNear,D.footFar)+cut(chest)
   +piece(...ear(1,.8),...ear(-1,.86),moved(D.skull,all(roll,shift(o.yaw*.2,-o.pitch*.12))))
   +'<g transform="rotate('+o.roll+' 150 160)">'+eye(35)+eye(-35)+cut(D.muzzle,front(-21,1.08))+add(D.smile,front(-25,1.14))+add(D.nose,front(-8,1.2))+'</g>'
   +piece(moved(D.acorn.nut,nutM))+piece(moved(cap,nutM))+piece(right)+piece(left)+'</mask>';
  return m+'<rect width="256" height="256" fill="'+ink+'" mask="url(#'+id+')"/>';
}
// 32 px and below: the still mark with a bigger acorn and a face of dots. Its pieces, back to front: the tail, [hidden: the acorn
// behind its back], the body, then [nut, paws] for the mark or [empty: one paw held out, the other behind its back] for the trick.
export const smallParts=()=>{const s=D.small,[x,y,r]=D.nuts[D.nuts.length-1];return{tail:path(D.tail.hollow,C.back)+path(D.tail.rim,C.fur),hidden:acorn(x,y,r,s.acorn[3]),
  body:path(D.body,C.fur)+path(s.belly,C.belly)+path(s.feet,C.fur)+path(s.head,C.fur)+path(s.rings,C.belly)+path(s.eyes,C.ink)+path(s.muzzle,C.belly)+path(s.nose,C.ink),
  nut:acorn(...s.acorn),paws:path(s.paws,C.fur),empty:path(D.contour(D.far,1),C.fur)+path(D.contour(D.near,1),C.fur)};};
export const small=()=>{const p=smallParts();return p.tail+p.body+p.nut+p.paws;};
// The trick at that size: the acorn, as big as in its paws, shows behind its back.
export const smallTrick=()=>{const p=smallParts();return p.tail+p.hidden+p.body+p.empty;};

// Runs of one colour become one rectangle.
export const pixelRects=(rows,h=1)=>rows.flatMap((row,y)=>[...row.matchAll(/([A-Z])\1*/g)].map(m=>'<rect x="'+m.index+'" y="'+y+'" width="'+m[0].length+'" height="'+h+'" fill="'+D.pixelInk[m[1]]+'"/>')).join('');
