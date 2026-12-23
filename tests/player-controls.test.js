import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {runInNewContext} from 'node:vm';
const source=readFileSync(new URL('../src/player-controls.js',import.meta.url),'utf8').replace(/^import .*$/m,'').replaceAll('export ','');
function controls(){
 const listeners={},frames=new Map(),observed=[];let beat=null;let serial=0,queries=0,mutation,disconnected=false,resized;
 const input=()=>({min:'0',max:'100',value:'0',isConnected:true,matches:()=>true,
  style:{values:new Map(),getPropertyValue(key){return this.values.get(key);},setProperty(key,value){this.values.set(key,value);}}});
 const seek=input(),volume=input(),nodes=[seek,volume];
 const document={hidden:false,documentElement:{},querySelectorAll:()=>{queries++;return nodes;},addEventListener:(name,fn)=>listeners[name]=fn};
 const api=runInNewContext(`(()=>{${source};return {registerPlaybackRange,isRangeDragging};})()`,{document,
  window:{addEventListener:(name,fn)=>listeners[name]=fn},onBeat:fn=>{beat=fn;return()=>{beat=null;};},requestAnimationFrame:fn=>{frames.set(++serial,fn);return serial;},cancelAnimationFrame:id=>frames.delete(id),
  MutationObserver:class {constructor(fn){mutation=fn;}observe(){}disconnect(){disconnected=true;}},
  ResizeObserver:class {constructor(fn){resized=fn;}observe(target){observed.push(target);}},devicePixelRatio:1});
 return {api,get beating(){return !!beat;},document,seek,volume,nodes,listeners,input,get queries(){return queries;},get disconnected(){return disconnected;},get pending(){return frames.size+(beat?1:0);},
  size:width=>resized(observed.map(target=>({target,contentRect:{width}}))),mutate:nodeType=>mutation([{addedNodes:[{nodeType}],removedNodes:[]}]),frame(){const [id,fn]=frames.entries().next().value||[];if(fn){frames.delete(id);fn();}else beat?.();}};
}
test('playback paints smooth values without rescanning the document on every frame or text update',()=>{
 const h=controls();let position=0;h.api.registerPlaybackRange(h.seek,()=>++position);
 h.listeners.playing({target:{paused:false,ended:false}});
 h.frame();h.size(400);
 for(let i=1;i<120;i++){h.mutate(3);h.frame();}
 assert.equal(h.queries,1);assert.equal(h.seek.value,'120');assert.equal(h.seek.style.values.get('--range-progress'),'100.0000%');
 const added=h.input();added.value='25';h.nodes.push(added);h.mutate(1);h.frame();
 assert.equal(h.queries,2);assert.equal(added.style.values.get('--range-progress'),'25.0000%');
 h.nodes.splice(0,1);h.seek.isConnected=false;h.mutate(1);h.frame();assert.equal(h.queries,3);
});
test('dragged seeks remain under user control and visibility restarts exactly one animation loop',()=>{
 const h=controls();h.api.registerPlaybackRange(h.seek,()=>80);h.listeners.playing({target:{paused:false,ended:false}});h.listeners.pointerdown({target:h.seek});h.seek.value='30';h.frame();
 assert.equal(h.seek.value,'30');assert.equal(h.api.isRangeDragging(h.seek),true);
 h.listeners.pointerup();h.frame();assert.equal(h.seek.value,'80');
 h.document.hidden=true;h.frame();assert.equal(h.pending,0);
 h.document.hidden=false;h.listeners.visibilitychange();h.listeners.visibilitychange();assert.equal(h.pending,1);
 h.listeners.pagehide();assert.equal(h.pending,0);assert.equal(h.disconnected,true);
});

test('track fill ends at the native thumb centre at both ends and intermediate positions',()=>{
 const h=controls();h.seek.min='20';h.seek.max='120';
 for(const fraction of [0,.1,.5,.9,1]){
  h.seek.value=String(20+fraction*100);h.listeners.input({target:h.seek});
  const fill=h.seek.style.values.get('--range-fill'),parts=fill.match(/calc\(([\d.]+)% \+ (-?[\d.]+) \*/);
  assert(parts);
  for(const width of [80,400,900]){
   const edge=Number(parts[1])/100*width+Number(parts[2])*10;
   assert(Math.abs(edge-(5+fraction*(width-10)))<.001);
  }
 }
});

test('a paused player costs no frames, and play wakes the loop again',()=>{
 const h=controls(),media={paused:false,ended:false};let reads=0;h.api.registerPlaybackRange(h.seek,()=>++reads);
 h.listeners.playing({target:media});h.frame();h.frame();assert.equal(h.pending,1);
 media.paused=true;h.listeners.pause({target:media});h.frame();assert.equal(h.pending,0,'the last frame paints the paused position and stops');
 const before=reads;h.frame();assert.equal(reads,before);
 media.paused=false;h.listeners.play({target:media});assert.equal(h.pending,1);
});

test('a playing timeline is written only when it moves half a pixel, and not at all while out of sight',()=>{
 const h=controls();let position=0;h.api.registerPlaybackRange(h.seek,()=>position);
 h.listeners.playing({target:{paused:false,ended:false}});
 const writes=()=>h.seek.style.values.get('--range-progress');
 h.frame();h.size(100);h.frame();
 const seen=new Set();
 for(let i=0;i<50;i++){position+=0.1;h.frame();seen.add(writes());}
 // 100 units over 100 px: a write every half unit, so 5 units of travel give about 10 different values.
 assert.ok(seen.size>=9&&seen.size<=11,String(seen.size));
 h.size(0);h.frame();const hidden=writes();
 for(let i=0;i<20;i++){position+=1;h.frame();}
 assert.equal(writes(),hidden,'a timeline out of sight is not written');
 h.listeners.input({target:h.seek});h.seek.value='40';h.listeners.input({target:h.seek});
 assert.equal(writes(),'40.0000%','a drag is painted at once');
});

test('a playing timeline waits for the beat between frames, a held one follows the hand on every frame',()=>{
 const h=controls();h.api.registerPlaybackRange(h.seek,()=>1);h.listeners.playing({target:{paused:false,ended:false}});
 h.frame();h.frame();assert.equal(h.beating,true);
 h.listeners.pointerdown({target:h.seek});h.frame();assert.equal(h.beating,false);assert.equal(h.pending,1);
 h.listeners.pointerup();h.frame();assert.equal(h.beating,true);
});
