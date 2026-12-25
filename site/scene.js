import * as THREE from 'three';
import { RoundedBoxGeometry } from 'three/examples/jsm/geometries/RoundedBoxGeometry.js';
import { brick, group, texture, decal, character, laptop } from './figures.js';

const clamp = value => Math.max(0,Math.min(1,value));
const mix = (from,to,amount) => from+(to-from)*amount;
const smooth = (from,to,value) => {
  const unit=clamp((value-from)/(to-from));
  return unit*unit*(3-2*unit);
};
const blue=0x355eea;
const orange=0xf66b28;
const dark=0x26252b;

function bubble(parent,left,phrase,wide=false) {
  const sign=group(parent);
  const width=wide ? 7.7 : left?5.05:4.38;
  const paint=left?blue:orange;
  const height=wide?1.72:2.1;
  brick(sign,paint,width,height,.66,0,0,0,.32);
  brick(sign,paint,.78,.78,.47,left?-1.1:1,-height*.48,0,.1).rotation.z=Math.PI/4;
  const print=texture(768,256,brush=>{
    brush.fillStyle='#fffdf9';
    brush.font=left?'bold 150px Arial, sans-serif':'bold 142px "PingFang SC",sans-serif';
    if(wide) brush.font='bold 126px "PingFang SC",Arial,sans-serif';
    brush.textAlign='center';
    brush.textBaseline='middle';
    brush.fillText(phrase,left?384:433,134,650);
  });
  decal(sign,print,width*.96,height*.93,0,0,.342);
  return sign;
}

function printDots(label) {
  const surface=document.createElement('canvas');
  surface.width=84;
  surface.height=30;
  const brush=surface.getContext('2d');
  brush.textAlign='center';
  brush.textBaseline='middle';
  brush.font='900 27px Arial, "PingFang SC", sans-serif';
  brush.fillText(label,42,16,82);
  const data=brush.getImageData(0,0,84,30).data;
  const dots=[];
  for(let row=0;row<30;row++) for(let col=0;col<84;col++) {
    if(data[(row*84+col)*4+3]>124) dots.push([(col-42)*.147,(15-row)*.147,0]);
  }
  return dots;
}

function logoDots(image) {
  const size=54;
  const surface=document.createElement('canvas');
  surface.width=surface.height=size;
  const brush=surface.getContext('2d');
  brush.drawImage(image,0,0,size,size);
  const data=brush.getImageData(0,0,size,size).data;
  const dots=[];
  for(let row=0;row<size;row++) for(let col=0;col<size;col++) {
    const offset=(row*size+col)*4;
    if(data[offset+3]>127) dots.push([(col-26.5)*.225,(26.5-row)*.225,data[offset]<152?1:0]);
  }
  return dots.sort((first,second)=>second[2]-first[2]);
}

