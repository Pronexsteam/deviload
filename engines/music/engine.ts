import { Innertube, UniversalCache, Constants, YTNodes } from 'youtubei.js';
import { SabrStream } from 'googlevideo/sabr-stream';
import { buildSabrFormat, EnabledTrackTypes } from 'googlevideo/utils';
type SabrFormat = ReturnType<typeof buildSabrFormat>;
import { safe } from './runtime.ts';
import { restricted, playbackError } from './errors.ts';
import { fileURLToPath } from 'node:url';
import { AudioCache, TRACK_LIMIT, byteRange, readBytes, writeBytes, same, validId, validLoudness } from './storage.ts';
import { pendingOpening } from './opening.ts';
import { idleRelease } from './idle.ts';
import { stallClock } from './stall.ts';
import { Ranges } from './ranges.ts';
import { continueFromReserve, mayRetryContinuation, continueDelay, type Transfer } from './reserve.ts';
import { segmentIndex, sessionStart, SegmentPlacer, type SegmentIndex } from './segments.ts';
import { clipFormat, clipHeights, clipHead, clipOffset, clipSlot, clipReach, linkSpeed, CLIP_OPENING } from './clip.ts';
import { BLOCK, FilmFile, FilmStore, filmLevel, filmLevels, filmOffset, filmPicture, filmSound, filmVoices } from './film.ts';

