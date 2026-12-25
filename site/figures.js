import * as THREE from 'three';
import { RoundedBoxGeometry } from 'three/examples/jsm/geometries/RoundedBoxGeometry.js';

const shapes = new Map();
const finishes = new Map();
const ink = 0x241e2a;
const cream = 0xfff9eb;
const cobalt = 0x315bee;
const navy = 0x26325e;
const orange = 0xff681e;
const silver = 0xe0e4ed;

export function group(parent, across = 0, up = 0, depth = 0) {
  const part = new THREE.Group();
  parent.add(part);
  part.position.set(across, up, depth);
  return part;
}

export function brick(parent, color, width, height, depth, across, up, forward, bevel = 0.09) {
  const key = [width, height, depth, bevel].join(':');
  if (!shapes.has(key)) shapes.set(key, new RoundedBoxGeometry(width, height, depth, bevel > 0.14 ? 3 : 1, bevel));
  if (!finishes.has(color)) finishes.set(color, new THREE.MeshStandardMaterial({color, roughness: 0.78}));
  const mesh = new THREE.Mesh(shapes.get(key), finishes.get(color));
  mesh.position.set(across, up, forward);
  mesh.castShadow = true;
  mesh.receiveShadow = true;
  parent.add(mesh);
  return mesh;
}

export function texture(width, height, draw) {
  const surface = document.createElement('canvas');
  surface.width = width;
  surface.height = height;
  draw(surface.getContext('2d'));
  const map = new THREE.CanvasTexture(surface);
  map.colorSpace = THREE.SRGBColorSpace;
  map.anisotropy = 4;
  return map;
}

export function decal(parent, map, width, height, across, up, forward) {
  const face = new THREE.Mesh(new THREE.PlaneGeometry(width, height), new THREE.MeshBasicMaterial({ map, transparent:true, depthWrite:false }));
  face.position.set(across, up, forward);
  parent.add(face);
  return face;
}

const shade = texture(128, 128, brush => {
  const gradient = brush.createRadialGradient(64,64,0,64,64,64);
  gradient.addColorStop(0,'#38234175');
  gradient.addColorStop(0.5,'#39203839');
  gradient.addColorStop(1,'#39203800');
  brush.fillStyle = gradient;
  brush.fillRect(0,0,128,128);
});

function shadow(parent, width, height, across, up, forward) {
  const plane = decal(parent, shade, width, height, across, up, forward);
  plane.rotation.x = -Math.PI / 2;
  return plane;
}

function hairStyle(head, left) {
  const hair = left ? 0x302432 : 0x702e22;
  const top = left ? 0x392b37 : 0x853920;
  const highlight = left ? 0x493640 : 0x994522;
  brick(head,hair,4.02,3.55,2.24,0,.28,-.73,.42);
  brick(head,top,4.03,1.22,3.38,0,1.65,0,.32);
  brick(head,top,3.15,.7,2.95,-.12,2.17,-.02,.22);
  if (left) {
    for (const [across,up,width,height] of [[-1.64,.94,.73,1.55],[-1.06,1.46,.89,1.15],[-.34,1.21,.86,1.15],[.35,1.74,.81,.88],[1.09,1.51,.85,1.03],[1.73,1.1,.51,1.4]]) {
      brick(head,hair,width,height,.66,across,up,1.51,.14);
    }
    brick(head,highlight,1.04,.49,1.65,-.52,2.38,.71,.12).rotation.z = -.16;
    brick(head,top,.93,.7,1.33,.28,2.23,.95,.14).rotation.z = .16;
    brick(head,cobalt,.72,.32,3.8,0,2.65,-.26,.13).rotation.y = Math.PI/2;
    for (const side of [-1,1]) {
      brick(head,navy,.38,2.5,.79,side*2.02,1.27,-.23,.15).rotation.z = side*.13;
      brick(head,cobalt,.59,.67,.73,side*1.8,2.38,-.24,.22);
      brick(head,navy,.52,1.72,1.57,side*2,-.19,.03,.22);
      brick(head,cobalt,.62,1.87,1.72,side*2.36,-.14,.04,.27);
      brick(head,0x7296ff,.15,1.27,1.17,side*2.7,-.14,.05,.1);
      for (let index=-1;index<=1;index++) brick(head,cream,.06,index===0?.72:.36,.105,side*2.79,-.14,.05+index*.23,.03);
    }
  } else {
    brick(head,hair,4.35,3.22,2.08,0,-.38,-.96,.42);
    for (const side of [-1,1]) {
      brick(head,top,.78,3.55,2.22,side*1.86,-.14,.06,.26);
      brick(head,hair,.78,1.83,1.23,side*1.88,-1.15,.44,.24);
      brick(head,hair,.53,1.96,.7,side*1.73,.43,1.38,.14);
    }
    for (const [across,up,width,height] of [[-1.39,1.17,1,1.15],[-.78,1.49,.76,.94],[-.13,1.58,.81,1.11],[.59,1.27,1,.97],[1.39,1,1.08,1.16]]) {
      brick(head,top,width,height,.67,across,up,1.48,.18);
    }
    brick(head,hair,1.05,.5,1.28,1.25,2.24,-.45,.16);
    brick(head,orange,1.27,.36,1.37,1.4,2.37,-.42,.11);
    brick(head,top,1.56,1.38,1.44,1.63,2.91,-.49,.34).rotation.z = -.2;
    brick(head,highlight,.8,.48,1.04,1.63,3.47,-.39,.16);
    const flower = group(head,1.72,1.15,1.87);
    flower.rotation.z = -.31;
    for (let index=0;index<5;index++) {
      const angle=index*2*Math.PI/5;
      brick(flower,cream,.39,.46,.2,Math.sin(angle)*.35,Math.cos(angle)*.35,0,.13).rotation.z = -angle;
    }
    brick(flower,0xffae24,.46,.46,.22,0,0,.12,.14);
  }
}

