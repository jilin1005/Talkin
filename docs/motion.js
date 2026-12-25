const story = document.querySelector('.story');
const stage = story.querySelector('.stage');
const canvas = story.querySelector('#voices');
const actors = story.querySelectorAll('.actor');
const chapters = [...story.querySelectorAll('article')];
const controls = story.querySelector('.steps-nav');
const next = story.querySelector('.next');
const pause = story.querySelector('#pause');
const reduced = matchMedia('(prefers-reduced-motion: reduce)');
const keys = ['opening','features','translate','speak','conversation','local','download'];
const links = [];
const anchors = [];
const last = chapters.length - 1;
const focus = { side: 1, power: 0 };
let scene, frame, previous, track, visible = true;
let chapter = -1, time = 0, target = 0, progress = 0;
let paused = reduced.matches, selected = 0, heldUntil = 0;
let pointerX = 0, pointerY = 0, look = 0, tilt = 0;

story.classList.add('interactive');
for (const [index, key] of keys.entries()) {
  const anchor = document.createElement('div');
  anchor.id = key;
  anchor.className = 'anchor';
  story.append(anchor);
  anchors.push(anchor);
  const link = document.createElement('a');
  link.href = '#' + key;
  link.title = chapters[index].querySelector('.eyebrow').textContent.trim();
  link.setAttribute('aria-label', link.title);
  controls.append(link);
  links.push(link);
}

function show(index) {
  if (index === chapter) return;
  chapter = index;
  story.dataset.scene = index;
  for (const [position, article] of chapters.entries()) {
    article.classList.toggle('visible', position === index);
    article.inert = position !== index;
    links[position].setAttribute('aria-current', String(position === index));
  }
  next.href = index === last ? '#captions' : '#' + keys[index+1];
  next.querySelector('span').textContent = index === last ? '预览字幕' : '滚动探索';
  story.querySelector('.hint').textContent = index < 5 ? '靠近人物，让他们开口' : '';
  for (const actor of actors) actor.disabled = index >= 5;
}

function requestDraw() {
  if (!frame && visible && !document.hidden && scene) frame = requestAnimationFrame(draw);
}

function draw(now) {
  frame = 0;
  const elapsed = Math.min(.06, (now - (previous || now)) / 1000);
  previous = now;
  if (!paused) time += elapsed;
  const ease = paused ? 1 : 1-Math.exp(-elapsed*10);
  progress += (target-progress)*ease;
  if (Math.abs(progress-target) < .001) progress = target;
  if (selected && heldUntil && now > heldUntil) selected = 0;
  if (selected) focus.side = selected;
  focus.power += ((selected ? 1 : 0)-focus.power)*ease;
  look += (pointerX-look)*ease;
  tilt += (pointerY-tilt)*ease;
  show(Math.round(progress));
  scene.draw(progress,time,focus,look,tilt);
  if (!paused) requestDraw();
}

function measure() {
  const distance = -story.getBoundingClientRect().top;
  const position = Math.max(0,Math.min(last,distance/track));
  const section = Math.floor(position);
  const fraction = Math.max(0,Math.min(1,(position-section-.12)/.76));
  target = section + fraction*fraction*(3-2*fraction);
  if (!scene || paused || Math.abs(progress-target)>1.25) {
    progress = paused ? Math.round(target) : target;
    target = progress;
    show(Math.round(progress));
  }
  requestDraw();
}

function resize() {
  const height = stage.offsetHeight;
  track = Math.round(height * .87);
  story.style.height = height + track*(last+.27) + 'px';
  anchors.forEach((anchor,index) => { anchor.style.top = index*track+'px'; });
  scene?.resize();
  measure();
}

function setPaused(value) {
  paused = value;
  story.classList.toggle('paused',paused);
  pause.title = paused ? '播放动画' : '暂停动画';
  pause.setAttribute('aria-label',pause.title);
  measure();
}

window.addEventListener('scroll',measure,{passive:true});
new ResizeObserver(resize).observe(stage);
new IntersectionObserver(([entry])=>{
  visible = entry.isIntersecting;
  if (visible) requestDraw();
}).observe(stage);
document.addEventListener('visibilitychange',requestDraw);
reduced.addEventListener('change',()=>setPaused(reduced.matches));
pause.addEventListener('click',()=>setPaused(!paused));
window.addEventListener('pointermove',event=>{
  if (event.pointerType === 'touch' || !visible || paused) return;
  const bounds = canvas.getBoundingClientRect();
  pointerX = Math.max(-1,Math.min(1,(event.clientX-bounds.left)/bounds.width*2-1));
  pointerY = Math.max(-1,Math.min(1,(event.clientY-bounds.top)/bounds.height*2-1));
},{passive:true});
actors.forEach((actor,index)=>{
  const side = index ? -1 : 1;
  actor.addEventListener('pointerenter',event=>{
    if (event.pointerType !== 'touch' && !paused) {
      selected=side;
      heldUntil=0;
    }
  });
  actor.addEventListener('pointerleave',()=>{
    if (!heldUntil) selected=0;
  });
  actor.addEventListener('click',()=>{
    selected=side;
    heldUntil=performance.now()+2500;
    if (paused) time += .41;
    requestDraw();
  });
});
resize();
setPaused(paused);
const requested = anchors.find(anchor => '#'+anchor.id === location.hash);
if (requested) requested.scrollIntoView({behavior:'instant'});

async function start() {
  const icon = document.querySelector('.brand img');
  const [{createStage}] = await Promise.all([import('./stage.js?v=3'),icon.decode()]);
  scene = createStage(canvas, icon);
  resize();
  scene.draw(progress,time,focus,look,tilt);
  story.classList.add('rendered');
  requestDraw();
}
canvas.addEventListener('webglcontextlost',event=>{
  event.preventDefault();
  story.classList.remove('rendered');
  cancelAnimationFrame(frame);
  frame=0;
  scene=undefined;
});
canvas.addEventListener('webglcontextrestored',start);
start().catch(()=>story.classList.remove('rendered'));
