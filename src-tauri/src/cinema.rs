//! Cinema uses the downloader's extraction transport, but never the music catalog,
//! recommendations, source selection or playback registry.
use serde::Serialize;
use serde_json::Value;
use std::{sync::{Arc, Mutex, OnceLock, Weak, atomic::{AtomicU64, Ordering}}, time::{Duration, Instant}};

static DISCOVERY: AtomicU64 = AtomicU64::new(0);
static HOME_DISCOVERY: AtomicU64 = AtomicU64::new(0);
// Cinema, the music video beside a song, the mini player's video and Canvas each keep one stream of their own:
// a new stream ends only the previous one of the same lane, never another lane's.
struct Lane { generation: AtomicU64, current: Mutex<Option<String>> }
impl Lane {
    const fn new() -> Self { Self { generation: AtomicU64::new(0), current: Mutex::new(None) } }
    fn release(&self) { if let Some(url)=self.current.lock().unwrap().take(){crate::music_audio::release_video(&url);} }
}
static LANES: [Lane;4] = [Lane::new(),Lane::new(),Lane::new(),Lane::new()];
fn lane_index(name: Option<&str>) -> usize { match name { Some("clip")=>1, Some("mini")=>2, Some("canvas")=>3, _=>0 } }
static SEARCH_HOME: AtomicU64 = AtomicU64::new(0);
static SEARCH_TOPIC: AtomicU64 = AtomicU64::new(0);
const PAGE: usize = 50;
// Automatic caption catalogs can exceed 10 MB for a single video. The player
// needs only the selected progressive format, never the entire extractor dump.
const STREAM_TEMPLATE: &str = "%(.{id,ext,vcodec,acodec,url,filesize,http_headers,height,is_live,has_drm})j";
const FORMAT_TEMPLATE: &str = "%(formats.:.{height,ext,vcodec,acodec,protocol})j";
const STREAM_KEYS: &[&str] = &["id","ext","vcodec","acodec","url","filesize","http_headers","height","is_live","has_drm"];
struct CachedVideo { id:String, quality:Option<u32>, silent:bool, proxy:String, value:Value, created:Instant, source:Weak<crate::music_audio::Source>, lifetime:Duration }
// A verified stream is reused for three minutes; an address looked up ahead of time (Canvas, the next song) is kept
// for twenty, as long as YouTube's own expiry allows, so a song skipped to early still finds it ready.
const VERIFIED_LIFETIME:Duration=Duration::from_secs(180);
const PREPARED_LIFETIME:Duration=Duration::from_secs(1200);
// Enough for the current and the next song of each lane; each entry is one small descriptor.
const CACHED_STREAMS:usize=8;
// Whether a stream found for one wanted height answers a request for another. Strictly, only when a new lookup
// would choose the same stream: it is no taller than wanted now, and it was the tallest under a ceiling at least
// as high. Canvas (loose) is a dimmed loop, so any stream no taller than wanted will do.
fn cache_serves(found_for:Option<u32>,height:Option<u64>,wanted:Option<u32>,loose:bool)->bool {
    if found_for==wanted{return true;}
    let (Some(height),Some(wanted))=(height,wanted) else{return false;};
    height<=u64::from(wanted)&&(loose||found_for.is_none_or(|ceiling|ceiling>=wanted))
}
static VERIFIED_STREAMS: OnceLock<Mutex<Vec<CachedVideo>>> = OnceLock::new();
fn compact_stream(value:&Value)->Value {
    let mut result=Value::Object(STREAM_KEYS.iter().filter_map(|key|value.get(*key).map(|v|((*key).to_owned(),v.clone()))).collect());
    result["qualities"]=serde_json::to_value(qualities(value)).unwrap();result
}
// A music video beside the song plays muted, so it needs no sound of its own (see cinema_stream).
fn picture(format:&Value)->bool {format["ext"]=="mp4"&&format["protocol"]=="https"&&format["vcodec"].as_str().is_some_and(|s|s.starts_with("avc1"))&&format["acodec"]=="none"}
fn progressive(format:&Value)->bool {format["ext"]=="mp4"&&format["protocol"]=="https"&&format["vcodec"].as_str().is_some_and(|s|s.starts_with("avc1"))&&format["acodec"].as_str().is_some_and(|s|s.starts_with("mp4a"))}
fn qualities(value:&Value)->Vec<u64>{
    let silent=value["acodec"]=="none";
    let mut heights:Vec<u64>=value["formats"].as_array().into_iter().flatten().filter(|f|if silent {picture(f)} else {progressive(f)}).filter_map(|f|f["height"].as_u64()).collect();
    heights.extend(value["qualities"].as_array().into_iter().flatten().filter_map(Value::as_u64));
    heights.extend(value["height"].as_u64());heights.retain(|h|(144..=4320).contains(h));heights.sort_unstable();heights.dedup();heights
}
fn parse_stream_output(bytes:&[u8])->Result<Value,String>{
    let mut rows=serde_json::Deserializer::from_slice(bytes).into_iter::<Value>();
    let mut selected=rows.next().transpose().map_err(|_|UNSUPPORTED)?.ok_or(UNSUPPORTED)?;
    if !selected.is_object(){return Err(UNSUPPORTED.into());}
    if let Some(formats)=rows.next(){selected["formats"]=formats.map_err(|_|UNSUPPORTED)?;}
    if rows.next().is_some(){return Err(UNSUPPORTED.into());}Ok(compact_stream(&selected))
}
fn cache_fresh(value:&Value, age:Duration, now:u64, lifetime:Duration)->bool {
    if age>=lifetime{return false;}
    let Some(url)=value["url"].as_str().and_then(|raw|url::Url::parse(raw).ok()) else{return false;};
    crate::music_audio::trusted_url(&url)&&url.query_pairs().find(|(key,_)|key=="expire")
        .and_then(|(_,v)|v.parse::<u64>().ok()).is_some_and(|expiry|expiry>now.saturating_add(60))
}
fn cached_stream(id:&str,quality:Option<u32>,silent:bool,proxy:&str,loose:bool)->Option<Value> {
    let now=std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).ok()?.as_secs();
    let mut entries=VERIFIED_STREAMS.get_or_init(Default::default).lock().unwrap();
    entries.retain(|entry|cache_fresh(&entry.value,entry.created.elapsed(),now,entry.lifetime)&&!entry.source.upgrade().is_some_and(|source|source.failed()));
    // The stream found for exactly this height first, then the tallest that serves.
    entries.iter().filter(|entry|entry.id==id&&entry.silent==silent&&entry.proxy==proxy&&cache_serves(entry.quality,entry.value["height"].as_u64(),quality,loose))
        .max_by_key(|entry|(entry.quality==quality,entry.value["height"].as_u64().unwrap_or(0))).map(|entry|entry.value.clone())
}
fn forget_stream(id:&str){VERIFIED_STREAMS.get_or_init(Default::default).lock().unwrap().retain(|entry|entry.id!=id);}
fn remember_stream(id:&str,quality:Option<u32>,silent:bool,proxy:&str,value:&Value,source:&Arc<crate::music_audio::Source>){
    let mut value=compact_stream(value);value["filesize"]=source.size.into();
    // Keep only a few tiny descriptors, no video buffers or library/profile data.
    let mut entries=VERIFIED_STREAMS.get_or_init(Default::default).lock().unwrap();
    entries.retain(|entry|entry.id!=id||entry.quality!=quality||entry.silent!=silent);while entries.len()>=CACHED_STREAMS {entries.remove(0);}
    entries.push(CachedVideo{id:id.into(),quality,silent,proxy:proxy.into(),value,created:Instant::now(),source:Arc::downgrade(source),lifetime:VERIFIED_LIFETIME});
}
const UNSUPPORTED: &str = "No compatible video with audio is available. Download the video to watch it.";
pub(crate) fn source_failure(error: crate::music_audio::SourceError) -> &'static str {
    use crate::music_audio::SourceError;
    match error {
        SourceError::Denied => "YouTube refused this video stream (HTTP 403/401). Choose another video or try again later.",
        SourceError::Limited => "YouTube is temporarily limiting playback. Try again later.",
        SourceError::Network => "The video connection timed out or was interrupted. Check your connection and retry.",
        SourceError::Invalid => "The video source returned an invalid response. Choose another video."
    }
}

