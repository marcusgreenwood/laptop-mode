// The folded Duo uses LaptopKeys. The flat screens use SystemKeyboard with
// Console's shortcut bar, and the iPhone keeps its emoji and mic keys outside.
const glyphs = {
  overview: 'M2 5h10v6H2zM2 14h10v5H2zM15 5h7v14h-7z',
  windows: 'M4 15H2V3h16v2M6 8h16v13H6zM9 11h.1m2.5 0h.1m2.5 0h.1',
  cycle: 'M6 17H3V3h13v3M8 8h13v13H8z',
  expand: 'M4 10V4h6M4 4l6 6m10 4v6h-6m6 0-6-6',
  search: 'M16 9a7 7 0 1 1-14 0 7 7 0 1 1 14 0ZM14 14l7 7',
  gear: 'M10 2h4l.6 2.6 1.9.8 2.2-1.3 2.5 2.7-1.4 2.1.7 1.7L23 11v3l-2.6.6-.8 1.8 1.2 2.1-2.6 2.4-2.2-1.3-1.8.7L14 23h-4l-.6-2.7-1.8-.7-2.1 1.3L3 18.4l1.3-2.2-.8-1.6L1 14v-3l2.5-.6.8-1.8L3 6.5 5.5 4l2.1 1.4 1.9-.8ZM16 12.4a4 4 0 1 1-8 0 4 4 0 1 1 8 0Z',
  Copy: 'M7 16H3V2h8l4 4M8 8h8l5 5v9H8zM16 8v5h5',
  Paste: 'M8 5H4v17h16V5h-4M8 3h8v4H8z',
  Undo: 'M8 4 2 10l6 6M3 10h13a5 5 0 0 1 0 10h-4',
  Redo: 'M16 4l6 6-6 6m5-6H8a5 5 0 0 0 0 10h4',
  shift: 'M8 20v-6H2L12 4l10 10h-6v6Z',
  delete: 'M1 12 8 4h14v16H8ZM12 9l6 6m0-6-6 6',
  mic: 'M9 5a3 3 0 0 1 6 0v7a3 3 0 0 1-6 0ZM5 10v2a7 7 0 0 0 14 0v-2M12 19v3m-3 0h6',
  return: 'M20 5v9H3m5-5-5 5 5 5',
  tab: 'M2 12h15m-6-6 6 6-6 6M21 5v14',
  emoji: 'M22 12a10 10 0 1 1-20 0 10 10 0 1 1 20 0ZM8 9v1m8-1v1M7 14q5 7 10 0',
  actions: 'M2 10v4m4-8v12m4-15v18m4-14v10m4-12v14m4-9v4',
  down: 'M5 9l7 7 7-7',
  keyboard: 'M1 5h22v14H1zM5 9h.1m3.4 0h.1m3.4 0h.1m3.4 0h.1m3.4 0h.1M5 12h.1m3.4 0h.1m3.4 0h.1m3.4 0h.1m3.4 0h.1M8 15h8'
};
function icon(name) {
  return '<svg class="key-icon key-' + name + '" viewBox="0 0 24 24"><path d="' + glyphs[name] + '"/></svg>';
}
const alpha = ['qwertyuiop', 'asdfghjkl', ['shift', ...'zxcvbnm', 'delete']];
const numeric = ['1234567890', '-/:;()$&@"', ['#+=', '.', ',', '?', '!', "'", 'delete']];
const widths = {shift:1.5, delete:1.5, '#+=':1.5, '123':1.5, ABC:1.5, actions:1.2, mic:1.2, space:4.1, return:2};
function row(className, labels) {
  const strip = document.createElement('div');
  strip.className = className;
  for (const label of labels) {
    const cap = document.createElement('b');
    cap.dataset.key = label;
    if (glyphs[label] && !(label === 'tab' && className === 'modifiers')) cap.innerHTML = icon(label);
    else if (label !== 'space') cap.textContent = label;
    if (widths[label]) cap.style.setProperty('--units', widths[label]);
    strip.append(cap);
  }
  return strip;
}
const keys = document.querySelector('#keys');
keys.append(row('windows', ['overview','windows','cycle','expand','search']),
  row('modifiers', ['esc','tab','⌃','⌥','⌘']), row('predictions', []));
const padControls = document.querySelector('.pad-controls');
const editsBar = row('edit', ['Copy','Paste','Undo','Redo']);
for (const item of editsBar.children) item.append(item.dataset.key);
padControls.append(row('blue', ['gear','Mac']), editsBar);