const SEEK_AHEAD = 524288, SEEK_SPACING = 300, SEEK_LIMIT = 24;
// A SABR session that delivers nothing for this long hands the song to the reserve.
const SABR_IDLE_MS = 8000;
// After SABR delivers nothing for a few songs in a row, songs go straight to the reserve for a while, so each
// one asks YouTube once instead of twice; then SABR is tried again.
const SABR_MISSES = 2, SABR_REST_MS = 10 * 60000;
let sabrMisses = 0, sabrRestUntil = 0;
// A music video is fetched about a minute ahead of what is watched, not to the end; the last few stay for a reopen.
const CLIP_AHEAD_S = 75, CLIP_RESUME_S = 40, CLIPS_KEPT = 4;
// A video's player answer serves every stream of it opened soon after: another quality, Canvas, the mini player.
const CLIP_INFO_MS = 10 * 60000, CLIP_INFOS = 6;
const emit = (message: unknown) => console.log(JSON.stringify(message));
const cache = new AudioCache('./audio');
await cache.open();
let stopped = false, serial = 0, selection = 0, selected = '', limitedUntil = 0;
let prepared = '', readerSerial = 0;
let foregroundGeneration = 0;
const sessions = new Map<string, Track>();
// Songs YouTube refused or limited in this run. Automatic recovery never retries them; a person's own
// choice of the song does.
const refused = new Map<string, 'restricted' | 'limited'>();
// A song's music video plays muted beside the audio. Each place that shows one (the music video, the mini player,
// Canvas) has its own stream, so they never stop one another; videos put aside wait in keptClips.
const clips = new Map<string, Track>();
const keptClips: Track[] = [];
// The video opened ahead for the song after this one, and the opening still under way, one per place at most.
const aheadClips = new Map<string, Track>(), aheadOpening = new Map<string, Track>();
const speed = linkSpeed();
// A player request for a video belongs to the one opening of it under way; with two at once neither may stop it.
function clipSignal(id: string) {
  const holders = [...clips.values(), ...aheadOpening.values()].filter(track => track.id === id && !track.size);
  return holders.length === 1 ? holders[0].control.signal : undefined;
}
const pending = new Map<number,{resolve:(data:any)=>void;reject:(error:Error)=>void;timer:ReturnType<typeof setTimeout>}>();
const inflight = new Map<string,Promise<Track>>();
const resolving = new Map<string,AbortController>();
const openingDeadlines = new Map<string,AbortSignal>();
const tokens = new Map<number,{resolve:(token:string)=>void;reject:(error:Error)=>void;timer:ReturnType<typeof setTimeout>}>();
const aborted = (error: unknown) => /abort|cancel/i.test(safe(error));
async function network(input: RequestInfo | URL, init?: RequestInit) {
  if (Date.now() < limitedUntil) throw Error('429 Playback temporarily limited');
  const url = new URL(input instanceof Request ? input.url : String(input));
  let selectionSignal: AbortSignal | undefined;
  if(url.pathname.endsWith('/player')){
    try{const payload=JSON.parse(typeof init?.body==='string'?init.body:input instanceof Request?await input.clone().text():'{}');selectionSignal=openingDeadlines.get(payload.videoId)||sessions.get(payload.videoId)?.control.signal||clipSignal(payload.videoId);}catch{}
  }
  const response = await fetch(input, { ...init, signal: AbortSignal.any([...(init?.signal?[init.signal]:[]),...(selectionSignal?[selectionSignal]:[]),AbortSignal.timeout(url.hostname.endsWith('.googlevideo.com')?60000:12000)]) });
  if (response.status === 429) { limitedUntil=Date.now()+Math.max(60,Math.min(86400,Number(response.headers.get('retry-after'))||60))*1000; await response.body?.cancel(); throw Error('429 Playback temporarily limited'); }
  return response;
}
// The initial direct fragment needs no remote player or session bootstrap.
// Prepare the richer SABR session concurrently, never on the first-audio path.
const client = await Innertube.create({fetch:network,lang:'en',location:'US',generate_session_locally:true,retrieve_player:false,retrieve_innertube_config:false});
let fullClient:Promise<Innertube>|undefined;
function fullSession(){
  if(!fullClient){const attempt=Innertube.create({cache:new UniversalCache(true,'./session'),fetch:network,lang:'en',location:'US',enable_session_cache:true});fullClient=attempt;attempt.catch(()=>{if(fullClient===attempt)fullClient=undefined;});}
  return fullClient;
}
// A music video opens through the visionOS client, whose streams need no token: any part of the file is one
// plain range request away. YouTube answers that client only for a session it issued itself, so this one asks
// for a real visitor (kept on disk between runs) but never for the player script.
let clipClient:Promise<Innertube>|undefined,clipRenewedAt=0;
const clipCache=new UniversalCache(true,'./session');
function clipSession(){
  if(!clipClient){const attempt=Innertube.create({cache:clipCache,fetch:network,lang:'en',location:'US',enable_session_cache:true,retrieve_player:false});clipClient=attempt;attempt.catch(()=>{if(clipClient===attempt)clipClient=undefined;});}
  return clipClient;
}
// A kept visitor can go stale, and YouTube then asks that client to sign in. The next video asks for a fresh
// visitor, at most once in ten minutes; this one falls back to the IOS client meanwhile.
function renewClipSession(){
  if(Date.now()-clipRenewedAt<10*60000)return;
  clipRenewedAt=Date.now();clipClient=undefined;void clipCache.remove('innertube_session_data').catch(()=>{});
}
let po: Worker | undefined, poAt = 0, poPromise: Promise<void> | undefined;
const guestIdle=idleRelease(()=>{if(tokens.size){guestIdle.arm();return;}po?.terminate();po=undefined;poPromise=undefined;poAt=0;});
function guest() {
  guestIdle.hold();
  if (poPromise && Date.now()-poAt<20*60000) {guestIdle.arm();return poPromise;}
  po?.terminate(); for(const p of tokens.values()){clearTimeout(p.timer);p.reject(Error('Guest session refreshed'));}tokens.clear();
  poAt=Date.now();
  po = new Worker(new URL('./po-worker.ts',import.meta.url),{type:'module',deno:{permissions:{read:[fileURLToPath(new URL('.',import.meta.url))],write:false,env:true,net:['www.youtube.com','www.google.com','jnn-pa.googleapis.com'],run:false,ffi:false}}} as any);
  poPromise=new Promise<void>((resolve,reject)=>{
    const timer=setTimeout(()=>reject(Error('Guest session timeout')),15000);
    po!.onmessage=e=>{if(e.data.ready){clearTimeout(timer);resolve();return;}const p=tokens.get(e.data.key);if(p){tokens.delete(e.data.key);clearTimeout(p.timer);e.data.error?p.reject(Error('Guest token unavailable')):p.resolve(e.data.token);}};
    po!.onerror=e=>{e.preventDefault();clearTimeout(timer);reject(Error('Guest session failed'));};
  });const attempt=poPromise;attempt.then(()=>guestIdle.arm(),()=>{if(poPromise===attempt){po?.terminate();po=undefined;poPromise=undefined;}});return attempt;
}
// Tokens travel as websafe base64; SABR asks for the raw bytes.
const websafeBytes=(text:string)=>Uint8Array.from(atob(text.replace(/-/g,'+').replace(/_/g,'/')+'==='.slice((text.length+3)%4)),c=>c.charCodeAt(0));
async function mint(id:string) {try{await guest();guestIdle.hold();return await new Promise<string>((resolve,reject)=>{const key=++serial,timer=setTimeout(()=>{tokens.delete(key);reject(Error('Guest token timeout'));},5000);tokens.set(key,{resolve,reject,timer});po!.postMessage({key,id});});}finally{guestIdle.arm();}}
function refuse(id:string,error:unknown){
  const reason=/429|rate limit/i.test(safe(error))?'limited':'restricted';refused.set(id,reason);
  emit({event:'source_protection',id,reason});
}
function fallback(id:string) {return new Promise<any>((resolve,reject)=>{const key=++serial,timer=setTimeout(()=>{pending.delete(key);reject(Error('Reserve timeout'));},35000);pending.set(key,{resolve,reject,timer});emit({event:'fallback',key,id});});}
function protectedFiles() {return new Set([...sessions.values()].filter(t=>t.id===selected||t.id===prepared||t.readers>0).map(t=>t.file));}
class Track {
  token=crypto.randomUUID();file=crypto.randomUUID()+'.audio';prefix=new Uint8Array();ranges=new Ranges();complete=false;error='';readers=0;
  control=new AbortController();started=false;at=Date.now();epoch=cache.epoch;
  failures=0;retryable=false;reserveOnly=false;reserve:Transfer|undefined;selectedAt=Date.now();startTimer:ReturnType<typeof setTimeout>|undefined;
  readAt=0;parked=false;choice={height:0,wanted:0,heights:[] as number[]};loudness:number|undefined;
  index:SegmentIndex|undefined;want:number|undefined;claim=0;sessionAt=0;starts=0;session:{from:number;control:AbortController}|undefined;
  // A video only: its direct address, the piece being fetched from it, and how far ahead of the viewer it goes.
  // idle: opened ahead of need, so only its opening is fetched until someone watches.
  direct:{url:URL;cpn:string}|undefined;directOff=false;directMisses=0;piece:{from:number;to:number;control:AbortController}|undefined;
  idle=false;aheadS=CLIP_AHEAD_S;resumeS=CLIP_RESUME_S;born=performance.now();opened=false;client='';
  // Until this time a reader behind the place the video was pointed at cannot pull the download back there: a
  // player reads a little from the start of the file before it jumps to its position.
  aimedUntil=0;
  constructor(readonly id:string,readonly size:number,readonly itag=140,readonly video=false){}
  async read(offset:number,length:number,reader=0,gone=()=>false,seek=false) {
    if(this.video){this.readAt=offset;this.idle=false;}
    if(offset<this.prefix.length)return this.prefix.slice(offset,Math.min(this.prefix.length,offset+length));
    const end=Math.min(this.size,offset+length),stalled=stallClock(65000);
    while(!this.ranges.covers(offset,end)){
      // A video hands on what it has: the first frame needs the beginning of a stretch, not all of it.
      if(this.video){const have=this.ranges.gap(offset,this.size)??this.size;if(have>offset)return readBytes(cache.path(this.file),offset,Math.min(have,end)-offset);}
      if(!this.started)this.continueLater(seek);
      if(this.error&&!this.revive())throw Error(this.error);if(this.control.signal.aborted||gone())throw Error('Cancelled');
      this.request(offset,reader);
      if(stalled(this.ranges.total))throw Error('Audio continuation timed out');await new Promise(r=>setTimeout(r,20));
    }
    return readBytes(cache.path(this.file),offset,end-offset);
  }
  request(offset:number,reader:number){
    // Only the newest listener may move the download, and never in a tight loop.
    const reserve=this.reserve;
    if(reserve){
      // A seek outside the reserve transfer moves it there instead of waiting for it to arrive in order.
      // The listener waits for the first byte still missing at or after its position, not the position itself.
      const missing=this.ranges.gap(offset,this.size);
      if(missing===undefined||missing>=offset+65536||reader<this.claim||Date.now()-this.sessionAt<SEEK_SPACING)return;
      if(missing>=reserve.from&&missing<=reserve.at()+SEEK_AHEAD)return;
      this.claim=reader;this.want=missing;this.sessionAt=Date.now();reserve.jump();return;
    }
    if(this.direct&&!this.directOff){
      // The direct download follows the newest viewer: a piece already on its way there is left to finish,
      // anything else gives way at once.
      const missing=this.ranges.gap(offset,this.size),piece=this.piece;
      if(missing===undefined||reader<this.claim)return;
      if(this.want!==undefined&&missing<this.want&&Date.now()<this.aimedUntil)return;
      if(piece&&(missing>=piece.from&&missing<piece.to+SEEK_AHEAD||Date.now()-this.sessionAt<SEEK_SPACING))return;
      this.claim=reader;this.want=missing;piece?.control.abort();return;
    }
    const session=this.session;
    // A video waiting between sessions is told where its viewer went, so the next session starts there.
    if(this.video&&!session&&this.index&&reader>=this.claim){this.claim=reader;this.want=offset;return;}
    if(!session||session.control.signal.aborted||!this.index||reader<this.claim||this.starts>=SEEK_LIMIT)return;
    const head=this.ranges.gap(session.from,this.size)??this.size;
    if(offset>=session.from&&offset<=head+SEEK_AHEAD||Date.now()-this.sessionAt<SEEK_SPACING)return;
    this.claim=reader;this.want=offset;session.control.abort();
  }
  next(){
    if(this.want!==undefined){const at=this.ranges.gap(this.want,this.size);if(at!==undefined)return at;this.want=undefined;}
    return this.ranges.gap(0,this.size);
  }
  cancel(){clearTimeout(this.startTimer);this.startTimer=undefined;if(!this.complete){this.control.abort();this.error='Cancelled';if(!this.readers)this.prefix=new Uint8Array();} }
  async place(file:Deno.FsFile,offset:number,bytes:Uint8Array){
    const end=offset+bytes.length;if(end>this.size)throw Error('Audio size mismatch');
    for(const [start,stop]of this.ranges.overlaps(offset,end))
      if(!same(bytes.subarray(start-offset,stop-offset),await readBytes(cache.path(this.file),start,stop-start)))throw Error('Audio streams differ');
    if(this.ranges.covers(offset,end))return false;
    await file.seek(offset,Deno.SeekMode.Start);await writeBytes(file,bytes);this.ranges.add(offset,end);return true;
  }
  // A passing failure is retried from the reserve when the player next asks for the missing audio.
  revive(){
    if(!this.error||!this.retryable||this.control.signal.aborted)return false;
    this.retryable=false;this.error='';this.started=false;this.start();return true;
  }
  // Video follows the viewer at once; audio waits until the song is being listened to (see continueDelay).
  continueLater(seek=false){
    if(this.started||this.complete)return;
    const delay=this.video?0:continueDelay(this.selectedAt,Date.now(),seek);
    if(!delay){this.start();return;}
    this.startTimer??=setTimeout(()=>{this.startTimer=undefined;this.start();},delay);
  }
  start(){
    clearTimeout(this.startTimer);this.startTimer=undefined;
    if(this.started||this.complete)return;this.started=true;
    void this.download().catch(error=>{const limited=restricted(error);if(limited&&!this.video)refuse(this.id,error);this.failures++;this.retryable=!limited&&mayRetryContinuation(safe(error),this.failures,this.video);this.error=limited?'Playback unavailable or temporarily limited':'Audio continuation failed';emit({event:'diagnostic',stage:'continuation',id:this.id,error:safe(error)});}).finally(()=>{if(!this.complete&&this.control.signal.aborted)void this.remove();});
  }
  async download(){
    const file=await Deno.open(cache.path(this.file),{read:true,write:true,create:true});
    try{
      if(this.prefix.length)await this.place(file,0,this.prefix);
      this.index=segmentIndex(this.prefix);if(this.index?.end!==this.size)this.index=undefined;
      // After one failed SABR attempt a retry goes straight to the reserve.
      try{
        if(this.reserveOnly||(!this.video&&Date.now()<sabrRestUntil))throw Error('Continuing from the reserve');
        // A video comes by direct requests while its address allows them; a full session takes over only when
        // YouTube refuses one (it does for the addresses of clients that need a token).
        // Audio from visionOS comes the same way, so it never waits on a session that may stall.
        if(this.direct&&!this.directOff)await this.fill(file);
        if(!this.ranges.covers(0,this.size))await this.stream(file);
      }catch(error){
        // The reserve is another route with its own checks, so a SABR refusal or mismatch still tries it.
        // A rate limit does not: asking YouTube again only prolongs it.
        if(this.video||this.control.signal.aborted||aborted(error)||/429|rate limit/i.test(safe(error)))throw error;
        this.reserveOnly=true;
        const source=await fallback(this.id);if(this.control.signal.aborted)throw Error('Cancelled');
        const url=new URL(source.url);if(url.hostname!=='127.0.0.1'||url.protocol!=='http:'||url.username||url.password)throw Error('Invalid reserve source');
        // Continue after the audio already here; a slow reserve may take its time while it keeps delivering.
        await continueFromReserve({size:this.size,next:()=>this.next(),signal:this.control.signal,onTransfer:transfer=>this.reserve=transfer,
          open:(from,signal)=>fetch(url,{headers:{range:`bytes=${from}-`},signal}),place:(offset,bytes)=>this.place(file,offset,bytes)});
      }
      if(!this.ranges.covers(0,this.size))throw Error('Incomplete audio stream');await file.sync();
    }finally{file.close();}
    this.complete=true;this.prefix=new Uint8Array();
    if(this.video)return;
    await cache.commit({id:this.id,file:this.file,size:this.size,at:Date.now(),...(validLoudness(this.loudness)?{loudness:this.loudness}:{})},this.epoch);
  }
  // The video by plain range requests: first where the viewer is, then on from there, a piece at a time.
  async fill(file:Deno.FsFile){
    const {url,cpn}=this.direct!;
    for(let from=this.next();from!==undefined;from=this.next()){
      if(this.control.signal.aborted)throw Error('Cancelled');
      // A video is fetched just ahead of its viewer; a song is fetched whole, as the session would.
      if(this.video){await this.pace(from,this.aheadS);from=this.next();if(from===undefined)break;}
      if(this.control.signal.aborted)throw Error('Cancelled');
      const control=new AbortController(),piece={from,to:this.ranges.reach(from,Math.min(this.size,from+CLIP_OPENING)),control};
      this.piece=piece;this.sessionAt=Date.now();
      try{
        await videoBytes(url,cpn,piece.from,piece.to,AbortSignal.any([this.control.signal,control.signal]),async(at,bytes)=>{
          await this.place(file,at,bytes);
          if(!this.opened){this.opened=true;clipStep(this,'opening','direct');}
        });
        this.directMisses=0;
      }catch(error){
        if(this.control.signal.aborted)throw Error('Cancelled');
        // A piece given up for a viewer who moved is not a failure; a refusal ends direct requests for this video,
        // and a broken connection is tried once more first.
        if(!control.signal.aborted){
          if(/429|rate limit/i.test(safe(error)))throw error;
          if(/Video HTTP|differ|too large/.test(safe(error))||++this.directMisses>1){this.directOff=true;clipStep(this,'direct_failed');return;}
        }
      }finally{if(this.piece===piece)this.piece=undefined;}
    }
  }
  async stream(file:Deno.FsFile){
    // Only uncached foreground audio needs the heavier guest session.
    void guest();
    const client=await fullSession();
    // The player request a web player makes: with the player's signature time and its playback context, and on a
    // reload the context the server handed back. SABR trusts such a session sooner than a bare info request.
    const load=async(reload?:unknown)=>{
      const extra:any={playbackContext:{contentPlaybackContext:{vis:0,splay:false,signatureTimestamp:client.session.player?.signature_timestamp}},contentCheckOk:true,racyCheckOk:true,client:'WEB'};
      if(reload)extra.playbackContext.reloadPlaybackContext=reload;
      const info:any=await new YTNodes.NavigationEndpoint({watchEndpoint:{videoId:this.id}}).call(client.actions,{...extra,parse:true});
      if(info.playability_status?.status!=='OK')throw Error(info.playability_status?.status||'Unplayable');
      const config=info.player_config?.media_common_config.media_ustreamer_request_config?.video_playback_ustreamer_config;
      const url=await client.session.player!.decipher(info.streaming_data!.server_abr_streaming_url);
      if(!config||!url)throw Error('Unsupported audio stream');
      return {info,url,config};
    };
    let source=await load();
    const format=source.info.streaming_data?.adaptive_formats.find((f:any)=>f.itag===this.itag&&!f.is_drc);
    if(!format||Number(format.content_length)!==this.size)throw Error('Audio streams differ');
    if(this.control.signal.aborted)throw Error('Cancelled');
    const formats=source.info.streaming_data!.adaptive_formats.map(buildSabrFormat);
    const clientInfo={clientName:Number(Constants.CLIENT_NAME_IDS[client.session.context.client.clientName as keyof typeof Constants.CLIENT_NAME_IDS]),clientVersion:client.session.context.client.clientVersion};
    for(let from=this.next();from!==undefined;from=this.next()){
      if(this.control.signal.aborted)throw Error('Cancelled');
      if(this.video){await this.pace(from,this.resumeS);from=this.next();if(from===undefined)break;}
      const start=sessionStart(this.index,from);
      const exact=(list:SabrFormat[])=>list.find(f=>f.itag===this.itag&&!f.isDrc&&Number(f.contentLength)===this.size);
      const control=new AbortController(),signal=AbortSignal.any([this.control.signal,control.signal]);
      const heartbeat=source.info.heartbeat_params;
      const sabr=new SabrStream({videoId:this.id,fetchFunction:(input,init)=>network(input,{...init,signal:AbortSignal.any([signal,...(init?.signal?[init.signal]:[])])}),
        serverAbrStreamingUrl:source.url,videoPlaybackUstreamerConfig:source.config,clientInfo,formats,poToken:await mint(this.id),
        ...(heartbeat?{heartbeatParams:{heartbeatToken:heartbeat.heartbeat_token,heartbeatServerData:heartbeat.heartbeat_server_data,intervalMilliseconds:heartbeat.interval_milliseconds}}:{}),
        // The server may ask for a fresh token, a fresh player response or a heartbeat mid-song; all are answered.
        callbacks:{onMintPoToken:async()=>websafeBytes(await mint(this.id)),
          onReloadPlayerResponse:async context=>{source=await load(context);return {serverAbrStreamingUrl:source.url,videoPlaybackUstreamerConfig:source.config};},
          onCheckHeartbeat:async body=>{const answer:any=await client.actions.execute('/player/heartbeat',{...body,parse:true});return {status:answer.playability_status?.status,pollDelayMs:answer.poll_delay_ms};}}});
      const session={from:start.begin,control};this.session=session;this.sessionAt=Date.now();this.starts++;
      const placer=new SegmentPlacer(this.index),media=this.index?.starts[0]??0;
      let fresh=false,added=false,stalled=false,timer:ReturnType<typeof setTimeout>|undefined;
      // A session that stops delivering hands the song to the reserve instead of holding it.
      const quiet=()=>{clearTimeout(timer);timer=setTimeout(()=>{stalled=true;control.abort();},SABR_IDLE_MS);};
      const stop=()=>void sabr.abort().catch(()=>{});signal.addEventListener('abort',stop,{once:true});
      try{
        quiet();
        const streams=sabr.start({...(this.video?{enabledTrackTypes:EnabledTrackTypes.VIDEO_ONLY,videoFormat:this.itag,audioFormat:140}:{enabledTrackTypes:EnabledTrackTypes.AUDIO_ONLY,audioFormat:exact}),
          isPostLiveDvr:false,maxRetries:2,stallDetectionMs:SABR_IDLE_MS,...(start.startTimeMs?{startTimeMs:start.startTimeMs}:{})});
        const reader=(this.video?streams.videoStream:streams.audioStream).getReader();
        try{
          reading:while(true){
            const {value,done}=await reader.read();if(done)break;
            const bytes=new Uint8Array(value.buffer,value.byteOffset,value.byteLength);
            for(const [offset,part]of placer.push(bytes)){
              // Only new audio counts as progress: while its token check is pending the server repeats the
              // opening, which must not keep a session that never gets further alive.
              if(await this.place(file,offset,part)){fresh=added=true;quiet();if(this.video&&!this.opened){this.opened=true;clipStep(this,'opening','sabr');}if(this.video&&(offset-this.readAt>this.byteRate()*this.aheadS||(this.idle&&offset-this.readAt>=CLIP_OPENING))){control.abort();break reading;}}
              // Stop once this session reaches audio another session already wrote.
              else if(fresh&&this.index&&offset>=media){control.abort();break reading;}
            }
          }
        }catch(error){if(!signal.aborted)throw error;}finally{await reader.cancel().catch(()=>{});}
      }finally{clearTimeout(timer);signal.removeEventListener('abort',stop);void sabr.abort().catch(()=>{});if(this.session===session)this.session=undefined;}
      if(this.control.signal.aborted)throw Error('Cancelled');
      if(!this.video){if(added){sabrMisses=0;}else if(stalled&&++sabrMisses>=SABR_MISSES){sabrMisses=0;sabrRestUntil=Date.now()+SABR_REST_MS;}}
      if(stalled)throw Error('Audio stream stalled');
      if(!added&&!control.signal.aborted)throw Error('Incomplete audio stream');
    }
  }
  byteRate(){const seconds=(this.index?.times.at(-1)||0)/1000;return seconds>0?this.size/seconds:Infinity;}
  // A video waits while it is far enough ahead of the viewer, while it is put aside, or, opened ahead of need,
  // once its opening is here. What lies behind the viewer is not fetched either: a video opened in the middle of
  // the song never goes back for its beginning unless someone seeks there.
  async pace(from:number,seconds:number){
    while(!this.control.signal.aborted&&(this.parked||(this.idle&&from-this.readAt>=CLIP_OPENING)||from-this.readAt>this.byteRate()*seconds||from+CLIP_OPENING<this.readAt)){
      await new Promise(resolve=>setTimeout(resolve,this.parked?200:50));from=this.next()??from;
    }
  }
  async remove(){if(this.video||!cache.entries.some(e=>e.file===this.file))await Deno.remove(cache.path(this.file)).catch(()=>{});}
}
// The first megabyte comes from a direct URL, so playback starts before a SABR session exists.
async function openingBytes(url:URL,cpn:string,size:number,signal:AbortSignal){
  url.searchParams.set('cpn',cpn);url.searchParams.set('range',`0-${Math.min(size,1048576)-1}`);
  const response=await network(url,{signal});
  if(!response.ok){await response.body?.cancel();throw Error('Audio HTTP '+response.status);}
  const pieces:Uint8Array[]=[];let received=0;
  const reader=response.body!.getReader();
  try{while(true){const {value,done}=await reader.read();if(done)break;received+=value.length;if(received>Math.min(size,1048576))throw Error('Opening audio too large');pieces.push(value);}}finally{await reader.cancel().catch(()=>{});}
  const prefix=new Uint8Array(received);let position=0;for(const bytes of pieces){prefix.set(bytes,position);position+=bytes.length;}
  if(prefix.length!==Math.min(size,1048576))throw Error('Incomplete opening audio');
  return prefix;
}
// A stretch of a video file by a plain range request; each part is handed on as it arrives.
async function videoBytes(source:URL,cpn:string,from:number,to:number,signal:AbortSignal,take:(at:number,bytes:Uint8Array)=>unknown){
  const url=new URL(source);url.searchParams.set('cpn',cpn);url.searchParams.set('range',`${from}-${to-1}`);
  // A connection that delivers nothing for a while is given up, so the next attempt or route can start.
  const quiet=new AbortController();let timer:ReturnType<typeof setTimeout>|undefined;
  const alive=()=>{clearTimeout(timer);timer=setTimeout(()=>quiet.abort(),SABR_IDLE_MS);};
  let at=from,began=0;
  try{
    alive();
    const response=await network(url,{signal:AbortSignal.any([signal,quiet.signal])});
    if(!response.ok){await response.body?.cancel();throw Error('Video HTTP '+response.status);}
    began=performance.now();
    const reader=response.body!.getReader();
    try{while(true){const {value,done}=await reader.read();if(done)break;alive();if(at+value.length>to)throw Error('Video range too large');await take(at,value);at+=value.length;}}finally{await reader.cancel().catch(()=>{});}
  }catch(error){if(quiet.signal.aborted&&!signal.aborted)throw Error('Video connection stalled');throw error;}finally{clearTimeout(timer);}
  if(at!==to)throw Error('Incomplete video range');
  speed.note(to-from,performance.now()-began);
}
// How long each step of opening a video took, for the host's log. Step names and times only: no video is named.
function clipStep(track:Track,step:string,route=''){emit({event:'diagnostic',stage:'clip',step,...(route?{route}:{}),client:track.client,ms:Math.round(performance.now()-track.born)});}
type ClipInfo={at:number;client:string;cpn:string;formats:any[];player:any;ms:{session:number;player:number}};
const clipInfos=new Map<string,ClipInfo>();
// The video's formats and addresses: from the visionOS client, or from the IOS client when that one is refused
// (its addresses serve only the beginning of the file directly; the rest then comes through a full session).
async function clipInfo(id:string,holder:Track):Promise<ClipInfo>{
  const known=clipInfos.get(id);
  if(known&&Date.now()-known.at<CLIP_INFO_MS)return {...known,ms:{session:0,player:0}};
  clipInfos.delete(id);
  const began=performance.now();let found:ClipInfo|undefined,opened=began;
  const usable=(info:any)=>info.playability_status?.status==='OK'&&clipHeights(info.streaming_data?.adaptive_formats||[]).length>0;
  try{
    const session=await clipSession();opened=performance.now();
    if(holder.control.signal.aborted)throw Error('Cancelled');
    const info=await session.getBasicInfo(id,{client:'VISIONOS'});
    if(usable(info))found={at:Date.now(),client:'VISIONOS',cpn:info.cpn,formats:info.streaming_data!.adaptive_formats,player:session.session.player,ms:{session:Math.round(opened-began),player:Math.round(performance.now()-opened)}};
    else if(info.playability_status?.status==='LOGIN_REQUIRED'&&/bot/i.test(String(info.playability_status?.reason||'')))renewClipSession();
  }catch(error){if(holder.control.signal.aborted||/429|rate limit/i.test(safe(error)))throw error;}
  if(!found){
    const from=performance.now(),info=await client.getBasicInfo(id,{client:'IOS'});
    if(info.playability_status?.status!=='OK')throw Error(info.playability_status?.status||'Unplayable');
    found={at:Date.now(),client:'IOS',cpn:info.cpn,formats:info.streaming_data?.adaptive_formats||[],player:client.session.player,ms:{session:Math.round(opened-began),player:Math.round(performance.now()-from)}};
  }
  clipInfos.set(id,found);
  while(clipInfos.size>CLIP_INFOS)clipInfos.delete(clipInfos.keys().next().value!);
  return found;
}
// Cinema. A film's player answer is kept for as long as its addresses live, and asked again when one is refused.
type FilmInfo={at:number;id:string;info:any;cpn:string;player:any;formats:any[];seconds:number};
const filmInfos=new Map<string,FilmInfo>(),filmAsking=new Map<string,Promise<FilmInfo>>();
const FILM_INFO_MS=4*3600000;
const filmFolder=`./film/${crypto.randomUUID()}`;let filmStore:FilmStore|undefined;
// What an earlier run left behind goes. Another player open right now may lose blocks of a film long paused; it
// fetches them again.
async function sweepFilms(){try{for await(const old of Deno.readDir('./film')){const path='./film/'+old.name;if(path===filmFolder)continue;const seen=(await Deno.stat(path)).mtime?.getTime()??0;if(Date.now()-seen>10*60000)await Deno.remove(path,{recursive:true}).catch(()=>{});}}catch{}}
void sweepFilms();
async function filmRoom(){
  if(filmStore)return filmStore;
  await Deno.mkdir(filmFolder,{recursive:true});return filmStore=new FilmStore(filmFolder);
}
class FilmRefused extends Error{constructor(readonly status:string,readonly reason:string){super(status);}}
function filmInfo(id:string,fresh=false):Promise<FilmInfo>{
  const known=filmInfos.get(id);if(known&&!fresh&&Date.now()-known.at<FILM_INFO_MS)return Promise.resolve(known);
  const asking=filmAsking.get(id);if(asking)return asking;
  const job=(async()=>{
    let refused:FilmRefused|undefined;
    for(let turn=0;turn<2;turn++){
      const session=await clipSession(),info:any=await session.getBasicInfo(id,{client:'VISIONOS'}),state=info.playability_status;
      const formats=info.streaming_data?.adaptive_formats??[];
      if(state?.status==='OK'&&(formats.length||info.streaming_data?.hls_manifest_url)){
        const found={at:Date.now(),id,info,cpn:info.cpn,player:session.session.player,formats,seconds:Number(info.basic_info?.duration)||0};
        filmInfos.delete(id);filmInfos.set(id,found);while(filmInfos.size>8)filmInfos.delete(filmInfos.keys().next().value!);
        return found;
      }
      const reason=String(state?.reason||'');refused=new FilmRefused(String(state?.status||'UNPLAYABLE'),reason.slice(0,200));
      // A stale visitor is told to prove it is no robot: a new one is asked for, once.
      if(turn||state?.status!=='LOGIN_REQUIRED'||!/bot/i.test(reason))break;
      const before=clipClient;renewClipSession();if(clipClient===before)break;
    }
    throw refused!;
  })();
  filmAsking.set(id,job);void job.catch(()=>{}).finally(()=>filmAsking.delete(id));return job;
}
type FilmPart={file:FilmFile;id:string;key:string;slot:string;format:any};
const films=new Map<string,FilmPart>();
function dropFilm(place:string){const part=films.get(place);if(!part)return;films.delete(place);void part.file.remove();}
async function filmPart(info:FilmInfo,format:any,kind:string,slot:string,at:number,idle:boolean):Promise<FilmPart>{
  const key=[info.id,format.itag,format.is_drc?1:0,format.audio_track?.id??''].join(':'),place=slot+':'+kind;
  const now=films.get(place);if(now?.key===key&&!now.file.closed&&!now.file.error){aimFilm(now,info,at);return now;}
  // Opened ahead for the next place in the line: it only changes its place.
  for(const [other,part]of films)if(other!==place&&other.startsWith('next:')&&part.key===key&&!part.file.closed&&!part.file.error&&slot!=='next'){films.delete(other);dropFilm(place);part.slot=slot;films.set(place,part);part.file.idle=idle;aimFilm(part,info,at);return part;}
  const size=Number(format.content_length),store=await filmRoom();let asked=0;
  const load=async(from:number,to:number,signal:AbortSignal,take:(at:number,bytes:Uint8Array)=>void)=>{
    const current=filmInfos.get(info.id)??info,same=current.formats.find((f:any)=>f.itag===format.itag&&!!f.is_drc===!!format.is_drc&&(f.audio_track?.id??'')===(format.audio_track?.id??'')&&Number(f.content_length)===size)??format;
    const url=new URL(await same.decipher(current.player));
    if(url.protocol!=='https:'||!url.hostname.endsWith('.googlevideo.com'))throw Error('Invalid video source');
    try{await videoBytes(url,current.cpn,from,to,signal,take);}
    catch(error){
      // The address grew old while the film stood still: one new answer serves every block that waits.
      if(/Video HTTP 40[1-4]/.test(safe(error))&&Date.now()-asked>15000){asked=Date.now();await filmInfo(info.id,true).catch(()=>{});}
      throw error;
    }
  };
  const file=new FilmFile(info.id,size,info.seconds,String(format.mime_type).split(';')[0],load,store,kind==='sound'?180:90,kind==='sound'?1:3);
  file.idle=idle;dropFilm(place);const part={file,id:info.id,key,slot,format};films.set(place,part);aimFilm(part,info,at);return part;
}
// The beginning holds the index; with it the exact place of the wanted second is known and fetched right after.
function aimFilm(part:FilmPart,info:FilmInfo,at:number){
  part.file.aim(0);if(!(at>1))return;
  void part.file.read(0,Math.min(part.file.size,65536)).then(async head=>{
    const end=Math.min(part.file.size,(Number(part.format.index_range?.end)||0)+1);let bytes=head;
    while(bytes.length<end&&bytes.length<BLOCK){const more=await part.file.read(bytes.length,Math.min(65536,end-bytes.length));const both=new Uint8Array(bytes.length+more.length);both.set(bytes);both.set(more,bytes.length);bytes=both;}
    if(!part.file.readers)part.file.aim(filmOffset(bytes,at,info.seconds,part.file.size));
  }).catch(()=>{});
}
async function openFilm(cmd:any){
  const slot=['film','film-b','next'].includes(cmd.slot)?cmd.slot:'film',what=cmd.what==='picture'||cmd.what==='sound'?cmd.what:'both',at=Math.max(0,Number(cmd.at)||0),idle=slot==='next';
  const began=performance.now(),info=await filmInfo(cmd.id),basic=info.info.basic_info,address=(part:FilmPart)=>`http://127.0.0.1:${server.addr.port}/${part.file.token}`;
  const about={id:cmd.id,title:String(basic?.title??''),channel:String(basic?.channel?.name??basic?.author??''),channelId:String(basic?.channel_id??basic?.channel?.id??''),seconds:info.seconds,live:!!basic?.is_live};
  if(about.live)return {...about,stream:String(info.info.streaming_data?.hls_manifest_url??'')};
  const levels=filmLevels(info.formats),data:any={...about,levels:levels.map(f=>({level:filmLevel(f),fps:Math.round(Number(f.fps)||0),rate:Number(f.bitrate)||0})),voices:filmVoices(info.formats).slice(0,40),
    even:info.formats.some((f:any)=>f.has_audio&&f.is_drc),loudness:Number(filmSound(info.formats)?.loudness_db)||0,
    words:(info.info.captions?.caption_tracks??[]).slice(0,60).map((c:any)=>({code:String(c.language_code),made:c.kind==='asr'})),
    boards:(info.info.storyboards?.boards??[]).map((b:any)=>({url:b.template_url,wide:b.thumbnail_width,tall:b.thumbnail_height,count:b.thumbnail_count,every:b.interval,columns:b.columns,rows:b.rows}))};
  if(what!=='sound'){const format=filmPicture(info.formats,Number(cmd.height)||1080);if(!format)throw Error('Unsupported video format');const part=await filmPart(info,format,'picture',slot,at,idle);data.picture=address(part);data.level=filmLevel(format);data.fps=Math.round(Number(format.fps)||0);data.wide=Number(format.width)||0;data.tall=Number(format.height)||0;}
  if(what!=='picture'){const format=filmSound(info.formats,String(cmd.voice??''),!!cmd.even);if(format){const part=await filmPart(info,format,'sound',slot,at,idle);data.sound=address(part);data.voice=String(format.audio_track?.id??'');}}
  data.speed=speed.value;data.ms=Math.round(performance.now()-began);return data;
}

