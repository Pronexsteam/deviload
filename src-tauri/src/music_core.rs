//! Deviload's music without a window, for the Qt player: requests come in on stdin and answers go out on stdout,
//! one JSON object a line. Built only with the "music-core" feature; the app itself never contains it.
use serde_json::{json, Value};
use std::io::{BufRead, Write};
use std::sync::atomic::{AtomicU64, Ordering};

static LISTENING: AtomicU64 = AtomicU64::new(0);

fn answer(id: &Value, result: Result<Value, String>) {
    let line = match result {
        Ok(data) => json!({"id": id, "data": data}),
        Err(error) => json!({"id": id, "error": error}),
    };
    let mut out = std::io::stdout().lock();
    let _ = writeln!(out, "{line}").and_then(|_| out.flush());
}

/// Something happened that nobody asked about just now: a button on the phone.
fn tell(event: &str, data: Value) {
    let mut out = std::io::stdout().lock();
    let _ = writeln!(out, "{}", json!({"event": event, "data": data})).and_then(|_| out.flush());
}

fn library() -> Result<std::path::PathBuf, String> {
    let dir = std::path::PathBuf::from(std::env::var_os("DEVILMUSIC_CACHE").ok_or("No folder for the music data")?);
    std::fs::create_dir_all(&dir).map_err(|e| e.to_string())?;
    Ok(dir)
}
// Deviload's own folder, when it is installed for this person.
pub(crate) fn deviload() -> Option<std::path::PathBuf> { std::env::var_os("DEVILMUSIC_DEVILOAD").map(std::path::PathBuf::from).or_else(|| dirs::data_dir().map(|dir| dir.join("com.deviload.desktop"))).filter(|dir| dir.is_dir()) }
/// The listener's own YouTube sign-in, when there is one.
#[cfg_attr(test, allow(dead_code))]
pub(crate) fn youtube_session() -> Option<std::path::PathBuf> { crate::account_window::youtube_session(&library().ok()?.with_file_name("accounts"), deviload().as_deref()) }
// The room helper Deviload has already downloaded serves here too; its checksum is verified either way.
fn room_folder() -> Result<std::path::PathBuf, String> { Ok(deviload().filter(|dir| dir.join("engines").join(crate::music_room::HELPER).is_file()).unwrap_or(library()?)) }

fn scrobble(command: &str, args: &Value, proxy: &str) -> Result<Value, String> {
    use crate::music_scrobble as service;
    let dir = library()?;
    let text = |name: &str| args[name].as_str().unwrap_or("").to_owned();
    match command {
        "scrobbleStatus" => Ok(service::status(&dir)),
        "scrobbleToken" => service::connect_listenbrainz(&dir, &text("token"), proxy),
        "scrobbleBegin" => service::begin_lastfm(&dir, proxy).map(|url| json!(url)),
        "scrobbleFinish" => service::finish_lastfm(&dir, proxy),
        "scrobbleDrop" => service::disconnect(&dir, &text("service")),
        "scrobbleNow" => { if let Some(listen) = service::checked(args, false) { service::now_playing(&dir, &listen, proxy); } Ok(Value::Null) }
        "scrobbleAdd" => { if let Some(listen) = service::checked(args, true) { service::queue(&dir, listen)?; service::flush(&dir, proxy); } Ok(service::status(&dir)) }
        _ => Err("Unknown command".into()),
    }
}

/// The moving picture a service publishes for the song, then the collection's clip.
fn living(title: &str, artist: &str, album: &str, duration: f64, proxy: &str) -> Option<Value> {
    let dir = library().ok()?;
    if let Some((kind, file)) = crate::music_motion::sources::find(&dir, title, artist, duration, None, proxy) { return Some(json!({"kind": kind, "path": file})); }
    crate::music_motion::fetch(&dir, title, artist, album, proxy).map(|file| json!({"kind": "clip", "path": file}))
}

fn value<T: serde::Serialize>(result: Result<T, String>) -> Result<Value, String> {
    result.and_then(|data| serde_json::to_value(data).map_err(|_| "Invalid response".into()))
}

