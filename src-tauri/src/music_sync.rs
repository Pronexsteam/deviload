//! Syncing the music library with Devil Music on an iPhone over the home Wi-Fi. Opt-in and short-lived, like the
//! phone remote (music_remote.rs) and independent from it: the page starts it with the current music profile, the
//! QR code it shows carries this computer's LAN address and a one-time token, and the iPhone app then
//!  - reads the profile (GET /profile) and merges it into its own library,
//!  - sends its liked songs and playlists back as a collection (POST /collection, the `devil-music-collection`
//!    format the page already merges without replacing anything).
//! Every request needs the token; browsers are refused (no Origin header is accepted) and the Host must be this
//! address, so a web page on the network cannot read the library. The session ends after the iPhone has sent its
//! collection, after ten minutes, or when the page stops it.
use rand::RngCore;
use serde::Serialize;
use std::{collections::HashMap, io::{Read, Write}, net::{TcpListener, TcpStream}, sync::{atomic::{AtomicBool, Ordering}, Arc, Mutex, OnceLock}, thread, time::{Duration, Instant}};
use tauri::Emitter;

const LIFETIME: Duration = Duration::from_secs(600);
const BODY_LIMIT: usize = 16 * 1024 * 1024;
const RECEIVED: &str = "music-sync-received";

struct Session { token: String, authority: String, profile: Vec<u8>, started: Instant }
struct Hub { session: Mutex<Session>, stopped: AtomicBool }
static HUB: OnceLock<Mutex<Option<Arc<Hub>>>> = OnceLock::new();
fn slot() -> &'static Mutex<Option<Arc<Hub>>> { HUB.get_or_init(|| Mutex::new(None)) }
fn active(hub: &Hub) -> bool { !hub.stopped.load(Ordering::Relaxed) && hub.session.lock().unwrap().started.elapsed() < LIFETIME }

#[derive(Serialize)]
pub struct SyncStatus {
    /// What the QR code holds: `devilmusic://sync?host=<address:port>&token=<hex>`.
    link: String,
}

fn link(session: &Session) -> String { format!("devilmusic://sync?host={}&token={}", session.authority, session.token) }

/// Starts (or restarts) a sync session serving `profile`, the page's current music profile (JSON).
#[tauri::command]
pub fn music_sync_start(app: tauri::AppHandle, window: tauri::WebviewWindow, profile: String) -> Result<SyncStatus, String> {
    if window.label() != "main" { return Err("Unavailable window".into()); }
    begin(profile, move |text| app.emit_to("main", RECEIVED, text).map_err(|e| e.to_string()))
}

/// The session itself; `received` takes what the iPhone sends back.
pub(crate) fn begin(profile: String, received: impl Fn(String) -> Result<(), String> + Send + 'static) -> Result<SyncStatus, String> {
    if profile.len() > BODY_LIMIT || serde_json::from_str::<serde_json::Value>(&profile).ok().and_then(|v| v["format"].as_str().map(str::to_owned)).as_deref() != Some("devil-music-profile") {
        return Err("Invalid music profile.".into());
    }
    let mut stored = slot().lock().unwrap();
    if let Some(old) = stored.take() { old.stopped.store(true, Ordering::Relaxed); }
    let ip = crate::share::lan_address()?;
    let listener = TcpListener::bind((ip, 0)).map_err(|e| e.to_string())?;
    listener.set_nonblocking(true).map_err(|e| e.to_string())?;
    let authority = listener.local_addr().map_err(|e| e.to_string())?.to_string();
    let mut bytes = [0u8; 32];
    rand::rng().fill_bytes(&mut bytes);
    let token = bytes.iter().map(|b| format!("{b:02x}")).collect();
    let hub = Arc::new(Hub { session: Mutex::new(Session { token, authority, profile: profile.into_bytes(), started: Instant::now() }), stopped: AtomicBool::new(false) });
    let worker = hub.clone();
    thread::spawn(move || {
        // One request at a time; the session is short and has one client.
        while active(&worker) {
            match listener.accept() {
                Ok((stream, _)) => { let _ = serve(stream, &worker, &received); }
                Err(e) if e.kind() == std::io::ErrorKind::WouldBlock => thread::sleep(Duration::from_millis(40)),
                Err(_) => break,
            }
        }
        worker.stopped.store(true, Ordering::Relaxed);
    });
    let status = SyncStatus { link: link(&hub.session.lock().unwrap()) };
    *stored = Some(hub);
    Ok(status)
}