// Never log extractor JSON, stderr, signed addresses or request headers.
fn stage<T>(name: &'static str, result: Result<T,String>) -> Result<T,String> {
    if result.is_err(){eprintln!("Cinema preparation failed: {name}");}
    result
}

#[derive(Serialize)]
#[serde(rename_all="camelCase")]
pub struct Entry { id: String, index: u64, title: String, duration: Option<f64>, unavailable: bool }
#[derive(Serialize)]
#[serde(rename_all="camelCase")]
pub struct Page { title: String, entries: Vec<Entry>, next: Option<u64> }
#[derive(Serialize)]
#[serde(rename_all="camelCase")]
pub struct Stream { url: String, height: Option<u64>, qualities: Vec<u64> }

#[derive(Serialize)]
#[serde(rename_all="camelCase")]
pub struct SearchEntry { id: String, title: String, channel: String, duration: Option<f64> }

fn search_lane(lane: &str) -> Result<&'static AtomicU64,String> {
    match lane { "home"=>Ok(&SEARCH_HOME), "topic"=>Ok(&SEARCH_TOPIC), _=>Err("Unknown search source".into()) }
}

#[tauri::command]
pub fn cinema_cancel_search(lane: String) -> Result<(),String> {
    search_lane(&lane)?.fetch_add(1,Ordering::SeqCst); Ok(())
}