/// The song whose saving was called off.
static CALLED_OFF: std::sync::Mutex<String> = std::sync::Mutex::new(String::new());
fn called_off(id: &str) -> bool { CALLED_OFF.lock().is_ok_and(|now| *now == id) }

/// How far a line of yt-dlp's says the download is: "DEVI_PART 1024/4096".
fn part_of(line: &str) -> Option<f64> {
    let (done, whole) = line.trim().strip_prefix("DEVI_PART ")?.split_once('/')?;
    let (done, whole): (f64, f64) = (done.trim().parse().ok()?, whole.trim().parse().ok()?);
    (whole > 0.0 && done >= 0.0).then(|| (done / whole).min(1.0))
}

/// Where a song goes: its file when it is there already, else the first free name: "Song.mp3", "Song (2).mp3".
fn place(folder: &std::path::Path, name: &str, kind: &str, own: impl Fn(&std::path::Path) -> bool) -> (std::path::PathBuf, bool) {
    for n in 1..1000 {
        let file = folder.join(if n == 1 { format!("{name}.{kind}") } else { format!("{name} ({n}).{kind}") });
        if !file.exists() { return (file, false); }
        if own(&file) { return (file, true); }
    }
    (folder.join(format!("{name} {}.{kind}", rand::random::<u32>())), false)
}

/// Whether a saved file says it is this song: yt-dlp writes the address into it.
fn says(file: &std::path::Path, id: &str) -> bool {
    let Ok(ffprobe) = crate::binary("ffprobe") else { return false };
    let mut command = crate::command(&ffprobe);
    command.args(["-v", "error", "-show_entries", "format_tags:stream_tags", "-of", "json"]).arg(file);
    crate::engine_update::json_output_large(&mut command, std::time::Duration::from_secs(20)).is_ok_and(|said| String::from_utf8_lossy(&said.stdout).contains(&format!("watch?v={id}")))
}

/// Saves a song with its cover and names, and answers with the file: the sound just as it came, or made into an MP3.
/// On the way it tells how far it is. What is not ready yet lies aside, never in the listener's own folder.
fn save(id: &str, name: &str, folder: &str, kind: &str, proxy: &str) -> Result<Value, String> {
    const FAILED: &str = "Could not save this song.";
    if id.len() != 11 || !id.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'_' || b == b'-') { return Err("Invalid music request".into()); }
    let folder = std::path::Path::new(folder);
    if !folder.is_absolute() { return Err(FAILED.into()); }
    std::fs::create_dir_all(folder).map_err(|_| FAILED)?;
    // Only what every file system takes; "%" would be read by yt-dlp as a field.
    let clean: String = name.chars().map(|c| if c.is_control() || r#"<>:"/\|?*%"#.contains(c) { ' ' } else { c }).take(150).collect();
    let clean = clean.split_whitespace().collect::<Vec<_>>().join(" ").trim_matches('.').to_owned();
    let clean = if clean.is_empty() { id.to_owned() } else { clean };
    let kind = if kind == "m4a" { "m4a" } else { "mp3" };
    // Another song can have the same name: it is told by its own mark inside the file and gets a number.
    let (file, there) = place(folder, &clean, kind, |file| says(file, id));
    if there { return Ok(json!(file)); }
    if let Ok(mut off) = CALLED_OFF.lock() { off.clear(); }
    let aside = library()?.join("saving").join(id);
    let _ = std::fs::remove_dir_all(&aside);
    std::fs::create_dir_all(&aside).map_err(|_| FAILED)?;
    let done = fetch_song(id, &clean, &aside, kind, proxy).and_then(|()| {
        let made = aside.join(format!("{clean}.{kind}"));
        // Another disk takes a copy instead of a move.
        std::fs::rename(&made, &file).or_else(|_| std::fs::copy(&made, &file).map(|_| ())).map_err(|_| { let _ = std::fs::remove_file(&file); FAILED.to_owned() })
    });
    let _ = std::fs::remove_dir_all(&aside);
    if called_off(id) { return Err("Stopped".into()); }
    done.map(|()| json!(file)).map_err(|error| { eprintln!("{error}"); FAILED.into() })
}

