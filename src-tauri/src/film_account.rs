//! A film YouTube shows only to who is signed in. A guest is always tried first; then the listener's own sign-in, the one
//! saved for downloads, opens the film through the local yt-dlp. What the engine tells of a film is told here in the same words.
use crate::music_audio::{register_video, release_video, Source};
use serde_json::{json, Value};
use std::{path::Path, sync::{Arc, Mutex}, time::{Duration, Instant}};

struct Known { id: String, info: Value, at: Instant }
static KNOWN: Mutex<Vec<Known>> = Mutex::new(Vec::new());
/// What is open now: the place of a picture or of a sound, and the address it is served at.
static OPEN: Mutex<Vec<(String, String)>> = Mutex::new(Vec::new());
const KEEPS: Duration = Duration::from_secs(3 * 3600);
const TEMPLATE: &str = "%(.{id,title,channel,uploader,channel_id,duration,is_live,formats,subtitles,automatic_captions})j";

/// Whether a sign-in can open what a guest was refused.
pub fn helps(answer: &Value) -> bool {
    let reason = answer["reason"].as_str().unwrap_or("").to_ascii_lowercase();
    answer["refused"].is_string() && (matches!(answer["refused"].as_str(), Some("LOGIN_REQUIRED" | "AGE_VERIFICATION_REQUIRED" | "AGE_CHECK_REQUIRED" | "CONTENT_CHECK_REQUIRED"))
        || ["sign in", "bot", "age", "member", "private"].iter().any(|word| reason.contains(word)))
}
fn known(id: &str) -> Option<Value> {
    let mut all = KNOWN.lock().unwrap();
    all.retain(|one| one.at.elapsed() < KEEPS);
    all.iter().find(|one| one.id == id).map(|one| one.info.clone())
}
pub fn is_known(id: &str) -> bool { known(id).is_some() }
pub fn forget(id: &str) { KNOWN.lock().unwrap().retain(|one| one.id != id); }
#[cfg(test)]
fn is_open(slot: &str) -> bool { OPEN.lock().unwrap().iter().any(|(place, _)| place.split(':').next() == Some(slot)) }
/// Closes a place, or only its picture or its sound; without a name, all of them.
pub fn close(slot: &str, what: &str) {
    OPEN.lock().unwrap().retain(|(place, address)| {
        let (at, kind) = place.split_once(':').unwrap_or((place, ""));
        let gone = (slot.is_empty() || at == slot) && (what == "both" || what.is_empty() || what == kind);
        if gone { release_video(address); }
        !gone
    });
}

fn ask(id: &str, session: &Path, proxy: &str) -> Result<Value, String> {
    crate::account_window::with_copy(session, |copy| {
        let mut command = crate::ytdlp_command_with(&crate::binary("yt-dlp")?, proxy);
        if let Ok(deno) = crate::binary("deno") { command.args(["--js-runtimes", &format!("deno:{}", deno.display())]); }
        command.arg("--cookies").arg(copy).args(["--extractor-args", "youtube:skip=dash,translated_subs", "--ignore-config", "--no-plugin-dirs", "--no-playlist", "--skip-download",
            "--no-warnings", "--no-colors", "--socket-timeout", "10", "--retries", "0", "--extractor-retries", "1", "--print", TEMPLATE, "--"]).arg(format!("https://www.youtube.com/watch?v={id}"));
        let output = crate::engine_update::json_output_cancellable(&mut command, Duration::from_secs(45), &|| false)?;
        if !output.status.success() {
            let said = String::from_utf8_lossy(&output.stderr);
            return Err(said.lines().rev().find(|line| line.starts_with("ERROR")).unwrap_or("YouTube did not open this video").chars().take(300).collect());
        }
        let info: Value = serde_json::from_slice(&output.stdout).map_err(|_| "YouTube did not open this video")?;
        if info["id"] != id { return Err("YouTube did not open this video".into()); }
        Ok(info)
    })
}