fn search_entries(value: &Value) -> Vec<SearchEntry> {
    let mut seen=std::collections::HashSet::new();
    value["entries"].as_array().into_iter().flatten().filter_map(|item|{
        let id=item["id"].as_str().unwrap_or("");
        let title=item["title"].as_str().unwrap_or("").trim();
        if !video_id(id)||title.is_empty()||!seen.insert(id)||item["is_live"]==true
            ||matches!(item["availability"].as_str(),Some("private"|"premium_only"|"subscriber_only"|"needs_auth")) {return None;}
        Some(SearchEntry{id:id.into(),title:title.into(),channel:item["channel"].as_str().or_else(||item["uploader"].as_str()).unwrap_or("").into(),duration:item["duration"].as_f64().filter(|n|n.is_finite()&&*n>=0.0)})
    }).take(20).collect()
}

#[tauri::command]
pub async fn cinema_search(query: String, lane: String, engine: tauri::State<'_,crate::Engine>) -> Result<Vec<SearchEntry>,String> {
    let query=query.trim().to_owned();
    if query.is_empty()||query.chars().count()>120 {return Err("Enter a query of 1 to 120 characters".into());}
    let sequence=search_lane(&lane)?;
    let generation=sequence.fetch_add(1,Ordering::SeqCst)+1;
    let proxy=crate::stored_proxy(&engine.dir);
    tauri::async_runtime::spawn_blocking(move||{
        let cancelled=||sequence.load(Ordering::SeqCst)!=generation;
        // Public metadata only: no account cookies, plugin, or stream extraction.
        let mut cmd=crate::ytdlp_command_with(&crate::binary("yt-dlp")?,&proxy);
        cmd.args(["--ignore-config","--no-plugin-dirs","--flat-playlist","--skip-download","--dump-single-json","--no-warnings","--no-colors","--socket-timeout","10","--retries","0","--extractor-retries","0","--"])
            .arg(format!("ytsearch20:{query}"));
        let output=crate::engine_update::json_output_cancellable(&mut cmd,Duration::from_secs(30),&cancelled)?;
        if cancelled(){return Err("Cancelled".into());}
        if !output.status.success(){return Err("Could not search videos. Try again.".into());}
        let value:Value=serde_json::from_slice(&output.stdout).map_err(|_|"Could not search videos. Try again.")?;
        Ok(search_entries(&value))
    }).await.map_err(|_|"Could not search videos. Try again.".to_owned())?
}

fn video_id(id: &str) -> bool { id.len()==11 && id.bytes().all(|b|b.is_ascii_alphanumeric()||b==b'_'||b==b'-') }
fn address(raw: &str) -> Result<String,String> {
    let u=url::Url::parse(raw.trim()).map_err(|_|"Enter a YouTube video or playlist link.")?;
    if !matches!(u.scheme(),"https"|"http") || !matches!(u.host_str(),Some("www.youtube.com"|"youtube.com"|"m.youtube.com"|"music.youtube.com"|"youtu.be"))
        || !u.username().is_empty() || u.password().is_some() || u.port().is_some() {return Err("Enter a YouTube video or playlist link.".into());}
    // Canonical URLs keep arbitrary URL paths and parameters out of extraction.
    if let Some((_,list))=u.query_pairs().find(|(key,_)|key=="list") {
        if list.len()>150 || list.is_empty() || !list.bytes().all(|b|b.is_ascii_alphanumeric()||b==b'_'||b==b'-'){return Err("Invalid playlist link".into());}
        return Ok(format!("https://www.youtube.com/playlist?list={list}"));
    }
    let id=if u.host_str()==Some("youtu.be") {u.path().trim_matches('/').to_owned()}
        else if let Some((_,id))=u.query_pairs().find(|(key,_)|key=="v"){id.into_owned()}
        else {u.path().strip_prefix("/shorts/").or_else(||u.path().strip_prefix("/embed/")).unwrap_or("").trim_matches('/').to_owned()};
    if !video_id(&id){return Err("Enter a YouTube video or playlist link.".into());}
    Ok(format!("https://www.youtube.com/watch?v={id}"))
}