#[tauri::command]
pub fn music_sync_stop(window: tauri::WebviewWindow) -> Result<(), String> {
    if window.label() != "main" { return Err("Unavailable window".into()); }
    end();
    Ok(())
}
pub(crate) fn end() { if let Some(hub) = slot().lock().unwrap().take() { hub.stopped.store(true, Ordering::Relaxed); } }

struct Request { method: String, path: String, headers: HashMap<String, String>, body: Vec<u8> }

fn read_request(stream: &mut TcpStream) -> std::io::Result<Request> {
    let start = Instant::now();
    let mut head = Vec::new();
    let mut byte = [0];
    while !head.ends_with(b"\r\n\r\n") {
        if head.len() >= 8192 || start.elapsed() > Duration::from_secs(3) { return Err(std::io::ErrorKind::InvalidData.into()); }
        stream.read_exact(&mut byte)?;
        head.push(byte[0]);
    }
    let text = std::str::from_utf8(&head).map_err(|_| std::io::ErrorKind::InvalidData)?;
    let mut lines = text.split("\r\n");
    let parts: Vec<_> = lines.next().unwrap_or("").split_whitespace().collect();
    if parts.len() != 3 || parts[2] != "HTTP/1.1" { return Err(std::io::ErrorKind::InvalidData.into()); }
    let mut headers = HashMap::new();
    for line in lines.filter(|l| !l.is_empty()) {
        let (key, value) = line.split_once(':').ok_or(std::io::ErrorKind::InvalidData)?;
        if headers.insert(key.trim().to_ascii_lowercase(), value.trim().to_string()).is_some() { return Err(std::io::ErrorKind::InvalidData.into()); }
    }
    if headers.contains_key("transfer-encoding") { return Err(std::io::ErrorKind::InvalidData.into()); }
    let length = headers.get("content-length").map(|v| v.parse::<usize>()).transpose().map_err(|_| std::io::ErrorKind::InvalidData)?.unwrap_or(0);
    if length > BODY_LIMIT { return Err(std::io::ErrorKind::InvalidData.into()); }
    let mut body = vec![0; length];
    stream.read_exact(&mut body)?;
    Ok(Request { method: parts[0].to_string(), path: parts[1].to_string(), headers, body })
}

fn respond(stream: &mut TcpStream, code: u16, kind: &str, body: &[u8]) -> std::io::Result<()> {
    write!(stream, "HTTP/1.1 {code} Response\r\nContent-Type: {kind}\r\nContent-Length: {}\r\nConnection: close\r\nCache-Control: no-store\r\nX-Content-Type-Options: nosniff\r\n\r\n", body.len())?;
    stream.write_all(body)
}