fn direct(one: &Value) -> bool { one["protocol"] == "https" && one["has_drm"] != true && one["url"].is_string() }
/// 1080 of "1080p60": a wide film is less tall than its level says.
fn level(one: &Value) -> u64 {
    let note = one["format_note"].as_str().unwrap_or("");
    let said = note.split(|c: char| !c.is_ascii_alphanumeric()).find_map(|word| word.split_once('p').filter(|(_, rest)| rest.bytes().all(|b| b.is_ascii_digit())).and_then(|(tall, _)| tall.parse().ok()));
    said.or_else(|| Some(one["width"].as_u64()?.min(one["height"].as_u64()?))).unwrap_or(0)
}
/// One picture for every level, the best first: the kind any computer shows easily, then the others.
fn pictures(info: &Value) -> Vec<&Value> {
    let rank = |one: &Value| { let kind = one["vcodec"].as_str().unwrap_or(""); if kind.starts_with("avc1") { 0 } else if kind.starts_with("vp") { 1 } else if kind.starts_with("av01") { 2 } else { 9 } };
    let all: Vec<&Value> = info["formats"].as_array().into_iter().flatten().filter(|one| direct(one) && one["acodec"] == "none" && rank(one) < 9 && level(one) > 0).collect();
    let plain: Vec<&Value> = all.iter().copied().filter(|one| one["dynamic_range"].as_str().is_none_or(|range| range == "SDR")).collect();
    let mut best: Vec<&Value> = Vec::new();
    for one in if plain.is_empty() { all } else { plain } {
        match best.iter_mut().find(|kept| level(kept) == level(one)) { Some(kept) => if rank(one) < rank(kept) { *kept = one }, None => best.push(one) }
    }
    best.sort_by_key(|one| std::cmp::Reverse(level(one)));
    best
}
fn sounds(info: &Value) -> Vec<&Value> { info["formats"].as_array().into_iter().flatten().filter(|one| direct(one) && one["vcodec"] == "none" && one["acodec"].as_str().is_some_and(|kind| kind != "none")).collect() }
fn even(one: &Value) -> bool { one["format_id"].as_str().is_some_and(|id| id.contains("drc")) }
/// The languages of a film, its own first.
fn voices(info: &Value) -> Vec<Value> {
    let mut all = sounds(info);
    all.sort_by_key(|one| -one["language_preference"].as_i64().unwrap_or(-1));
    let (mut had, mut out) = (Vec::new(), Vec::new());
    for one in all {
        let language = one["language"].as_str().unwrap_or("");
        if had.contains(&language) { continue; }
        had.push(language);
        let name = one["format_note"].as_str().unwrap_or("").split([',', '(']).next().unwrap_or("").trim();
        out.push(json!({"id": language, "name": name, "language": language, "original": out.is_empty(), "made": false}));
    }
    out
}
fn sound<'a>(info: &'a Value, voice: &str, evened: bool) -> Option<&'a Value> {
    let all = voices(info);
    let voice = all.iter().filter_map(|one| one["id"].as_str()).find(|id| *id == voice).or_else(|| all.first()?["id"].as_str()).unwrap_or("").to_owned();
    let rank = |one: &Value| { let id = one["format_id"].as_str().unwrap_or(""); (even(one) != evened) as u8 * 10 + if id.starts_with("140") { 0 } else if id.starts_with("251") { 1 } else if id.starts_with("250") { 2 } else { 3 } };
    sounds(info).into_iter().filter(|one| one["language"].as_str().unwrap_or("") == voice).min_by_key(|one| rank(one))
}
fn serve(one: &Value, place: String, proxy: &str) -> Result<String, String> {
    let url = url::Url::parse(one["url"].as_str().unwrap_or("")).map_err(|_| "Invalid video source")?;
    let size = one["filesize"].as_u64().or_else(|| url.query_pairs().find(|(key, _)| key == "clen").and_then(|(_, size)| size.parse().ok())).unwrap_or(0);
    let address = register_video(Arc::new(Source::video(url, size, one["http_headers"]["User-Agent"].as_str().unwrap_or("Mozilla/5.0"), proxy)?))?;
    OPEN.lock().unwrap().push((place, address.clone()));
    Ok(address)
}
fn described(id: &str, info: &Value) -> Value {
    let codes = |kind: &str, made: bool| info[kind].as_object().into_iter().flatten().filter(|(code, _)| *code != "live_chat").take(60)
        .map(|(code, _)| json!({"code": if made { code.trim_end_matches("-orig") } else { code.as_str() }, "made": made})).collect::<Vec<_>>();
    let mut words = codes("subtitles", false);
    for one in codes("automatic_captions", true) { if !words.contains(&one) { words.push(one); } }
    json!({"id": id, "title": info["title"].as_str().unwrap_or(""), "channel": info["channel"].as_str().or_else(|| info["uploader"].as_str()).unwrap_or(""), "channelId": info["channel_id"].as_str().unwrap_or(""),
        "seconds": info["duration"].as_f64().unwrap_or(0.0), "live": info["is_live"] == true, "account": true, "loudness": 0, "boards": [], "words": words, "voices": voices(info), "even": sounds(info).iter().any(|one| even(one)),
        "levels": pictures(info).iter().map(|one| json!({"level": level(one), "fps": one["fps"].as_f64().unwrap_or(0.0).round() as u64, "rate": (one["tbr"].as_f64().unwrap_or(0.0) * 1000.0) as u64})).collect::<Vec<_>>()})
}
/// Opens a film the way the engine does, with the listener's own sign-in.
pub fn open(args: &Value, session: &Path, proxy: &str) -> Result<Value, String> {
    let id = args["id"].as_str().unwrap_or("");
    let slot = args["slot"].as_str().filter(|slot| ["film", "film-b", "next"].contains(slot)).unwrap_or("film");
    let what = args["what"].as_str().filter(|what| ["picture", "sound"].contains(what)).unwrap_or("both");
    let info = match known(id) {
        Some(info) => info,
        None => match ask(id, session, proxy) {
            Ok(info) => { let mut all = KNOWN.lock().unwrap(); if all.len() >= 6 { all.remove(0); } all.push(Known { id: id.into(), info: info.clone(), at: Instant::now() }); info }
            Err(reason) => return Ok(json!({"id": id, "refused": "ACCOUNT", "reason": reason, "account": true})),
        },
    };
    close(slot, what);
    let mut told = described(id, &info);
    if info["is_live"] == true {
        told["stream"] = json!(info["formats"].as_array().into_iter().flatten().find_map(|one| one["manifest_url"].as_str().filter(|_| one["protocol"].as_str().is_some_and(|kind| kind.starts_with("m3u8")))).unwrap_or(""));
        return Ok(told);
    }
    if what != "sound" {
        let (all, want) = (pictures(&info), args["height"].as_u64().unwrap_or(1080));
        let one = all.iter().find(|one| level(one) <= want).or(all.last()).ok_or("Unsupported video format")?;
        told["picture"] = json!(serve(one, format!("{slot}:picture"), proxy)?);
        (told["level"], told["fps"], told["wide"], told["tall"]) = (json!(level(one)), json!(one["fps"].as_f64().unwrap_or(0.0).round() as u64), one["width"].clone(), one["height"].clone());
    }
    if what != "picture" {
        if let Some(one) = sound(&info, args["voice"].as_str().unwrap_or(""), args["even"] == true) {
            told["sound"] = json!(serve(one, format!("{slot}:sound"), proxy)?);
            told["voice"] = json!(one["language"].as_str().unwrap_or(""));
        }
    }
    Ok(told)
}
/// Where the subtitles of such a film are.
pub fn words(id: &str, code: &str, made: bool) -> Option<String> {
    let info = known(id)?;
    let find = |kind: &str, code: &str| info[kind][code].as_array().into_iter().flatten().find_map(|one| one["url"].as_str().map(str::to_owned));
    if made { find("automatic_captions", &format!("{code}-orig")).or_else(|| find("automatic_captions", code)) } else { find("subtitles", code) }
}

