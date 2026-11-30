import test from 'node:test';
import assert from 'node:assert/strict';
import {canvasLoopStart,canvasQuality,canvasStart,createCanvasSources,CANVAS_LOOP} from '../src/music-canvas.js';

test('a music video loops a stretch past its intro that fits before the end',()=>{
 assert.equal(canvasLoopStart(210),210*0.33);
 assert.equal(canvasLoopStart(14),5-1);assert.equal(canvasLoopStart(30),10*0.99);
 for(const duration of [12,16,30,90,600]){const start=canvasLoopStart(duration);assert.ok(start>=0);assert.ok(start+CANVAS_LOOP<=duration);}
 for(const duration of [NaN,Infinity,0,8,CANVAS_LOOP+2])assert.equal(canvasLoopStart(duration),0);
});

test('the canvas picture is sharp enough for the window it fills',()=>{
 // A dimmed loop stays light on its own; a sharper picture is the listener's choice.
 assert.equal(canvasQuality(800,1),480);assert.equal(canvasQuality(1000,1),720);assert.equal(canvasQuality(800,1.5),720);
 assert.equal(canvasQuality(undefined,undefined),480);
 assert.equal(canvasQuality(800,1,1080),1080);assert.equal(canvasQuality(2000,2,720),720);assert.equal(canvasQuality(800,1,'huge'),480);
});

test('the loop stays where its stream was opened when that fits the video',()=>{
 // The stream was opened a third into the song; the video is a little longer or shorter than the song.
 assert.equal(canvasStart(70,215),70);assert.equal(canvasStart(70,74),74-CANVAS_LOOP-1);
 // No place was chosen ahead (the reserve stream): worked out from the video itself.
 assert.equal(canvasStart(0,210),canvasLoopStart(210));assert.equal(canvasStart(undefined,210),canvasLoopStart(210));
 assert.equal(canvasStart(70,NaN),0);assert.equal(canvasStart(70,6),0);
});

const settle=async()=>{for(let i=0;i<8;i++)await new Promise(resolve=>setImmediate(resolve));};
const track={id:'song-1',title:'Song',artists:['Artist'],duration:210};
// The lookup of a service loop is listed apart, so each test names only the calls it is about.
function sources(answers,options={}){
 const calls=[],service=[];
 const invoke=(command,args)=>{(command==='music_canvas_source'?service:calls).push([command,args]);const answer=answers[command];return typeof answer==='function'?answer(args):Promise.resolve(answer??null);};
 return {calls,service,made:createCanvasSources({invoke,convertFileSrc:path=>'asset://'+path,findClip:async()=>'AbCdEfGhIjK',storage:null,...options})};
}

test('a loop published by a music service comes before every other source and is asked for with the song only',async()=>{
 const {calls,service,made}=sources({music_canvas_source:{kind:'spotify',path:'C:/cache/canvas.mp4'},music_motion:'C:/cache/clip.mp4',music_clip_stream:args=>Promise.resolve(args.id?{url:'http://127.0.0.1/engine'}:null)});
 assert.deepEqual(await made.get(track),{canvas:true,url:'asset://C:/cache/canvas.mp4',kind:'spotify'});
 assert.deepEqual(service,[['music_canvas_source',{title:'Song',artist:'Artist',duration:210,privateSession:false}]]);
 await settle();
 // The video opened meanwhile is let go.
 assert.deepEqual(calls.at(-1),['music_clip_stream',{id:null,slot:'canvas'}]);
 // Asked again in the same session, the song is answered from memory.
 await made.get(track);assert.equal(service.length,1);
 // In a private session the lookup says so, and the app leaves the Spotify sign-in out.
 const hidden=sources({},{isPrivate:()=>true});
 await hidden.made.get(track);
 assert.equal(hidden.service[0][1].privateSession,true);
});

test('a service that answers slowly or fails does not hold the Canvas back',async t=>{
 t.mock.timers.enable({apis:['setTimeout']});
 const {made}=sources({music_canvas_source:()=>new Promise(()=>{}),music_clip_stream:args=>Promise.resolve(args.id?{url:'http://127.0.0.1/engine'}:null)});
 const pending=made.get(track);
 await settle();t.mock.timers.tick(8000);
 assert.equal((await pending).url,'http://127.0.0.1/engine');
 const broken=sources({music_canvas_source:()=>Promise.reject(new Error('offline')),music_motion:'C:/cache/clip.mp4'});
 assert.deepEqual(await broken.made.get(track),{canvas:true,url:'asset://C:/cache/clip.mp4'});
});