fn fetch_song(id: &str, name: &str, aside: &std::path::Path, kind: &str, proxy: &str) -> Result<(), String> {
    use std::process::Stdio;
    use std::time::{Duration, Instant};
    let mut command = crate::command(&crate::binary("yt-dlp")?);
    command.args(["--ignore-config", "--no-playlist", "--no-warnings", "-q", "-f", "bestaudio[ext=m4a]/bestaudio", "-x", "--audio-format", kind, "--audio-quality", "0", "--embed-metadata", "--embed-thumbnail", "--convert-thumbnails", "jpg"])
        .args(["--newline", "--progress", "--progress-delta", "0.2", "--progress-template", "download:DEVI_PART %(progress.downloaded_bytes)s/%(progress.total_bytes,progress.total_bytes_estimate)s"])
        .arg("--ffmpeg-location").arg(crate::binary("ffmpeg")?)
        .arg("--js-runtimes").arg(format!("deno:{}", crate::binary("deno")?.display()))
        .arg("-o").arg(format!("{}.%(ext)s", aside.join(name).display()));
    if !proxy.is_empty() { command.args(["--proxy", proxy]); }
    command.arg(format!("https://music.youtube.com/watch?v={id}")).stdin(Stdio::null()).stdout(Stdio::piped()).stderr(Stdio::piped());
    #[cfg(unix)] { use std::os::unix::process::CommandExt; command.process_group(0); }
    let mut child = command.spawn().map_err(|e| e.to_string())?;
    crate::child_job::bind(&child);
    let (out, mut err) = (child.stdout.take(), child.stderr.take());
    let song = id.to_owned();
    let told = std::thread::spawn(move || {
        let mut last = -1.0;
        for line in out.into_iter().flat_map(|out| std::io::BufReader::new(out).lines()).map_while(Result::ok) {
            if let Some(part) = part_of(&line) { if part >= 1.0 || part - last >= 0.01 || part < last { last = part; tell("save-part", json!({"id": song, "part": part})); } }
        }
    });
    let trouble = std::thread::spawn(move || { let mut text = Vec::new(); if let Some(err) = err.as_mut() { let _ = std::io::Read::read_to_end(err, &mut text); } String::from_utf8_lossy(&text).into_owned() });
    let end = Instant::now() + Duration::from_secs(300);
    let ended = loop {
        match child.try_wait() {
            Ok(Some(status)) => break Some(status),
            Ok(None) if !called_off(id) && Instant::now() < end => std::thread::sleep(Duration::from_millis(50)),
            _ => { crate::kill_tree(child.id()); let _ = child.kill(); let _ = child.wait(); break None }
        }
    };
    let _ = told.join();
    let trouble = trouble.join().unwrap_or_default();
    if ended.is_some_and(|status| status.success()) { Ok(()) } else { Err(trouble) }
}

