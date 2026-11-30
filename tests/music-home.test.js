import {distinctSongs} from "../src/music-recommendation-engine.js";
import {creditArtistCards} from '../src/music-ui-model.js';
import test from "node:test";
import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
import {runInNewContext} from "node:vm";
import {createRecommendationSession} from "../src/music-recommendation-session.js";
import {canonicalArtistKey} from "../src/music-taste.js";
import {createRecordingView} from "../src/music-recording-view.js";
import {resolveRecordingSource} from "../src/music-recordings.js";
const source=readFileSync(new URL("../src/devil-music.js",import.meta.url),"utf8");
const code=source.slice(source.indexOf("  function resetPublicDiscovery("),source.indexOf("  function recommendationOptions("))+
  source.slice(source.indexOf("  async function personalize("),source.indexOf("  function showLocal("));
const song=(n,title)=>({kind:"song",id:String(n).padStart(11,"0"),title,artists:["Artist"]});
const local=song(1,"Regional release"),personal=song(2,"Related to liked artist"),recent=song(3,"Last played"),liked=song(4,"Liked song");
const base=[{title:"New releases",items:[local]}];

test("opening home asks the home catalog for its shelves without a catalog request of its own, while explicit search remains available",async()=>{
 const calls=[],node={querySelector:()=>null},ctx={creditArtistCards,window:{scrollTo(){}},$:()=>node,
  rememberNavigation(){},searchFilter:'songs',activeMood:'all',browseItem:null,request:0,
  selectView(){},t:s=>s,status(){},skeleton(){},render(){},homeSections:()=>[],personalize(){},
  language:()=> 'ru',audio:{paused:false},invoke:async(command,args)=>{calls.push({command,...args});return {sections:base};},
  homeCache:{sections:base},saved:{showRegional:true},listFilter:'',listSort:'',view:'home',lastQuery:{kind:'home'},
  continuation:null,morePending:false,loading:false,sections:[],loaded:false,moodShelves:{get:()=>null,set(){}},readMoodsAhead(){},
  privateSession:false,refreshes:[],refreshHomeCatalog(force){ctx.refreshes.push(force);}};
 const load=runInNewContext(`(()=>{${source.slice(source.indexOf('  async function load('),source.indexOf('  function renderInterestPool('))};return load;})()`,ctx);
 await load('home');await load('home','','',true);assert.equal(calls.length,0);
 // The catalog shelves have their own cache and request limit (music-home-catalog.js); a manual refresh forces them.
 assert.deepEqual(ctx.refreshes,[false,true]);
 await load('search','Any artist');assert.equal(calls.length,1);
 assert.equal(calls[0].kind,'search');assert.equal(calls[0].value,'Any artist');
 assert.deepEqual(ctx.sections,base);
});
function home(showRegional){
  const ctx={saved:{favorites:[],recent:[recent],showRegional,sourceBindings:[],interestMixes:[],playlists:[],collections:[]},taste:{},queue:[],request:1,personalization:0,playbackContext:[],playbackSourceContext:{kind:"manual"},followedCursor:0,privateSession:false,recommendationReasons:new Map(),current:null,sections:[],audio:{paused:true},prepared:[],tracks:items=>items,intent:{enter:id=>ctx.prepared.push(id)},captureListening(){},tasteSeeds:()=>[liked],radio:async()=>[personal],createRecordingView,recommendationSession:{seeds:(_,seeds)=>seeds,contextItems:()=>[],preferenceItems:()=>[],mergePools:pools=>({items:pools.flatMap(pool=>pool.items),scores:new Map()}),allowed:items=>items},recommendationOptions:()=>({}),rankMusicRecommendations:items=>items.map(item=>({item,reason:{code:"catalog"}})),t:s=>s,render(){}};
  Object.assign(ctx,{personalShelves:()=>[],topArtists:()=>[],catalogShelves:[],homeCatalogShelves:()=>ctx.catalogShelves,discoveryCandidates:[],newReleases:{cached:()=>[],load:async()=>[]},publicDiscovery:{candidates:async()=>[],clear(){}},publicGeneration:0,sourceRevision:0,navigator:{},resolveRecordingSource,language:()=>"en",view:"home",lastQuery:{kind:"home"},recommendationRevision:0,listeningRevision:0,homeListeningRevision:0,homeBuiltAt:0,distinctSongs,homeRefreshRevision:-1,nextHomeCandidates:[],homeSeedRotation:0});
  return {ctx,...runInNewContext(`(()=>{${code};return {personalize,homeSections};})()`,ctx)};
}

