//! The file library for the Qt player: what was downloaded or added there, and Deviload's own library beside it.
//! Deviload's records are only read. An item's key says whose it is: "o12" is the player's, "d12" is Deviload's.
use crate::library_files::{in_library, item_url, locate_in, move_in, refetch_in};
use crate::{allocate_id, duplicates_of, forget_in, library_card, library_index, measure_in, model::{Job, Options}, now_seconds, plain_folder, save, section_downloads, share, Engine};
use serde_json::{json, Value};
use std::collections::{HashMap, HashSet};
use std::path::{Path, PathBuf};
use std::time::UNIX_EPOCH;

const VIDEO: &[&str] = &["mp4", "mkv", "webm", "mov", "m4v", "avi", "ts", "flv", "wmv"];
const AUDIO: &[&str] = &["mp3", "m4a", "opus", "ogg", "flac", "wav", "aac", "wma", "aiff"];
const PHOTO: &[&str] = &["jpg", "jpeg", "png", "webp", "gif", "bmp"];
const MOST_ADDED: usize = 5000;

pub(crate) fn kind(file: &Path) -> Option<&'static str> {
    let ext = file.extension()?.to_str()?.to_ascii_lowercase();
    [("video", VIDEO), ("audio", AUDIO), ("photo", PHOTO)].iter().find(|(_, all)| all.contains(&ext.as_str())).map(|(name, _)| *name)
}

fn same(file: &str) -> String { if cfg!(windows) { file.replace('\\', "/").to_lowercase() } else { file.to_owned() } }

/// Deviload's finished files, as its own library shows them.
fn theirs(dir: Option<&Path>) -> (Vec<Job>, Value) {
    let read = |name: &str| dir.and_then(|dir| std::fs::read(dir.join(name)).ok()).and_then(|bytes| serde_json::from_slice::<Value>(&bytes).ok()).unwrap_or_default();
    let mut jobs: Vec<Job> = read("queue.json")["jobs"].as_array().into_iter().flatten().filter_map(|job| serde_json::from_value(job.clone()).ok()).collect();
    let mut next = 1;
    library_index::index_library(&mut jobs, &mut next, cfg!(windows));
    (jobs, read("library.json")["library"].take())
}

/// A drive that is not there answers slowly for every file on it, so it is asked once.
#[derive(Default)]
struct Drives(HashMap<PathBuf, bool>);
impl Drives {
    fn look(&mut self, file: &Path) -> Option<std::fs::Metadata> {
        let root = file.ancestors().last().unwrap_or(file).to_path_buf();
        if !*self.0.entry(root.clone()).or_insert_with(|| root.as_os_str().is_empty() || root.exists()) { return None; }
        file.metadata().ok().filter(|meta| meta.is_file())
    }
}

fn items(jobs: &[Job], whose: char, seen: &mut HashSet<String>, drives: &mut Drives) -> Vec<Value> {
    // A playlist's files know their list by its first task.
    jobs.iter().rev().filter(|job| in_library(job)).filter_map(|job| {
        let file = Path::new(&job.file);
        let kind = kind(file)?;
        if !seen.insert(same(&job.file)) { return None; }
        let meta = drives.look(file);
        let made = meta.as_ref().and_then(|meta| meta.modified().ok()).and_then(|at| at.duration_since(UNIX_EPOCH).ok()).map_or(0, |at| at.as_millis() as u64);
        let list = job.library_parent.or((job.downloads.len() > 1).then_some(job.id));
        let url = item_url(jobs, job);
        Some(json!({"key": format!("{whose}{}", job.id), "file": job.file, "name": file.file_name().unwrap_or_default().to_string_lossy(), "kind": kind,
            "bytes": meta.as_ref().map_or(if job.bytes > 1 { job.bytes } else { 0 }, |meta| meta.len()), "duration": job.duration, "channel": job.channel, "url": url.as_deref().unwrap_or(&job.url), "again": url.is_some(),
            "at": if job.completed_at > 0 { job.completed_at } else { made }, "list": list.map(|id| format!("{whose}{id}")), "gone": meta.is_none(), "measured": job.bytes > 0, "collection": job.options.collection}))
    }).collect()
}

fn list(engine: &Engine, deviload: Option<&Path>) -> Value {
    let own = engine.data.lock().unwrap().jobs.clone();
    let (jobs, marks) = theirs(deviload);
    let (mut seen, mut drives) = (HashSet::new(), Drives::default());
    let mut all = items(&own, 'o', &mut seen, &mut drives);
    all.extend(items(&jobs, 'd', &mut seen, &mut drives));
    json!({"items": all, "marks": marks})
}