/// Serves until stdin closes, that is until the player is gone. The engine it started ends with this process.
pub fn serve() {
    // The same program is also its own sign-in window: "--sign-in youtube <folder>".
    let mut line = std::env::args_os().skip(1);
    if line.next().is_some_and(|word| word == "--sign-in") {
        let (service, dir) = (line.next().unwrap_or_default(), line.next().unwrap_or_default());
        std::process::exit(crate::account_window::window(&service.to_string_lossy(), std::path::Path::new(&dir)));
    }
    // The listener's proxy; the first start in Deviload's place brings Deviload's own (see "deviloadTake").
    let proxy = std::env::var("DEVILMUSIC_PROXY").ok().and_then(|text| crate::model::parse_proxy(&text).ok())
        .or_else(|| library().ok().map(|dir| crate::stored_proxy(&dir.with_file_name("downloads")))).unwrap_or_default();
    if let Ok(mut own) = crate::PROXY.lock() { own.clone_from(&proxy); }
    for line in std::io::stdin().lock().lines().map_while(Result::ok) {
        let Ok(request) = serde_json::from_str::<Value>(&line) else { continue };
        let (id, args) = (request["id"].clone(), request["args"].clone());
        let command = request["command"].as_str().unwrap_or("").to_owned();
        let proxy = crate::PROXY.lock().map(|proxy| proxy.clone()).unwrap_or_default();
        // The order of songs is the order of the clicks, so a song takes its turn here and not on its thread.
        let turn = match command.as_str() {
            "cancel" => { crate::music::music_cancel_stream(args["preserve"].as_bool()); answer(&id, Ok(Value::Null)); continue }
            "stream" => match crate::music::stream_turn(args["id"].as_str().unwrap_or(""), &proxy, args["refresh"] == true, args["preload"] == true) {
                Ok(turn) => Some(turn),
                Err(error) => { answer(&id, Err(error)); continue }
            },
            _ => None,
        };
        std::thread::spawn(move || {
            let text = |name: &str| args[name].as_str().unwrap_or("").to_owned();
            let number = |name: &str| args[name].as_f64().unwrap_or(0.0);
            let language = args["language"].as_str().unwrap_or("en");
            let wait = tauri::async_runtime::block_on::<std::pin::Pin<Box<dyn std::future::Future<Output = Result<Value, String>>>>>;
            let result = match command.as_str() {
                "prepare" => { if proxy.is_empty() { crate::music::prepare_engine(); } Ok(Value::Null) }
                "home" => value(crate::music::home_feed(language, &proxy, None)),
                "catalog" => value(crate::music::catalog_page_for_recovery(&text("kind"), &text("value"), language, &proxy, args["filter"].as_str().unwrap_or("all"), &text("continuation"), &text("params"), None)),
                "suggest" => value(crate::music::suggestions(&text("value"), language, &proxy)),
                "stream" => value(turn.map_or_else(|| Err("Invalid music request".into()), |turn| turn())),
                "lyrics" => crate::music_lyrics::lyrics(&text("title"), &text("artist"), number("duration"), &proxy),
                "lyricsFind" => crate::music_lyrics::versions(&text("query"), &proxy),
                "lyricsOne" => crate::music_lyrics::version(args["id"].as_u64().unwrap_or(0), &proxy),
                "words" => value(Ok(match args["provider"].as_str() {
                    Some("unison") => crate::music_word_lyrics::fetch_unison(&text("videoId"), number("duration"), &proxy),
                    _ => crate::music_word_lyrics::fetch(&text("title"), &text("artist"), &text("album"), number("duration"), &proxy),
                })),
                "clip" => {
                    let (id, height, warm, at, slot, span) = (args["id"].as_str().map(str::to_owned), args["height"].as_u64().map(|h| h as u32), args["warm"].as_bool(), args["at"].as_f64(), args["slot"].as_str().map(str::to_owned), args["span"].as_f64());
                    wait(Box::pin(async move { value(crate::music_engine::music_clip_stream(id, height, warm, at, slot, None, span).await) }))
                }
                "segments" => crate::music_segments::segments(&text("id"), &proxy),
                "translate" => value(crate::music_translate::translate(&serde_json::from_value::<Vec<String>>(args["lines"].clone()).unwrap_or_default(), &text("source"), &text("target"), &proxy).map_err(str::to_owned)),
                "playlist" => crate::music_playlist_import::read_public_playlist(&text("link")),
                "listen" => {
                    // One at a time: a new request, or "hush", ends the one before.
                    let turn = LISTENING.fetch_add(1, Ordering::SeqCst) + 1;
                    let device = text("device");
                    let ear = if args["from"] == "microphone" { crate::music_recognize::Ear::Microphone(&device) } else { crate::music_recognize::Ear::Computer(&device) };
                    crate::music_recognize::capture(ear, 10, |loud| { tell("ear", json!(loud)); LISTENING.load(Ordering::SeqCst) == turn }).map(|(mono, rate)| json!(crate::music_recognize::to_payload(&mono, rate)))
                }
                "listenFile" => crate::music_recognize::decode_file(std::path::Path::new(&text("path"))).map(|sound| json!(sound)),
                "hush" => { LISTENING.fetch_add(1, Ordering::SeqCst); Ok(Value::Null) }
                "others" => { crate::other_audio::follow(args["on"] == true, |playing| tell("others", json!(playing))); Ok(Value::Null) }
                name if name.starts_with("loads") => library().and_then(|dir| crate::section_downloads::call(name, &args, &dir.with_file_name("downloads"), tell)),
                name if name.starts_with("cut") => library().and_then(|dir| crate::section_cut::call(name, &args, &dir.with_file_name("downloads"), deviload().as_deref(), tell)),
                name if name.starts_with("cinema") => crate::section_cinema::call(name, &args, &proxy),
                name if name.starts_with("convert") => library().and_then(|dir| crate::section_convert::call(name, &args, &dir.with_file_name("downloads"), tell)),
                name if name.starts_with("shelf") => library().and_then(|dir| { let own = dir.with_file_name("downloads"); crate::section_library::call(name, &args, &own, deviload().filter(|_| !crate::old_storage::taken(&own)).as_deref(), tell) }),
                "recognize" => value(crate::music_recognize::recognize(&text("uri"), number("samplems") as u32)),
                "motion" => Ok(json!(std::env::var_os("DEVILMUSIC_CACHE").and_then(|dir| crate::music_motion::fetch(std::path::Path::new(&dir), &text("title"), &text("artist"), &text("album"), &proxy)))),
                "living" => Ok(json!(living(&text("title"), &text("artist"), &text("album"), number("duration"), &proxy))),
                "beats" => { let (url, from, length) = (text("url"), number("from"), number("length")); wait(Box::pin(async move { value(crate::music_beats::music_beat_grid(url, from, length).await) })) }
                "pinyin" => Ok(json!(crate::music_pinyin::music_pinyin(text("text")))),
                name if name.starts_with("update") => crate::app_update::call(name, &args, &proxy, tell),
                "engineUpdate" => crate::section_downloads::renew(),
                "proxy" => library().and_then(|dir| match args["proxy"].as_str() {
                    Some(proxy) => crate::keep_proxy(proxy, &dir.with_file_name("downloads")).map(|proxy| json!(proxy)),
                    None => Ok(json!(proxy)),
                }),
                name if name.starts_with("watch") => library().and_then(|dir| crate::section_downloads::watched(name, &args, &dir.with_file_name("downloads"), tell)),
                "syncStart" => crate::music_sync::begin(args["profile"].to_string(), |text| { tell("synced", serde_json::from_str(&text).unwrap_or_default()); Ok(()) }).and_then(|status| value(Ok(status))),
                "syncStop" => { crate::music_sync::end(); Ok(Value::Null) }
                name if name.starts_with("account") => library().and_then(|dir| crate::account_window::call(name, &args, &dir.with_file_name("accounts"), deviload().as_deref(), &proxy)),
                "liked" => library().and_then(|dir| crate::account_window::youtube_session(&dir.with_file_name("accounts"), deviload().as_deref()).ok_or_else(|| "Sign in first.".to_owned()))
                    .and_then(|session| crate::account_window::with_copy(&session, |copy| crate::music_account_import::liked_from(copy, args["limit"].as_u64().unwrap_or(200) as usize))),
                name if name.starts_with("scrobble") => scrobble(name, &args, &proxy),
                "roomHost" => serde_json::from_value(args.clone()).map_err(|_| "Invalid room".to_owned()).and_then(|state| room_folder().and_then(|dir| value(crate::music_room::host(&dir, state)))),
                "roomReady" => Ok(json!(room_folder().is_ok_and(|dir| dir.join("engines").join(crate::music_room::HELPER).is_file()))),
                "roomTell" => serde_json::from_value(args.clone()).map_err(|_| "Invalid room".to_owned()).and_then(|state| value(crate::music_room::refresh(state))),
                "roomRead" => value(crate::music_room::follow(&text("link"))),
                "roomWave" => { crate::music_room::wave(args["sign"].as_u64().unwrap_or(99).min(99) as u8); Ok(Value::Null) }
                "roomStop" => { crate::music_room::stop(); Ok(Value::Null) }
                "phoneStart" => serde_json::from_value(args.clone()).map_err(|_| "Invalid state".to_owned()).and_then(|state| value(crate::music_remote::begin(state, |action, amount| { tell("phone", json!({"action": action, "value": amount})); Ok(()) }))),
                "phoneTell" => serde_json::from_value(args.clone()).map_err(|_| "Invalid state".to_owned()).and_then(|state| value(Ok(crate::music_remote::refresh(state)))),
                "phoneStop" => { crate::music_remote::end(); Ok(Value::Null) }
                "castDevices" => value(crate::music_cast::devices()),
                "castPlay" => value(crate::music_cast::play(args["device"].as_str(), &text("id"), &text("url"), &text("title"), &text("artist"), &text("image"), number("position"), args["playing"] != false)),
                "castControl" => value(crate::music_cast::control(&text("action"), args["value"].as_f64())),
                "castStatus" => value(crate::music_cast::status()),
                "presence" => serde_json::from_value(args.clone()).map(|presence| json!(crate::music_presence::show(presence))).map_err(|_| "Invalid presence".into()),
                name if name.starts_with("local") => library().and_then(|dir| crate::music_local::core(name, &args, &dir)),
                // Deviload's own likes, playlists and files: read, never written.
                "deviloadLibrary" => Ok(deviload().and_then(|dir| crate::music_backup::newest(&dir)).map_or(Value::Null, |(profile, at)| json!({"profile": profile, "at": at}))),
                "deviloadState" => Ok(crate::old_storage::read()),
                "deviloadTake" => library().and_then(|dir| {
                    let Some(old) = deviload() else { return Ok(json!(false)) };
                    let own = dir.with_file_name("downloads");
                    let done = crate::old_storage::take(&old, &own)?;
                    crate::old_storage::take_beside(&old, &own, &dir);
                    if let Ok(mut now) = crate::PROXY.lock() { if now.is_empty() { *now = crate::stored_proxy(&own); } }
                    Ok(json!(done))
                }),
                "deviloadFiles" => Ok(json!(deviload().map(|dir| crate::music_offline::downloaded_in(&dir)).unwrap_or_default())),
                "aiArtists" => value(crate::music_ai_artists::download(&proxy)),
                "saveStop" => { if let Ok(mut off) = CALLED_OFF.lock() { *off = text("id"); } Ok(Value::Null) }
                "save" => save(&text("id"), &text("name"), &text("folder"), &text("kind"), &proxy),
                // Which of these files are not where they were.
                "filesGone" => Ok(json!(args["files"].as_array().into_iter().flatten().filter_map(Value::as_str).filter(|file| !std::path::Path::new(file).is_file()).collect::<Vec<_>>())),
                // Whose this file is, when several songs lay claim to it.
                "fileOwner" => Ok(json!(args["ids"].as_array().into_iter().flatten().filter_map(Value::as_str).find(|id| says(std::path::Path::new(&text("file")), id)))),
                "loudness" => { let id = text("id"); wait(Box::pin(async move { value(crate::music_engine::music_loudness(id).await) })) }
                _ => Err("Unknown command".into()),
            };
            answer(&id, result);
        });
    }
    crate::account_window::close();
    crate::music_sync::end();
    crate::share::core::stop();
    crate::section_cut::close();
    crate::section_convert::close();
    crate::section_downloads::stop();
}

