use discord_rich_presence::{activity::StatusDisplayType, DiscordIpc, DiscordIpcClient};
use serde::Deserialize;
use serde_json::{json, Value};
use std::{sync::{Arc, Mutex, OnceLock}, thread, time::{Duration, Instant, SystemTime, UNIX_EPOCH}};

// Public application identifier, shared by every installation. No account tokens.
const APPLICATION_ID: &str = include_str!("../discord-application-id.txt");

#[derive(Clone, Default, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Presence {
    enabled: bool,
    playing: bool,
    private_session: bool,
    #[serde(default)] title: String,
    #[serde(default)] artist: String,
    #[serde(default)] image: String,
    #[serde(default)] position: f64,
    #[serde(default)] duration: f64,
}

fn configured() -> bool {
    let id = APPLICATION_ID.trim();
    (17..=20).contains(&id.len()) && id.bytes().all(|c| c.is_ascii_digit())
}

fn clean(value: &str) -> String {
    let mut result = String::new();
    for c in value.trim().chars().filter(|c| !c.is_control()) {
        if result.len() + c.len_utf8() > 120 { break; }
        result.push(c);
    }
    result
}

// Discord refuses the whole status (error 4000) when one of its lines is shorter than two characters. An empty line
// is left out; a title of one letter is made longer by a space that has no width.
fn line(value: &str) -> Option<String> {
    let mut text = clean(value);
    match text.chars().count() { 0 => None, 1 => { text.push('\u{200b}'); Some(text) }, _ => Some(text) }
}

fn activity(value: &Presence, now: i64) -> Value {
    let Some(title) = line(&value.title) else { return Value::Null };
    if !value.enabled || !value.playing || value.private_session { return Value::Null; }
    let image = url::Url::parse(&value.image).ok().filter(|url| url.scheme() == "https" && url.username().is_empty() && url.password().is_none() && url.port().is_none()
        && matches!(url.host_str(), Some("i.ytimg.com" | "lh3.googleusercontent.com" | "yt3.googleusercontent.com")) && value.image.len() <= 512);
    // Discord uses the application name in compact statuses by default. The
    // documented Details display type selects the song without renaming the app.
    let mut result = json!({"type": 2, "status_display_type": StatusDisplayType::Details, "details": title,
        "assets":{"large_image":image.as_ref().map(|url| url.as_str()).unwrap_or("download"),"large_text":"Devil Music","small_image":"download","small_text":"Deviload"}});
    if let Some(artist) = line(&value.artist) { result["state"] = json!(artist); }
    if value.duration.is_finite() && value.position.is_finite() && value.duration > 0.0 && value.position >= 0.0 {
        let duration = value.duration.min(86400.0);
        let start = now - (value.position.min(duration) * 1000.0) as i64;
        result["timestamps"] = json!({"start": start, "end": start + (duration * 1000.0) as i64});
    }
    result
}

fn activity_command(next: &Value, sequence: u64) -> Value {
    json!({"cmd":"SET_ACTIVITY","args":{"pid":std::process::id(),"activity":next},"nonce":sequence.to_string()})
}

#[derive(Debug, PartialEq)]
enum Answer { Shown, Refused, Lost }

// A refused status is an answer, not a broken connection: the line stays open for the next song, and the song before it
// is taken off, so that friends do not see a wrong one.
fn tell(connection: &mut impl DiscordIpc, next: &Value, sequence: &mut u64) -> Answer {
    let mut ask = |activity: &Value| {
        *sequence += 1;
        connection.send(activity_command(activity, *sequence), 1).and_then(|_| connection.recv())
    };
    match ask(next) {
        Ok((1, reply)) if reply["evt"] != "ERROR" => Answer::Shown,
        Ok((1, _)) => if matches!(ask(&Value::Null), Ok((1, _))) { Answer::Refused } else { Answer::Lost },
        _ => Answer::Lost,
    }
}

struct Latest { value: Presence, updated: Instant }
static LATEST: OnceLock<Arc<Mutex<Latest>>> = OnceLock::new();

