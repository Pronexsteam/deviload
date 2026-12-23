//! The downloads section for the Qt player: Deviload's own queue, kept in a folder of its own.
use crate::model::{self, Job, Options};
use crate::{change_job_in, clear_finished_in, enqueue_in, inspect_now, move_job_in, open_engine, playlist_now, remove_job_in, run_queue, save, Engine};
use serde_json::{json, Value};
use std::path::Path;
use std::sync::{atomic::Ordering, Mutex};
use std::time::Duration;

static OPEN: Mutex<Option<Engine>> = Mutex::new(None);

/// What a row shows; the log stays here until it is asked for.
fn row(job: &Job) -> Value {
    let name = Path::new(&job.file).file_name().map(|name| name.to_string_lossy().into_owned()).unwrap_or_default();
    json!({"id": job.id, "url": job.url, "status": job.status, "percent": (job.percent * 10.0).round() / 10.0, "speed": job.speed, "eta": job.eta, "file": job.file, "name": name,
        "stage": job.stage, "quality": job.options.quality, "container": job.options.container, "folder": job.options.folder, "playlist": job.options.playlist, "clip": job.options.clip_start.is_some(),
        "bytes": job.bytes, "duration": job.duration, "channel": job.channel, "live": job.live, "since": job.live_since, "at": job.completed_at, "scheduled": job.scheduled_at, "archived": job.archived,
        "files": different(&job.downloads), "tries": job.retry_attempts, "error": if job.status == "error" { reason(&job.log) } else { Value::Null }})
}

/// Why it failed: a kind the player has words for, and the line itself.
fn reason(log: &[String]) -> Value {
    let line = log.iter().rev().find(|line| line.contains("ERROR")).or(log.last()).cloned().unwrap_or_default();
    json!({"kind": format!("{:?}", crate::download_recovery::classify(log)), "line": line.chars().take(400).collect::<String>()})
}

fn rows(engine: &Engine) -> Value {
    let data = engine.data.lock().unwrap();
    // A playlist's extra files are records of the library, not tasks.
    Value::Array(data.jobs.iter().rev().filter(|job| !job.hidden_in_queue && job.library_parent.is_none()).map(row).collect())
}

/// Opens the queue at the first use, runs it and says what changes in it.
pub(crate) fn engine(dir: &Path, say: fn(&str, Value)) -> Result<Engine, String> {
    let mut open = OPEN.lock().map_err(|_| "The queue stopped")?;
    if let Some(engine) = &*open { return Ok(engine.clone()); }
    std::fs::create_dir_all(dir).map_err(|e| e.to_string())?;
    let engine = open_engine(dir.to_path_buf()).map_err(|e| e.to_string())?;
    let (saver, runner, teller, follower) = (engine.clone(), engine.clone(), engine.clone(), engine.clone());
    // Lists followed for new things are looked at every six hours, as in Deviload.
    std::thread::spawn(move || crate::watch::follow(&follower, |found, _| {
        if let Some((title, count)) = found.filter(|(_, count)| *count > 0) { say("found", json!({"title": title, "count": count})); }
    }));
    std::thread::spawn(move || saver.save_cut_recordings());
    std::thread::spawn(move || run_queue(&runner, |_| ()));
    std::thread::spawn(move || {
        let mut last = Value::Null;
        while !teller.shutdown.load(Ordering::Relaxed) {
            let now = rows(&teller);
            if now != last { say("downloads", now.clone()); last = now; }
            std::thread::sleep(Duration::from_millis(250));
        }
    });
    *open = Some(engine.clone());
    Ok(engine)
}

/// The player is closing: what runs is stopped and can be continued next time.
pub fn stop() { if let Some(engine) = OPEN.lock().ok().and_then(|mut open| open.take()) { engine.stop(); } }