function alphabet(parent,icon) {
  const english=printDots('Hello!');
  const chinese=printDots('你好!');
  const emblem=logoDots(icon);
  const total=Math.max(english.length,chinese.length,emblem.length);
  const cubes=new THREE.InstancedMesh(new RoundedBoxGeometry(1,1,1,1,.105),new THREE.MeshStandardMaterial({roughness:.74}),total);
  cubes.frustumCulled=false;
  cubes.instanceMatrix.setUsage(THREE.DynamicDrawUsage);
  parent.add(cubes);
  const dummy=new THREE.Object3D();
  const tint=new THREE.Color();
  const cobalt=new THREE.Color(blue);
  const amber=new THREE.Color(orange);
  const seeds=Array.from({length:total},(_,index)=>[Math.sin(index*83.7),Math.cos(index*51.5),Math.sin(index*13.4)]);
  return (progress,time)=>{
    const ending=progress>5.06;
    const reveal=ending?smooth(5.06,5.93,progress):smooth(.12,.86,progress);
    const change=smooth(1.12,2.01,progress);
    const release=smooth(2.1,2.86,progress);
    cubes.visible=ending || (reveal>0 && release<1);
    if(!cubes.visible) return;
    const count=ending ? emblem.length : Math.max(chinese.length,english.length);
    cubes.count=count;
    for(let index=0;index<count;index++) {
      const [spin,drift,delay]=seeds[index];
      let scale,twist;
      if(ending) {
        const [across,up,isInk]=emblem[index];
        const amount=smooth(0,.72,reveal-(delay+1)*.13);
        twist=1-amount;
        dummy.position.set(mix(7*spin,across,amount),mix(drift*6,up,amount),mix(delay*6,isInk?.4:0,amount));
        scale=.223*amount;
        tint.setHex(isInk?dark:0xfff4df);
      } else {
        const [start,high]=english[index%english.length];
        const [end,low]=chinese[index%chinese.length];
        const phase=smooth(0,.82,change-(delay+1)*.085);
        const amount=smooth(0,.76,reveal-(delay+1)*.11);
        const leaving=smooth(0,.78,release-(spin+1)*.1);
        const spread=Math.sin(phase*Math.PI);
        const across=mix(start,end,phase)+spin*spread*3;
        const up=mix(high,low,phase)+drift*spread*3;
        twist=spread+(1-amount)+leaving;
        dummy.position.set(mix(mix(-5+spin,across,amount),-4+drift,leaving),mix(mix(2+drift,up,amount),1.2+spin,leaving),delay*twist*2);
        scale=.139*amount*(1-leaving)*mix(index<english.length?1:0,index<chinese.length?1:0,phase);
        tint.copy(cobalt).lerp(amber,phase);
      }
      dummy.rotation.set(spin*twist*3,drift*twist*3,delay*twist*3);
      dummy.scale.set(scale,scale,scale*(ending?2.2:1.5));
      dummy.updateMatrix();
      cubes.setMatrixAt(index,dummy.matrix);
      cubes.setColorAt(index,tint);
    }
    cubes.instanceMatrix.needsUpdate=true;
    cubes.instanceColor.needsUpdate=true;
    cubes.rotation.y=ending?-.22+Math.sin(time*.75)*.09:Math.sin(time)*.075;
    cubes.rotation.x=ending?.07:.12;
    cubes.position.y=ending?Math.sin(time*1.6)*.19:3.17+Math.sin(time*1.6)*.12;
    cubes.position.z=ending?1.2:3;
  };
}

