import { readFileSync } from 'node:fs';
import { runInNewContext } from 'node:vm';
import test from 'node:test';
import assert from 'node:assert/strict';

function setup(fetch, duoReducedBandwidth = true) {
  const events = [];
  let now = 0, tick, pending;
  const video = {
    srcObject: { getVideoTracks: () => [{id: 'remote'}] },
    requestVideoFrameCallback(fn) { pending = fn; return 1; },
    cancelVideoFrameCallback() { pending = null; },
    play() { events.push('play'); return Promise.resolve(); },
  };
  class Peer extends EventTarget {
    connectionState = 'connected';
    getReceivers() { return [{track:{id:'remote'}}]; }
    createDataChannel() { return {readyState:'open', send: msg => events.push(msg)}; }
    close() { events.push('close'); this.connectionState = 'closed'; }
  }
  const document = new EventTarget();
  const window = Object.assign(new EventTarget(), {RTCPeerConnection:Peer,fetch,duoReducedBandwidth});
  window.addEventListener('online', () => events.push('online'));
  document.getElementById = id => ({stage:new EventTarget(),screen:video,connection:{hidden:true}})[id];
  runInNewContext(readFileSync(new URL('../Duo/Playback.js',import.meta.url),'utf8'), {
    window,document,RTCPeerConnection:Peer,Event,performance:{now:()=>now},setInterval:fn=>{tick=fn;}
  });
  const peer = new Peer();
  const channel = peer.createDataChannel('input');
  peer.createDataChannel('mouse');
  document.dispatchEvent(new Event('DOMContentLoaded'));
  const advance = ms => { now += ms; tick(); };
  advance(500);
  pending();
  advance(500);
  return {window,video,events,document,peer,advance,channel,health:window.duoStreamHealth,frame:()=>pending(),move:()=>document.dispatchEvent(new Event('mousemove'))};
}

test('quiet desktop, healthy video and background sessions are left alone',()=>{
  const t=setup();
  t.advance(60000);
  t.move();
  t.frame();
  t.advance(3000);
  t.move();
  t.document.hidden = true;
  t.advance(3000);
  assert.deepEqual(t.events,['video-ready','video-ready']);
});
test('moving cursor with stalled video requests a keyframe and stops after presentation',()=>{
  const t=setup();
  t.move();
  t.advance(2500);
  t.frame();
  t.advance(5000);
  assert.deepEqual(t.events.filter(e=>e!=='video-ready'),['request-keyframe']);
});
test('persistent video freeze keeps the same peer and input channel alive',()=>{
  const t=setup();
  t.move();
  t.advance(2500);
  const stream=t.video.srcObject;
  Object.defineProperty(t.video,'srcObject',{
    get:()=>stream, set:()=>assert.fail('must never detach a live stream')
  });
  t.move();
  t.advance(2000);
  assert.equal(t.video.srcObject,stream);
  t.move();
  t.advance(4000);
  t.advance(3000);
  assert.equal(t.health().repairs,1);
  for(let i=0;i<120;i++) { t.move(); t.advance(500); }
  assert.equal(t.peer.connectionState,'connected');
  assert.equal(t.channel.readyState,'open');
  assert.equal(t.events.includes('close'),false);
  assert.equal(t.events.includes('online'),false);
  assert.equal(t.health().replacements,0);
  assert.ok(t.events.filter(e=>e==='request-keyframe').length >= 3);
  t.frame();
  const probes=t.events.filter(e=>e==='request-keyframe').length;
  t.advance(5000);
  assert.equal(t.events.filter(e=>e==='request-keyframe').length,probes);
});
test('keepalive stays inside the Mac idle limit without competing with queued input',()=>{
  const t=setup();
  for(let i=0;i<20;i++) t.advance(500);
  assert.deepEqual(t.events,Array(4).fill('video-ready'));
  t.channel.bufferedAmount = 32;
  t.advance(2500);
  t.channel.bufferedAmount = 0;
  t.channel.readyState = 'closed';
  t.advance(2500);
  assert.equal(t.events.length,4);
});
test('isolated touch on a quiet screen never tears down the peer',()=>{
  const t=setup();
  t.move();
  for(let i=0;i<40;i++) t.advance(500);
  assert.equal(t.peer.connectionState,'connected');
  assert.equal(t.events.includes('online'),false);
  assert.equal(t.health().repairs,0);
});
test('renewed frame callback can recover even when WebKit lost the original callback',()=>{
  const t=setup();
  t.move();
  t.advance(2500);
  t.move();
  t.advance(2000);
  t.move();
  t.advance(500);
  t.frame();
  t.advance(5000);
  assert.equal(t.peer.connectionState,'connected');
  assert.equal(t.events.filter(e=>e==='request-keyframe').length,2);
});
test('transport interruptions count once per outage and suspend the playback watchdog',()=>{
  const t=setup();
  for(const state of ['disconnected','failed','connected','disconnected']) {
    t.peer.connectionState=state;
    t.peer.dispatchEvent(new Event('connectionstatechange'));
    t.advance(5000);
  }
  assert.equal(t.health().interruptions,2);
  assert.deepEqual(t.events,[]);
  new t.peer.constructor().createDataChannel('input');
  assert.equal(t.health().replacements,1);
});