type ClipRequest={id:string;height:number;slot:string;at:number;idle:boolean;ahead:boolean;span:number};
type ClipOpening={track:Track;reused:boolean;buffered:boolean;timing:{session:number;player:number;head:number;total:number}};
// Openings under way, by their placeholder: a second request for the same video joins the first instead of
// starting over (a pointer rests on the button, then presses it).
const clipOpenings=new Map<Track,Promise<ClipOpening>>();
function dropClip(track:Track){track.cancel();void track.remove();}
// The current video of a place is put aside rather than thrown away, so going back to it costs nothing.
function stopClip(slot:string){
  const old=clips.get(slot);if(!old)return;clips.delete(slot);
  if(old.error||!old.size||old.control.signal.aborted){dropClip(old);return;}
  old.parked=true;old.session?.control.abort();old.piece?.control.abort();keep(old);
}
function keep(track:Track){
  keptClips.unshift(track);
  while(keptClips.length>CLIPS_KEPT)dropClip(keptClips.pop()!);
}
// Points a video at the moment about to be watched. One nobody is reading yet starts its download there; a
// reader, once there is one, moves it by itself.
function aim(track:Track,request:ClipRequest){
  if(!request.idle)track.idle=false;
  const reach=clipReach(request.span,CLIP_AHEAD_S,CLIP_RESUME_S);track.aheadS=reach.ahead;track.resumeS=reach.resume;
  const start=clipOffset(track.index,request.at),here=Math.max(start,track.prefix.length);
  const buffered=start<track.prefix.length||track.complete||track.ranges.covers(start,Math.min(track.size,start+262144));
  if(track.readers===0){
    track.readAt=start;
    if(!buffered&&track.ranges.gap(here,track.size)===here&&track.want!==here){track.want=here;track.aimedUntil=Date.now()+2500;track.piece?.control.abort();track.session?.control.abort();}
  }
  return buffered;
}
async function createClip(request:ClipRequest,holder:Track,current:()=>boolean):Promise<ClipOpening>{
  const began=performance.now(),signal=AbortSignal.any([holder.control.signal,AbortSignal.timeout(12000)]);
  const info=await clipInfo(request.id,holder);
  if(!current())throw Error('Cancelled');
  const format=clipFormat(info.formats,request.height);
  if(!format)throw Error('Unsupported video format');
  const url=new URL(await format.decipher(info.player)),size=Number(format.content_length);
  if(url.protocol!=='https:'||!url.hostname.endsWith('.googlevideo.com'))throw Error('Invalid video source');
  // Only the head of the file is waited for: it holds the index that says where the wanted moment is. The
  // picture itself follows through the download, so the player is already loading while it arrives.
  const length=clipHead(format,size),head=new Uint8Array(length),from=performance.now();
  await videoBytes(url,info.cpn,0,length,signal,(at,bytes)=>head.set(bytes,at));
  if(!current())throw Error('Cancelled');
  const track=new Track(request.id,size,format.itag,true);track.prefix=head;track.direct={url,cpn:info.cpn};track.client=info.client;track.born=began;
  track.choice={height:Number(format.height),wanted:request.height,heights:clipHeights(info.formats)};
  track.index=segmentIndex(head);if(track.index?.end!==size)track.index=undefined;
  track.idle=request.idle;aim(track,request);
  // Without direct addresses for the whole file the rest needs a full session; it warms up meanwhile.
  if(info.client!=='VISIONOS'){void guest()?.catch(()=>{});void fullSession().catch(()=>{});}
  track.start();
  return {track,reused:false,buffered:false,timing:{...info.ms,head:Math.round(performance.now()-from),total:Math.round(performance.now()-began)}};
}
async function openClip(request:ClipRequest):Promise<ClipOpening|undefined>{
  const fits=(track:Track|undefined)=>!!track&&track.id===request.id&&track.choice.wanted===request.height&&!!track.size&&!track.error&&!track.control.signal.aborted;
  const reuse=(track:Track):ClipOpening=>({track,reused:true,buffered:aim(track,request),timing:{session:0,player:0,head:0,total:0}});
  if(request.ahead){
    // The song after this one: its video is opened beside the current one, never in its place, and only its
    // opening is fetched. A newer choice of next song replaces an older one nobody watched.
    if([...clips.values(),...keptClips].some(fits))return undefined;
    aheadOpening.get(request.slot)?.control.abort();
    const old=aheadClips.get(request.slot),at=old?keptClips.indexOf(old):-1;
    if(at>=0&&old!.idle){keptClips.splice(at,1);dropClip(old!);}
    aheadClips.delete(request.slot);
    const holder=new Track(request.id,0,0,true);aheadOpening.set(request.slot,holder);
    try{
      const opening=await createClip({...request,idle:true},holder,()=>aheadOpening.get(request.slot)===holder&&!holder.control.signal.aborted);
      aheadClips.set(request.slot,opening.track);keep(opening.track);return opening;
    }finally{if(aheadOpening.get(request.slot)===holder)aheadOpening.delete(request.slot);}
  }
  const live=clips.get(request.slot);
  if(fits(live))return reuse(live!);
  const pending=live&&!live.size&&live.id===request.id&&live.choice.wanted===request.height?clipOpenings.get(live):undefined;
  if(pending){
    const opening=await pending;
    if(clips.get(request.slot)!==opening.track)throw Error('Cancelled');
    return {...opening,buffered:aim(opening.track,request)};
  }
  stopClip(request.slot);
  const kept=keptClips.findIndex(fits);
  if(kept>=0){const track=keptClips.splice(kept,1)[0];track.parked=false;clips.set(request.slot,track);return reuse(track);}
  const holder=new Track(request.id,0,0,true);holder.choice.wanted=request.height;clips.set(request.slot,holder);
  const job=createClip(request,holder,()=>clips.get(request.slot)===holder).then(opening=>{
    if(clips.get(request.slot)!==holder){dropClip(opening.track);throw Error('Cancelled');}
    clips.set(request.slot,opening.track);return opening;
  });
  clipOpenings.set(holder,job);
  try{return await job;}finally{clipOpenings.delete(holder);}
}
async function getTrack(id:string,preload:boolean,refresh:boolean,generation:number):Promise<Track>{
  let track=sessions.get(id);
  if(track?.complete&&!await Deno.stat(cache.path(track.file)).then(s=>s.size===track!.size).catch(()=>false)){sessions.delete(id);track=undefined;}
  if(track&&!track.error&&!track.control.signal.aborted&&!refresh){if(!preload)track.continueLater();return track;}
  const pending=await pendingOpening(id,inflight,resolving);if(pending)return pending;
  if(generation!==selection&&selected!==id)throw Error('Cancelled');
  // Another waiter may have started a replacement while cancellation settled.
  if(inflight.has(id))return inflight.get(id)!;
  const control=new AbortController();resolving.set(id,control);
  // A stalled opening must release the foreground to the reserve promptly.
  const openingSignal=AbortSignal.any([control.signal,AbortSignal.timeout(5000)]);openingDeadlines.set(id,openingSignal);
  const job=(async()=>{
    const cached=!refresh?await cache.find(id):undefined;
    if(cached){track=new Track(id,cached.size);track.file=cached.file;track.ranges.add(0,cached.size);track.complete=true;track.loudness=cached.loudness;}
    else{
      if(preload&&[...sessions.values()].some(t=>!t.complete&&t.id!==selected&&t.id!==id&&!t.control.signal.aborted))throw Error('Preload busy');
      // The visionOS client first: its addresses serve the whole file by plain range requests, also for the label
      // videos whose IOS addresses stop after two megabytes and whose full session then stalls (songs stuck on
      // "Buffering audio", then skipped). IOS stays the fallback when visionOS refuses.
      let info:any,player=client.session.player,direct=false;
      try{
        const session=await clipSession();
        if(control.signal.aborted)throw Error('Cancelled');
        const vision=await session.getBasicInfo(id,{client:'VISIONOS'});
        if(vision.playability_status?.status==='OK'&&vision.streaming_data?.adaptive_formats?.some((f:any)=>f.itag===140&&!f.is_drc)){info=vision;player=session.session.player;direct=true;}
        else if(vision.playability_status?.status==='LOGIN_REQUIRED'&&/bot/i.test(String(vision.playability_status?.reason||'')))renewClipSession();
      }catch(error){if(control.signal.aborted||/429|rate limit/i.test(safe(error)))throw error;}
      if(!info)info=await client.getBasicInfo(id,{client:'IOS'});
      if(info.playability_status?.status!=='OK')throw Error(info.playability_status?.status||'Unplayable');
      const format=info.streaming_data?.adaptive_formats.find((f:any)=>f.itag===140&&!f.is_drc);
      const size=Number(format?.content_length);if(!format||!Number.isSafeInteger(size)||size<=0||size>TRACK_LIMIT)throw Error('Unsupported audio format');
      if(control.signal.aborted)throw Error('Cancelled');
      const reserved=size+[...sessions.values()].filter(t=>!t.complete&&!t.control.signal.aborted).reduce((n,t)=>n+t.size,0);
      await cache.makeSpace(reserved,protectedFiles());
      const url=new URL(await format.decipher(player));
      if(url.protocol!=='https:'||!url.hostname.endsWith('.googlevideo.com'))throw Error('Invalid audio source');
      track=new Track(id,size);const loudness=Number(format.loudness_db);if(validLoudness(loudness))track.loudness=loudness;track.prefix=await openingBytes(url,info.cpn,size,openingSignal);
      if(direct){track.direct={url,cpn:info.cpn};track.client='VISIONOS';}
    }
    if(control.signal.aborted||(generation!==selection&&selected!==id))throw Error('Cancelled');
    sessions.get(id)?.cancel();sessions.set(id,track!);
    for(const [key,old]of sessions)if(sessions.size>12&&key!==selected&&key!==prepared&&old.readers===0){old.cancel();sessions.delete(key);void old.remove();}
    if(!preload||selected===id)track!.continueLater();return track!;
  })();inflight.set(id,job);
  try{return await job;}catch(error){
    if(openingSignal.aborted&&!control.signal.aborted)throw Error('Opening audio timed out');
    throw error;
  }finally{if(inflight.get(id)===job){inflight.delete(id);resolving.delete(id);openingDeadlines.delete(id);}}
}
function select(id:string){
  selected=id;selection++;
  for(const [key,control]of resolving)if(key!==id)control.abort();
  for(const [key,track]of sessions)if(key!==id&&!track.complete){track.cancel();if(!track.started)void track.remove();}
  for(const track of sessions.values())if(track.id!==id&&track.readers===0)void track.remove();
  prepared='';
}
const server=Deno.serve({hostname:'127.0.0.1',port:0,onListen:()=>{}},request=>{
  const url=new URL(request.url);
  if(url.hostname!=='127.0.0.1'||url.port!==String(server.addr.port))return new Response(null,{status:403});
  if(!['GET','HEAD'].includes(request.method))return new Response(null,{status:405});
  const film=[...films.values()].find(part=>'/'+part.file.token===url.pathname)?.file;
  const track=film??[...sessions.values(),...clips.values()].find(t=>'/'+t.token===url.pathname);
  if(!track)return new Response(null,{status:404});
  let start:number,end:number;try{[start,end]=byteRange(request.headers.get('range'),track.size);}catch{return new Response(null,{status:416,headers:{'Content-Range':`bytes */${track.size}`}});}
  const headers:HeadersInit={'Content-Type':film?film.mime:track.video?'video/mp4':'audio/mp4','Content-Length':String(end-start+1),'Accept-Ranges':'bytes','Cache-Control':'no-store','Access-Control-Allow-Origin':'*'};
  if(request.headers.has('range'))headers['Content-Range']=`bytes ${start}-${end}/${track.size}`;
  if(request.method==='HEAD')return new Response(null,{status:request.headers.has('range')?206:200,headers});
  // A request that begins past the opening is a seek: the rest of the song is needed now.
  const seek=start>0&&start>=track.prefix.length;
  if(track.readers>=(track.video?16:6))return new Response(null,{status:503});track.readers++;let closed=false;const reader=++readerSerial;
  const finish=()=>{if(!closed){closed=true;track.readers--;if(!track.video&&!film&&track.id!==selected&&track.readers===0)void track.remove();}};
  const body=new ReadableStream<Uint8Array>({async pull(controller){try{if(closed)return;const bytes=await track.read(start,Math.min(65536,end-start+1),reader,()=>closed,seek);if(closed)return;start+=bytes.length;controller.enqueue(bytes);if(start>end){finish();controller.close();}}catch(e){finish();controller.error(e);}},cancel(){finish();}});
  return new Response(body,{status:request.headers.has('range')?206:200,headers});
});
// recoveryGuard: this engine reports refusals and answers recovery_check, so the host may recover automatically.
emit({event:'ready',port:server.addr.port,version:'1.0.0',recoveryGuard:1});
async function command(cmd:any){
  try{
    if(cmd.action==='prepare'){return;}
    // How loud the recording is, for optional volume levelling; null when unknown.
    if(cmd.action==='loudness'){if(!validId(cmd.id))throw Error('Invalid music request');const value=sessions.get(cmd.id)?.loudness??(await cache.find(cmd.id))?.loudness;emit({key:cmd.key,data:validLoudness(value)?value:null});return;}
    if(cmd.action==='recovery_check'){emit({key:cmd.key,data:{allowed:validId(cmd.id)&&!refused.has(cmd.id)}});return;}
    if(cmd.action==='reserve'){const p=pending.get(cmd.key);if(p){pending.delete(cmd.key);clearTimeout(p.timer);cmd.error?p.reject(Error(cmd.error)):p.resolve(cmd);}return;}
    if(cmd.action==='cancel'){
      if(Number(cmd.generation)<foregroundGeneration)return;
      foregroundGeneration=Number(cmd.generation)||foregroundGeneration;
      for(const control of resolving.values())control.abort();
      for(const track of sessions.values())if(track.id!==selected&&!track.complete){track.cancel();if(!track.started)void track.remove();}
      prepared='';selection++;emit({key:cmd.key,data:null});return;
    }
    if(cmd.action==='cache'){
      if(cmd.limit!==undefined&&cmd.limit!==null){
        const reserved=[...sessions.values()].filter(t=>!t.complete&&!t.control.signal.aborted).reduce((n,t)=>n+t.size,0);
        await cache.setLimit(cmd.limit,reserved,protectedFiles());
      }
      if(cmd.clear){await cache.clear(protectedFiles());for(const [id,track]of sessions)if(id!==selected&&track.readers===0){track.cancel();sessions.delete(id);void track.remove();}}
      emit({key:cmd.key,data:{bytes:cache.entries.reduce((n,e)=>n+e.size,0),limit:cache.limit}});return;
    }
    if(cmd.action==='clip'){
      const slot=clipSlot(cmd.slot);
      // No video: stop the one this place shows, or only get the session ready for a music video soon.
      if(!cmd.id){if(cmd.warm)void clipSession().catch(()=>{});else stopClip(slot);emit({key:cmd.key,data:null});return;}
      if(!validId(cmd.id))throw Error('Invalid music request');
      // at: the second of the song about to be shown. warm: opened ahead of need, so only the opening is fetched.
      // ahead: for the song after this one. span: how many seconds are ever shown (a short loop).
      const opening=await openClip({id:cmd.id,height:Math.max(144,Math.min(2160,Number(cmd.height)||720)),slot,at:Math.max(0,Math.min(86400,Number(cmd.at)||0)),idle:!!cmd.warm,ahead:!!cmd.ahead,span:Number(cmd.span)||0});
      if(!opening){emit({key:cmd.key,data:null});return;}
      const {track}=opening;
      emit({key:cmd.key,data:{url:`http://127.0.0.1:${server.addr.port}/${track.token}`,height:track.choice.height,heights:track.choice.heights,client:track.client,reused:opening.reused,buffered:opening.buffered,speed:speed.value,timing:opening.timing}});return;
    }
    // Cinema: a film's picture and sound, how much of it is already here, and where its subtitles are.
    if(cmd.action==='film'){
      if(!cmd.id){for(const place of [...films.keys()])if(!cmd.slot||place===cmd.slot+':'+(cmd.what||'picture')||(!cmd.what&&place.startsWith(cmd.slot+':')))dropFilm(place);emit({key:cmd.key,data:null});return;}
      if(!validId(cmd.id))throw Error('Invalid music request');
      try{emit({key:cmd.key,data:await openFilm(cmd)});}
      catch(error){if(error instanceof FilmRefused)emit({key:cmd.key,data:{id:cmd.id,refused:error.status,reason:error.reason}});else throw error;}
      return;
    }
    if(cmd.action==='film_state'){
      const picture=films.get((cmd.slot||'film')+':picture')?.file,sound=films.get((cmd.sound||'film')+':sound')?.file;
      emit({key:cmd.key,data:{picture:picture?Math.round(picture.ready*10)/10:0,sound:sound?Math.round(sound.ready*10)/10:0,speed:speed.value,error:picture?.error||sound?.error||'',bytes:filmStore?.bytes??0}});return;
    }
    if(cmd.action==='film_words'){
      if(!validId(cmd.id))throw Error('Invalid music request');
      const tracks=(await filmInfo(cmd.id)).info.captions?.caption_tracks??[],track=tracks.find((c:any)=>c.language_code===cmd.code&&(c.kind==='asr')===!!cmd.made)??tracks.find((c:any)=>c.language_code===cmd.code);
      emit({key:cmd.key,data:track?{url:String(track.base_url)}:null});return;
    }
    if(cmd.action!=='play'||!validId(cmd.id))throw Error('Invalid music request');
    if(Number(cmd.generation)<foregroundGeneration)throw Error('Cancelled');
    if(!cmd.preload)foregroundGeneration=Number(cmd.generation)||foregroundGeneration;
    if(!cmd.preload&&!cmd.automatic)refused.delete(cmd.id);
    if(!cmd.preload)select(cmd.id);else{
      // A newer next-track choice replaces the old one, which only holds its opening audio.
      if(prepared&&prepared!==cmd.id){resolving.get(prepared)?.abort();const old=sessions.get(prepared);if(old&&!old.complete&&!old.started&&old.readers===0){old.cancel();sessions.delete(prepared);void old.remove();}}
      prepared=cmd.id;
    }
    const generation=selection,track=await getTrack(cmd.id,!!cmd.preload,!!cmd.refresh,generation);
    if(generation!==selection&&selected!==cmd.id)throw Error('Cancelled');
    if(!cmd.preload){track.selectedAt=Date.now();track.continueLater();}
    emit({key:cmd.key,data:{url:`http://127.0.0.1:${server.addr.port}/${track.token}`}});
  }catch(error){emit({key:cmd.key,error:playbackError(error),restricted:restricted(error)});}
}
let buffer='';
for await(const chunk of Deno.stdin.readable.pipeThrough(new TextDecoderStream())){
  buffer+=chunk;if(buffer.length>65536)break;
  let index;while((index=buffer.indexOf('\n'))>=0){const line=buffer.slice(0,index);buffer=buffer.slice(index+1);try{void command(JSON.parse(line));}catch{}}
}
stopped=true;guestIdle.hold();for(const track of sessions.values())track.cancel();for(const slot of [...clips.keys()])stopClip(slot);for(const track of keptClips)track.cancel();for(const part of films.values())part.file.cancel();if(filmStore)await Deno.remove(filmFolder,{recursive:true}).catch(()=>{});po?.terminate();await server.shutdown();