fn parse_page(value: &Value, start: u64) -> Page {
    let rows=value["entries"].as_array().cloned().unwrap_or_else(||vec![value.clone()]);
    let more=rows.len()>PAGE;
    let entries=rows.iter().take(PAGE).enumerate().map(|(offset,item)| {
        let id=item["id"].as_str().unwrap_or("");
        let availability=item["availability"].as_str().unwrap_or("");
        Entry {id:id.to_owned(),index:item["playlist_index"].as_u64().unwrap_or(start+offset as u64),
            title:item["title"].as_str().filter(|s|!s.is_empty()).unwrap_or("Unavailable video").to_owned(),duration:item["duration"].as_f64(),
            unavailable:!video_id(id)||matches!(availability,"private"|"premium_only"|"subscriber_only"|"needs_auth")||matches!(item["title"].as_str(),Some("[Deleted video]"|"[Private video]"))}
    }).collect();
    Page {title:value["title"].as_str().unwrap_or("Online video").to_owned(),entries,next:more.then_some(start+PAGE as u64)}
}

#[tauri::command]
pub async fn cinema_entries(address: String, start: Option<u64>, lane: Option<String>, engine: tauri::State<'_,crate::Engine>) -> Result<Page,String> {
    let address=self::address(&address)?;
    let start=start.unwrap_or(1);
    if start==0||start>100_000{return Err("Invalid playlist page".into());}
    let sequence=if lane.as_deref()==Some("home"){&HOME_DISCOVERY}else{&DISCOVERY};
    let generation=sequence.fetch_add(1,Ordering::SeqCst)+1;
    let proxy=crate::stored_proxy(&engine.dir);
    tauri::async_runtime::spawn_blocking(move||{
        let cancelled=||sequence.load(Ordering::SeqCst)!=generation;
        let mut cmd=crate::ytdlp_command_with(&crate::binary("yt-dlp")?,&proxy);
        cmd.args(["--ignore-config","--no-plugin-dirs","--flat-playlist","--skip-download","--ignore-errors","--no-warnings","--no-colors","--socket-timeout","10","--retries","0","--extractor-retries","0"]);
        // A single watch URL is not flat even with --flat-playlist. Project its
        // metadata so caption catalogs cannot exhaust the bounded JSON reader.
        if address.contains("/watch?v=") {cmd.args(["--print","%(.{id,title,duration,availability})j"]);} else {cmd.arg("--dump-single-json");}
        cmd.args(["--playlist-start",&start.to_string(),"--playlist-end",&(start+PAGE as u64).to_string()]).arg("--").arg(address);
        let output=crate::engine_update::json_output_cancellable(&mut cmd,Duration::from_secs(35),&cancelled)?;
        if cancelled(){return Err("Cancelled".into());}
        let value:Value=serde_json::from_slice(&output.stdout).map_err(|_|"Could not open the video or playlist. Check the link and try again.")?;
        // --ignore-errors may legitimately return a partial playlist. An error
        // object or failed single extraction must not become a successful page.
        if !value["entries"].is_array() && (!output.status.success()||!value["id"].as_str().is_some_and(video_id)) {
            return Err("Could not open the video or playlist. Check the link and try again.".into());
        }
        Ok(parse_page(&value,start))
    }).await.map_err(|_|"Could not open the video or playlist. Check the link and try again.".to_owned())?
}

fn video_source(value: &Value, proxy: &str, silent: bool) -> Result<crate::music_audio::Source,String> {
    let video=value["vcodec"].as_str().unwrap_or("");
    let audio=value["acodec"].as_str().unwrap_or("");
    let sound_ok=if silent {audio=="none"} else {audio.starts_with("mp4a")};
    if value["ext"]!="mp4" || !video.starts_with("avc1") || !sound_ok || value["is_live"]==true || value["has_drm"]==true {return stage("format-compatibility",Err(UNSUPPORTED.into()));}
    let raw=stage("missing-address",value["url"].as_str().ok_or_else(||UNSUPPORTED.to_owned()))?;
    let url=url::Url::parse(raw).map_err(|_|{eprintln!("Cinema preparation failed: invalid-address");UNSUPPORTED})?;
    let size=value["filesize"].as_u64().or_else(||url.query_pairs().find(|(k,_)|k=="clen").and_then(|(_,v)|v.parse().ok())).unwrap_or(0);
    crate::music_audio::Source::video(url,size,value["http_headers"]["User-Agent"].as_str().unwrap_or("Mozilla/5.0"),proxy)
}

fn selected_source(id: &str, value: &Value, proxy: &str, silent: bool) -> Result<crate::music_audio::Source,String> {
    if value["id"].as_str()!=Some(id){return stage("video-identity",Err("Could not start the video. Try again later.".into()));}
    video_source(value,proxy,silent)
}