function systemKeyboard(mode) {
  const portrait = mode === 'portrait';
  const phone = portrait || mode === 'landscape';
  const soft = document.createElement('div');
  soft.className = 'soft';
  const bar = document.createElement('div');
  bar.className = 'accessory';
  const hide = row('hide', ['keyboard']);
  hide.firstChild.append(row('chevron', ['down']));
  bar.append(hide, row('actions-key', portrait ? ['actions'] : ['actions','Actions']),
    row('escape', ['esc','tab']), row('mods', ['shift','⌃','⌥','⌘']), row('menu', ['Mac','down']));
  const field = document.createElement('div');
  field.className = 'field';
  field.append(row('predictions', ['I', 'The', phone ? "I'm" : 'control']));
  if (phone) field.append(row('edges', ['emoji','mic']));
  soft.append(bar, field);
  return soft;
}

// Cache the two layouts. Switching between letters and numbers also changes
// the number of keys and the relative pitch of the punctuation row.
function keyRows(layout, rows) {
  const laptop = layout === keys;
  const phone = layout.querySelector('.edges');
  const toggle = rows === alpha ? '123' : 'ABC';
  const bottom = laptop ? [toggle,'actions','space','mic','return'] :
    phone ? [toggle,'space','return'] : [toggle,'emoji','space','mic','return'];
  const letters = document.createElement('div');
  letters.className = 'letters ' + (rows === alpha ? 'alpha' : 'numeric');
  for (const r of rows) letters.append(row('key-row', r));
  letters.append(row('key-row bottom', bottom));
  return letters;
}

const scene = document.querySelector('.scene');
const stage = scene.querySelector('.stage');
const original = stage.querySelector('.desktop');
const upper = stage.querySelector('.lid .screen');
const lower = stage.querySelector('.base .screen');
const modes = [...scene.querySelectorAll('[data-mode]')];
const playback = scene.querySelector('.play');
const reduced = matchMedia('(prefers-reduced-motion: reduce)');

const families = [...scene.querySelectorAll('[data-family-choice]')];
const groups = {duo:['laptop','open','book'],phone:['portrait','landscape']};
const lastMode = {duo:'laptop',phone:'portrait'};


const bloom = original.querySelector('.bloom');
for (let angle = 0; angle < 360; angle += 30) {
  const petal = document.createElementNS('http://www.w3.org/2000/svg', 'ellipse');
  petal.setAttribute('cy', '-25');
  petal.setAttribute('rx', '9');
  petal.setAttribute('ry', '24');
  petal.setAttribute('transform', 'rotate(' + angle + ')');
  bloom.append(petal);
}

// The two inner panels clip the same desktop at the physical hinge.
const shortcut = document.createElement('div');
shortcut.className = 'shortcut';
shortcut.innerHTML = icon('keyboard');
original.append(shortcut);
for (const mode of ['open', 'book', 'portrait']) {
  const panel = original.cloneNode(true);
  panel.classList.add(mode);
  panel.append(systemKeyboard(mode));
  upper.append(panel);
  if (mode !== 'portrait') lower.append(panel.cloneNode(true));
}
original.append(systemKeyboard('landscape'));
const device = stage.querySelector('.device');
const pointers = stage.querySelectorAll('.cursor');
const shortcuts = stage.querySelectorAll('.shortcut');
function movePointer(x, y) {
  for (const pointer of pointers) {
    pointer.style.left = Math.max(1, Math.min(99, x * 100)) + '%';
    pointer.style.top = Math.max(1, Math.min(99, y * 100)) + '%';
  }
}
const pad = stage.querySelector('#pad');
const contact = pad.querySelector('.contact');
// Draw both ends of a trackpad gesture in the same frame. Leave room
// around the animated fingertips, but follow direct input edge to edge.
function touchPad(x, y, opacity, pair = false) {
  movePointer(x, y);
  contact.style.left = (hovering ? x : .16 + .82 * x) * 100 + '%';
  contact.style.top = (hovering ? y : .13 + .78 * y) * 100 + '%';
  contact.style.opacity = opacity;
  contact.classList.toggle('pair', pair);
}

