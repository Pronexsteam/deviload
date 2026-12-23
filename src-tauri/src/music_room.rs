//! Experimental, host-controlled listening rooms. Only track metadata and the
//! playback clock cross the tunnel; audio, files and library data never do.
use rand::RngCore;
use serde::{Deserialize, Serialize};
use sha2::{Digest,Sha256};
use std::{fs,io::{Read,Write,BufRead,BufReader},net::{TcpListener,TcpStream},path::{Path,PathBuf},process::{Child,Stdio},sync::{Arc,Mutex,OnceLock,atomic::{AtomicBool,AtomicU64,Ordering}},thread,time::{Duration,Instant}};

const RELEASE:&str="https://github.com/cloudflare/cloudflared/releases/download/2026.10.3/";
/// The tunnel's program for this system and its SHA-256 from the release page. For a Mac it is an archive with one file.
const MODULE:Option<(&str,&str)>=if cfg!(all(target_os="windows",target_arch="x86_64")){Some(("cloudflared-windows-amd64.exe","76b2805253d0d6ffacb092a7acfbee99e7af6917835c0c5410e23f3ef5052da2"))}
 else if cfg!(all(target_os="macos",target_arch="aarch64")){Some(("cloudflared-darwin-arm64.tgz","1165d14b6f6360a3b8c283d7d1100024d6ec7cd9bc9e32519e96150645f3ec55"))}
 else if cfg!(all(target_os="macos",target_arch="x86_64")){Some(("cloudflared-darwin-amd64.tgz","81b7b85f2376815c4f59b1aa323887b62e16ce8b67555c2e1577dc23f2a82000"))}
 else if cfg!(all(target_os="linux",target_arch="x86_64")){Some(("cloudflared-linux-amd64","053b80b0a23031a038fdbf3c073f59f82b8f1f152aa67971d7383ffafc0dbab0"))}
 else{None};