/// The saved choices with what the player asks for laid over them.
fn options(engine: &Engine, asked: &Value) -> Result<Options, String> {
    let mut all = serde_json::to_value(&engine.data.lock().unwrap().options).map_err(|e| e.to_string())?;
    // What belongs to one link never comes from the last one.
    for name in ["playlistItems", "formatId", "audioFormatId", "audioLanguage", "collection", "downloadEngine", "galleryFingerprint"] { all[name] = json!(""); }
    for name in ["clipStart", "clipEnd", "sourceSize"] { all[name] = Value::Null; }
    for name in ["playlist", "splitChapters", "formatHasAudio"] { all[name] = json!(false); }
    all["clipFormat"] = json!("source");
    if let Some(asked) = asked.as_object() { for (name, value) in asked { all[name] = value.clone(); } }
    let options: Options = serde_json::from_value(all).map_err(|_| "Unknown download settings".to_owned())?;
    options.validate()?;
    Ok(options)
}

/// yt-dlp is renewed only while nothing uses it: Windows does not replace a running program.
pub fn renew() -> Result<Value, String> {
    let busy = OPEN.lock().ok().and_then(|open| open.as_ref().map(|engine| engine.data.lock().unwrap().jobs.iter().any(|job| job.status == "running"))).unwrap_or(false);
    if busy { return Err("Downloads are running".into()); }
    crate::update_engine().and_then(|done| serde_json::to_value(done).map_err(|e| e.to_string()))
}

/// Channels, playlists and artists whose new things come by themselves.
pub fn watched(command: &str, args: &Value, dir: &Path, say: fn(&str, Value)) -> Result<Value, String> {
    let engine = engine(dir, say)?;
    let id = args["id"].as_u64().unwrap_or(0);
    let list = || serde_json::to_value(crate::watch::views(&engine.dir)).map_err(|e| e.to_string());
    match command {
        "watchList" => list(),
        "watchAdd" => {
            let options = options(&engine, &args["options"])?;
            crate::watch::begin(&engine, args["url"].as_str().unwrap_or(""), options, args["artist"] == true, args["backfill"] == true)?;
            list()
        }
        "watchDrop" => { crate::watch::forget(&engine.dir, id)?; list() }
        "watchCheck" => crate::watch::check(&engine, id).map(|(_, count)| json!(count)),
        _ => Err("Unknown command".into()),
    }
}

pub fn call(command: &str, args: &Value, dir: &Path, say: fn(&str, Value)) -> Result<Value, String> {
    let engine = engine(dir, say)?;
    let text = |name: &str| args[name].as_str().unwrap_or("").to_owned();
    let id = args["id"].as_u64().unwrap_or(0);
    let done = |result: Result<(), String>| result.map(|_| Value::Null);
    match command {
        "loadsOpen" => {
            let data = engine.data.lock().unwrap();
            let shown = serde_json::to_value(&data.options).map_err(|e| e.to_string())?;
            let (parallel, warning) = (data.parallel, data.warning.clone());
            drop(data);
            Ok(json!({"jobs": rows(&engine), "options": shown, "parallel": parallel, "warning": warning}))
        }
        "loadsLinks" => Ok(json!(model::parse_urls(&text("text")).unwrap_or_default())),
        "loadsAdd" => {
            let options = options(&engine, &args["options"])?;
            let parallel = args["parallel"].as_u64().map_or_else(|| engine.data.lock().unwrap().parallel, |n| n as usize);
            enqueue_in(text("text"), options, parallel, args["at"].as_u64(), true, args["limit"].as_u64(), args["daily"].as_bool(), None, &engine).map(|count| json!(count))
        }
        "loadsKeep" => {
            // Choices are kept as they are made, without a download.
            let options = options(&engine, &args["options"])?;
            let mut data = engine.data.lock().unwrap();
            data.options = options;
            if let Some(parallel) = args["parallel"].as_u64() { data.parallel = (parallel as usize).clamp(1, 8); }
            save(&engine.dir, &data).map(|_| Value::Null)
        }
        "loadsLook" => {
            let urls = model::parse_urls(&text("text"))?;
            let auth = options(&engine, &args["options"])?;
            let proxy = crate::PROXY.lock().map(|own| own.clone()).unwrap_or_default();
            let quick = crate::section_cinema::look(&urls[0], &proxy).transpose()?;
            let face = quick.as_ref().and_then(|info| info["thumbnail"].as_str()).unwrap_or("").to_owned();
            let info = match quick { Some(info) => crate::inspected(&info, &urls[0]), None => inspect_now(&urls[..1], auth, &engine.dir)? };
            let mut info = serde_json::to_value(info).map_err(|e| e.to_string())?;
            if info["thumbnail"] == "" { info["thumbnail"] = json!(face); }
            Ok(info)
        }
        "loadsChapters" => {
            let urls = model::parse_urls(&text("text"))?;
            crate::section_cinema::chapters(&urls[0], &crate::PROXY.lock().map(|own| own.clone()).unwrap_or_default())
        }
        "loadsName" => {
            let urls = model::parse_urls(&text("text"))?;
            crate::section_cinema::glance(&urls[0], &crate::PROXY.lock().map(|own| own.clone()).unwrap_or_default())
        }
        "loadsList" => {
            let urls = model::parse_urls(&text("text"))?;
            let auth = options(&engine, &args["options"])?;
            playlist_now(&urls[..1], auth, &engine.dir).and_then(|info| serde_json::to_value(info).map_err(|e| e.to_string()))
        }
        "loadsDo" => done(change_job_in(id, text("action"), None, &engine)),
        "loadsMove" => done(move_job_in(id, text("to"), &engine)),
        "loadsDrop" => done(remove_job_in(id, args["file"].as_bool(), &engine)),
        "loadsClear" => done(clear_finished_in(&engine)),
        "loadsLog" => Ok(json!(engine.data.lock().unwrap().jobs.iter().find(|job| job.id == id).map(|job| job.log.clone()).unwrap_or_default())),
        _ => Err("Unknown command".into()),
    }
}