/// Media in what was given: files as they are, folders with everything inside.
fn gather(paths: &[PathBuf]) -> Vec<PathBuf> {
    let (mut found, mut open) = (vec![], paths.iter().rev().cloned().collect::<Vec<_>>());
    while let Some(path) = open.pop() {
        if found.len() >= MOST_ADDED { break; }
        // A link to a folder may lead back to where it stands.
        if path.is_symlink() { continue; }
        if path.is_dir() {
            let mut inside: Vec<PathBuf> = std::fs::read_dir(&path).into_iter().flatten().flatten().map(|entry| entry.path()).collect();
            inside.sort_by(|a, b| b.cmp(a));
            open.extend(inside);
        } else if kind(&path).is_some() && path.is_file() { found.push(path); }
    }
    found
}

fn add(paths: Vec<PathBuf>, engine: &Engine, deviload: Option<&Path>) -> Result<Value, String> {
    let files = gather(&paths);
    if files.is_empty() { return Ok(json!({"added": 0, "found": 0})); }
    let mut known: HashSet<String> = theirs(deviload).0.iter().filter(|job| in_library(job)).map(|job| same(&job.file)).collect();
    let mut d = engine.data.lock().unwrap();
    let old = d.clone();
    known.extend(d.jobs.iter().filter(|job| in_library(job)).map(|job| same(&job.file)));
    let mut added = 0;
    for file in &files {
        let name = file.to_string_lossy().into_owned();
        if !known.insert(same(&name)) { continue; }
        let options = Options { quality: if kind(file) == Some("audio") { "mp3" } else { "best" }.into(), archive: false, ..Options::default() };
        let id = allocate_id(&mut d);
        d.jobs.push(Job { id, options, status: "done".into(), percent: 100.0, file: name, hidden_in_queue: true, completed_at: now_seconds() * 1000, ..Job::default() });
        added += 1;
    }
    if let Err(error) = save(&engine.dir, &d) { *d = old; return Err(error); }
    Ok(json!({"added": added, "found": files.len()}))
}

fn number(key: &str) -> Result<u64, String> { key.strip_prefix('o').and_then(|id| id.parse().ok()).ok_or_else(|| "This file belongs to Deviload".into()) }

/// The file of an item, whoever it belongs to. Nothing outside the library is opened, sent or deleted.
pub(crate) fn file_of(key: &str, engine: &Engine, deviload: Option<&Path>) -> Result<PathBuf, String> {
    let find = |jobs: &[Job]| key.get(1..).and_then(|id| id.parse::<u64>().ok()).and_then(|id| jobs.iter().find(|job| job.id == id && in_library(job)).map(|job| PathBuf::from(&job.file)));
    let file = if key.starts_with('o') { find(&engine.data.lock().unwrap().jobs) } else { find(&theirs(deviload).0) }.ok_or("Task not found")?;
    if file.is_file() { Ok(file) } else { Err("The file is no longer at the saved path".into()) }
}