#[cfg(test)]
mod tests {
    use super::*;
    fn film() -> Value {
        let url = |n: u32| format!("https://rr1.googlevideo.com/videoplayback?itag={n}&clen=1000");
        json!({"id": "abcdefghijk", "title": "T", "channel": "C", "channel_id": "UC1", "duration": 60, "is_live": false,
            "subtitles": {"en": [{"ext": "json3", "url": "https://www.youtube.com/api/timedtext?v=1"}], "live_chat": [{"url": "x"}]}, "automatic_captions": {"en-orig": [{"url": "https://www.youtube.com/api/timedtext?v=2"}], "en": [{"url": "https://www.youtube.com/api/timedtext?v=3"}]},
            "formats": [
                {"format_id": "sb0", "protocol": "mhtml", "url": "https://i.ytimg.com/sb", "vcodec": "none", "acodec": "none"},
                {"format_id": "18", "protocol": "https", "url": url(18), "vcodec": "avc1.42001E", "acodec": "mp4a.40.2", "width": 640, "height": 360},
                {"format_id": "248", "protocol": "https", "url": url(248), "vcodec": "vp9", "acodec": "none", "width": 1920, "height": 800, "fps": 24, "format_note": "1080p", "tbr": 2000.5},
                {"format_id": "137", "protocol": "https", "url": url(137), "vcodec": "avc1.640028", "acodec": "none", "width": 1920, "height": 800, "fps": 24, "format_note": "1080p, THROTTLED"},
                {"format_id": "313", "protocol": "https", "url": url(313), "vcodec": "vp9", "acodec": "none", "width": 3840, "height": 1600, "fps": 23.976, "format_note": "2160p"},
                {"format_id": "337", "protocol": "https", "url": url(337), "vcodec": "vp09.02", "acodec": "none", "width": 3840, "height": 1600, "dynamic_range": "HDR10", "format_note": "2160p60 HDR"},
                {"format_id": "95", "protocol": "m3u8_native", "url": "https://manifest.googlevideo.com/x", "manifest_url": "https://manifest.googlevideo.com/m", "vcodec": "avc1", "acodec": "mp4a"},
                {"format_id": "140-0", "protocol": "https", "url": url(140), "vcodec": "none", "acodec": "mp4a.40.2", "language": "de", "language_preference": -1, "format_note": "German, medium"},
                {"format_id": "251-1", "protocol": "https", "url": url(251), "vcodec": "none", "acodec": "opus", "language": "en", "language_preference": 10, "format_note": "English original (default), medium"},
                {"format_id": "140-1", "protocol": "https", "url": url(140), "vcodec": "none", "acodec": "mp4a.40.2", "language": "en", "language_preference": 10, "format_note": "English original (default), medium"},
                {"format_id": "140-drc", "protocol": "https", "url": url(140), "vcodec": "none", "acodec": "mp4a.40.2", "language": "en", "language_preference": 10, "format_note": "English original (default), medium, DRC"}]})
    }
    #[test] fn a_guest_who_was_refused_is_told_from_a_film_nobody_can_see() {
        for (status, reason) in [("LOGIN_REQUIRED", "Sign in to confirm you're not a bot"), ("AGE_VERIFICATION_REQUIRED", ""), ("UNPLAYABLE", "Join this channel to get access to members-only content")] { assert!(helps(&json!({"refused": status, "reason": reason}))); }
        for answer in [json!({"refused": "UNPLAYABLE", "reason": "The uploader has not made this video available in your country"}), json!({"refused": "ERROR", "reason": "Video unavailable"}), json!({"picture": "x"})] { assert!(!helps(&answer), "{answer}"); }
    }
    #[test] fn one_picture_for_every_level_and_the_films_own_voice_first() {
        let film = film();
        assert_eq!(pictures(&film).iter().map(|one| (level(one), one["format_id"].as_str().unwrap())).collect::<Vec<_>>(), [(2160, "313"), (1080, "137")]);
        assert_eq!(voices(&film).iter().map(|one| (one["id"].as_str().unwrap(), one["name"].as_str().unwrap(), one["original"] == true)).collect::<Vec<_>>(), [("en", "English original", true), ("de", "German", false)]);
        assert_eq!([sound(&film, "", false), sound(&film, "de", false), sound(&film, "en", true), sound(&film, "xx", false)].map(|one| one.unwrap()["format_id"].as_str().unwrap()), ["140-1", "140-0", "140-drc", "140-1"]);
        let told = described("abcdefghijk", &film);
        assert_eq!(told["words"], json!([{"code": "en", "made": false}, {"code": "en", "made": true}]));
        assert_eq!((told["even"].as_bool(), told["account"].as_bool(), told["levels"][1]["level"].as_u64()), (Some(true), Some(true), Some(1080)));
    }
    /// The whole way with a guest's empty sign-in file: YouTube, the address for the player, and bytes from its beginning and its middle.
    #[test] #[ignore = "live public film; set DEVILOAD_LIVE_FILM to its id"] fn a_film_opens_through_a_sign_in_file() {
        let Ok(id) = std::env::var("DEVILOAD_LIVE_FILM") else { return };
        let dir = tempfile::tempdir().unwrap(); let session = dir.path().join("cookies.txt");
        std::fs::write(&session, "# Netscape HTTP Cookie File\n").unwrap();
        let from = Instant::now();
        let told = open(&json!({"id": id, "height": 1080, "slot": "film", "what": "both"}), &session, "").unwrap();
        println!("OPENED in {:?}: refused {} reason {} level {} fps {} voice {} levels {} words {}", from.elapsed(), told["refused"], told["reason"], told["level"], told["fps"], told["voice"], told["levels"], told["words"].as_array().map_or(0, Vec::len));
        assert!(told["refused"].is_null());
        for kind in ["picture", "sound"] { for start in [0u64, 3_000_000] {
            let from = Instant::now();
            let answer = reqwest::blocking::Client::builder().no_proxy().build().unwrap().get(told[kind].as_str().unwrap()).header("Range", format!("bytes={start}-{}", start + 1_999_999)).send().unwrap();
            let (status, range) = (answer.status(), answer.headers().get("content-range").and_then(|v| v.to_str().ok()).unwrap_or("").to_owned());
            println!("{kind} from {start}: {status} {range} {} bytes in {:?}", answer.bytes().unwrap().len(), from.elapsed());
            assert_eq!(status.as_u16(), 206);
        } }
        close("", "both"); assert!(!is_open("film"));
    }
    #[test] fn a_known_film_opens_changes_its_level_and_lets_its_places_go() {
        let mut one = film(); one["id"] = json!("known_film1"); 
        KNOWN.lock().unwrap().push(Known { id: "known_film1".into(), info: one, at: Instant::now() });
        let nobody = Path::new("nowhere");
        let told = open(&json!({"id": "known_film1", "height": 1440, "slot": "film", "what": "both"}), nobody, "").unwrap();
        assert_eq!((told["level"].as_u64(), told["voice"].as_str()), (Some(1080), Some("en"))); assert!(told["picture"].as_str().unwrap().starts_with("http://127.0.0.1:") && told["sound"].is_string() && is_open("film"));
        let next = open(&json!({"id": "known_film1", "height": 2160, "slot": "film-b", "what": "picture"}), nobody, "").unwrap();
        assert_eq!((next["level"].as_u64(), next["sound"].is_null()), (Some(2160), true));
        close("film", "picture"); assert!(is_open("film")); close("film", "both"); assert!(!is_open("film") && is_open("film-b")); close("film-b", "");
        assert!(!is_open("film-b"));
        assert!(words("known_film1", "en", true).unwrap().ends_with("v=2") && words("known_film1", "en", false).unwrap().ends_with("v=1") && words("known_film1", "fr", false).is_none());
        forget("known_film1"); assert!(!is_known("known_film1"));
    }
}