fn serve(mut stream: TcpStream, hub: &Hub, received: &dyn Fn(String) -> Result<(), String>) -> std::io::Result<()> {
    stream.set_nonblocking(false)?;
    stream.set_read_timeout(Some(Duration::from_secs(10)))?;
    stream.set_write_timeout(Some(Duration::from_secs(10)))?;
    let request = match read_request(&mut stream) { Ok(request) => request, Err(_) => return respond(&mut stream, 400, "text/plain", b"Invalid request") };
    if !active(hub) { return respond(&mut stream, 410, "text/plain", b"Sync ended"); }
    let (token, authority, profile) = {
        let session = hub.session.lock().unwrap();
        (session.token.clone(), session.authority.clone(), session.profile.clone())
    };
    // Only the iPhone app: the right host, no browser origin, the session's token.
    if request.headers.get("host") != Some(&authority) || request.headers.contains_key("origin") || request.headers.get("x-sync-token") != Some(&token) {
        return respond(&mut stream, 403, "text/plain", b"Forbidden");
    }
    match (request.method.as_str(), request.path.as_str()) {
        ("GET", "/profile") => respond(&mut stream, 200, "application/json", &profile),
        ("POST", "/collection") => {
            if request.headers.get("content-type").map(String::as_str) != Some("application/json") { return respond(&mut stream, 415, "text/plain", b"JSON only"); }
            let text = match String::from_utf8(request.body) { Ok(text) => text, Err(_) => return respond(&mut stream, 400, "text/plain", b"Invalid collection") };
            let valid = serde_json::from_str::<serde_json::Value>(&text).is_ok_and(|value| value["format"] == "devil-music-collection" && value["version"] == 1);
            if !valid { return respond(&mut stream, 400, "text/plain", b"Invalid collection"); }
            if received(text).is_err() { return respond(&mut stream, 503, "text/plain", b"Unavailable"); }
            // One exchange per QR code.
            hub.stopped.store(true, Ordering::Relaxed);
            respond(&mut stream, 200, "application/json", b"{}")
        }
        _ => respond(&mut stream, 404, "text/plain", b"Not found"),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn hub(listener: &TcpListener) -> Arc<Hub> {
        let authority = listener.local_addr().unwrap().to_string();
        Arc::new(Hub { session: Mutex::new(Session { token: "secret-token".into(), authority, profile: br#"{"format":"devil-music-profile"}"#.to_vec(), started: Instant::now() }), stopped: AtomicBool::new(false) })
    }

    fn call(listener: &TcpListener, hub: &Hub, received: &dyn Fn(String) -> Result<(), String>, request: String) -> String {
        let address = listener.local_addr().unwrap();
        let client = thread::spawn(move || {
            let mut stream = TcpStream::connect(address).unwrap();
            stream.write_all(request.as_bytes()).unwrap();
            let mut answer = String::new();
            let _ = stream.read_to_string(&mut answer);
            answer
        });
        let (stream, _) = listener.accept().unwrap();
        serve(stream, hub, received).unwrap();
        client.join().unwrap()
    }

    #[test]
    fn the_library_is_served_only_with_the_token_to_the_app() {
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        let hub = hub(&listener);
        let host = listener.local_addr().unwrap().to_string();
        let none = |_: String| -> Result<(), String> { panic!("nothing is received") };
        let get = |extra: &str| format!("GET /profile HTTP/1.1\r\nHost: {host}\r\n{extra}\r\n");
        assert!(call(&listener, &hub, &none, get("")).starts_with("HTTP/1.1 403"));
        assert!(call(&listener, &hub, &none, get("X-Sync-Token: wrong\r\n")).starts_with("HTTP/1.1 403"));
        assert!(call(&listener, &hub, &none, get("X-Sync-Token: secret-token\r\nOrigin: http://evil.test\r\n")).starts_with("HTTP/1.1 403"));
        assert!(call(&listener, &hub, &none, "GET /profile HTTP/1.1\r\nHost: evil.test\r\nX-Sync-Token: secret-token\r\n\r\n".into()).starts_with("HTTP/1.1 403"));
        let answer = call(&listener, &hub, &none, get("X-Sync-Token: secret-token\r\n"));
        assert!(answer.starts_with("HTTP/1.1 200") && answer.ends_with(r#"{"format":"devil-music-profile"}"#));
        assert!(call(&listener, &hub, &none, format!("GET /../secret HTTP/1.1\r\nHost: {host}\r\nX-Sync-Token: secret-token\r\n\r\n")).starts_with("HTTP/1.1 404"));
    }

    #[test]
    fn one_valid_collection_is_received_and_ends_the_session() {
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        let hub = hub(&listener);
        let host = listener.local_addr().unwrap().to_string();
        let got = Mutex::new(Vec::new());
        let received = |text: String| -> Result<(), String> { got.lock().unwrap().push(text); Ok(()) };
        let post = |body: &str, kind: &str| format!("POST /collection HTTP/1.1\r\nHost: {host}\r\nX-Sync-Token: secret-token\r\nContent-Type: {kind}\r\nContent-Length: {}\r\n\r\n{body}", body.len());
        assert!(call(&listener, &hub, &received, post("{\"format\":\"other\"}", "application/json")).starts_with("HTTP/1.1 400"));
        assert!(call(&listener, &hub, &received, post("{}", "text/plain")).starts_with("HTTP/1.1 415"));
        let collection = r#"{"format":"devil-music-collection","version":1,"favorites":[],"playlists":[]}"#;
        assert!(call(&listener, &hub, &received, post(collection, "application/json")).starts_with("HTTP/1.1 200"));
        assert_eq!(got.lock().unwrap().as_slice(), [collection.to_owned()]);
        assert!(call(&listener, &hub, &received, post(collection, "application/json")).starts_with("HTTP/1.1 410"));
    }

    #[test]
    fn sessions_expire() {
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        let hub = hub(&listener);
        let Some(old) = Instant::now().checked_sub(LIFETIME) else { return };
        hub.session.lock().unwrap().started = old;
        assert!(!active(&hub));
    }
}