pub(crate) const HELPER:&str=if cfg!(windows){"cloudflared-2026.10.3.exe"}else if cfg!(target_os="macos"){"cloudflared-2026.10.3.tgz"}else{"cloudflared-2026.10.3"};
const LIMIT:u64=96*1024*1024;
const FAILURE: &str = "Could not connect the listening room. Try again or create a new room.";
// The host closed the room or quit the app: Cloudflare answers for a tunnel that is gone, or the host says so.
const ENDED: &str = "The host closed the listening room.";
#[derive(Clone,Default,Serialize,Deserialize)]
pub struct RoomState{#[serde(default)]pub id:String,#[serde(default)]pub title:String,#[serde(default)]pub artists:Vec<String>,#[serde(default)]pub image:String,#[serde(default)]pub position:f64,#[serde(default)]pub duration:f64,#[serde(default)]pub playing:bool,
 /// The id is a film to watch, not a song. An older guest does not know the word and simply hears it.
 #[serde(default)]pub film:bool,
 /// How the leader hears the song: the name of a mood such as "slowed", and the speed. An older guest knows neither word.
 #[serde(default)]pub mood:String,#[serde(default)]pub rate:f64}
fn checked(mut s:RoomState)->Result<RoomState,String>{
 if (!s.id.is_empty()&&(s.id.len()!=11||!s.id.bytes().all(|b|b.is_ascii_alphanumeric()||b==b'_'||b==b'-')))||!s.position.is_finite()||!s.duration.is_finite(){return Err(FAILURE.into());}
 s.title=s.title.chars().take(240).collect();s.artists=s.artists.into_iter().take(4).map(|a|a.chars().take(80).collect()).collect();
 s.image=if s.image.len()<=256&&url::Url::parse(&s.image).is_ok_and(|u|u.scheme()=="https"&&matches!(u.host_str(),Some("i.ytimg.com"|"lh3.googleusercontent.com"|"yt3.googleusercontent.com"))){s.image}else{String::new()};
 s.position=s.position.clamp(0.,86400.);s.duration=s.duration.clamp(0.,86400.);if s.id.is_empty(){s.playing=false;}
 if s.mood.len()>12||!s.mood.bytes().all(|b|b.is_ascii_lowercase()||b.is_ascii_digit()){s.mood.clear();}if !(0.5..=2.).contains(&s.rate){s.rate=1.;}Ok(s)
}
// Each guest app names itself with a random id per run, so the host can count who is listening. It also says whether it can take over
// the leader's speed: with one in the room that cannot, everybody stays at the usual speed.
struct Clock{state:RoomState,updated:Instant,guests:std::collections::HashMap<String,(Instant,bool)>,waves:Vec<Wave>,waved:u64}
/// A reaction of somebody in the room: only the number of a sign, so nothing but these signs can ever be sent.
#[derive(Clone,Serialize,Deserialize)]
pub struct Wave{pub n:u64,pub sign:u8,#[serde(default)]pub who:String}
const SIGNS:u8=6;
const WAVES:usize=12;
impl Clock{
 fn new(state:RoomState)->Clock{Clock{state,updated:Instant::now(),guests:Default::default(),waves:Vec::new(),waved:0}}
 fn wave(&mut self,sign:u8,who:&str){if sign>=SIGNS{return;}self.waved+=1;self.waves.push(Wave{n:self.waved,sign,who:who.chars().take(6).collect()});let extra=self.waves.len().saturating_sub(WAVES);self.waves.drain(..extra);}
}
static WAVING:Mutex<Option<u8>>=Mutex::new(None);
/// The host's own goes to the guests at once, a guest's with its next question.
#[cfg(feature="music-core")]
pub(crate) fn wave(sign:u8){
 if sign>=SIGNS{return;}
 if let Some(host)=slot().lock().unwrap().as_ref(){host.clock.lock().unwrap().wave(sign,"host");return;}
 *WAVING.lock().unwrap()=Some(sign);
}
fn listeners(clock:&mut Clock)->usize{clock.guests.retain(|_,(at,_)|at.elapsed()<Duration::from_secs(5));clock.guests.len()}
fn guest_id()->&'static str{static ID:OnceLock<String>=OnceLock::new();ID.get_or_init(||{let mut bytes=[0u8;8];rand::rng().fill_bytes(&mut bytes);bytes.iter().map(|b|format!("{b:02x}")).collect()})}
struct Host{clock:Mutex<Clock>,token:String,stopped:AtomicBool,child:Mutex<Option<Child>>}
impl Host{fn stop(&self){self.stopped.store(true,Ordering::Relaxed);if let Some(mut child)=self.child.lock().unwrap().take(){let _=child.kill();let _=child.wait();}}}
static ROOM:OnceLock<Mutex<Option<Arc<Host>>>>=OnceLock::new();
static STARTING:Mutex<()>=Mutex::new(());
static GENERATION:AtomicU64=AtomicU64::new(0);
fn slot()-> &'static Mutex<Option<Arc<Host>>>{ROOM.get_or_init(||Mutex::new(None))}
pub fn stop(){GENERATION.fetch_add(1,Ordering::SeqCst);if let Some(host)=slot().lock().unwrap().take(){host.stop();}}
fn allowed(window:&tauri::WebviewWindow)->Result<(),String>{if window.label()=="main"{Ok(())}else{Err("Listening rooms are only available in the main window.".into())}}
fn client()->Result<reqwest::blocking::Client,String>{let _=rustls::crypto::ring::default_provider().install_default();reqwest::blocking::Client::builder().timeout(Duration::from_secs(8)).redirect(reqwest::redirect::Policy::none()).build().map_err(|_|FAILURE.into())}
type DnsEntries=std::collections::HashMap<String,(Instant,Vec<std::net::SocketAddr>)>;
static ROOM_DNS:OnceLock<Mutex<DnsEntries>>=OnceLock::new();
// 410: the host stopped the room. 502, 530 and 404: Cloudflare has no tunnel or no app behind that address any more.
fn checked_status(response:reqwest::blocking::Response)->Result<reqwest::blocking::Response,String>{
 let code=response.status().as_u16();
 if response.status().is_success(){Ok(response)}else if matches!(code,404|410|502|530){Err(ENDED.into())}else{Err(FAILURE.into())}
}
fn room_request(url:&str,token:&str,wave:Option<u8>)->Result<reqwest::blocking::Response,String>{
 let _=rustls::crypto::ring::default_provider().install_default();
 let parsed=url::Url::parse(url).map_err(|_|FAILURE)?;let hostname=parsed.host_str().ok_or(FAILURE)?;
 let cache=ROOM_DNS.get_or_init(||Mutex::new(DnsEntries::new()));
 let cached=cache.lock().unwrap().get(hostname).filter(|(at,_)|at.elapsed()<Duration::from_secs(120)).map(|(_,addresses)|addresses.clone());
 let request=|addresses:Option<&[std::net::SocketAddr]>|{
  let mut builder=reqwest::blocking::Client::builder().timeout(Duration::from_secs(8)).redirect(reqwest::redirect::Policy::none());
  if let Some(addresses)=addresses{builder=builder.resolve_to_addrs(hostname,addresses);}
  let mut ask=builder.build()?.get(url).header("X-Room-Token",token).header("X-Room-Guest",guest_id());
  if cfg!(feature="music-core"){ask=ask.header("X-Room-Sound","1");}
  if let Some(sign)=wave{ask=ask.header("X-Room-Wave",sign.to_string());}
  ask.send()
 };
 match request(cached.as_deref()){
  Ok(response)=>return checked_status(response),
  Err(error) if !error.is_connect()=>return Err(FAILURE.into()),
  Err(_)=>{}
 }
 // Some ISP resolvers negatively cache newly created Quick Tunnel names.
 // Ask the tunnel provider for this public host only; never change system DNS.
 let mut dns_url=url::Url::parse("https://1.1.1.1/dns-query").map_err(|_|FAILURE)?;dns_url.query_pairs_mut().append_pair("name",hostname).append_pair("type","A");
 let response=client()?.get(dns_url).header("Accept","application/dns-json").send().and_then(|r|r.error_for_status()).map_err(|_|FAILURE)?;
 let mut bytes=Vec::new();response.take(16385).read_to_end(&mut bytes).map_err(|_|FAILURE)?;if bytes.len()>16384{return Err(FAILURE.into());}
 let dns:serde_json::Value=serde_json::from_slice(&bytes).map_err(|_|FAILURE)?;
 let addresses:Vec<std::net::SocketAddr>=dns["Answer"].as_array().into_iter().flatten().filter(|answer|answer["type"]==1).filter_map(|answer|answer["data"].as_str()?.parse::<std::net::Ipv4Addr>().ok()).filter(|ip|{
  let o=ip.octets();!ip.is_private()&&!ip.is_loopback()&&!ip.is_link_local()&&!ip.is_unspecified()&&!ip.is_documentation()&&o[0]<224&&o[0]!=0&&!(o[0]==100&&(64..=127).contains(&o[1]))&&!(o[0]==198&&(18..=19).contains(&o[1]))
 }).take(8).map(|ip|std::net::SocketAddr::new(ip.into(),443)).collect();
 if addresses.is_empty(){return Err(FAILURE.into());}
 let response=request(Some(&addresses)).map_err(|_|FAILURE.to_string()).and_then(checked_status)?;
 let mut entries=cache.lock().unwrap();if entries.len()>=8{entries.clear();}entries.insert(hostname.into(),(Instant::now(),addresses));Ok(response)
}

fn helper(dir:&Path)->Result<PathBuf,String>{
 let _=rustls::crypto::ring::default_provider().install_default();
 let (name,checksum)=MODULE.ok_or("Internet room hosting is not available on this system.")?;
 let folder=dir.join("engines");fs::create_dir_all(&folder).map_err(|_|FAILURE)?;let path=folder.join(HELPER);
 let read=|from:&mut dyn Read|->Result<Vec<u8>,String>{let mut bytes=Vec::new();from.take(LIMIT+1).read_to_end(&mut bytes).map_err(|_|FAILURE)?;
  if bytes.len() as u64>LIMIT||format!("{:x}",Sha256::digest(&bytes))!=checksum{return Err("The room helper checksum did not match. Nothing was started.".into());}Ok(bytes)};
 let bytes=if path.is_file(){read(&mut fs::File::open(&path).map_err(|_|FAILURE)?)?}else{
  let client=reqwest::blocking::Client::builder().timeout(Duration::from_secs(180)).build().map_err(|_|FAILURE)?;
  let mut response=client.get(format!("{RELEASE}{name}")).send().and_then(|r|r.error_for_status()).map_err(|_|"Could not download the room helper. Try again.")?;
  let bytes=read(&mut response)?;keep(&folder,&path,&bytes)?;bytes};
 if !name.ends_with(".tgz"){return Ok(path);}
 // Only the archive has a published checksum, so the program is taken out of it anew every time.
 let program=folder.join("cloudflared-2026.10.3");keep(&folder,&program,&unpacked(&bytes).ok_or(FAILURE)?)?;Ok(program)
}
/// Writes a program whole or not at all.
fn keep(folder:&Path,path:&Path,bytes:&[u8])->Result<(),String>{
 let mut file=tempfile::NamedTempFile::new_in(folder).map_err(|_|FAILURE)?;file.write_all(bytes).map_err(|_|FAILURE)?;file.as_file().sync_all().map_err(|_|FAILURE)?;
 #[cfg(unix)]{use std::os::unix::fs::PermissionsExt;file.as_file().set_permissions(fs::Permissions::from_mode(0o755)).map_err(|_|FAILURE)?;}
 file.persist(path).map_err(|_|FAILURE)?;Ok(())
}
/// The file "cloudflared" out of a .tgz.
fn unpacked(archive:&[u8])->Option<Vec<u8>>{
 let mut tar=Vec::new();flate2::read::GzDecoder::new(archive).take(2*LIMIT).read_to_end(&mut tar).ok()?;let mut at=0;
 while let Some(head)=tar.get(at..at+512){
  let text=|from:usize,to:usize|std::str::from_utf8(&head[from..to]).ok().map(|part|part.trim_matches(|c:char|c=='\0'||c==' '));
  let name=text(0,100)?;if name.is_empty(){return None;}let size=usize::from_str_radix(text(124,136)?,8).ok()?;let body=at+512;
  if name.rsplit('/').next()==Some("cloudflared")&&matches!(head[156],0|b'0'){return tar.get(body..body.checked_add(size)?).map(<[u8]>::to_vec);}
  at=body.checked_add(size)?.checked_next_multiple_of(512)?;
 }
 None
}
#[derive(Serialize,Deserialize)]
pub struct Packet{pub state:RoomState,pub age_ms:u64,#[serde(default)]pub transport_ms:u64,#[serde(default)]pub waves:Vec<Wave>}
#[derive(Serialize)]
pub struct HostStatus{connected:bool,listeners:usize,/** Those who cannot take over the leader's speed. */plain:usize,waves:Vec<Wave>}
fn response(stream:&mut TcpStream,code:u16,body:&[u8])->std::io::Result<()>{write!(stream,"HTTP/1.1 {code} Response\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\nCache-Control: no-store\r\nReferrer-Policy: no-referrer\r\n\r\n",body.len())?;stream.write_all(body)}
fn serve(mut stream:TcpStream,host:&Host)->std::io::Result<()>{
 // Windows hands the listener's non-blocking mode down: without this a request still on its way is cut off.
 stream.set_nonblocking(false)?;
 stream.set_read_timeout(Some(Duration::from_secs(1)))?;stream.set_write_timeout(Some(Duration::from_secs(1)))?;
 let mut bytes=Vec::new();let mut byte=[0];let started=Instant::now();
 while !bytes.ends_with(b"\r\n\r\n"){if bytes.len()>=8192||started.elapsed()>Duration::from_secs(2){return response(&mut stream,400,b"{}");}stream.read_exact(&mut byte)?;bytes.push(byte[0]);}
 let text=String::from_utf8_lossy(&bytes);let mut lines=text.split("\r\n");if lines.next()!=Some("GET /state HTTP/1.1"){return response(&mut stream,404,b"{}");}
 let mut token=None;let mut guest="anonymous".to_string();let mut sign=None;let mut sound=false;for line in lines{if let Some((key,value))=line.split_once(':'){if key.eq_ignore_ascii_case("x-room-token"){if token.is_some(){return response(&mut stream,403,b"{}");}token=Some(value.trim());}else if key.eq_ignore_ascii_case("x-room-guest"){let value=value.trim();if !value.is_empty()&&value.len()<=32&&value.bytes().all(|b|b.is_ascii_hexdigit()){guest=value.to_string();}}else if key.eq_ignore_ascii_case("x-room-wave"){sign=value.trim().parse::<u8>().ok();}else if key.eq_ignore_ascii_case("x-room-sound"){sound=value.trim()=="1";}}}
 if token!=Some(host.token.as_str()){return response(&mut stream,403,b"{}");}
 let mut clock=host.clock.lock().unwrap();if host.stopped.load(Ordering::Relaxed)||clock.updated.elapsed()>Duration::from_secs(30){return response(&mut stream,410,b"{}");}
 listeners(&mut clock);if clock.guests.len()<32||clock.guests.contains_key(&guest){if let Some(sign)=sign{clock.wave(sign,&guest);}clock.guests.insert(guest,(Instant::now(),sound));}let packet=Packet{state:clock.state.clone(),age_ms:clock.updated.elapsed().as_millis() as u64,transport_ms:0,waves:clock.waves.clone()};
 response(&mut stream,200,&serde_json::to_vec(&packet)?)
}
fn connection(link:&str)->Result<(String,String),String>{
 let url=url::Url::parse(link).map_err(|_|FAILURE)?;let host=url.host_str().unwrap_or("");let prefix=host.strip_suffix(".trycloudflare.com").unwrap_or("");
 let token=url.fragment().unwrap_or("");
 if url.scheme()!="https"||prefix.is_empty()||prefix.len()>63||!prefix.bytes().all(|b|b.is_ascii_lowercase()||b.is_ascii_digit()||b==b'-')||!url.username().is_empty()||url.password().is_some()||url.port().is_some()||url.path()!="/"||url.query().is_some()||token.len()!=64||!token.bytes().all(|b|b.is_ascii_hexdigit()){return Err("Paste the full listening room link, including its invitation code.".into());}
 Ok((format!("https://{host}/state"),token.into()))
}
// Is the name of a new tunnel published? Asked at the server that answers for the zone: every other resolver, the guest's own too,
// remembers a "no such name" for a minute. None: that server cannot be reached from here, so nothing is known.
fn published(hostname:&str)->Option<bool>{
 use std::net::{ToSocketAddrs,UdpSocket};
 let server=("kevin.ns.cloudflare.com",53).to_socket_addrs().ok()?.find(|address|address.is_ipv4())?;
 let socket=UdpSocket::bind("0.0.0.0:0").ok()?;socket.set_read_timeout(Some(Duration::from_millis(1500))).ok()?;socket.connect(server).ok()?;
 let mut mark=[0;2];rand::rng().fill_bytes(&mut mark);
 socket.send(&name_question(hostname,mark)?).ok()?;
 let mut answer=[0;1500];let size=socket.recv(&mut answer).ok()?;name_answer(&answer[..size],mark)
}
fn name_question(hostname:&str,mark:[u8;2])->Option<Vec<u8>>{
 let mut bytes=vec![mark[0],mark[1],0,0,0,1,0,0,0,0,0,0];
 for label in hostname.split('.'){if label.is_empty()||label.len()>63{return None;}bytes.push(label.len() as u8);bytes.extend_from_slice(label.as_bytes());}
 bytes.extend_from_slice(&[0,0,1,0,1]);Some(bytes)
}
fn name_answer(bytes:&[u8],mark:[u8;2])->Option<bool>{
 if bytes.len()<12||bytes[..2]!=mark||bytes[2]&0x80==0{return None;}
 match bytes[3]&15{0=>Some(bytes[6]!=0||bytes[7]!=0),3=>Some(false),_=>None}
}
fn start_host(dir:&Path,state:RoomState)->Result<String,String>{
  let _guard=STARTING.try_lock().map_err(|_|FAILURE)?;stop();let generation=GENERATION.load(Ordering::SeqCst);let exe=helper(dir)?;
  if generation!=GENERATION.load(Ordering::SeqCst){return Err(FAILURE.into());}
  let listener=TcpListener::bind("127.0.0.1:0").map_err(|_|FAILURE)?;listener.set_nonblocking(true).map_err(|_|FAILURE)?;let address=listener.local_addr().map_err(|_|FAILURE)?;
  let mut random=[0;32];rand::rng().fill_bytes(&mut random);let token:String=random.iter().map(|b|format!("{b:02x}")).collect();
  let mut child=crate::command(&exe).args(["tunnel","--no-autoupdate","--url",&format!("http://{address}"),"--protocol","http2"]).stdout(Stdio::null()).stderr(Stdio::piped()).stdin(Stdio::null()).spawn().map_err(|_|FAILURE)?;crate::child_job::bind(&child);
  let stderr=child.stderr.take().ok_or(FAILURE)?;let (tx,rx)=std::sync::mpsc::channel();
  // The address is named before the tunnel stands: it is given out only when the tunnel has registered, or a friend finds nothing behind it.
  let up=Arc::new(AtomicBool::new(false));let registered=up.clone();
  thread::spawn(move||{for line in BufReader::new(stderr).lines().map_while(Result::ok){if line.contains("status 429"){let _=tx.send(None);return;}if line.contains("Registered tunnel connection"){registered.store(true,Ordering::Relaxed);}for word in line.split_whitespace(){let candidate=word.trim_matches(|c:char|!c.is_ascii_alphanumeric()&&c!=':'&&c!='/'&&c!='.'&&c!='-');if candidate.starts_with("https://")&&candidate.ends_with(".trycloudflare.com"){let _=tx.send(Some(candidate.to_string()));}}}});
  let host=Arc::new(Host{clock:Mutex::new(Clock::new(state)),token,stopped:AtomicBool::new(false),child:Mutex::new(Some(child))});
  *slot().lock().unwrap()=Some(host.clone());let worker=host.clone();
  thread::spawn(move||{while !worker.stopped.load(Ordering::Relaxed){if worker.clock.lock().unwrap().updated.elapsed()>Duration::from_secs(90){break;}match listener.accept(){Ok((stream,_))=>{let _=serve(stream,&worker);},Err(e) if e.kind()==std::io::ErrorKind::WouldBlock=>thread::sleep(Duration::from_millis(20)),Err(_)=>break}}worker.stop();});
  let named=rx.recv_timeout(Duration::from_secs(50));
  if matches!(named,Ok(Some(_))){for _ in 0..200{if up.load(Ordering::Relaxed)||generation!=GENERATION.load(Ordering::SeqCst){break;}thread::sleep(Duration::from_millis(100));}
   if !up.load(Ordering::Relaxed){host.stop();return Err(FAILURE.into());}
   // A link nobody can open is worse than none.
   if let Ok(Some(url))=&named{let name=url.trim_start_matches("https://").to_string();let since=Instant::now();let mut silent=0;
    loop{if generation!=GENERATION.load(Ordering::SeqCst){break;}
     match published(&name){Some(true)=>break,None=>{silent+=1;if silent>2{break;}},Some(false)=>{}}
     if since.elapsed()>Duration::from_secs(25){host.stop();return Err(if cfg!(feature="music-core"){"unpublished: the address of the room was not opened"}else{FAILURE}.into());}
     thread::sleep(Duration::from_millis(600));}}}
  match named{Ok(None)=>{host.stop();Err(if cfg!(feature="music-core"){"busy: too many rooms were opened from here"}else{FAILURE}.into())}Ok(Some(url))=>{let link=format!("{url}/#{}",host.token);if connection(&link).is_err()||generation!=GENERATION.load(Ordering::SeqCst){host.stop();return Err(FAILURE.into());}host.clock.lock().unwrap().updated=Instant::now();Ok(link)},Err(_)=>{host.stop();Err(FAILURE.into())}}
}
#[tauri::command]
pub async fn music_room_create(window:tauri::WebviewWindow,engine:tauri::State<'_,crate::Engine>,state:RoomState)->Result<String,String>{
 allowed(&window)?;let state=checked(state)?;let dir=engine.dir.clone();
 tauri::async_runtime::spawn_blocking(move||{
  start_host(&dir,state)
 }).await.map_err(|_|FAILURE)?
}
#[tauri::command]
pub fn music_room_update(window:tauri::WebviewWindow,state:RoomState)->Result<HostStatus,String>{
 allowed(&window)?;refresh(state)
}
pub(crate) fn refresh(state:RoomState)->Result<HostStatus,String>{
 let state=checked(state)?;let stored=slot().lock().unwrap();let host=stored.as_ref().filter(|h|!h.stopped.load(Ordering::Relaxed)).ok_or(FAILURE)?;let mut clock=host.clock.lock().unwrap();clock.state=state;clock.updated=Instant::now();let count=listeners(&mut clock);Ok(HostStatus{connected:count>0,listeners:count,plain:clock.guests.values().filter(|(_,sound)|!sound).count(),waves:clock.waves.iter().filter(|one|one.who!="host").cloned().collect()})
}
#[tauri::command]
pub fn music_room_stop(window:tauri::WebviewWindow)->Result<(),String>{allowed(&window)?;stop();Ok(())}
#[tauri::command]
pub async fn music_room_poll(window:tauri::WebviewWindow,link:String)->Result<Packet,String>{
 allowed(&window)?;connection(&link)?;
 tauri::async_runtime::spawn_blocking(move||follow(&link)).await.map_err(|_|FAILURE)?
}
pub(crate) fn follow(link:&str)->Result<Packet,String>{
 let (url,token)=connection(link)?;let start=Instant::now();let waving=WAVING.lock().unwrap().take();let response=room_request(&url,&token,waving)?;let mut bytes=Vec::new();response.take(16385).read_to_end(&mut bytes).map_err(|_|FAILURE)?;if bytes.len()>16384{return Err(FAILURE.into());}let mut packet:Packet=serde_json::from_slice(&bytes).map_err(|_|FAILURE)?;packet.state=checked(packet.state)?;packet.age_ms=packet.age_ms.min(30000);packet.transport_ms=(start.elapsed().as_millis() as u64/2).min(4000);
 // One's own sign was shown the moment it was pressed.
 packet.waves.retain(|one|one.sign<SIGNS&&(one.who.is_empty()||!guest_id().starts_with(one.who.as_str())));packet.waves.truncate(WAVES);for one in &mut packet.waves{one.who.clear();}Ok(packet)
}
#[cfg(feature="music-core")]
pub(crate) fn host(dir:&Path,state:RoomState)->Result<String,String>{start_host(dir,checked(state)?)}

#[cfg(test)]mod tests{
 use super::*;
 #[test]fn room_links_cannot_access_local_files_private_services_or_redirect_targets(){
  let code="a".repeat(64);assert!(connection(&format!("https://one-two.trycloudflare.com/#{code}")).is_ok());
  for base in ["http://one.trycloudflare.com/","https://127.0.0.1/","file:///private","https://evil.test/","https://one.trycloudflare.com.evil.test/","https://user@one.trycloudflare.com/","https://one.trycloudflare.com/anything","https://one.trycloudflare.com/?x=1"]{assert!(connection(&format!("{base}#{code}")).is_err());}
  assert!(connection("https://one.trycloudflare.com/#short").is_err());
  let ask=name_question("one.trycloudflare.com",[7,9]).unwrap();assert_eq!(&ask[..13],&[7,9,0,0,0,1,0,0,0,0,0,0,3]);assert_eq!(&ask[ask.len()-9..],b"\x03com\0\0\x01\0\x01");assert!(name_question("a..b",[0,0]).is_none());
  assert_eq!(name_answer(&[7,9,0x84,0,0,1,0,2,0,0,0,0],[7,9]),Some(true));assert_eq!(name_answer(&[7,9,0x84,3,0,1,0,0,0,1,0,0],[7,9]),Some(false));
  assert_eq!(name_answer(&[7,8,0x84,0,0,1,0,2,0,0,0,0],[7,9]),None);assert_eq!(name_answer(&[7,9],[7,9]),None);
 }
 #[test]fn the_module_is_taken_out_of_its_archive(){
  let entry=|name:&str,kind:u8,body:&[u8]|{let mut head=vec![0u8;512];head[..name.len()].copy_from_slice(name.as_bytes());head[124..135].copy_from_slice(format!("{:011o}",body.len()).as_bytes());head[156]=kind;head.extend_from_slice(body);head.resize(head.len().next_multiple_of(512),0);head};
  let pack=|tar:Vec<u8>|{let mut zip=flate2::write::GzEncoder::new(Vec::new(),flate2::Compression::fast());zip.write_all(&tar).unwrap();zip.finish().unwrap()};
  let body=vec![7u8;700];let tar=[entry("./",b'5',b""),entry("README",b'0',b"text"),entry("./cloudflared",b'0',&body),vec![0;1024]].concat();
  assert_eq!(unpacked(&pack(tar)),Some(body));assert_eq!(unpacked(&pack([entry("other",b'0',b"x"),vec![0;1024]].concat())),None);assert_eq!(unpacked(b"not an archive"),None);
 }
 #[test]#[ignore="downloads Cloudflare's tunnel program and asks for its version"]fn room_module_arrives_and_starts(){
  if MODULE.is_none(){return;}let dir=tempfile::tempdir().unwrap();
  for turn in 0..2{let exe=helper(dir.path()).unwrap();let said=crate::command(&exe).arg("--version").output().unwrap();let text=String::from_utf8_lossy(&said.stdout).into_owned();println!("{turn}: {text}");assert!(text.contains("2026.10.3"));}
 }
 #[test]fn room_metadata_is_bounded_and_does_not_accept_arbitrary_artwork(){let s=checked(RoomState{title:"x".repeat(999),image:"file:///secret".into(),artists:vec!["a".repeat(100);20],position:-10.,duration:1e9,..Default::default()}).unwrap();assert_eq!(s.title.len(),240);assert_eq!(s.artists.len(),4);assert_eq!(s.image,"");assert!(!s.playing);assert_eq!(s.position,0.);assert_eq!(s.duration,86400.);assert!(checked(RoomState{position:f64::NAN,..Default::default()}).is_err());}
 #[test]fn listener_only_serves_authenticated_metadata(){
  let host=Arc::new(Host{clock:Mutex::new(Clock::new(RoomState::default())),token:"private".into(),stopped:AtomicBool::new(false),child:Mutex::new(None)});
  for(request,expected)in [("GET /state HTTP/1.1\r\nHost: localhost\r\n\r\n",403),("GET /state HTTP/1.1\r\nX-Room-Token: private\r\n\r\n",200),("POST /action HTTP/1.1\r\nX-Room-Token: private\r\n\r\n",404)]{
   let listener=TcpListener::bind("127.0.0.1:0").unwrap();let mut client=TcpStream::connect(listener.local_addr().unwrap()).unwrap();let h=host.clone();let thread=thread::spawn(move||serve(listener.accept().unwrap().0,&h).unwrap());client.write_all(request.as_bytes()).unwrap();let mut response=String::new();client.read_to_string(&mut response).unwrap();thread.join().unwrap();assert!(response.starts_with(&format!("HTTP/1.1 {expected}")));
  }
 }
 #[test]fn the_host_counts_each_guest_once(){
  let host=Arc::new(Host{clock:Mutex::new(Clock::new(RoomState::default())),token:"private".into(),stopped:AtomicBool::new(false),child:Mutex::new(None)});
  for guest in ["aa11","bb22","aa11","zz-not-hex",""]{
   let listener=TcpListener::bind("127.0.0.1:0").unwrap();let mut client=TcpStream::connect(listener.local_addr().unwrap()).unwrap();let h=host.clone();let thread=thread::spawn(move||serve(listener.accept().unwrap().0,&h).unwrap());
   client.write_all(format!("GET /state HTTP/1.1\r\nX-Room-Token: private\r\nX-Room-Guest: {guest}\r\n\r\n").as_bytes()).unwrap();let mut response=String::new();client.read_to_string(&mut response).unwrap();thread.join().unwrap();
  }
  // Two named guests, and the two without a usable id count as one anonymous guest.
  assert_eq!(listeners(&mut host.clock.lock().unwrap()),3);
 }

 #[test]fn a_reaction_reaches_everybody_and_is_only_one_of_the_signs(){
  let host=Arc::new(Host{clock:Mutex::new(Clock::new(RoomState{id:"fixture0001".into(),film:true,..Default::default()})),token:"private".into(),stopped:AtomicBool::new(false),child:Mutex::new(None)});
  let mut last=String::new();
  for sign in ["3","200","<b>",""]{
   let listener=TcpListener::bind("127.0.0.1:0").unwrap();let mut client=TcpStream::connect(listener.local_addr().unwrap()).unwrap();let h=host.clone();let thread=thread::spawn(move||serve(listener.accept().unwrap().0,&h).unwrap());
   client.write_all(format!("GET /state HTTP/1.1\r\nX-Room-Token: private\r\nX-Room-Guest: aa11bb22\r\nX-Room-Wave: {sign}\r\n\r\n").as_bytes()).unwrap();last.clear();client.read_to_string(&mut last).unwrap();thread.join().unwrap();
  }
  let packet:Packet=serde_json::from_str(last.split("\r\n\r\n").nth(1).unwrap()).unwrap();
  assert!(packet.state.film);assert_eq!(packet.waves.iter().map(|one|(one.n,one.sign,one.who.as_str())).collect::<Vec<_>>(),[(1,3,"aa11bb")]);
  let mut clock=host.clock.lock().unwrap();for _ in 0..40{clock.wave(1,"host");}assert_eq!(clock.waves.len(),WAVES);assert_eq!(clock.waves.last().unwrap().n,41);
 }
 #[test]fn an_older_host_without_films_or_reactions_is_still_understood(){
  let packet:Packet=serde_json::from_str(r#"{"state":{"id":"fixture0001","title":"x","position":3.5,"playing":true},"age_ms":10}"#).unwrap();assert!(!packet.state.film);assert!(packet.waves.is_empty());
 }

 #[test]fn the_sound_of_the_leader_is_one_word_and_a_sane_speed(){
  let of=|mood:&str,rate:f64|{let s=checked(RoomState{mood:mood.into(),rate,..Default::default()}).unwrap();(s.mood,s.rate)};
  assert_eq!(of("slowed",1.25),("slowed".into(),1.25));assert_eq!(of("8d",0.5),("8d".into(),0.5));
  assert_eq!(of("<script>",9.),(String::new(),1.));assert_eq!(of("averyverylongword",f64::NAN),(String::new(),1.));
  let old:Packet=serde_json::from_str(r#"{"state":{"id":"fixture0001","position":3.5,"playing":true},"age_ms":10}"#).unwrap();let old=checked(old.state).unwrap();assert_eq!((old.mood.as_str(),old.rate),("",1.));
 }
 #[test]fn the_host_knows_who_cannot_take_over_the_speed(){
  let host=Arc::new(Host{clock:Mutex::new(Clock::new(checked(RoomState{id:"fixture0001".into(),mood:"slowed".into(),..Default::default()}).unwrap())),token:"private".into(),stopped:AtomicBool::new(false),child:Mutex::new(None)});
  let mut last=String::new();
  for (guest,sound) in [("aa11","X-Room-Sound: 1\r\n"),("bb22","")]{
   let listener=TcpListener::bind("127.0.0.1:0").unwrap();let mut client=TcpStream::connect(listener.local_addr().unwrap()).unwrap();let h=host.clone();let thread=thread::spawn(move||serve(listener.accept().unwrap().0,&h).unwrap());
   client.write_all(format!("GET /state HTTP/1.1\r\nX-Room-Token: private\r\nX-Room-Guest: {guest}\r\n{sound}\r\n").as_bytes()).unwrap();last.clear();client.read_to_string(&mut last).unwrap();thread.join().unwrap();
  }
  let packet:Packet=serde_json::from_str(last.split("\r\n\r\n").nth(1).unwrap()).unwrap();assert_eq!((packet.state.mood.as_str(),packet.state.rate),("slowed",1.));
  let mut clock=host.clock.lock().unwrap();assert_eq!(listeners(&mut clock),2);assert_eq!(clock.guests.values().filter(|(_,sound)|!sound).count(),1);
 }

 // Opt-in network smoke check: never contacts Cloudflare in the normal suite.
 #[test]fn live_tunnel_roundtrip_when_explicitly_requested(){
  let Some(dir)=std::env::var_os("DEVILOAD_ROOM_NETWORK_TEST") else{return;};
  struct Cleanup;impl Drop for Cleanup{fn drop(&mut self){stop();}}let _cleanup=Cleanup;
  let state=RoomState{id:"fixture0001".into(),title:"Room transport test".into(),position:12.,playing:true,..Default::default()};
  let link=start_host(Path::new(&dir),state).expect("start room");let (url,token)=connection(&link).unwrap();
  fs::write(Path::new(&dir).join("test-host.txt"),url::Url::parse(&url).unwrap().host_str().unwrap()).unwrap();
  let mut packet=None;
  for _ in 0..12{if let Ok(response)=room_request(&url,&token,None){eprintln!("room response {}",response.status());if response.status().is_success(){packet=response.json::<Packet>().ok();if packet.is_some(){break;}}}thread::sleep(Duration::from_secs(1));}
  if packet.is_none(){if let Err(error)=client().unwrap().get(&url).header("X-Room-Token",&token).send(){eprintln!("room network failure: {error}");}}
  let packet=packet.expect("read room through public tunnel");assert_eq!(packet.state.id,"fixture0001");assert_eq!(packet.state.position,12.);assert!(packet.state.playing);
  assert!(room_request(&url,"wrong-invitation",None).is_err());
 }
}