// One worker and one replaceable snapshot: Discord never runs on the audio/UI thread.
fn worker(latest: Arc<Mutex<Latest>>) {
    let mut client: Option<DiscordIpcClient> = None;
    let mut last = Value::Null;
    let mut retry = Instant::now();
    let mut sequence = 0u64;
    let mut sent = Instant::now() - Duration::from_secs(30);
    loop {
        thread::sleep(Duration::from_secs(2));
        let value = {
            let state = latest.lock().unwrap();
            if state.updated.elapsed() > Duration::from_secs(45) { Presence::default() } else {
                let mut value = state.value.clone();
                if value.playing { value.position += state.updated.elapsed().as_secs_f64(); }
                value
            }
        };
        let now = SystemTime::now().duration_since(UNIX_EPOCH).unwrap_or_default().as_millis() as i64;
        let next = activity(&value, now);
        if next.is_null() {
            if let Some(mut connection) = client.take() { let _ = connection.clear_activity(); let _ = connection.close(); }
            last = Value::Null;
            continue;
        }
        if client.is_none() {
            if Instant::now() < retry { continue; }
            retry = Instant::now() + Duration::from_secs(15);
            let mut connection = DiscordIpcClient::new(APPLICATION_ID.trim());
            // Validate READY rather than treating any handshake response as success.
            let ready = connection.connect_ipc().and_then(|_| connection.send(json!({"v":1,"client_id":APPLICATION_ID.trim()}), 0))
                .and_then(|_| connection.recv());
            if !matches!(ready, Ok((1, ref reply)) if reply["evt"] == "READY") { continue; }
            client = Some(connection);
        }
        // The frontend supplies a snapshot every 15 seconds. Small clock jitter is ignored.
        let same_track = next["details"] == last["details"] && next["state"] == last["state"] && next["assets"] == last["assets"];
        let same_time = (next["timestamps"]["start"].as_i64().unwrap_or(0) - last["timestamps"]["start"].as_i64().unwrap_or(0)).abs() < 2000;
        if sent.elapsed() < Duration::from_secs(5) || (same_track && same_time && sent.elapsed() < Duration::from_secs(15)) { continue; }
        match tell(client.as_mut().unwrap(), &next, &mut sequence) {
            Answer::Shown | Answer::Refused => { last = next; sent = Instant::now(); }
            Answer::Lost => { client = None; last = Value::Null; retry = Instant::now() + Duration::from_secs(15); }
        }
    }
}

#[tauri::command]
pub fn music_presence(window: tauri::WebviewWindow, presence: Presence) -> bool { window.label() == "main" && show(presence) }