// One extractor run for a video's stream address and its quality levels.
fn extract(id:&str,quality:Option<u32>,silent:bool,proxy:&str,cancelled:&dyn Fn()->bool)->Result<Value,String> {
    let mut cmd=crate::ytdlp_command_with(&crate::binary("yt-dlp")?,proxy);
    if let Ok(deno)=crate::binary("deno"){cmd.args(["--js-runtimes",&format!("deno:{}",deno.display())]);}
    let limit=quality.map(|height|format!("[height<={height}]")).unwrap_or_default();
    let format=if silent {format!("bestvideo[ext=mp4][vcodec^=avc1][protocol=https]{limit}")} else {format!("best[ext=mp4][vcodec^=avc1][acodec^=mp4a][protocol=https]{limit}")};
    if silent {cmd.args(["--extractor-args","youtube:player_client=visionos,web_embedded;skip=hls,dash"]);}
    cmd.args(["--ignore-config","--no-plugin-dirs","--no-playlist","--skip-download","--print",STREAM_TEMPLATE,"--print",FORMAT_TEMPLATE,"--no-warnings","--no-colors","--socket-timeout","10","--retries","0","--extractor-retries","0","-f",&format])
        .arg("--").arg(format!("https://www.youtube.com/watch?v={id}"));
    let output=stage("extractor-process",crate::engine_update::json_output_cancellable(&mut cmd,Duration::from_secs(40),cancelled))?;
    if !output.status.success(){return stage("extractor-exit",Err(UNSUPPORTED.into()));}
    stage("extractor-json",parse_stream_output(&output.stdout))
}
static PREPARING: Mutex<()> = Mutex::new(());
// A prepared address has no source yet: it lives only until the cache's own age and expiry limits.
fn remember_prepared(id:&str,quality:Option<u32>,silent:bool,proxy:&str,value:&Value){
    let mut entries=VERIFIED_STREAMS.get_or_init(Default::default).lock().unwrap();
    entries.retain(|entry|entry.id!=id||entry.quality!=quality||entry.silent!=silent);while entries.len()>=CACHED_STREAMS {entries.remove(0);}
    entries.push(CachedVideo{id:id.into(),quality,silent,proxy:proxy.into(),value:compact_stream(value),created:Instant::now(),source:Weak::new(),lifetime:PREPARED_LIFETIME});
}

/// Looks a video up ahead of time (the song after this one, for Canvas), so the next cinema_stream for it starts
/// from the cache instead of a new extractor run. Nothing plays, and the video now on screen is left alone.
#[tauri::command]
pub async fn cinema_prepare(id: String, quality: Option<u32>, silent: Option<bool>, engine: tauri::State<'_,crate::Engine>) -> Result<bool,String> {
    let silent=silent.unwrap_or(false);
    if !video_id(&id){return Err("Unavailable video".into());}
    let quality=quality.filter(|height|(144..=4320).contains(height));
    let proxy=crate::stored_proxy(&engine.dir);
    tauri::async_runtime::spawn_blocking(move||{
        if cached_stream(&id,quality,silent,&proxy,silent).is_some(){return Ok(true);}
        // One lookup ahead at a time; a second request while one runs is simply skipped.
        let Ok(_busy)=PREPARING.try_lock() else {return Ok(false);};
        let value=extract(&id,quality,silent,&proxy,&||false)?;
        if value["id"].as_str()!=Some(id.as_str()){return Ok(false);}
        remember_prepared(&id,quality,silent,&proxy,&value);
        Ok(true)
    }).await.map_err(|_|"Could not prepare the video.".to_owned())?
}

#[tauri::command]
// silent: a music video playing muted beside its song. It needs only the picture, which YouTube also
// serves for label videos through the visionos client (the progressive format with sound is refused).
// lane: who shows it ("clip", "mini", "canvas"; Cinema itself when absent). A new stream replaces only the
// previous one of its own lane.
pub async fn cinema_stream(id: String, quality: Option<u32>, silent: Option<bool>, lane: Option<String>, engine: tauri::State<'_,crate::Engine>) -> Result<Stream,String> {
    let silent=silent.unwrap_or(false);
    if !video_id(&id){return Err("Unavailable video".into());}
    let quality=quality.filter(|height|(144..=4320).contains(height));
    let index=lane_index(lane.as_deref());let lane=&LANES[index];
    // Canvas takes any cached stream no taller than it wants; the others only the one a new lookup would pick.
    let loose=silent&&index==3;
    let generation=lane.generation.fetch_add(1,Ordering::SeqCst)+1;
    lane.release();
    let proxy=crate::stored_proxy(&engine.dir);
    tauri::async_runtime::spawn_blocking(move||{
        let cancelled=||lane.generation.load(Ordering::SeqCst)!=generation;
        if cancelled(){return Err("Cancelled".into());}
        let began=Instant::now();let cached=cached_stream(&id,quality,silent,&proxy,loose);let reused=cached.is_some();
        let value:Value=if let Some(value)=cached {value} else {extract(&id,quality,silent,&proxy,&cancelled)?};
        eprintln!("Cinema timing: metadata_ms={}, reused={reused}",began.elapsed().as_millis());
        if cancelled(){return Err("Cancelled".into());}
        let source=Arc::new(stage("source-selection",selected_source(&id,&value,&proxy,silent)).inspect_err(|_|forget_stream(&id))?);
        source.verify_cancellable(Instant::now()+Duration::from_secs(12),&cancelled).map_err(|error|{
            forget_stream(&id);
            eprintln!("Cinema preparation failed: first-buffer ({error:?}, cancelled={})",cancelled());
            source_failure(error)
        })?;
        if cancelled(){return Err("Cancelled".into());}
        remember_stream(&id,quality,silent,&proxy,&value,&source);
        eprintln!("Cinema timing: ready_ms={}",began.elapsed().as_millis());
        let url=stage("relay-registration",crate::music_audio::register_video(source))?;
        // Checked and recorded under one lock, so a newer request of this lane never leaves this stream behind.
        let mut current=lane.current.lock().unwrap();
        if cancelled(){drop(current);crate::music_audio::release_video(&url);return Err("Cancelled".into());}
        *current=Some(url.clone());drop(current);
        Ok(Stream {url,height:value["height"].as_u64(),qualities:qualities(&value)})
    }).await.map_err(|_|"Could not start the video. Try again later.".to_owned())?
}