let current = 0;
let playing = !reduced.matches;
let tour = true;
let visible = false;
let hovering = false;
let frameId;
let previousTime;
let elapsed = 0;
let steps = [];
let editIndex = 0;
const duration = 8200;
const progress = playback.querySelector('circle');
const sources = [...stage.querySelectorAll('.source')].map(source => [...source.querySelectorAll('i')]);
const layouts = [keys, ...stage.querySelectorAll('.soft')].map(layout => ({
  field: layout.querySelector('.field') || layout,
  rows: new Map([alpha, numeric].map(rows => [rows, keyRows(layout, rows)]))
}));
// Word edits include the next two choices from the app's SwipeMatcher.
// Keep the angle edits as taps so the tour also shows the numeric layout.
const edits = [
  [0, 'coral', 'corral', 'choral'], [1, 'navy', 'baby', 'macy'],
  [0, 'pink', 'punk', 'link'], [2, '95deg'],
  [1, 'indigo', 'imbroglio', 'insightful'], [0, 'aqua', 'aria', 'swiss'],
  [1, 'purple', 'people', 'proper'], [2, '255deg'],
  [0, 'gold', 'hold', 'golf'], [1, 'black', 'blank', 'bojack'], [2, '15deg']
];
const properties = ['--poster-paper', '--poster-ink', '--bloom-angle'];
const values = sources[0].map(el => el.textContent);

function setLayout(rows) {
  for (const {field, rows: choices} of layouts) {
    const current = field.querySelector('.letters');
    const next = choices.get(rows);
    if (!current) field.append(next);
    else if (current !== next) current.replaceWith(next);
  }
}
function tapKey(label) {
  for (const {field} of layouts) {
    const key = field.querySelector('.letters [data-key="' + label + '"]');
    key.classList.add('pressed');
  }
}
function releaseTouches() {
  stage.querySelectorAll('.pressed').forEach(key => key.classList.remove('pressed'));
}
function activeDesktop() {
  return upper.querySelector('.desktop.' + scene.dataset.view) || original;
}

// Measure in the keyboard's own plane so the same trace follows the keys
// through the fold, rotation and the two clipped copies of the inner display.
function swipePath(letters, word) {
  const scale = 1000 / letters.clientWidth;
  const centers = [...word].map(letter => {
    const key = letters.querySelector('[data-key="' + letter + '"]');
    return [(key.offsetLeft + key.offsetWidth / 2) * scale, (key.offsetTop + key.offsetHeight / 2) * scale];
  });
  const path = [centers[0]];
  for (let i = 1; i < centers.length; i++) {
    const a = centers[i - 1], b = centers[i];
    const before = centers[i - 2] || a, after = centers[i + 1] || b;
    // Short tangents round the turns without skipping any letter centers.
    const count = 24 + Math.round(Math.hypot(b[0] - a[0], b[1] - a[1]) / 9);
    for (let j = 1; j <= count; j++) {
      const t = j / count, u = 1 - t;
      path.push(a.map((v, k) => v + (b[k] - v) * smooth(t) +
        .24 * t * u * (u * (b[k] - before[k]) + t * (v - after[k]))));
    }
  }
  return path;
}

