const preview = document.querySelector('#preview');
const zoom = document.querySelector('#zoom');
const themes = document.querySelectorAll('[data-color]');
for (const option of themes) {
  option.addEventListener('click', () => {
    for (const other of themes) other.setAttribute('aria-pressed', String(other === option));
    const color = option.dataset.color;
    document.querySelector('#captions').dataset.theme = color;
    preview.src = 'assets/' + color + '.png';
    preview.alt = 'Talkin ' + option.textContent + '主题：一段关于爵士乐的英中双语对话';
  });
}
document.querySelector('.screenshot').addEventListener('click', () => {
  zoom.querySelector('img').src = preview.src;
  zoom.showModal();
});
zoom.addEventListener('click', () => zoom.close());
const copyButton = document.querySelector('#copy-prompt');
copyButton.addEventListener('click', async () => {
  const field = document.querySelector('textarea');
  const label = copyButton.querySelector('span');
  try {
    await navigator.clipboard.writeText(field.value);
    label.textContent = '已复制，发给你的 Agent 即可';
  } catch {
    field.focus();
    field.select();
    label.textContent = '已选中，请手动复制';
  }
  setTimeout(() => { label.textContent = '复制安装提示词'; }, 3400);
});
for (const track of document.querySelectorAll('.bars')) {
  for (let index = 0; index < 39; index++) {
    const bar = document.createElement('i');
    bar.style.height = (4 + Math.random() * 26) + 'px';
    bar.style.animationDelay = -Math.random() * 3 + 's';
    track.append(bar);
  }
}