test('a song video opens through the music engine at the loop, while the canvas clip is still being looked up',async()=>{
 let answerMotion;
 const {calls,made}=sources({music_motion:()=>new Promise(resolve=>{answerMotion=resolve;}),music_clip_stream:args=>Promise.resolve(args.id?{url:'http://127.0.0.1/engine'}:null)});
 const pending=made.get(track);
 await settle();
 // Both lookups are under way before the canvas clip's answer is in.
 assert.deepEqual(calls.map(([command])=>command),['music_motion','music_clip_stream']);
 assert.deepEqual(calls[1][1],{id:'AbCdEfGhIjK',height:480,at:canvasLoopStart(210),slot:'canvas',span:CANVAS_LOOP+3});
 answerMotion(null);
 assert.deepEqual(await pending,{canvas:false,url:'http://127.0.0.1/engine',at:canvasLoopStart(210),engine:1});
 assert.equal(calls.some(([command])=>command==='cinema_stream'),false);
});

test('a real canvas clip wins over the video, whose stream is let go',async()=>{
 const {calls,made}=sources({music_motion:'C:/cache/clip.mp4',music_clip_stream:args=>Promise.resolve(args.id?{url:'http://127.0.0.1/engine'}:null)});
 assert.deepEqual(await made.get(track),{canvas:true,url:'asset://C:/cache/clip.mp4'});
 await settle();
 assert.deepEqual(calls.at(-1),['music_clip_stream',{id:null,slot:'canvas'}]);
});

test('the extractor is the reserve: when the engine has no stream, and for a stream that broke',async()=>{
 const down=sources({music_clip_stream:()=>Promise.reject(new Error('unavailable')),cinema_stream:{url:'http://127.0.0.1/reserve'}});
 assert.deepEqual(await down.made.get(track),{canvas:false,url:'http://127.0.0.1/reserve'});
 assert.deepEqual(down.calls.find(([command])=>command==='cinema_stream')[1],{id:'AbCdEfGhIjK',quality:480,silent:true,lane:'canvas'});
 // With the engine down the next song is prepared for the reserve too.
 down.made.prepare({...track,id:'song-2'});
 await settle();
 assert.deepEqual(down.calls.at(-1),['cinema_prepare',{id:'AbCdEfGhIjK',quality:480,silent:true}]);
 const up=sources({music_clip_stream:args=>Promise.resolve(args.id?{url:'http://127.0.0.1/engine'}:null),cinema_stream:{url:'http://127.0.0.1/reserve'}});
 assert.equal((await up.made.get(track)).url,'http://127.0.0.1/engine');
 up.made.forget(up.made.key(track));
 assert.equal((await up.made.get(track)).url,'http://127.0.0.1/reserve');
});

test('the video of the next song is opened ahead beside the current one, unless it has a canvas clip',async()=>{
 const {calls,made}=sources({music_clip_stream:args=>Promise.resolve(args.id?{url:'http://127.0.0.1/engine'}:null)});
 made.prepare({...track,id:'song-2'});made.prepare({...track,id:'song-2'});
 await settle();
 assert.deepEqual(calls.map(([command])=>command),['music_motion','music_clip_stream']);
 assert.deepEqual(calls[1][1],{id:'AbCdEfGhIjK',height:480,at:canvasLoopStart(210),slot:'canvas',span:CANVAS_LOOP+3,ahead:true});
 const clip=sources({music_motion:'C:/cache/next.mp4'});
 clip.made.prepare({...track,id:'song-3'});
 await settle();
 assert.deepEqual(clip.calls.map(([command])=>command),['music_motion']);
 // A service loop for the next song is fetched ahead too, and then nothing else is asked.
 const loop=sources({music_canvas_source:{kind:'apple',path:'C:/cache/apple.mp4'}});
 loop.made.prepare({...track,id:'song-4'});
 await settle();
 assert.equal(loop.service.length,1);assert.deepEqual(loop.calls,[]);
});