let swipe;
function beginSwipe(word, start, span) {
  const view = scene.dataset.view;
  const fields = view === 'laptop' ? [keys] : [activeDesktop().querySelector('.field')];
  const otherHalf = lower.querySelector('.desktop.' + view + ' .field');
  if (otherHalf) fields.push(otherHalf);
  const letters = fields[0].querySelector('.letters');
  const path = swipePath(letters, word);
  const height = Math.round(1000 * letters.clientHeight / letters.clientWidth);
  const layers = fields.map(field => {
    const layer = document.createElement('div');
    layer.className = 'swipe';
    layer.innerHTML = '<canvas></canvas><span class="contact"><span class="finger"></span></span>';
    const canvas = layer.firstChild;
    canvas.width = 1000;
    canvas.height = height;
    field.querySelector('.letters').append(layer);
    return {layer, tip:layer.lastChild, ctx:canvas.getContext('2d')};
  });
  swipe = {start, span, path, height, layers};
}
function drawSwipe() {
  const {start, span, path, height, layers} = swipe;
  const t = elapsed - start;
  const progress = Math.max(0, Math.min(1, (t - 140) / (span - 280)));
  const index = Math.round(progress * (path.length - 1));
  const [x, y] = path[index];
  for (const {layer, tip, ctx} of layers) {
    layer.style.opacity = smooth(t / 120) * smooth((span - t) / 120);
    tip.style.left = x / 10 + '%';
    tip.style.top = y / height * 100 + '%';
    ctx.clearRect(0, 0, 1000, height);
    ctx.lineCap = 'round';
    ctx.strokeStyle = '#6255d9';
    // Like LetterSurface, taper by distance travelled, independent of frame rate.
    let distance = 0;
    for (let i = index; i > 0; i--) {
      const a = path[i], b = path[i - 1];
      distance += Math.hypot(b[0] - a[0], b[1] - a[1]);
      if (distance >= 320) break;
      const strength = 1 - distance / 320;
      ctx.globalAlpha = .62 * strength;
      ctx.lineWidth = 5 + 20 * strength;
      ctx.beginPath();
      ctx.moveTo(...a);
      ctx.lineTo(...b);
      ctx.stroke();
    }
  }
}
function clearSwipe() {
  if (!swipe) return;
  for (const {layer} of swipe.layers) layer.remove();
  swipe = null;
}
function showChoices(choices) {
  for (const {field} of layouts) {
    const strip = field.querySelector('.predictions');
    if (choices) {
      const result = row('predictions result', choices);
      strip.after(result);
    } else field.querySelector('.result')?.remove();
  }
}
// Coordinates are local to the unfolded desktop. The two clipped panels
// share the same pointer, even when the device is tilted or rotated.
function targetPoint(selector, x = .5, y = .5) {
  const desktop = activeDesktop();
  let node = desktop.querySelector(selector);
  let left = node.offsetWidth * x, top = node.offsetHeight * y;
  while (node !== desktop) {
    if (node.classList.contains('editor')) {
      const matrix = new DOMMatrixReadOnly(getComputedStyle(node).transform);
      left = left * matrix.a + matrix.e;
      top = top * matrix.d + matrix.f;
    }
    left += node.offsetLeft;
    top += node.offsetTop;
    node = node.offsetParent;
  }
  return [left / desktop.clientWidth, top / desktop.clientHeight];
}
function pointAt(...target) {
  movePointer(...targetPoint(...target));
}

// Both displays use the same playhead, including when the demo pauses.
// Move one finger for pointing, lift to tap, then use two for scrolling.
const smooth = t => {
  const u = Math.min(1, Math.max(0, t));
  return u * u * (3 - 2 * u);
};
const scrollOrigin = [.36, .8];
let stroke;
function glide(start, duration, from, to, end, tap = false) {
  stroke = {start, duration, from, to, end, tap};
}
function drawGesture() {
  if (swipe) return drawSwipe();
  // Reduced motion disables autoplay. A user who presses Play still gets
  // the pointer and trackpad gestures, driven by the same playhead.
  if (scene.dataset.view !== 'laptop' || hovering) return;
  if (elapsed >= 6410) {
    const t = elapsed - 6410;
    const scroll = smooth((t - 150) / 500) - smooth((t - 860) / 540);
    touchPad(scrollOrigin[0], scrollOrigin[1] - .38 * scroll,
      smooth(t / 150) * smooth((1570 - t) / 170), true);
    original.style.setProperty('--scroll', -300 * scroll + '%');
    return;
  }
  if (!stroke) return;
  const {start, duration, from, to, end, tap} = stroke;
  const t = elapsed - start;
  const p = smooth(t / duration);
  const x = from[0] + (to[0] - from[0]) * p;
  const y = from[1] + (to[1] - from[1]) * p - .035 * Math.sin(p * Math.PI);
  const lift = tap ? smooth((t - 670) / 95) - smooth((t - 850) / 120) : 0;
  touchPad(x, y, smooth(t / 120) * smooth((end - elapsed) / 135) * (1 - lift));
  if (elapsed >= end) stroke = null;
}
function resetEdit() {
  clearSwipe();
  showChoices(null);
  stroke = null;
  contact.style.opacity = 0;
  contact.classList.remove('pair');
  original.style.removeProperty('--scroll');
  releaseTouches();
  setLayout(alpha);
  stage.classList.remove('clicking', 'typing');
  for (const source of sources) source.forEach((node, i) => {
    node.textContent = values[i];
    node.parentElement.classList.remove('editing', 'selected');
  });
}
function prepareDemo() {
  resetEdit();
  elapsed = 0;
  progress.style.strokeDashoffset = 1;
  steps = [];
  const [line, value, left, right] = edits[editIndex];
  const eachLine = fn => sources.forEach(source => fn(source[line]));
  const at = (time, run) => steps.push({time, run});
  const laptop = scene.dataset.view === 'laptop';
  const selection = '.source div:nth-child(' + [2,3,6][line] + ') i';
  if (laptop) {
    let poster;
    at(590, () => {
      poster = targetPoint('.poster', .71, .7);
      glide(590, 1050, [.62, .42], poster, 1980);
    });
    at(2320, () => glide(2320, 660, poster, targetPoint(selection), 3650, true));
  } else {
    // The keyboard shortcut is on the touchscreen. Leave the Mac pointer parked.
    at(1570, () => shortcuts.forEach(button => button.classList.add('pressed')));
    at(1910, () => {
      releaseTouches();
      scene.dataset.keys = 'on';
    });
    at(2530, () => pointAt(selection));
  }
  at(3300, () => {
    stage.classList.add('clicking');
    eachLine(node => node.parentElement.classList.add('selected'));
  });
  if (!laptop) at(3510, () => pointAt('.tools', .77, .5));
  at(3620, () => {
    stage.classList.remove('clicking');
    if (laptop) stage.classList.add('typing');
  });

  let time = 3860;
  function press(key, action) {
    at(time, () => {
      tapKey(key);
      if (action) action();
    });
    at(time + 160, releaseTouches);
    time += 245;
  }
  function write(text) {
    eachLine(node => {
      node.parentElement.classList.remove('selected');
      node.parentElement.classList.add('editing');
      node.textContent = text;
    });
    if (text === value) {
      values[line] = value;
      stage.style.setProperty(properties[line], value);
      editIndex = (editIndex + 1) % edits.length;
    }
  }
  if (left && !reduced.matches) {
    const start = time, span = 830 + 175 * value.length;
    at(start, () => beginSwipe(value, start, span));
    time += span;
    at(time, () => {
      clearSwipe();
      write(value);
      showChoices([left, value, right]);
    });
    time += 400;
  } else {
    let digits = false;
    [...value].forEach((char, i) => {
      const number = /[0-9]/.test(char);
      if (number !== digits) {
        press(number ? '123' : 'ABC');
        at(time - 60, () => setLayout(number ? numeric : alpha));
        digits = number;
      }
      press(char, () => write(value.slice(0, i + 1)));
    });
  }
  at(time + 60, () => {
    if (laptop) {
      const start = time + 60;
      glide(start, Math.max(1, 6410 - start), targetPoint(selection), scrollOrigin, 6410);
    }
    stage.classList.remove('typing');
    eachLine(node => node.parentElement.classList.remove('editing'));
    if (!laptop) pointAt('.poster', .65, .65);
  });
  if (laptop) at(6410, () => showChoices(null));
  else at(7050, () => pointAt('.poster', .23, .28));
}

