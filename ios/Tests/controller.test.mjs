import assert from 'node:assert/strict';
import test from 'node:test';
import { installInput } from '../../web/input.js';

test('Duo drives TailRemote input and stops during reconnect', async () => {
  class Element {
    listeners = {};
    addEventListener(type, fn, options) {
      const list = this.listeners[type] ??= [];
      if (options?.capture) list.unshift(fn); else list.push(fn);
    }
    dispatchEvent(e) {
      for (const fn of this.listeners[e.type] || []) { fn(e); if (e.stopped) return; }
      if (e.bubbles && this !== window) window.dispatchEvent(e);
    }
    contains() { return true; }
    focus() {}
  }
  class NativeEvent {
    constructor(type, props) { this.type = type; Object.assign(this, props); }
    preventDefault() {}
  }
  globalThis.KeyboardEvent = globalThis.MouseEvent = globalThis.WheelEvent = NativeEvent;
  globalThis.MutationObserver = class { observe() {} };
  globalThis.window = new Element();
  globalThis.document = new Element();
  const frame = { left: 0, top: 0, width: 400, height: 240 };
  const elements = {
    stage: Object.assign(new Element(), {getBoundingClientRect: () => frame}),
    softKeyboard: new Element(), connection: {hidden:true},
    screen: Object.assign(new Element(), { videoWidth: 800, getBoundingClientRect: () => frame })
  };
  document.getElementById = id => elements[id];
  window.webkit = {messageHandlers:{status:{postMessage: value => assert.ok(value === true || value === 'pointer')}}};
  const sent = [];
  installInput({ ...elements, touchViewer:true, mode:()=> 'trackpad',
    zoom:{frame, viewport:frame, scale:1}, send: e => sent.push(e) });
  await import('../Duo/Controller.js');
  const send = window.duo;
  send({action:'key',code:'KeyA',mods:['MetaLeft']});
  assert.deepEqual(sent.splice(0).map(e=>[e.action,e.code]), [
    ['down','MetaLeft'],['down','KeyA'],['up','KeyA'],['up','MetaLeft']
  ]);
  send({action:'text',code:"Hi 🌍 ' \\ "});
  assert.equal(sent.pop().text,"Hi 🌍 ' \\ ");
  send({action:'move',dx:100,dy:0});
  assert.equal(sent.pop().x,.75);
  send({action:'wheel',dy:4});
  assert.equal(sent.pop().dy,4);
  send({action:'click',button:2});
  assert.deepEqual(sent.splice(0).map(e=>[e.action,e.button]),[['down',2],['up',2]]);
  send({action:'down'});
  send({action:'move',dx:-10});
  assert.equal(sent.pop().buttons,1);
  send({action:'release'});
  assert.equal(sent.pop().action,'up');
  elements.touchCursor = {hidden:false,style:{}};
  function touch(type, x) {
    elements.stage.dispatchEvent({type, isTrusted:true, cancelable:true,preventDefault(){},
      stopImmediatePropagation(){this.stopped=true;},
      targetTouches:x==null?[]:[{clientX:x,clientY:100}]});
  }
  elements.stage.dataset = {duoSpeed:'2'};
  for (const end of ['touchend','touchcancel']) {
    touch('touchstart',120);
    sent.length=0;
    touch('touchend');
    touch('touchstart',123);
    touch('touchmove',142);
    touch(end);
    assert.equal(Math.round((sent[1].x-sent[0].x)*frame.width),38);
    assert.deepEqual(sent.map(e=>[e.action,e.buttons]),[['down',1],['move',1],['up',0]]);
  }
  touch('touchstart',120);
  sent.length=0;
  touch('touchend');
  touch('touchstart',121);
  touch('touchend');
  assert.deepEqual(sent.map(e=>e.action), ['down','up','down','up']);
  touch('touchstart',123);
  sent.length=0;
  touch('touchend');
  await new Promise(resolve=>setTimeout(resolve,520));
  assert.deepEqual(sent.map(e=>e.action), ['down','up']);
  send({action:'move',dx:500,dy:500});
  sent.length = 0;
  send({action:'down'});
  send({action:'move',dx:-20});
  send({action:'up'});
  assert.deepEqual(sent.map(e=>[e.action,e.buttons]),[['down',1],['move',1],['up',0]]);
  // Swipes must suppress the host's default viewport pan and trailing clicks.
  const gestures = [];
  window.webkit.messageHandlers.status.postMessage = value => {
    if (typeof value === 'object') gestures.push(value);
  };
  function multi(type, count, x = 0, y = 0) {
    elements.stage.dispatchEvent({type, isTrusted:true, cancelable:true,preventDefault(){},
      stopImmediatePropagation(){this.stopped=true;},
      targetTouches:Array.from({length:count}, (_,i)=>({clientX:60+i*32+x,clientY:100+y}))});
  }
  sent.length = 0;
  for (const count of [3,4]) {
    multi('touchstart',3);
    if (count === 4) multi('touchstart',4);
    multi('touchmove',count,15,0);
    multi('touchmove',count,45,4);
    for (let n=count-1; n>=0; n--) multi('touchend',n);
    assert.deepEqual(gestures.splice(0),[{fingers:count,dx:45,dy:4}]);
  }
  multi('touchstart',4);
  multi('touchmove',4,0,-50);
  multi('touchcancel',0);
  multi('touchstart',5);
  multi('touchmove',5,60,0);
  multi('touchend',0);
  assert.deepEqual(gestures,[]);
  assert.deepEqual(sent,[]);
  elements.stage.dataset.duoThreePan='true';
  multi('touchstart',3);
  multi('touchstart',4);
  multi('touchmove',4,1,-70);
  multi('touchend',0);
  assert.deepEqual(gestures,[{fingers:4,dx:1,dy:-70}]);
  elements.connection.hidden = false;
  sent.length = 0;
  send({action:'click'});
  assert.equal(sent.length,0);
});
