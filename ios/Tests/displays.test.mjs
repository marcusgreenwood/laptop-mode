import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {runInNewContext} from 'node:vm';

const script = readFileSync(new URL('../Duo/Displays.js', import.meta.url), 'utf8');
function viewer(displays) {
  const calls = [];
  let click;
  const bar = {style:{},click(){calls.push('toolbar');},setAttribute(){},addEventListener(_,fn){click=fn;}};
  const gear = {style:{},setAttribute(){},addEventListener(){}};
  const toolbar = {prepend(){}};
  const window = {dispatchEvent:e=>calls.push(e.type),
    webkit:{messageHandlers:{status:{postMessage:m=>calls.push(m)}}}};
  runInNewContext(script, {
    window, document:{createElement:()=>gear,getElementById:id=>({revealBar:bar,toolbar})[id]},
    location:{pathname:'/display/mac'}, history:{replaceState:(_,__,p)=>calls.push(p)},
    PopStateEvent:class {constructor(type){this.type=type;}},
    fetch:async (path, options)=>{
      assert.equal(options.mode,'same-origin');
      if (path==='/api/status') return Response.json({platform:'macos',displays});
      const body=JSON.parse(options.body);
      calls.push([path,body]);
      return Response.json({id:'virtual',...body});
    }
  });
  return {calls,click,bar,gear,setVisible:window.duoToolbarSettings,run:async request=>JSON.parse(await window.duoDisplay(request))};
}
const mode={width:662,height:1440,hiDPI:true};
test('white bar opens settings, status is read only, matching selects new desktop',async()=>{
  const {calls,click,run}=viewer([{id:'mac'}]);
  click({isTrusted:true,stopImmediatePropagation(){}});
  assert.equal((await run({action:'status'})).current,'mac');
  assert.deepEqual(calls,['settings']);
  await run({action:'match',id:'',mode});
  assert.deepEqual(calls,['settings',['/api/displays',mode],'/display/virtual','popstate']);
});
test('reuse the virtual display, reject stale changes and switch back',async()=>{
  const {calls,run}=viewer([{id:'mac'},{id:'virtual',isVirtual:true}]);
  assert.ok((await run({action:'match',id:'',mode})).error);
  assert.deepEqual(calls,[]);
  await run({action:'match',id:'virtual',mode});
  await run({action:'select',id:'mac'});
  assert.deepEqual(calls,[['/api/displays/virtual/mode',mode],'/display/virtual','popstate','/display/mac','popstate']);
});

test('laptop mode hides both toolbar settings controls and still allows viewer controls',async()=>{
  const {calls,bar,gear,setVisible,run}=viewer([]);
  setVisible(false);
  assert.equal(bar.style.display,'none');
  assert.equal(gear.style.display,'none');
  await run({action:'toolbar'});
  assert.deepEqual(calls,['toolbar']);
  setVisible(true);
  assert.equal(bar.style.display,'');
  assert.equal(gear.style.display,'');
});