export function createStage(canvas,icon) {
  const renderer=new THREE.WebGLRenderer({canvas,alpha:true,antialias:true,powerPreference:'low-power'});
  renderer.setClearColor(0,0);
  renderer.shadowMap.enabled=true;
  renderer.shadowMap.type=THREE.PCFShadowMap;
  const scene=new THREE.Scene();
  const camera=new THREE.OrthographicCamera(-10,10,8,-8,.1,110);
  camera.position.set(0,7.6,45);
  camera.lookAt(0,0,0);
  const key=new THREE.DirectionalLight(0xfff5eb,2.12);
  key.position.set(-5.2,21,12);
  key.castShadow=true;
  key.shadow.mapSize.set(1024,1024);
  Object.assign(key.shadow.camera,{left:-13,right:13,top:14,bottom:-14,near:1,far:60});
  key.shadow.normalBias=.04;
  key.shadow.bias=-.00035;
  key.shadow.radius=3;
  scene.add(key,new THREE.HemisphereLight(0xfffaff,0xf1d6ce,1.82));
  const fill=new THREE.DirectionalLight(0xcad9ff,1.12);
  fill.position.set(9,4,-8);
  scene.add(fill);
  const floor=new THREE.Mesh(new THREE.PlaneGeometry(90,90),new THREE.ShadowMaterial({opacity:.065}));
  floor.rotation.x=-Math.PI/2;
  floor.position.y=-5.27;
  floor.receiveShadow=true;
  scene.add(floor);
  const duo=group(scene);
  const blueKid=character(duo,true);
  const peachKid=character(duo,false);
  const hello=bubble(duo,true,'Hello!');
  const hi=bubble(duo,false,'你好！');
  const question=bubble(duo,true,'How are you?',true);
  const answer=bubble(duo,false,'我很好！',true);
  const reply=bubble(duo,true,'I’m good!',true);
  const computer=laptop(scene);
  const letters=alphabet(scene,icon);
  const bars=Array.from({length:17},(_,index)=>brick(duo, index<8?blue:index===8?0x9678ca:orange,.155,1,.28,(index-8)*.276,0,.15,.075));
  const confetti=Array.from({length:10},(_,index)=>{
    const tile=brick(duo,index%2?blue:orange,.35,.35,.35,0,0,0,.065);
    tile.castShadow=false;
    return tile;
  });
  function resize() {
    const width=canvas.clientWidth,height=canvas.clientHeight;
    if(!width||!height) return;
    const aspect=width/height;
    const span=Math.max(15.3,20.7/aspect);
    camera.left=-span*aspect/2;
    camera.right=-camera.left;
    camera.top=span/2;
    camera.bottom=-camera.top;
    camera.updateProjectionMatrix();
    renderer.setPixelRatio(Math.min(2,devicePixelRatio,Math.sqrt(1850000/(width*height))));
    renderer.setSize(width,height,false);
  }
  resize();
  function pose(sign,across,up,scale,tilt) {
    sign.visible=scale>.01;
    sign.position.set(across,up,0);
    sign.scale.setScalar(scale);
    sign.rotation.set(-.03,across<0?.16:-.16,tilt);
  }
  function draw(progress,time,focus,look,tilt) {
    const spell=smooth(.2,1,progress)-smooth(2.08,2.96,progress);
    const respond=smooth(2.42,3,progress)-smooth(3.2,3.92,progress);
    const chatting=smooth(3.33,4,progress)-smooth(4.18,4.85,progress);
    const mac=smooth(4.13,5,progress);
    const dissolve=smooth(5.06,5.72,progress);
    const automatic=Math.tanh(4*Math.cos(time*1.25));
    const speaker=mix(mix(automatic,-1,respond),focus.side,focus.power);
    const first=clamp(speaker*1.8);
    const second=clamp(-speaker*1.8);
    const energy=(Math.sin(time*15)+Math.sin(time*28)+2)*.25;
    const fade=1-dissolve;
    const shrink=1-.35*spell-.39*mac;
    const spacing=4.95+spell*2.2+respond*.85;
    blueKid.root.position.x=-spacing;
    peachKid.root.position.x=spacing;
    blueKid.animate(time,first,look,tilt,energy);
    peachKid.animate(time,second,look,tilt,energy);
    duo.visible=fade>.001;
    duo.scale.setScalar(shrink*fade);
    duo.position.set(0,-5.24*(1-shrink)+mac*3.34,mac*.84);
    duo.rotation.y=look*.065;
    const lift=Math.sin(time*2.1)*.11;
    const greeting=1-smooth(.06,.5,progress)+smooth(4.38,4.95,progress);
    pose(hello,-4.95,5+lift+.28*first,greeting*(.94+.09*first),.064+first*.045);
    pose(hi,5.02,5.84-lift+.22*second,greeting*(.94+.09*second),-.066-second*.05);
    pose(question,-4.65,5+lift,chatting*smooth(3.62,3.94,progress)*(.92+.1*first),.06);
    pose(answer,4.75,5.68-lift,(chatting+respond)*(.94+.08*second),-.04);
    pose(reply,-5.04,5+lift,respond*(1-smooth(3.2,3.62,progress)),.05);
    const wave=(1-spell)*(.91+respond*.57);
    for(const [index,bar] of bars.entries()) {
      const envelope=Math.sin(index*Math.PI/16);
      const level=Math.sin(index*1.15-time*6*speaker)*.5+.5;
      bar.scale.set(wave,wave*(.21+envelope*(.35+level*1.54)),wave);
      bar.position.x=(index-8)*.276*wave;
      bar.position.y=.08+.17*Math.sin(time*2-index*.27);
      bar.visible=wave>.01;
    }
    for(const [index,tile] of confetti.entries()) {
      const travel=(index*.31+time*.45)%1;
      const direction=index%2?1:-1;
      tile.position.set(direction*(travel-.5)*7.6,1.68+Math.sin(travel*Math.PI)*1.36+direction*.41,Math.sin(index)*.64);
      tile.rotation.set(time*.9,index*12+time*1.5,time+travel*3);
      tile.scale.setScalar(Math.sin(travel*Math.PI)*(.46*greeting+chatting*1.1+respond*.65));
      tile.visible=tile.scale.x>.005;
    }
    computer.visible=mac>.001 && fade>.001;
    computer.scale.setScalar(mac*fade);
    computer.position.y=-6*(1-mac);
    computer.rotation.y=look*.05;
    letters(progress,time);
    renderer.render(scene,camera);
  }
  return {draw,resize};
}