test('taste radio starts before a slow followed-artist page completes, without publishing stale results',async()=>{
 const h=home(false),radios=[];let complete;
 h.ctx.saved.collections=[{kind:'artist',id:'UCslow',title:'Artist'}];h.ctx.canonicalArtistKey=canonicalArtistKey;
 h.ctx.invoke=()=>new Promise(resolve=>complete=resolve);h.ctx.radio=async seed=>{radios.push(seed.id);return [personal];};
 const pending=h.personalize(1,[]);assert.deepEqual(radios,[liked.id]);
 h.ctx.request=2;complete({sections:[]});await pending;assert.equal(h.ctx.sections.length,0);
});
test('an artist can still supply initial radio seeds when the profile has none',async()=>{
 const h=home(false),radios=[];h.ctx.tasteSeeds=()=>[];
 h.ctx.saved.collections=[{kind:'artist',id:'UCstarter',title:'Artist'}];h.ctx.canonicalArtistKey=canonicalArtistKey;
 h.ctx.invoke=async()=>({sections:[{items:[liked]}]});h.ctx.radio=async seed=>{radios.push(seed.id);return [personal];};
 await h.personalize(1,[]);assert.deepEqual(radios,[liked.id]);assert.ok(h.ctx.sections[0].items.some(item=>item.id===personal.id));
});
test("catalog shelves are shown last and never become recommendations",async()=>{
  const h=home(false),chart=song(7,"Chart song");
  h.ctx.catalogShelves=[{title:"Trending now",items:[chart],catalog:true}];
  await h.personalize(1,[]);
  assert.deepEqual(Array.from(h.ctx.sections,section=>section.title),["For you","Recently played","Trending now"]);
  assert.deepEqual(Array.from(h.ctx.sections[0].items,item=>item.id),[personal.id]);
  assert.deepEqual(Array.from(h.ctx.discoveryCandidates,item=>item.id),[personal.id],"the discovery pool holds ranked picks only");
  assert.deepEqual(h.ctx.prepared,[personal.id]);
  // Without any taste the catalog shelves still show, and still nothing is recommended from them.
  h.ctx.tasteSeeds=()=>[];h.ctx.saved.recent=[];await h.personalize(1,[]);
  assert.deepEqual(Array.from(h.ctx.sections,section=>section.title),["Trending now"]);
  assert.equal(h.ctx.discoveryCandidates.length,0);
});
test("legacy regional preferences cannot reintroduce regional catalog sections",async()=>{
  const h=home(true);await h.personalize(1,base);
  assert.equal(h.ctx.sections[0].title,"For you");assert.equal(h.ctx.sections[0].items.length,1);assert.equal(h.ctx.sections[0].items[0].id,personal.id);assert.equal(h.ctx.sections.length,2);assert.ok(!h.ctx.sections.flatMap(s=>s.items).some(item=>item.id===local.id));
  assert.deepEqual(h.ctx.prepared,[personal.id]);
});
test("hiding regional releases retains recent listening and personal discovery",async()=>{
  const h=home(false);await h.personalize(1,base);
  assert.equal(h.ctx.sections.length,2);assert.equal(h.ctx.sections[1].items[0].id,recent.id);assert.ok(!h.ctx.sections.flatMap(section=>section.items).some(item=>item.id===local.id));
  h.ctx.tasteSeeds=()=>[];await h.personalize(1,base);assert.equal(h.ctx.sections.length,1);assert.equal(h.ctx.sections[0].title,"Recently played");
});

test("home represents the chosen music context within three stations and rotates other followed artists",async()=>{
  const song=(n,artist)=>({kind:"song",id:String(n).padStart(11,"0"),title:`Song ${n}`,artists:[artist]});
  const h=home(false),queries=[],radios=[],context=[song(1,"Jazz A"),song(2,"Jazz B"),song(3,"Jazz C")];
  h.ctx.recommendationSession=createRecommendationSession();h.ctx.recommendationSession.setContext(context);
  h.ctx.saved.collections=["Jazz A","Other 1","Other 2","Other 3"].map((title,index)=>({kind:"artist",id:`UC${index}`,title}));
  h.ctx.canonicalArtistKey=canonicalArtistKey;h.ctx.language=()=>"en";h.ctx.tasteSeeds=()=>[song(9,"Phonk")];
  h.ctx.invoke=async(_,args)=>{queries.push(args.value);return {sections:[{items:[]}]};};
  h.ctx.radio=async seed=>{radios.push(seed.id);return [song(20+Number(seed.id),seed.artists[0])];};
  for(let i=0;i<4;i++){const before=radios.length;await h.personalize(1,[]);assert.equal(radios.length-before,3);}
  for(let i=0;i<radios.length;i+=3){const seeds=radios.slice(i,i+3);assert.ok(context.some(item=>item.id===seeds[0]));assert.ok(seeds.includes(song(9,"Phonk").id));}
  assert.equal(queries.length,8);
  assert.deepEqual(new Set(queries),new Set(["UC0","UC1","UC2","UC3"]));
});

test("home retrieval follows a newly qualified current interest while retaining the original source context",async()=>{
  const h=home(false),initial={...song(10,"Initial"),artists:["Original artist"]},live={...song(11,"New"),artists:["Current artist"]},radios=[];
  h.ctx.recommendationSession=createRecommendationSession();h.ctx.recommendationSession.setContext([initial]);
  h.ctx.recommendationSession.recordListen(live,{seconds:40,duration:180,session:1});
  h.ctx.canonicalArtistKey=canonicalArtistKey;h.ctx.radio=async seed=>{radios.push(seed.id);return [personal];};
  await h.personalize(1,[]);
  assert.equal(radios[0],live.id);assert.ok(radios.length<=3);
  assert.deepEqual(h.ctx.recommendationSession.contextItems(),[initial]);
  assert.equal(h.ctx.saved.favorites.length,0);assert.deepEqual(h.ctx.queue,[]);
});
