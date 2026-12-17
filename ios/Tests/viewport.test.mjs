import assert from 'node:assert/strict';
import test from 'node:test';
import {readFileSync} from 'node:fs';
import {runInThisContext} from 'node:vm';
import {createZoom} from '../../web/zoom.js';
import {installTouchInput} from '../../web/input-touch.js';

const adapter = readFileSync(new URL('../Duo/Viewport.js', import.meta.url), 'utf8');
for (const [w,h,short,scale] of [[402,874,510,3.9],[874,402,180,1],[760,820,425,2.4]]) {
  test('keyboard keeps scale and centers cursor at ' + w + ' × ' + h, () => {
    const callbacks = [];
    globalThis.ResizeObserver = class {
      constructor(fn) { callbacks.push(fn); }
      observe() {}
    };
    globalThis.requestAnimationFrame = fn => fn();
    globalThis.cancelAnimationFrame = () => {};
    globalThis.matchMedia = () => new EventTarget();
    globalThis.window = Object.assign(new EventTarget(), {devicePixelRatio:3});
    let height = h;
    const stage = Object.assign(new EventTarget(), {
      focus(){}, getBoundingClientRect:()=>({left:0,top:0,right:w,bottom:height,width:w,height})
    });
    const video = Object.assign(new EventTarget(), {
      videoWidth:1920,videoHeight:1080,style:{},getBoundingClientRect:()=>zoom.frame
    });
    const state = {pos:{x:.55,y:.7},buttons:0};
    const cursor = {style:{},classList:{remove(){}},getBoundingClientRect:()=>({
      left:zoom.frame.left+state.pos.x*zoom.frame.width,top:zoom.frame.top+state.pos.y*zoom.frame.height
    })};
    globalThis.document = {head:{appendChild(){}},createElement:()=>({}),
      getElementById:id=>({stage,screen:video,touchCursor:cursor})[id]};
    const zoom = createZoom(stage, video);
    installTouchInput({stage, zoom, touchViewer:true,touchCursor:cursor,softKeyboard:new EventTarget(),
      mode:()=> 'trackpad',state,send:assert.fail,pointer:assert.fail});
    runInThisContext(adapter);
    zoom.zoomAt(scale,{x:w/2,y:h/2});
    const original = {...zoom.frame};
    window.duoKeyboardResize();
    for (height of [(short+h)/2,short]) {
      callbacks.forEach(fn=>fn());
      assert.ok(Math.abs(zoom.frame.height-original.height)<1);
      // The first animation step can still be too tall to center the pointer.
      const expectedY = Math.max(height/2, height - .3*original.height);
      assert.ok(Math.abs(cursor.getBoundingClientRect().top-expectedY)<1);
      const expectedX = original.width < w ? w/2 + .05*original.width : Math.max(w/2, w - .45*original.width);
      assert.ok(Math.abs(cursor.getBoundingClientRect().left-expectedX)<1);
      assert.deepEqual(state.pos,{x:.55,y:.7});
    }
    window.duoKeyboardResize();
    height = h;
    callbacks.forEach(fn=>fn());
    assert.ok(Math.abs(zoom.frame.height-original.height)<1);
  });
}

test('sensitivity scales only relative single-finger travel, leaving pinch and direct input alone', () => {
  const listeners = {};
  const moves = [];
  const cursor = {hidden:false};
  const stage = {
    dataset: {duoSpeed:'2'},
    addEventListener(type, fn, options) {
      if (options?.capture || type === 'touchstart') (listeners[type] ??= []).push(fn);
    },
    dispatchEvent(event) { moves.push(event.targetTouches[0]); }
  };
  const video = Object.assign(new EventTarget(), {getBoundingClientRect:()=>({width:0,height:0})});
  globalThis.document = {head:{appendChild(){}},createElement:()=>({}),
    getElementById:id=>({stage,screen:video,touchCursor:cursor})[id]};
  globalThis.window = {};
  globalThis.ResizeObserver = class { observe() {} };
  runInThisContext(adapter);
  function touch(type,x,count=1) {
    const targetTouches = Array(count).fill({clientX:x,clientY:100});
    const event = {isTrusted:true, targetTouches, stopImmediatePropagation(){}};
    listeners[type].forEach(fn=>fn(event));
  }
  touch('touchstart',50);
  touch('touchmove',65);
  touch('touchmove',70);
  touch('touchstart',70,2);
  touch('touchmove',85,2);
  cursor.hidden=true;
  touch('touchstart',50);
  touch('touchmove',65);
  cursor.hidden=false;
  stage.dataset.duoSpeed='0.5';
  touch('touchstart',50);
  touch('touchmove',70);
  touch('touchcancel',0,0);
  touch('touchmove',75);
  assert.deepEqual(moves.map(p=>p.clientX),[80,90,60]);
});