function tick(now) {
  elapsed += previousTime === undefined ? 0 : Math.min(80, now - previousTime);
  previousTime = now;
  while (steps.length && elapsed >= steps[0].time) steps.shift().run();
  drawGesture();
  progress.style.strokeDashoffset = Math.max(0, 1 - elapsed / duration);
  if (elapsed >= duration) {
    if (tour) advance(1);
    else {
      playing = false;
      updatePlayback();
    }
  } else frameId = requestAnimationFrame(tick);
}
function updatePlayback() {
  cancelAnimationFrame(frameId);
  previousTime = undefined;
  playback.classList.toggle('paused', !playing);
  playback.setAttribute('aria-label', playing ? 'Pause animation' : 'Play mode tour');
  const running = playing && visible && !document.hidden && !hovering;
  stage.classList.toggle('tracking', hovering);
  stage.classList.toggle('running', running);
  if (running) frameId = requestAnimationFrame(tick);
}
function showMode(index) {
  const vertical = i => ['book', 'portrait'].includes(modes[i].dataset.mode);
  const rotating = vertical(current) !== vertical(index);
  if (!reduced.matches && rotating) {
    device.animate([{scale:'1'}, {scale:'.84', offset:.39}, {scale:'1'}],
      {duration: 1050, easing: 'ease-in-out'});
  }
  hovering = false;
  current = index;
  scene.dataset.view = modes[index].dataset.mode;
  const family = groups.duo.includes(scene.dataset.view) ? 'duo' : 'phone';
  scene.dataset.family = family;
  lastMode[family] = scene.dataset.view;
  families.forEach(button => button.setAttribute('aria-pressed', String(button.dataset.familyChoice === family)));
  modes.forEach((button, i) => {
    button.hidden = !groups[family].includes(button.dataset.mode);
    button.setAttribute('aria-pressed', String(i === index));
  });
  scene.dataset.keys = scene.dataset.view === 'laptop' ? 'on' : 'off';
  movePointer(.62, .42);
  prepareDemo();
  updatePlayback();
}
function advance(direction) {
  const group = groups[scene.dataset.family];
  const index = group.indexOf(scene.dataset.view);
  const next = group[(index + direction + group.length) % group.length];
  showMode(modes.findIndex(button => button.dataset.mode === next));
}
function selectMode(index) {
  tour = false;
  playing = !reduced.matches;
  showMode(index);
}
families.forEach(button => button.addEventListener('click', () => {
  const view = lastMode[button.dataset.familyChoice];
  selectMode(modes.findIndex(mode => mode.dataset.mode === view));
}));
modes.forEach((button, i) => button.addEventListener('click', () => selectMode(i)));
playback.addEventListener('click', () => {
  playing = !playing;
  if (playing) {
    tour = true;
    if (elapsed >= duration) showMode(current);
  }
  updatePlayback();
});
function trackPointer(event) {
  if (!event.isPrimary || scene.dataset.view !== 'laptop') return;
  if (!hovering) {
    hovering = true;
    updatePlayback();
  }
  const clamp = n => Math.max(0, Math.min(1, n));
  touchPad(clamp(event.offsetX / pad.clientWidth), clamp(event.offsetY / pad.clientHeight), 1);
}
function releasePad(event) {
  if (!event.isPrimary || (event.type === 'pointerup' && event.pointerType === 'mouse')) return;
  if (!hovering) return;
  hovering = false;
  contact.style.opacity = 0;
  drawGesture();
  updatePlayback();
}
pad.addEventListener('pointerdown', event => {
  // A swipe that starts on the trackpad should never change screen modes.
  event.stopPropagation();
  if (event.isPrimary && event.pointerType !== 'mouse') pad.setPointerCapture(event.pointerId);
  trackPointer(event);
});
pad.addEventListener('pointermove', trackPointer);
for (const type of ['pointerup', 'pointercancel', 'pointerleave']) pad.addEventListener(type, releasePad);
reduced.addEventListener('change', () => {
  if (reduced.matches) { playing = false; showMode(current); }
  updatePlayback();
});
document.addEventListener('visibilitychange', updatePlayback);
new IntersectionObserver(([entry]) => {
  visible = entry.intersectionRatio >= .35;
  updatePlayback();
}, {threshold: [.35]}).observe(scene);
let touchStart;
stage.addEventListener('pointerdown', event => {
  if (event.isPrimary && event.pointerType === 'touch') touchStart = event;
});
stage.addEventListener('pointercancel', () => { touchStart = null; });
stage.addEventListener('pointerup', event => {
  if (event.pointerId !== touchStart?.pointerId) return;
  const dx = event.clientX - touchStart.clientX;
  const dy = event.clientY - touchStart.clientY;
  touchStart = null;
  if (Math.abs(dx) < Math.max(36, Math.abs(dy) * 1.5)) return;
  tour = false;
  playing = !reduced.matches;
  advance(dx < 0 ? 1 : -1);
});
showMode(0);

