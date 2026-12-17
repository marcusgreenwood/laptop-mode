// Adapt the installed host's viewer without changing the browser client.
(() => {
  const stage = document.getElementById('stage');
  const video = document.getElementById('screen');
  if (!stage || !video) return;
  const style = document.createElement('style');
  // The viewer translates each SVG's hotspot to (0,0). Scale around that
  // point, keeping the outer cursor's movement and zoom transform intact.
  style.textContent = `
    #stage #touchCursor svg {
      transform-origin: 0 0;
      scale: var(--duo-pointer-size, 2);
    }
    #stage #touchCursor.pressed svg {
      scale: calc(var(--duo-pointer-size, 2) * 0.86);
    }
    #toolbar { left: 40%; }
    #mouseDock, #dockKeyboard, #keyBar, #toolbar #keyboardButton, #toolbar #mouseButton {
      display: none !important;
    }
  `;
  document.head.appendChild(style);

  // Keyboard transitions can involve several resizes, especially with the
  // iOS keyboard. Save the rendered size, not the zoom relative to fit.
  const cursor = document.getElementById('touchCursor');
  // Replay scaled one-finger travel through the installed viewer so its
  // edge panning, pointer acceleration and long-press drag still work.
  let origin;
  stage.addEventListener('touchstart', event => {
    if (!event.isTrusted) return;
    const speed = Number(stage.dataset?.duoSpeed) || 1;
    const touches = event.targetTouches;
    origin = null;
    if (speed === 1 || !cursor || cursor.hidden || touches.length !== 1) return;
    const {clientX, clientY} = touches[0];
    origin = {x:clientX, y:clientY, speed};
  }, {passive:true});
  for (const type of ['touchend','touchcancel']) {
    stage.addEventListener(type, () => { origin = null; }, {capture:true, passive:true});
  }
  stage.addEventListener('touchmove', event => {
    if (!event.isTrusted || !origin || cursor.hidden || event.targetTouches.length !== 1) return;
    const {clientX, clientY} = event.targetTouches[0];
    const {x,y,speed} = origin;
    const move = new Event('touchmove', {cancelable:true});
    Object.defineProperty(move, 'targetTouches', {value:[{
      clientX:x + (clientX-x)*speed, clientY:y + (clientY-y)*speed
    }]});
    event.stopImmediatePropagation();
    if (event.cancelable) event.preventDefault();
    stage.dispatchEvent(move);
  }, {capture:true, passive:false});

  let keyboard, settle, lastPoint;
  const relative = (x, y, frame) => ({
    u: (x - frame.left) / frame.width, v: (y - frame.top) / frame.height
  });
  // Direct touch has no cursor element. Remember the last single touch.
  function remember(event) {
    if (!event.isTrusted || event.targetTouches.length !== 1) return;
    const {clientX, clientY} = event.targetTouches[0];
    const frame = video.getBoundingClientRect();
    if (frame.width && frame.height) lastPoint = relative(clientX, clientY, frame);
  }
  stage.addEventListener('touchstart', remember, {passive: true});
  stage.addEventListener('touchmove', remember, {passive: true});
  function settled() {
    clearTimeout(settle);
    settle = setTimeout(() => { keyboard = null; }, 500);
  }
  window.duoKeyboardResize = () => {
    const view = stage.getBoundingClientRect();
    const frame = video.getBoundingClientRect();
    if (!frame.height || !video.videoHeight) return;
    const point = cursor?.style.transform && !cursor.hidden ? cursor.getBoundingClientRect() : null;
    const anchor = point ? relative(point.left, point.top, frame) :
      lastPoint || relative(view.left + view.width / 2, view.top + view.height / 2, frame);
    keyboard = { ...anchor, width: view.width, height: frame.height };
    settled();
  };

  // Run through the viewer's gestures to keep its input coordinates in sync.
  function gesture(type, x, y, radius) {
    const event = new Event(type, {cancelable: true});
    const offsets = radius ? [-radius, radius] : [-10, 0, 10];
    const touches = type === 'touchcancel' ? [] :
      offsets.map(dx => ({clientX: x + dx, clientY: y}));
    Object.defineProperty(event, 'targetTouches', {value: touches});
    stage.dispatchEvent(event);
  }

  function fit() {
    const view = stage.getBoundingClientRect();
    const frame = video.getBoundingClientRect();
    if (!video.videoWidth || !video.videoHeight || !frame.height || !view.height) return;
    if (keyboard && keyboard.width !== view.width) keyboard = null;
    const fitHeight = Math.min(view.height, view.width * video.videoHeight / video.videoWidth);
    const height = keyboard?.height ?? (view.height > view.width ? view.height : fitHeight);
    const cx = view.left + view.width / 2;
    const cy = view.top + view.height / 2;
    const x = keyboard ? frame.left + frame.width * keyboard.u : cx;
    const y = keyboard ? frame.top + frame.height * keyboard.v : cy;
    const travel = Math.hypot(cx - x, cy - y);
    if (keyboard) settled();
    if (Math.abs(height - frame.height) >= 1) {
      const factor = height / frame.height;
      // The viewer distinguishes pinch from scroll using spread vs travel.
      const radius = Math.max(80, (travel + 20) / Math.abs(factor - 1));
      gesture('touchstart', x, y, radius);
      gesture('touchmove', cx, cy, radius * factor);
    } else if (travel >= 3) {
      gesture('touchstart', x, y);
      gesture('touchmove', cx, cy);
    } else return;
    gesture('touchcancel');
  }

  let pending;
  function schedule() {
    cancelAnimationFrame(pending);
    pending = requestAnimationFrame(fit);
  }
  new ResizeObserver(schedule).observe(stage);
  video.addEventListener('resize', () => { keyboard = lastPoint = null; schedule(); });
  video.addEventListener('loadedmetadata', schedule);
  video.addEventListener('playing', schedule);
})();