export function character(parent,left) {
  const root=group(parent);
  const body=group(root);
  const head=group(body,0,.24,.06);
  const skin=left?0xffb282:0xffc79e;
  const jacket=left?cobalt:orange;
  const facing=left?1:-1;
  const eyes=[];
  const arms=[];
  const shadePlane=shadow(root,7.4,4.9,0,-5.26,.1);
  brick(head,skin,3.75,3.55,3.17,0,-.03,.04,.47);
  hairStyle(head,left);
  for (const side of [-1,1]) {
    const eye=group(head,side*.865,-.19,1.659);
    brick(eye,ink,.335,.585,.19,0,0,0,.11);
    brick(eye,cream,.093,.115,.035,-.045,.13,.101,.016);
    eyes.push(eye);
    brick(head,left?0x472d33:0x793325,.56,.13,.13,side*.88,.4,1.655,.055).rotation.z = -side*.08;
    brick(head,left?0xf58663:0xff897a,.55,.24,.08,side*1.234,-.69,1.634,.04);
    const leg=group(root,side*.63,-3.64,0);
    brick(leg,left?navy:0x66342e,.99,1.32,1.18,0,-.32,0,.13);
    brick(leg,cream,.96,.57,1.1,0,-.83,.06,.12);
    brick(leg,left?cream:orange,1.15,.69,1.68,0,-1.13,.22,.2);
    brick(leg,cream,1.18,.26,1.77,0,-1.45,.23,.1);
    brick(leg,left?cobalt:cream,.96,.14,.32,0,-.91,.88,.05);
    shadow(root,2.4,3.3,side*.63,-5.23,.22);
    const arm=group(body,side*1.32,-2.14,0);
    brick(arm,jacket,.87,1.48,1.05,0,-.35,0,.21);
    brick(arm,left?0x2746c5:0xde4912,.87,.35,.99,0,-1.025,0,.105);
    brick(arm,skin,.76,.75,.84,0,-1.49,.04,.21);
    brick(arm,skin,.36,.46,.4,-side*.29,-1.39,.31,.13);
    arms.push(arm);
  }
  const mouth=group(head,0,-.955,1.663);
  brick(mouth,0x561e26,.68,.64,.13,0,0,0,.065);
  brick(mouth,0xff7966,.41,.2,.07,0,-.18,.066,.03);
  for (const side of [-1,1]) brick(mouth,0x561e26,.16,.33,.09,side*.323,.22,0,.044);
  brick(body,jacket,2.64,2.18,1.81,0,-2.73,0,.34);
  brick(body,left?0x294ad2:0xe45216,2.48,.4,1.7,0,-3.68,0,.15);
  brick(body,left?0x527bff:0xff8535,2.88,.71,2.17,0,-1.89,-.15,.22);
  brick(body,cream,1.16,.5,1.91,0,-1.96,0,.11);
  if (left) {
    brick(body,0x466fff,1.62,.67,.17,0,-3.15,.935,.08);
    for (const side of [-1,1]) brick(body,cream,.1,.68,.12,side*.41,-2.37,.968,.045);
  } else {
    brick(body,cream,.88,1.73,.19,0,-2.77,.88,.06);
    for (const side of [-1,1]) brick(body,0xff8337,.42,1.72,.26,side*.55,-2.74,.90,.1).rotation.z=side*.09;
    brick(body,0xffbf35,.32,.32,.15,0,-2.56,1.06,.07);
  }
  return {root,animate(time,speaking,look,tilt,energy) {
    const clock=time+(left?0:1.6);
    const breath=Math.sin(clock*2.7);
    const blink=(clock+1.7)%4.25;
    root.rotation.y=facing*.61+look*.07;
    body.position.y=.045*breath+speaking*.085*Math.sin(clock*8);
    head.rotation.set(tilt*.14+Math.sin(clock*2)*.025 +speaking*.05*Math.sin(clock*10),look*.28-facing*.11,breath*.032-facing*.055*speaking);
    for (const eye of eyes) eye.scale.y = blink<.16 ? 1-.96*Math.sin(Math.PI*blink/.16) : 1;
    mouth.scale.y=.2+speaking*(.31+.68*energy);
    mouth.scale.x=.92+speaking*(.17-.28*energy);
    arms.forEach((arm,index)=>{
      const side=index?1:-1;
      const gesture=side===facing?speaking:0;
      arm.rotation.z=side*(.21+breath*.049+gesture*(1.1+.25*Math.sin(clock*5)));
      arm.rotation.x=-.15-gesture*.82;
    });
    shadePlane.scale.x=1+breath*.02;
  }};
}

export function laptop(parent) {
  const base=group(parent);
  brick(base,silver,19,.46,6.6,0,-4.63,2.55,.2);
  brick(base,0x9ba2b4,18.7,.28,6.2,0,-4.87,2.52,.13);
  brick(base,0x9ea7bc,3.5,.17,.16,0,-4.49,5.81,.055);
  brick(base,silver,17.86,11.2,.48,0,1,-.75,.24);
  brick(base,0x252933,17.7,11.07,.36,0,1,-.61,.18);
  brick(base,0xf5f1e9,17.06,10.42,.16,0,1,-.46,.08).receiveShadow=false;
  brick(base,0x252933,2.74,.43,.15,0,6.03,-.34,.07);
  brick(base,0x36405a,14,.13,2.6,0,-4.39,1.52,.06);
  brick(base,0xb6bbca,5,.09,2.3,0,-4.39,4.18,.04);
  shadow(base,25,12,0,-5.1,3);
  return base;
}
