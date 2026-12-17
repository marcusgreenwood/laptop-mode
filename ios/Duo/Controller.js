// Isolated WebKit world. Use the viewer's normal input handlers so installed,
// bundled hosts and source builds share the same WebRTC transport.
(() => {
  const byID = id => document.getElementById(id);
  const stage = byID('stage'), video = byID('screen'), field = byID('softKeyboard');
  if (!stage || !video || !field) return;
  const ready = () => byID('connection')?.hidden && video.videoWidth > 0 && !video.paused;
  const modifiers = {
    MetaLeft: 'metaKey', ShiftLeft: 'shiftKey', ControlLeft: 'ctrlKey', AltLeft: 'altKey'
  };
  let firstTap, start, second, swipe;
  let x = .5, y = .5, dragging = false;
  window.duo = ({action, code, mods = [], dx = 0, dy = 0, button = 0}) => {
    if (action === 'release') {
      swipe = null;
      dragging = false;
      firstTap = start = second = null;
      stage.dispatchEvent(new Event('blur'));
      return;
    }
    if (firstTap && action !== 'up') releaseTap();
    if (!ready() && !(action === 'up' && dragging)) return;
    const flags = {bubbles: true, cancelable: true};
    const key = (type, code) => stage.dispatchEvent(new KeyboardEvent(type, {...flags, code}));
    for (const mod of mods) {
      flags[modifiers[mod]] = true;
      key('keydown', mod);
    }
    try {
      if (action === 'key') {
        key('keydown', code);
        key('keyup', code);
      } else if (action === 'text') {
        field.dispatchEvent(new Event('focus'));
        field.value = code;
        field.dispatchEvent(new Event('input', flags));
      } else {
        const frame = video.getBoundingClientRect();
        if (!frame.width || !frame.height) return;
        const cursor = byID('touchCursor');
        if (cursor && !cursor.hidden && cursor.style.transform && cursor.getClientRects().length) {
          const point = cursor.getBoundingClientRect();
          x = (point.left - frame.left) / frame.width;
          y = (point.top - frame.top) / frame.height;
        }
        const move = action === 'move';
        x = Math.max(0, Math.min(1, x + (move ? dx / frame.width : 0)));
        y = Math.max(0, Math.min(1, y + (move ? dy / frame.height : 0)));
        // MouseEvent coordinates are integral in WebKit. Round inward at the
        // letterbox boundary so the viewer accepts clicks at the screen edge.
        const inside = (v, lo, hi) => Math.max(Math.ceil(lo), Math.min(Math.floor(hi), Math.round(v)));
        const viewport = stage.getBoundingClientRect();
        const pos = {...flags, button,
          clientX: inside(frame.left + x * frame.width, Math.max(frame.left, viewport.left),
            Math.min(frame.left + frame.width, Math.ceil(viewport.left + viewport.width) - 1)),
          clientY: inside(frame.top + y * frame.height, Math.max(frame.top, viewport.top),
            Math.min(frame.top + frame.height, Math.ceil(viewport.top + viewport.height) - 1))};

        const mouse = type => stage.dispatchEvent(new MouseEvent(type, pos));
        if (move) mouse('mousemove');
        if (action === 'wheel') stage.dispatchEvent(new WheelEvent('wheel', {...pos, deltaX: dx, deltaY: dy}));
        if (action === 'down' || action === 'click') {
          mouse('mousedown');
          dragging = true;
        }
        if ((action === 'up' || action === 'click') && dragging) {
          mouse('mouseup');
          dragging = false;
        }
      }
    } finally {
      for (const mod of mods.reverse()) {
        flags[modifiers[mod]] = false;
        key('keyup', mod);
      }
    }
  };
  // Hold the first press briefly. A second contact can then extend it into
  // one continuous drag, without sending macOS a double-click on a title bar.
  let releaseTimer;
  function releaseTap() {
    clearTimeout(releaseTimer);
    firstTap = null;
    if (dragging) window.duo({action:'up'});
  }
  const near = (a,b,d) => Math.hypot(a.x-b.x,a.y-b.y) < d;
  const center = touches => {
    let x = 0, y = 0;
    for (const touch of touches) { x += touch.clientX; y += touch.clientY; }
    return {x: x / touches.length, y: y / touches.length};
  };
  function macSwipe(event, touches) {
    const count = touches.length;
    if (!swipe) {
      if (event.type !== 'touchstart' || !ready() || count < 3 ||
          (count === 3 && stage.dataset.duoThreePan === 'true')) return false;
      // Stop the viewer's previous one/two-finger interaction before taking over.
      releaseTap();
      start = second = null;
      stage.dispatchEvent(new Event('touchcancel'));
      swipe = {};
    }
    event.stopImmediatePropagation();
    if (event.cancelable) event.preventDefault();
    if (event.type === 'touchcancel') {
      swipe = null;
    } else if (!swipe.finished && event.type === 'touchstart') {
      // Rebase on the fourth finger so its landing cannot look like movement.
      swipe = {count, origin: center(touches), finished: count > 4};
    } else if (!swipe.finished && event.type === 'touchmove' && count === swipe.count) {
      swipe.last = center(touches);
    } else if (event.type === 'touchend') {
      if (!swipe.finished && swipe.last && ready()) {
        window.webkit.messageHandlers.status.postMessage({
          fingers:swipe.count, dx:swipe.last.x-swipe.origin.x, dy:swipe.last.y-swipe.origin.y
        });
      }
      // Consume the remaining lifts, including a possible trailing one-finger tap.
      swipe.finished = true;
      if (!count) swipe = null;
    }
    return true;
  }
  function tapDrag(event) {
    if (!event.isTrusted) return;
    if (event.type === 'touchstart') window.webkit.messageHandlers.status.postMessage('pointer');
    const touches = event.targetTouches;
    if (macSwipe(event, touches)) return;
    const t = touches[0];
    const p = t && {x:t.clientX, y:t.clientY, time:performance.now()};
    if (event.type === 'touchcancel' || touches.length > 1) {
      if (firstTap || second) releaseTap();
      start = second = null;
      return;
    }
    const claim = () => {
      event.stopImmediatePropagation();
      if (event.cancelable) event.preventDefault();
    };
    if (event.type === 'touchstart') {
      const cursor = byID('touchCursor');
      if (!p || !ready() || !cursor || cursor.hidden) return;
      if (firstTap && near(firstTap,p,48)) {
        clearTimeout(releaseTimer);
        firstTap = null;
        second = {origin:p, last:p, moved:false};
        claim();
        return;
      }
      if (firstTap) releaseTap();
      start = p;
      return;
    }
    if (second) {
      claim();
      if (p) {
        if (!second.moved && near(second.origin,p,3)) return;
        second.moved = true;
        const speed = Number(stage.dataset?.duoSpeed) || 1;
        window.duo({action:'move',dx:(p.x-second.last.x)*speed,dy:(p.y-second.last.y)*speed});
        second.last = p;
      } else {
        const doubleClick = !second.moved && performance.now()-second.origin.time < 300;
        second = null;
        releaseTap();
        if (doubleClick) window.duo({action:'click'});
      }
    } else if (start && p && !near(start,p,8)) {
      start = null;
    } else if (start && event.type === 'touchend') {
      const tap = start;
      start = null;
      if (performance.now()-tap.time >= 300 || !ready()) return;
      claim();
      // Cancel the viewer's pending tap/hold before supplying our own press.
      stage.dispatchEvent(new Event('touchcancel'));
      window.duo({action:'down'});
      firstTap = tap;
      releaseTimer = setTimeout(releaseTap, 480);
    }
  }
  for (const name of ['touchstart','touchmove','touchend','touchcancel']) {
    stage.addEventListener(name,tapDrag,{capture:true,passive:false});
  }
  stage.addEventListener('blur', () => {
    swipe = null;
    clearTimeout(releaseTimer);
    firstTap = start = second = null;
    dragging = false;
  });
  for (const event of ['duo-interruption','duo-freeze','duo-replacement',
                       'duo-h264','duo-hevc','duo-other-codec','duo-independent','duo-display','duo-fallback','duo-decoded','duo-loss','duo-decode-stall','duo-quiet']) {
    document.addEventListener(event, () => window.webkit.messageHandlers.status.postMessage(event));
  }
  const report = () => window.webkit.messageHandlers.status.postMessage(Boolean(ready()));
  for (const name of ['playing', 'pause', 'emptied', 'resize']) video.addEventListener(name, report);
  new MutationObserver(report).observe(byID('connection'), {attributes: true, attributeFilter: ['hidden']});
  report();
})();