// Stopping playback ends the stream of one lane only: Cinema's own unless another is named.
#[tauri::command]
pub fn cinema_cancel(discovery: Option<bool>, playback: Option<bool>, home_discovery: Option<bool>, lane: Option<String>) {
    if home_discovery.unwrap_or(false){HOME_DISCOVERY.fetch_add(1,Ordering::SeqCst);}
    if discovery.unwrap_or(false){DISCOVERY.fetch_add(1,Ordering::SeqCst);}
    if playback.unwrap_or(true){let lane=&LANES[lane_index(lane.as_deref())];lane.generation.fetch_add(1,Ordering::SeqCst);lane.release();}
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;
    #[test] fn compact_extractor_records_list_only_playable_quality_levels() {
        let selected=json!({"id":"abcdefghijk","height":360});
        let formats=json!([
            {"height":360,"ext":"mp4","protocol":"https","vcodec":"avc1.4d","acodec":"mp4a.40"},
            {"height":720,"ext":"mp4","protocol":"https","vcodec":"avc1.4d","acodec":"mp4a.40"},
            {"height":1080,"ext":"mp4","protocol":"https","vcodec":"avc1.4d","acodec":"none"},
            {"height":720,"ext":"mp4","protocol":"https","vcodec":"avc1.4d","acodec":"mp4a.40"}]);
        let parsed=parse_stream_output(format!("{selected}\n{formats}\n").as_bytes()).unwrap();
        assert_eq!(qualities(&parsed),vec![360,720]);assert!(parsed.get("formats").is_none());
        assert!(parse_stream_output(b"null").is_err());assert!(parse_stream_output(b"{}\n[]\n{}").is_err());
    }
    #[test] fn stream_projection_drops_caption_catalogs_and_other_formats() {
        let input=json!({"id":"abcdefghijk","url":"https://rr1.googlevideo.com/a?expire=9000","ext":"mp4","vcodec":"avc1.4d","acodec":"mp4a.40.2","filesize":12345,"http_headers":{"User-Agent":"test"},"automatic_captions":{"en":{"url":"x".repeat(10*1024*1024)}},"formats":[{"url":"unused"}]});
        let result=compact_stream(&input);assert!(serde_json::to_vec(&result).unwrap().len()<1024);
        assert_eq!(result["id"],input["id"]);assert_eq!(result["url"],input["url"]);assert_eq!(result["http_headers"],input["http_headers"]);
        assert!(result.get("automatic_captions").is_none());assert!(result.get("formats").is_none());
    }
    #[test] fn verified_descriptor_cache_expires_before_signed_address_and_has_a_hard_age_limit() {
        let value=json!({"url":"https://rr1.googlevideo.com/a?expire=1000"});
        assert!(cache_fresh(&value,Duration::from_secs(1),939,VERIFIED_LIFETIME));
        assert!(!cache_fresh(&value,Duration::from_secs(1),940,VERIFIED_LIFETIME));
        assert!(!cache_fresh(&value,Duration::from_secs(180),100,VERIFIED_LIFETIME));
        assert!(cache_fresh(&value,Duration::from_secs(600),100,PREPARED_LIFETIME));
        assert!(!cache_fresh(&value,Duration::from_secs(1200),100,PREPARED_LIFETIME));
        assert!(!cache_fresh(&json!({"url":"https://rr1.googlevideo.com/a"}),Duration::ZERO,100,VERIFIED_LIFETIME));
        assert!(!cache_fresh(&json!({"url":"https://example.com/a?expire=1000"}),Duration::ZERO,100,VERIFIED_LIFETIME));
    }
    #[test] fn verified_descriptors_are_small_bounded_and_separate_by_proxy() {
        let expires=std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).unwrap().as_secs()+600;
        let make=|id:&str|json!({"id":id,"url":format!("https://rr1.googlevideo.com/a?expire={expires}"),"ext":"mp4","vcodec":"avc1.4d","acodec":"mp4a.40.2","filesize":100});
        let (a,b,c)=(make("cache-test1"),make("cache-test2"),make("cache-test3"));
        let source=Arc::new(video_source(&a,"",false).unwrap());
        remember_stream("cache-test1",None,false,"",&a,&source);remember_stream("cache-test2",None,false,"",&b,&source);remember_stream("cache-test3",None,false,"",&c,&source);
        assert!(cached_stream("cache-test2",None,false,"",false).is_some());assert!(cached_stream("cache-test2",None,false,"different",false).is_none());
        forget_stream("cache-test2");assert!(cached_stream("cache-test2",None,false,"",false).is_none());
        // The cache never grows past its few descriptors, whatever else the other tests keep in it.
        for n in 0..CACHED_STREAMS+3 {let id=format!("cache-fill{n:01x}");remember_stream(&id,None,false,"",&make(&id),&source);}
        assert!(VERIFIED_STREAMS.get().unwrap().lock().unwrap().len()<=CACHED_STREAMS);
        for id in ["cache-test1","cache-test3"]{forget_stream(id);}
        for n in 0..CACHED_STREAMS+3 {forget_stream(&format!("cache-fill{n:01x}"));}
    }
    #[test] fn a_cached_stream_serves_another_height_only_when_a_new_lookup_would_pick_it() {
        // The same request always reuses its own answer.
        assert!(cache_serves(Some(720),Some(720),Some(720),false));assert!(cache_serves(None,None,None,false));
        // Found under 1080 and only 480 tall: a request for 720 would find the same stream.
        assert!(cache_serves(Some(1080),Some(480),Some(720),false));
        // Found without a ceiling and 480 tall: nothing taller exists, so it serves 720 too, but never 360.
        assert!(cache_serves(None,Some(480),Some(720),false));assert!(!cache_serves(None,Some(480),Some(360),false));
        // Found under 480: a request for 720 might find a taller one, so a music video looks again...
        assert!(!cache_serves(Some(480),Some(480),Some(720),false));
        // ...while Canvas, a dimmed loop, takes anything no taller than it wants.
        assert!(cache_serves(Some(480),Some(480),Some(720),true));assert!(!cache_serves(Some(1080),Some(1080),Some(720),true));
        // A request for the best never takes a stream found under a ceiling, and unknown heights never match.
        assert!(!cache_serves(Some(720),Some(720),None,true));assert!(!cache_serves(Some(480),None,Some(720),true));
    }
    #[test] fn canvas_takes_the_tallest_cached_stream_under_its_height_and_lanes_stay_apart() {
        let expires=std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).unwrap().as_secs()+600;
        let make=|height:u64|json!({"id":"laneTest001","url":format!("https://rr1.googlevideo.com/a?expire={expires}&clen=1000"),"ext":"mp4","vcodec":"avc1.4d","acodec":"none","filesize":1000,"height":height});
        remember_prepared("laneTest001",Some(360),true,"",&make(360));remember_prepared("laneTest001",Some(480),true,"",&make(480));remember_prepared("laneTest001",Some(1080),true,"",&make(1080));
        assert_eq!(cached_stream("laneTest001",Some(720),true,"",true).unwrap()["height"],480);
        assert!(cached_stream("laneTest001",Some(720),true,"",false).is_none());
        assert_eq!(cached_stream("laneTest001",Some(1080),true,"",false).unwrap()["height"],1080);
        forget_stream("laneTest001");
        // Each lane has its own generation and current stream; unknown names are Cinema's.
        assert_eq!(lane_index(None),0);assert_eq!(lane_index(Some("other")),0);
        let lanes:std::collections::HashSet<usize>=[Some("clip"),Some("mini"),Some("canvas"),None].into_iter().map(lane_index).collect();assert_eq!(lanes.len(),4);
        LANES[1].generation.fetch_add(1,Ordering::SeqCst);let before=LANES[3].generation.load(Ordering::SeqCst);
        LANES[1].release();assert_eq!(LANES[3].generation.load(Ordering::SeqCst),before);
    }
    #[test] fn metadata_search_deduplicates_and_filters_without_stream_fields() {
        let rows=search_entries(&json!({"entries":[null,{"id":"abcdefghijk","title":"A","channel":"Author","duration":90,"url":"must-not-leak"},{"id":"abcdefghijk","title":"Duplicate"},{"id":"bbbbbbbbbbb","title":"Private","availability":"private"},{"id":"ccccccccccc","title":"Live","is_live":true},{"id":"ddddddddddd","title":"D","uploader":"Uploader"}]}));
        assert_eq!(rows.len(),2);assert_eq!(rows[0].channel,"Author");assert_eq!(rows[1].channel,"Uploader");
        let encoded=serde_json::to_string(&rows).unwrap();assert!(!encoded.contains("must-not-leak"));
    }
    #[test] fn metadata_lanes_are_isolated() {
        assert!(!std::ptr::eq(search_lane("home").unwrap(),search_lane("topic").unwrap()));
        assert!(!std::ptr::eq(search_lane("home").unwrap(),&DISCOVERY));
        assert!(!std::ptr::eq(&HOME_DISCOVERY,&DISCOVERY));assert!(search_lane("other").is_err());
        assert!(!std::ptr::eq(&LANES[0].generation,&DISCOVERY));
    }
    #[test] fn canonical_links_reject_other_hosts_and_keep_playlist() {
        assert_eq!(address("https://youtu.be/abcdefghijk?t=3").unwrap(),"https://www.youtube.com/watch?v=abcdefghijk");
        assert_eq!(address("https://www.youtube.com/watch?v=abcdefghijk&list=PLabc").unwrap(),"https://www.youtube.com/playlist?list=PLabc");
        for url in ["https://youtube.com.evil/watch?v=abcdefghijk","https://user@youtube.com/watch?v=abcdefghijk","file:///etc/passwd","https://youtube.com/redirect?q=x"] {assert!(address(url).is_err());}
    }
    #[test] fn unavailable_positions_and_lookahead_survive() {
        let mut rows=vec![Value::Null;51];rows[1]=json!({"id":"abcdefghijk","title":"A","playlist_index":52});
        let page=parse_page(&json!({"entries":rows}),51);
        assert_eq!(page.entries.len(),50);assert_eq!(page.next,Some(101));assert!(page.entries[0].unavailable);assert_eq!(page.entries[1].index,52);
    }
    #[test] fn rejects_audio_only_adaptive_drm_and_remote_urls() {
        for value in [json!({"ext":"mp4","vcodec":"none","acodec":"mp4a.40.2"}),json!({"ext":"mp4","vcodec":"avc1.4d","acodec":"none"}),json!({"ext":"mp4","vcodec":"avc1.4d","acodec":"mp4a.40.2","has_drm":true}),json!({"ext":"mp4","vcodec":"avc1.4d","acodec":"mp4a.40.2","filesize":100,"url":"https://example.org/a"})] {assert!(video_source(&value,"",false).is_err());}
    }
    #[test] fn source_must_match_requested_video_and_uses_video_mime() {
        let value=json!({"id":"abcdefghijk","ext":"mp4","vcodec":"avc1.4d401e","acodec":"mp4a.40.2","filesize":3000000000_u64,"url":"https://rr1.googlevideo.com/videoplayback"});
        assert!(selected_source("differentID",&value,"",false).is_err());
        let source=selected_source("abcdefghijk",&value,"",false).unwrap();assert_eq!(source.mime,"video/mp4");assert_eq!(source.size,3000000000);
    }
    #[test]
    fn a_muted_music_video_takes_the_picture_only_and_never_shares_the_cache_with_cinema(){
        let picture=json!({"id":"abcdefghijk","ext":"mp4","vcodec":"avc1.4d401f","acodec":"none","url":"https://rr1.googlevideo.com/videoplayback?expire=9999999999&clen=1000","filesize":1000,"height":720,
            "formats":[{"height":720,"ext":"mp4","vcodec":"avc1.4d401f","acodec":"none","protocol":"https"},{"height":360,"ext":"mp4","vcodec":"avc1.42001E","acodec":"mp4a.40.2","protocol":"https"},{"height":480,"ext":"mp4","vcodec":"avc1.4d401e","acodec":"none","protocol":"https"}]});
        // Silent: the picture-only format is the right one; Cinema, which needs sound, refuses it.
        assert!(video_source(&picture,"",true).is_ok());
        assert!(video_source(&picture,"",false).is_err());
        // The offered heights are the picture-only ones.
        assert_eq!(qualities(&picture),vec![480,720]);
        let source=Arc::new(video_source(&picture,"",true).unwrap());
        remember_stream("silentTest1",Some(720),true,"",&compact_stream(&picture),&source);
        assert!(cached_stream("silentTest1",Some(720),true,"",false).is_some());
        assert!(cached_stream("silentTest1",Some(720),false,"",false).is_none(),"Cinema never receives a muted stream");
        forget_stream("silentTest1");
    }
}