test('advancing presentation counts prevent false stalls if WebKit loses its callback',()=>{
  const t=setup();
  let frames=100;
  t.video.getVideoPlaybackQuality=()=>({totalVideoFrames:frames++,droppedVideoFrames:2});
  for(let i=0;i<80;i++) { t.move(); t.advance(500); }
  assert.equal(t.health().repairs,0);
  assert.equal(t.events.includes('request-keyframe'),false);
  t.video.getVideoPlaybackQuality=()=>({totalVideoFrames:frames,droppedVideoFrames:frames++ - 178});
  for(let i=0;i<12;i++) { t.move(); t.advance(500); }
  assert.equal(t.health().repairs,1);
});

test('paused video resumes without a stream change',()=>{
  const t=setup();
  t.video.paused=true;
  t.advance(1500);
  assert.deepEqual(t.events,['request-keyframe','play']);
});
test('video stall diagnosis distinguishes silence, loss and decoder progress',async()=>{
  for(const [event,delta] of [['quiet',{}],['loss',{packetsLost:2}],
      ['decode-stall',{packetsReceived:12}],['decoded',{framesDecoded:3}]]) {
    const t=setup();
    let stats={type:'inbound-rtp',kind:'video',packetsReceived:10,packetsLost:0,framesDecoded:2};
    t.peer.getStats=async()=>[stats];
    let reported=false;
    t.document.addEventListener('duo-'+event,()=>{reported=true;});
    t.move();
    t.advance(1500);
    stats={...stats,...delta};
    t.move();
    t.advance(2000);
    await new Promise(resolve=>setImmediate(resolve));
    assert.ok(reported,event);
  }
});

test('passive playback detects continued decoding but leaves a static scene alone',async()=>{
  const t=setup();
  let framesDecoded=20, detected=0;
  t.peer.getStats=async()=>[{type:'inbound-rtp',kind:'video',framesDecoded}];
  t.document.addEventListener('duo-decoded',()=>detected++);
  t.advance(1000);
  t.advance(1000);
  await new Promise(resolve=>setImmediate(resolve));
  assert.equal(detected,0);
  framesDecoded++;
  t.advance(1000);
  await new Promise(resolve=>setImmediate(resolve));
  assert.equal(detected,1);
});
test('delayed stats cannot switch views after presentation resumes',async()=>{
  const t=setup();
  let framesDecoded=0, detected=0;
  t.peer.getStats=async()=>[{type:'inbound-rtp',kind:'video',framesDecoded:framesDecoded++}];
  t.document.addEventListener('duo-decoded',()=>detected++);
  t.move();
  t.advance(750);
  t.advance(750);
  t.advance(250);
  t.frame();
  await new Promise(resolve=>setImmediate(resolve));
  assert.equal(detected,0);
});

test('frame cap only applies to this viewer’s video settings',()=>{
  const {window}=setup((url,options)=>JSON.parse(options.body));
  const call=(url,fps)=>window.fetch(url,{method:'POST',body:JSON.stringify({fps,maxWidth:2160,audio:true})});
  for(const path of ['/api/offer','/api/sessions/test/stream','/api/sessions/test/display']) {
    const cap = path === '/api/offer' ? {maxWidth:1440,maxHeight:1440,maxBitrateMbps:5} : {maxWidth:2160};
    assert.deepEqual(call(path,60),{fps:30,...cap,audio:true});
    assert.equal(call(path,24).fps,24);
  }
  assert.equal(call('/api/status',60).fps,60);
  assert.equal(call('https://example.com/api/offer',60).fps,60);
});

test('automatic video requests prefer H264 but leave explicit codecs intact',()=>{
  const {window}=setup((url,options)=>JSON.parse(options.body));
  const offer=fields=>window.fetch('/api/offer',{method:'POST',body:JSON.stringify(fields)});
  assert.deepEqual(offer({preferredCodec:'H265',fps:60,audio:true}),{preferredCodec:'H264',fps:30,audio:true,maxWidth:1440,maxHeight:1440,maxBitrateMbps:5});
  assert.deepEqual(offer({codec:'H265',fps:30}),{codec:'H265',fps:30,maxWidth:1440,maxHeight:1440,maxBitrateMbps:5});
});

test('full quality passes through, reduced mode preserves tighter limits',()=>{
  const offer=(enabled,body)=>setup((url,opts)=>JSON.parse(opts.body),enabled).window.fetch(
    '/api/offer',{method:'POST',body:JSON.stringify(body)});
  const full={fps:60,maxWidth:3840,maxHeight:2160,preferredCodec:'H265'};
  const small={fps:24,maxWidth:720,maxHeight:600,maxBitrateMbps:3};
  assert.deepEqual(offer(false,full),full);
  assert.deepEqual(offer(true,small),small);
});