/// A download that was broken off and continued has its video in the list twice.
fn different(downloads: &[[String; 2]]) -> usize {
    downloads.iter().map(|[key, _]| key).collect::<std::collections::HashSet<_>>().len()
}

#[cfg(test)]
mod tests {
    use super::*;

    fn quiet(_: &str, _: Value) {}

    #[test]
    fn choices_for_one_link_do_not_stay_for_the_next() {
        let dir = tempfile::tempdir().unwrap();
        let engine = open_engine(dir.path().into()).unwrap();
        { let mut data = engine.data.lock().unwrap(); data.options.format_id = "137".into(); data.options.clip_start = Some(1.0); data.options.clip_end = Some(9.0); data.options.quality = "720".into(); }
        let next = options(&engine, &json!({"container": "mkv"})).unwrap();
        assert_eq!((next.format_id.as_str(), next.clip_start, next.quality.as_str(), next.container.as_str()), ("", None, "720", "mkv"));
        assert!(options(&engine, &json!({"quality": "8k"})).is_err());
    }

    #[test]
    fn a_file_begun_again_is_counted_once() {
        let one = |key: &str, file: &str| [key.to_string(), file.to_string()];
        assert_eq!(different(&[one("youtube a", ""), one("youtube a", "/one.mp4"), one("youtube b", "/two.mp4")]), 2);
    }

    #[test]
    fn the_sound_or_a_piece_of_a_video_is_another_download() {
        let video = Options::default();
        let (sound, piece) = (Options { quality: "mp3".into(), ..video.clone() }, Options { clip_start: Some(1.0), clip_end: Some(5.0), ..video.clone() });
        assert!(crate::same_download(&video, &video.clone()));
        assert!(!crate::same_download(&video, &sound) && !crate::same_download(&video, &piece));
    }

    #[test]
    fn the_queue_lives_in_its_own_folder_and_says_why_a_task_failed() {
        let dir = tempfile::tempdir().unwrap();
        let own = dir.path().join("downloads");
        let first = call("loadsOpen", &Value::Null, &own, quiet).unwrap();
        assert_eq!(first["jobs"], json!([]));
        assert!(own.join("queue.json").is_file());
        assert_eq!(reason(&["ERROR: [youtube] x: Video unavailable".into(), "exited with code 1".into()])["line"], "ERROR: [youtube] x: Video unavailable");
        assert!(call("loadsDo", &json!({"id": 5, "action": "pause"}), &own, quiet).is_err());
        stop();
    }
}