#[cfg(test)]
mod tests {
    #[test]
    fn another_song_of_the_same_name_is_not_taken_for_this_one() {
        let dir = tempfile::tempdir().unwrap();
        let put = |name: &str, whose: &str| std::fs::write(dir.path().join(name), whose).unwrap();
        let of = |id: &'static str| super::place(dir.path(), "Song", "mp3", move |file| std::fs::read_to_string(file).unwrap() == id);
        assert_eq!(of("a"), (dir.path().join("Song.mp3"), false));
        put("Song.mp3", "a");
        assert_eq!(of("a"), (dir.path().join("Song.mp3"), true));
        assert_eq!(of("b"), (dir.path().join("Song (2).mp3"), false));
        put("Song (2).mp3", "b");
        assert_eq!(of("b"), (dir.path().join("Song (2).mp3"), true));
        assert_eq!(of("c"), (dir.path().join("Song (3).mp3"), false));
    }

    #[test]
    fn the_part_of_a_download_is_read_from_its_line() {
        assert_eq!(super::part_of("DEVI_PART 1024/4096"), Some(0.25));
        assert_eq!(super::part_of("DEVI_PART 10/4.0"), Some(1.0));
        assert_eq!(super::part_of("DEVI_PART 1024/NA"), None);
        assert_eq!(super::part_of("[download] 5%"), None);
    }
}