pub(crate) fn show(mut presence: Presence) -> bool {
    if !configured() { return false; }
    presence.title = clean(&presence.title);
    presence.artist = clean(&presence.artist);
    if !presence.enabled || presence.private_session { presence = Presence::default(); }
    if !presence.enabled && LATEST.get().is_none() { return true; }
    let latest = LATEST.get_or_init(|| {
        let state = Arc::new(Mutex::new(Latest { value: Presence::default(), updated: Instant::now() }));
        let worker_state = state.clone();
        thread::spawn(move || worker(worker_state));
        state
    });
    *latest.lock().unwrap() = Latest { value: presence, updated: Instant::now() };
    true
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn presence_clears_on_pause_disable_and_private_session() {
        let mut p = Presence { enabled:true, playing:true, title:"Song".into(), ..Default::default() };
        assert!(!activity(&p, 100000).is_null());
        p.private_session = true; assert!(activity(&p, 100000).is_null());
        p.private_session = false; p.playing = false; assert!(activity(&p, 100000).is_null());
        p.playing = true; p.enabled = false; assert!(activity(&p, 100000).is_null());
    }
    #[test]
    fn presence_bounds_metadata_and_builds_seek_timestamps() {
        let p = Presence { enabled:true, playing:true, title:"🔥".repeat(100), artist:"A\nB".into(), position:30.0, duration:180.0, ..Default::default() };
        let a = activity(&p, 1000000);
        assert_eq!(a["timestamps"], json!({"start":970000,"end":1150000}));
        assert!(a["details"].as_str().unwrap().len() <= 120);
        assert_eq!(a["state"], "AB");
        assert_eq!(a["type"], 2);
    }
    #[test]
    fn a_line_discord_would_refuse_is_left_out_or_made_longer() {
        let song = |title: &str, artist: &str| activity(&Presence { enabled:true, playing:true, title:title.into(), artist:artist.into(), ..Default::default() }, 100000);
        for nobody in ["", "  ", "\n"] {
            let a = song("SPRITE", nobody);
            assert_eq!(a["details"], "SPRITE");
            assert!(a.get("state").is_none());
        }
        let short = song(" X ", "Y");
        assert_eq!(short["details"], "X\u{200b}"); assert_eq!(short["state"], "Y\u{200b}");
        let two = song("IV", "U2");
        assert_eq!(two["details"], "IV"); assert_eq!(two["state"], "U2");
        assert!(song(" ", "Artist").is_null());
    }
    #[test]
    fn a_refused_status_keeps_the_connection_and_takes_the_old_song_off() {
        type Said<T> = Result<T, discord_rich_presence::error::Error>;
        struct Talk { sent: Vec<u8>, answers: std::io::Cursor<Vec<u8>> }
        impl DiscordIpc for Talk {
            fn get_client_id(&self) -> &str { "test" }
            fn connect_ipc(&mut self) -> Said<()> { unreachable!() }
            fn write(&mut self, bytes: &[u8]) -> Said<()> { self.sent.extend_from_slice(bytes); Ok(()) }
            fn read(&mut self, buffer: &mut [u8]) -> Said<()> { std::io::Read::read_exact(&mut self.answers, buffer).map_err(discord_rich_presence::error::Error::ReadError) }
            fn close(&mut self) -> Said<()> { Ok(()) }
        }
        let talk = |answers: &[(u32, Value)]| Talk { sent: vec![], answers: std::io::Cursor::new(answers.iter().flat_map(|(op, answer)| {
            let text = answer.to_string().into_bytes();
            [op.to_le_bytes().to_vec(), (text.len() as u32).to_le_bytes().to_vec(), text].concat()
        }).collect()) };
        let sent = |talk: &Talk| {
            let (mut left, mut all) = (&talk.sent[..], Vec::<Value>::new());
            while !left.is_empty() {
                let end = 8 + u32::from_le_bytes(left[4..8].try_into().unwrap()) as usize;
                all.push(serde_json::from_slice(&left[8..end]).unwrap()); left = &left[end..];
            }
            all
        };
        let (fine, refused) = (json!({"cmd":"SET_ACTIVITY","evt":null}), json!({"cmd":"SET_ACTIVITY","evt":"ERROR","data":{"code":4000}}));
        let (song, mut sequence) = (json!({"details":"Song"}), 0);

        let mut good = talk(&[(1, fine.clone())]);
        assert_eq!(tell(&mut good, &song, &mut sequence), Answer::Shown);
        assert_eq!(sent(&good).len(), 1);

        let mut bad = talk(&[(1, refused.clone()), (1, fine)]);
        assert_eq!(tell(&mut bad, &song, &mut sequence), Answer::Refused);
        let said = sent(&bad);
        assert_eq!(said.len(), 2);
        assert_eq!(said[0]["args"]["activity"], song); assert!(said[1]["args"]["activity"].is_null());
        assert_eq!((said[0]["nonce"].as_str(), said[1]["nonce"].as_str()), (Some("2"), Some("3")));

        assert_eq!(tell(&mut talk(&[(2, json!({"code":4000}))]), &song, &mut sequence), Answer::Lost);
        assert_eq!(tell(&mut talk(&[]), &song, &mut sequence), Answer::Lost);
        assert_eq!(tell(&mut talk(&[(1, refused)]), &song, &mut sequence), Answer::Lost);
    }
    #[test]
    fn compact_status_selects_song_details_and_preserves_the_profile_card() {
        let p = Presence { enabled:true, playing:true, title:"Around the World".into(), artist:"Daft Punk".into(),
            image:"https://i.ytimg.com/vi/test/default.jpg".into(),position:30.0,duration:180.0,..Default::default() };
        let a = activity(&p, 1000000);
        // Discord's Status Display Types: Name=0, State=1, Details=2.
        assert_eq!(a["status_display_type"], 2);
        assert_eq!(a["details"], "Around the World");assert_eq!(a["state"], "Daft Punk");assert_eq!(a["type"], 2);
        assert!(a.get("name").is_none() && a.get("application_id").is_none());
        assert_eq!(a["assets"],json!({"large_image":"https://i.ytimg.com/vi/test/default.jpg","large_text":"Devil Music","small_image":"download","small_text":"Deviload"}));
        assert_eq!(a["timestamps"],json!({"start":970000,"end":1150000}));
    }
    #[test]
    fn actual_ipc_frame_keeps_the_compact_status_field_in_set_activity() {
        // Exercise the pinned crate's real send/serialization path without
        // connecting to Discord or changing the developer's actual presence.
        #[derive(Default)]
        struct CapturedIpc(Vec<u8>);
        impl DiscordIpc for CapturedIpc {
            fn get_client_id(&self)->&str {"test"}
            fn connect_ipc(&mut self)->Result<(),discord_rich_presence::error::Error> {unreachable!()}
            fn write(&mut self,bytes:&[u8])->Result<(),discord_rich_presence::error::Error> {self.0.extend_from_slice(bytes);Ok(())}
            fn read(&mut self,_:&mut[u8])->Result<(),discord_rich_presence::error::Error> {unreachable!()}
            fn close(&mut self)->Result<(),discord_rich_presence::error::Error> {Ok(())}
        }
        let p=Presence {enabled:true,playing:true,title:"Track B".into(),artist:"Artist B".into(),..Default::default()};
        let mut capture=CapturedIpc::default();capture.send(activity_command(&activity(&p,1000000),7),1).unwrap();
        assert_eq!(u32::from_le_bytes(capture.0[..4].try_into().unwrap()),1);
        assert_eq!(u32::from_le_bytes(capture.0[4..8].try_into().unwrap()) as usize,capture.0.len()-8);
        let frame:Value=serde_json::from_slice(&capture.0[8..]).unwrap();
        assert_eq!(frame["cmd"],"SET_ACTIVITY");assert_eq!(frame["nonce"],"7");assert_eq!(frame["args"]["pid"],std::process::id());
        assert_eq!(frame["args"]["activity"]["status_display_type"],2);
        assert_eq!(frame["args"]["activity"]["details"],"Track B");assert_eq!(frame["args"]["activity"]["state"],"Artist B");
        assert!(frame["args"]["activity"].get("statusDisplayType").is_none());
    }
}
