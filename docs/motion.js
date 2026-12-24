(() => {
  const canvas = document.querySelector('#voices');
  const hero = canvas.parentElement;
  const pause = document.querySelector('#pause');
  const reduced = matchMedia('(prefers-reduced-motion: reduce)');
  let paused = reduced.matches;
  let visible = true;
  let frame;
  let last = 0;
  let time = 0;
  let width, height, scale, origin, inset;
  const pointer = [-500, -500];
  const context = canvas.getContext('2d');
  const portraits = [];
  const utterance = hero.querySelector('.utterance');
  const lines = [Array.from(utterance.children, node => node.textContent),
    ['I’ve been listening to jazz lately.', '最近我在听爵士乐。']];
  const phrases = [
    [0, .72, .15, .94, .42, .1, .3, .8, .16, .4, .08, .63, .22, 1, .26, .02, 0, 0, 0],
    [0, .55, .12, .85, .15, .6, .28, .13, .79, .08, .34, .9, .2, .46, .1, 0, 0, 0, 0]
  ];
  let speaker = -1;
  let started = 0;
  let touchEnd = 0;
  const openness = [0, 0];
  const energy = [0, 0];
  function selectSpeaker(side) {
    if (side === speaker) return;
    speaker = side;
    started = time;
    hero.dataset.speaker = ['left', 'right'][side] || 'none';
    if (side < 0) return;
    Array.from(utterance.children).forEach((node,index) => {
      node.textContent = lines[side][index];
    });
  }
  const profiles = [
    'M-115 235 C-14 155 5 65 148 69 C250 69 318 117 332 192 C341 233 326 239 342 267 C355 285 365 299 383 315 Q398 332 366 339 Q344 341 354 362 L361 370 Q365 377 345 384 Q360 391 353 400 C339 414 344 424 343 434 C342 461 323 467 286 463 L235 454 C193 453 198 553 265 591 C300 611 344 629 395 689',
    'M-100 214 C12 180 27 80 145 72 C238 64 305 97 331 171 C340 202 344 239 337 252 C332 268 363 307 384 328 Q392 342 363 344 Q343 347 351 364 L357 371 Q360 378 342 382 Q357 389 350 397 C338 410 349 427 341 445 Q334 466 296 464 L248 461 C207 459 195 510 239 558 C295 614 322 604 397 670'
  ];
  const details = [
    ['M310 257 Q272 255 230 230 Q255 264 301 264 Q261 284 217 258',14,3],
    ['M310 230 C282 204 226 206 191 233 Q253 196 307 239',17,4],
    ['M330 331 Q313 316 298 330 Q315 326 322 338 Q357 343 368 329',10,2],
    ['M355 380 Q317 374 286 382 Q319 387 347 385',10,1.9],
    ['M350 395 Q317 407 297 391',9,3],
    ['M310 462 Q224 484 110 370 Q182 462 227 476',23,7],
    ['M255 575 C151 482 88 523 -76 478',22,10],
    ['M-120 308 Q78 293 111 150 Q50 302 -32 308',18,8]
  ];
  function pathFor(data) {
    const path = document.createElementNS('http://www.w3.org/2000/svg', 'path');
    path.setAttribute('d',data);
    return path;
  }
  let seed = 145;
  function random() {
    seed = (Math.imul(1664525,seed) + 1013904223) >>> 0;
    return seed / 4294967296;
  }
  const noise = () => random() + random() + random() - 1.5;
  function portrait(profile, side) {
    const bitmap = document.createElement('canvas');
    bitmap.width = 1250;
    bitmap.height = 1540;
    const pen = bitmap.getContext('2d');
    pen.scale(2,2);
    pen.translate(156,24);
    const jaw = [];
    const gradient = pen.createLinearGradient(-95,0,390,0);
    const colors = side === 0 ? ['#586cc8','#293a94','#162c78'] : ['#f2a254','#de562c','#b53814'];
    colors.forEach((color,index) => gradient.addColorStop(index / 2,color));
    pen.fillStyle = gradient;
    const path = pathFor(profile);
    const outline = [];
    for (let row = 0; row < 710; row++) outline.push(-180);
    const profileLength = path.getTotalLength();
    for (let step = 0; step < profileLength; step += .46) {
      const point = path.getPointAtLength(step);
      const row = Math.round(point.y);
      outline[row] = Math.max(outline[row],point.x);
    }
    function dot(horizontal,vertical,radius,alpha) {
      const fade = Math.min(1,(690-vertical)/180,(horizontal+145)/120);
      const opacity = Math.max(0,Math.min(1,alpha * fade));
      if (horizontal>110 && vertical>330 && vertical<555) {
        const leverage = Math.min(1,(horizontal-110)/235);
        const seam = 381 + (horizontal-316)*.04;
        const lip = Math.max(0,Math.min(1,(horizontal-290)/57));
        const chin = leverage*Math.min(1,(555-vertical)/92);
        const lower = vertical >= seam;
        const amount = lower ? Math.max(lip,chin*Math.min(1,(vertical-seam)/55)) : 0;
        const lift = Math.max(0,1-Math.abs(vertical-seam)/48);
        jaw.push([horizontal,vertical,radius,opacity,-amount*5+lip*lift*3,
          lower ? 18*amount+lip*lift*3 : -4.5*lip*lift]);
        return;
      }
      pen.globalAlpha = opacity;
      pen.fillRect(horizontal,vertical,radius,radius);
    }
    for (let strand=0; strand<194; strand++) {
      const depth = Math.pow(strand/194,1.38);
      const displacement = depth*488;
      const variance = random()*6;
      for (let row=85;row<657;row+=.72+random()*2.15) {
        const boundary = outline[Math.round(row)];
        const curve = Math.sin(row/57 + 1.3*depth + side)*40 + Math.sin(row/98-depth)*54;
        const horizontal = boundary-displacement+curve*depth+noise()*(1+depth*7)+variance;
        const vertical = row+depth*64*Math.sin(row/76+depth*7)+noise()*2;
        const shade = .3 + .7*Math.pow(Math.cos(depth*11+row/113),2);
        dot(horizontal,vertical,.65+random()*1.45,shade*(.8-depth*.45));
      }
    }
    const contours = [[profile,24,3.5], ...details];
    for (const [data,weight,blur] of contours) {
      const stroke = pathFor(data);
      const length = stroke.getTotalLength();
      for (let distance=0;distance<length;distance+=.8) {
        const point = stroke.getPointAtLength(distance);
        for (let index=0;index<weight;index++) {
          const spread = blur*(index<weight*.75 ? 1 : 4.5);
          dot(point.x+noise()*spread,point.y+noise()*spread,.55+random()*1.3,.12+random()*.5);
        }
      }
    }
    for (let strand=0;strand<125;strand++) {
      const depth = strand/125;
      const offset = random()*11;
      for(let horizontal=-130;horizontal<313;horizontal+=1.5+random()*3) {
        const vertical = 74+depth*360+Math.sin(horizontal/84+depth*5+side)*38+offset+noise()*3;
        if(horizontal>outline[Math.round(vertical)]-34 || vertical<80) continue;
        dot(horizontal,vertical,.7+random()*1.2,.14+random()*.35);
      }
    }
    for (let index=0; index<23000; index++) {
      const vertical = 80+random()*558;
      const horizontal = outline[Math.round(vertical)]-Math.pow(random(),.65)*570+noise()*73;
      dot(horizontal,vertical+noise()*50,.6+random()*2.1,.09+random()*.42);
    }
    const poses = [];
    function pose(open) {
      const index = Math.round(open*12);
      if (poses[index]) return poses[index];
      const layer = document.createElement('canvas');
      layer.width = 728;
      layer.height = 470;
      const ink = layer.getContext('2d');
      ink.scale(2,2);
      ink.translate(-106,-326);
      ink.fillStyle = gradient;
      const weight = index/12;
      for (const [horizontal, vertical, size, opacity, shift, drop] of jaw) {
        ink.globalAlpha = opacity;
        ink.fillRect(horizontal+shift*weight,vertical+drop*weight,size,size);
      }
      poses[index] = layer;
      return layer;
    }
    return {bitmap, pose};
  }
  profiles.forEach((profile,index) => portraits.push(portrait(profile,index)));
  const grains = Array.from({length:3100},(_,index)=>({
    side:index%2, position:random(), height:noise(), depth:random(), jitter:noise(), speed:.4+random()*.6
  }));
  function resize() {
    width = hero.clientWidth;
    height = hero.clientHeight;
    const ratio = Math.min(devicePixelRatio,2);
    canvas.width = width*ratio;
    canvas.height = height*ratio;
    context.setTransform(ratio,0,0,ratio,0,0);
    const mobile = width<=740;
    scale = mobile ? Math.min(width/875,(height-442)/660) : Math.min(width/1250,height/865);
    origin = mobile ? height*.72-335*scale : height*.51-350*scale;
    inset = mobile ? width*.42-385*scale : Math.min(0,width*.306-385*scale,width/2-209-385*scale);
    draw();
  }
  function draw(elapsed = 0) {
    context.clearRect(0,0,width,height);
    const progress = Math.min(1, Math.max(0,-hero.getBoundingClientRect().top/height*1.65));
    const blend = paused ? 0 : progress*progress*(3-2*progress);
    if (blend>.3 || (touchEnd && time>=touchEnd)) resetPointer();
    const breath = Math.sin(time*.8)*3;
    for (let side=0;side<2;side++) {
      const speaking = speaker===side && !paused;
      const phrase = phrases[side];
      const beat = (time-started)*7.8 % phrase.length;
      const syllable = Math.floor(beat);
      const fraction = (1-Math.cos(Math.PI*(beat-syllable)))/2;
      const target = speaking ? phrase[syllable]*(1-fraction)+phrase[(syllable+1)%phrase.length]*fraction : 0;
      openness[side] += (target-openness[side])*(1-Math.exp(-elapsed*26));
      energy[side] += (Number(speaking)-energy[side])*(1-Math.exp(-elapsed*8));
      context.save();
      context.translate(side ? width-inset : inset, origin+breath*scale);
      context.scale(side ? -scale : scale,scale);
      context.translate(-110*blend+energy[side]*4,openness[side]*1.5);
      context.globalAlpha = .95*(1-blend);
      context.drawImage(portraits[side].bitmap,-156,-24,625,770);
      context.drawImage(portraits[side].pose(openness[side]),106,326,364,235);
      if (energy[side]>.01) drawVoice(side,blend);
      context.restore();
    }
    const center = origin+scale*380;
    const amplitude = Math.min(125,height*.15);
    for (const grain of grains) {
      const {side,position,depth,jitter,speed} = grain;
      const phase = (position+time*speed*.032)%1;
      const base = (340+phase*185+grain.height*62)*scale+inset;
      const across = phase*width*.62;
      const offset = across*blend + base*(1-blend);
      let horizontal = side ? width-offset : offset;
      const wave = Math.sin(phase*10+time*1.3+depth*2)*Math.sin(phase*5+time+side)*amplitude;
      let vertical = (center+(jitter*phase*175+grain.height*28+Math.sin(phase*8-time+depth)*20)*scale)*(1-blend) + (height*.78+wave+jitter*30)*blend;
      const deltaX = horizontal-pointer[0], deltaY = vertical-pointer[1];
      const distance = Math.hypot(deltaX,deltaY);
      if(distance<96 && !paused) {
        const force = (1-distance/96)**2;
        horizontal+=deltaX*force*3;
        vertical+=deltaY*force*3;
      }
      context.globalAlpha = (blend*.68+(1-blend)*.29*(1-phase))*Math.sin(phase*Math.PI)*speed;
      context.fillStyle = side ? '#ce5329' : '#273dac';
      const size = (.65+1.95*depth)*Math.max(.7,scale);
      context.fillRect(horizontal,vertical,size,size);
    }
    context.globalAlpha = 1;
  }
  function drawVoice(side,blend) {
    const span = Math.min(145, (width/2-inset-185)/scale-380);
    const length = width<=740 ? Math.min(126,(width/2-inset)/scale-380) : span;
    if (length<18) return;
    context.fillStyle = side ? '#d25a2d' : '#354aa6';
    const elapsed = Math.max(0,time-started);
    for (let index=0;index<30;index++) {
      const phase = index/30;
      const pulse = Math.sin(time*14-phase*11)*Math.cos(time*6-phase*7);
      const strength = Math.sin(phase*Math.PI)*(1-phase*.66)*energy[side];
      const volume = (4+35*openness[side])*strength;
      const center = 383+openness[side]*9+pulse*volume;
      context.globalAlpha = (1-blend)*strength*(.25+openness[side]) * Math.min(1,Math.max(0,elapsed*5-phase));
      for (let row=-2;row<=2;row++) {
        const size = 2.5-Math.abs(row)*.6;
        context.fillRect(375+phase*length,center+row*(3+volume*.1),size,size);
      }
    }
  }
  function animate(now) {
    if (now-last>32) {
      const elapsed = Math.min(60,now-last)/1000;
      time+=elapsed;
      last=now;
      draw(elapsed);
    }
    frame=requestAnimationFrame(animate);
  }
  function update() {
    cancelAnimationFrame(frame);
    document.body.classList.toggle('paused',paused);
    pause.title = paused ? '播放动画' : '暂停动画';
    pause.setAttribute('aria-label',pause.title);
    if (paused || !visible || document.hidden) {
      resetPointer();
      openness.fill(0);
      energy.fill(0);
    }
    draw();
    if(!paused && visible && !document.hidden) frame=requestAnimationFrame(animate);
  }
  function resetPointer() {
    pointer.fill(-500);
    touchEnd = 0;
    selectSpeaker(-1);
  }
  function interact(event) {
    if (paused || event.target.closest('a,button,.sample')) return resetPointer();
    pointer[0]=event.clientX;
    pointer[1]=event.clientY-hero.getBoundingClientRect().top;
    const horizontal = (Math.min(pointer[0],width-pointer[0])-inset)/scale;
    const vertical = (pointer[1]-origin)/scale;
    if (horizontal < -120 || horizontal > 418 || vertical < 48 || vertical > 565) return resetPointer();
    selectSpeaker(pointer[0]<width/2 ? 0 : 1);
    touchEnd = event.pointerType==='touch' ? time+2.4 : 0;
    if (touchEnd) pointer.fill(-500);
  }
  hero.addEventListener('pointermove',event=>{
    if (event.pointerType!=='touch') interact(event);
  });
  hero.addEventListener('pointerdown',interact);
  hero.addEventListener('pointerleave',event=>{
    if (event.pointerType!=='touch') resetPointer();
  });
  hero.addEventListener('pointercancel',resetPointer);
  window.addEventListener('blur',resetPointer);
  pause.addEventListener('click',()=>{paused=!paused;update()});
  reduced.addEventListener('change',()=>{paused=reduced.matches;update()});
  new IntersectionObserver(entries=>{visible=entries[0].isIntersecting;update()}).observe(hero);
  document.addEventListener('visibilitychange',update);
  window.addEventListener('resize',resize);
  resize();
  update();
})();