const buttons = [...document.querySelectorAll('[data-step]')];
function choose(index) {
  buttons.forEach((button, i) => button.setAttribute('aria-pressed', String(i === index)));
  document.querySelectorAll('.instructions article').forEach((panel, i) => panel.hidden = i !== index);
}
buttons.forEach((button, i) => button.addEventListener('click', () => choose(i)));
const guide = document.querySelector('.instructions');
function openStep(i) {
  choose(i);
  guide.focus({preventScroll: true});
  guide.scrollIntoView({block: 'start'});
}
guide.querySelectorAll('article').forEach((article, i) => {
  if (!buttons[i + 1]) return;
  const next = document.createElement('button');
  next.className = 'button next';
  next.textContent = 'Next · ' + buttons[i + 1].textContent.slice(2).trim() + ' →';
  next.addEventListener('click', () => openStep(i + 1));
  article.append(next);
});
choose(0);
for (const button of document.querySelectorAll('.copy')) {
  const label = button.textContent;
  button.addEventListener('click', async () => {
    const pre = button.previousElementSibling;
    try {
      await navigator.clipboard.writeText(pre.textContent);
      button.textContent = 'Copied ✓';
    } catch {
      window.getSelection().selectAllChildren(pre);
      button.textContent = 'Selected — copy using your device';
    }
    setTimeout(() => button.textContent = label, 2200);
  });
}