pub fn call(command: &str, args: &Value, dir: &Path, deviload: Option<&Path>, say: fn(&str, Value)) -> Result<Value, String> {
    let engine = section_downloads::engine(dir, say)?;
    let text = |name: &str| args[name].as_str().unwrap_or("").to_owned();
    let texts = |name: &str| args[name].as_array().into_iter().flatten().filter_map(|one| one.as_str().map(str::to_owned)).collect::<Vec<_>>();
    let to_json = |error: serde_json::Error| error.to_string();
    match command {
        "shelfList" => Ok(list(&engine, deviload)),
        "shelfAdd" => add(texts("paths").iter().map(PathBuf::from).filter(|path| path.is_absolute()).collect(), &engine, deviload),
        "shelfMeasure" => Ok(json!(measure_in(&engine))),
        "shelfCover" => { let file = file_of(&text("key"), &engine, deviload)?; Ok(json!(library_card::cover_file(dir, &file))) }
        "shelfCard" => { let file = file_of(&text("key"), &engine, deviload)?; serde_json::to_value(library_card::describe(&file, &library_card::probe(&file)?)).map_err(to_json) }
        "shelfMove" => {
            let ids = texts("keys").iter().map(|key| number(key)).collect::<Result<Vec<_>, _>>()?;
            serde_json::to_value(move_in(ids, plain_folder(&text("folder")).to_string_lossy().into_owned(), &engine)?).map_err(to_json)
        }
        "shelfLocate" => locate_in(number(&text("key"))?, text("path"), &engine).map(|file| json!(file)),
        "shelfAgain" => refetch_in(number(&text("key"))?, &engine).map(|_| Value::Null),
        // To the Recycle Bin, never past it.
        "shelfTrash" => {
            let key = text("key");
            if key.starts_with('o') { return forget_in(number(&key)?, Some(true), &engine).map(|_| Value::Null); }
            trash::delete(file_of(&key, &engine, deviload)?).map(|_| Value::Null).map_err(|e| format!("Could not move the file to the trash: {e}"))
        }
        "shelfTwins" => {
            let mut all: Vec<Job> = engine.data.lock().unwrap().jobs.iter().filter(|job| in_library(job)).cloned().collect();
            all.extend(theirs(deviload).0.into_iter().filter(in_library));
            let mut seen = HashSet::new();
            all.retain(|job| seen.insert(same(&job.file)));
            duplicates_of(&all).and_then(|found| serde_json::to_value(found).map_err(to_json))
        }
        "shelfPhone" => {
            let files = texts("keys").iter().map(|key| file_of(key, &engine, deviload)).collect::<Result<Vec<_>, _>>()?;
            let folder = Some(plain_folder(&text("folder"))).filter(|folder| folder.is_absolute()).ok_or("Unknown folder")?;
            share::core::send(files, serde_json::from_value(args["page"].clone()).unwrap_or_default(), folder, &engine, say)
        }
        "shelfPhoneStatus" => Ok(share::core::status()),
        "shelfPhoneAnswer" => share::core::answer(args["id"].as_u64().unwrap_or(0), args["accept"] == true).map(|_| Value::Null),
        "shelfPhoneStop" => { share::core::stop(); Ok(Value::Null) }
        _ => Err("Unknown command".into()),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn done(id: u64, file: &Path) -> Job { Job { id, file: file.to_string_lossy().into_owned(), url: "https://example.com/v".into(), status: "done".into(), ..Job::default() } }

    #[test]
    fn both_libraries_stand_together_and_deviloads_is_only_read() {
        let root = tempfile::tempdir().unwrap();
        let (own, other, media) = (root.path().join("own"), root.path().join("deviload"), root.path().join("media"));
        for dir in [&own, &other, &media] { std::fs::create_dir_all(dir).unwrap(); }
        for name in ["both.mp4", "theirs.mp3", "notes.txt", "photo.JPG"] { std::fs::write(media.join(name), name).unwrap(); }
        let jobs = vec![done(1, &media.join("both.mp4")), done(2, &media.join("theirs.mp3")), done(3, &media.join("gone.mkv")), done(4, &media.join("notes.txt"))];
        let queue = serde_json::to_vec(&json!({"jobs": jobs})).unwrap();
        std::fs::write(other.join("queue.json"), &queue).unwrap();
        std::fs::write(other.join("library.json"), json!({"library": {"x": {"favorite": true}}}).to_string()).unwrap();

        let engine = crate::open_engine(own.clone()).unwrap();
        assert_eq!(add(vec![media.join("both.mp4"), media.join("photo.JPG")], &engine, None).unwrap()["added"], 2);
        assert_eq!(add(vec![media.clone()], &engine, Some(&other)).unwrap(), json!({"added": 0, "found": 3}), "what is known is not added twice");
        let all = list(&engine, Some(&other));
        let seen: Vec<(String, String, bool)> = all["items"].as_array().unwrap().iter()
            .map(|one| (one["key"].as_str().unwrap()[..1].to_owned(), one["name"].as_str().unwrap().to_owned(), one["gone"] == true)).collect();
        assert_eq!(seen, [("o".into(), "photo.JPG".into(), false), ("o".into(), "both.mp4".into(), false), ("d".into(), "gone.mkv".into(), true), ("d".into(), "theirs.mp3".into(), false)]);
        assert_eq!(all["marks"]["x"]["favorite"], true);

        assert!(file_of("d2", &engine, Some(&other)).unwrap().ends_with("theirs.mp3"));
        assert!(file_of("d3", &engine, Some(&other)).is_err() && file_of("d99", &engine, Some(&other)).is_err() && file_of("", &engine, None).is_err());
        assert!(number("d2").is_err() && number("o7").is_ok());
        assert_eq!(std::fs::read(other.join("queue.json")).unwrap(), queue);
    }

    #[test]
    fn a_missing_drive_is_asked_once() {
        let mut drives = Drives::default();
        let root = if cfg!(windows) { "Q:\\" } else { "/" };
        drives.0.insert(root.into(), false);
        assert!(drives.look(&Path::new(root).join("a.mp4")).is_none());
        assert_eq!(drives.0.len(), 1);
    }
}
