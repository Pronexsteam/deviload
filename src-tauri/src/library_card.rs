// What a finished file carries inside: its own cover for the library, and everything its tags and streams say for
// the file's card. Files are only read; the covers found are kept as small pictures in the app's folder.
use crate::{completed_media, music_local::capture_until, Engine};
use serde::Serialize;
use serde_json::Value;
use sha2::{Digest, Sha256};
use std::{collections::BTreeMap, fs, path::{Path, PathBuf}, sync::{atomic::AtomicBool, Mutex}, time::UNIX_EPOCH};

const DIR: &str = "library-art";
const MAX_COVER: u64 = 1_048_576;
const MAX_COVERS_KEPT: usize = 4000;
static NEVER: AtomicBool = AtomicBool::new(false);
// One file at a time: a library opened for the first time must not start a crowd of ffmpeg processes.
static WORKING: Mutex<()> = Mutex::new(());

/// The name of a file's cover: it changes with the file, so an edited file gets its new picture.
pub(crate) fn cover_key(file: &Path) -> Option<String> {
    let meta = file.metadata().ok()?;
    let changed = meta.modified().ok()?.duration_since(UNIX_EPOCH).unwrap_or_default().as_nanos();
    Some(format!("{:x}", Sha256::digest(format!("{}\n{}\n{changed}", file.display(), meta.len()))))
}

pub fn cover_name(name: &str) -> bool {
    name.strip_suffix(".jpg").is_some_and(|key| key.len() == 64 && key.bytes().all(|b| b.is_ascii_digit() || (b'a'..=b'f').contains(&b)))
}

pub fn read_cover(dir: &Path, name: &str) -> Option<Vec<u8>> {
    if !cover_name(name) { return None; }
    let path = dir.join(DIR).join(name);
    if path.metadata().ok()?.len() > MAX_COVER { return None; }
    fs::read(path).ok().filter(|data| !data.is_empty())
}

pub(crate) fn probe(file: &Path) -> Result<Value, String> {
    let ffprobe = crate::binary("ffprobe")?;
    let bytes = capture_until(crate::command(&ffprobe).args(["-v", "error", "-protocol_whitelist", "file,pipe", "-max_alloc", "67108864",
        "-show_format", "-show_streams", "-show_chapters", "-of", "json"]).arg(file), 2_097_152, &NEVER)
        .map_err(|_| "Could not read this file's details".to_string())?;
    serde_json::from_slice(&bytes).map_err(|e| e.to_string())
}

fn is_cover(stream: &Value) -> bool { stream["disposition"]["attached_pic"].as_i64() == Some(1) }

// The picture embedded in the file; a video without one shows a frame from its first minute.
fn draw_cover(file: &Path, info: &Value) -> Option<Vec<u8>> {
    let streams = info["streams"].as_array()?;
    let embedded = streams.iter().find(|s| is_cover(s));
    let picture = embedded.or_else(|| streams.iter().find(|s| s["codec_type"] == "video"))?;
    let map = format!("0:{}", picture["index"].as_u64()?);
    let mut cmd = crate::command(&crate::binary("ffmpeg").ok()?);
    cmd.args(["-hide_banner", "-loglevel", "error", "-nostdin", "-protocol_whitelist", "file,pipe", "-max_alloc", "67108864"]);
    if embedded.is_none() {
        let length = info["format"]["duration"].as_str().and_then(|v| v.parse::<f64>().ok()).filter(|v| v.is_finite()).unwrap_or(0.0);
        // A photo is one frame long, and looking for a place in it finds nothing.
        if length > 0.2 { cmd.args(["-ss", &format!("{:.2}", (length * 0.1).clamp(0.0, 60.0))]); }
    }
    cmd.arg("-i").arg(file).args(["-map", &map, "-frames:v", "1", "-vf", "scale=480:480:force_original_aspect_ratio=decrease",
        "-c:v", "mjpeg", "-q:v", "4", "-f", "image2pipe", "-"]);
    capture_until(&mut cmd, MAX_COVER, &NEVER).ok().filter(|data| data.starts_with(&[255, 216]))
}

/// The cover as a file on the disk, for a program that reads it by itself.
#[cfg(feature = "music-core")]
pub(crate) fn cover_file(dir: &Path, file: &Path) -> Option<PathBuf> { cover(dir, file).map(|name| dir.join(DIR).join(name)) }

/// The cover's name, drawing it once. A file without any picture is remembered by an empty file.
fn cover(dir: &Path, file: &Path) -> Option<String> {
    let name = format!("{}.jpg", cover_key(file)?);
    let path = dir.join(DIR).join(&name);
    let known = |path: &Path| path.metadata().ok().map(|meta| meta.len() > 0);
    if let Some(found) = known(&path) { return found.then_some(name); }
    let _one = WORKING.lock().ok()?;
    if let Some(found) = known(&path) { return found.then_some(name); }
    let info = probe(file).ok()?;
    let data = draw_cover(file, &info).unwrap_or_default();
    fs::create_dir_all(dir.join(DIR)).ok()?;
    let mut temp = tempfile::NamedTempFile::new_in(dir.join(DIR)).ok()?;
    std::io::Write::write_all(&mut temp, &data).ok()?;
    temp.persist(&path).ok()?;
    (!data.is_empty()).then_some(name)
}

// Covers of files that were changed or removed long ago: the oldest go when there are too many.
fn sweep(dir: &Path, keep: usize) {
    let Ok(entries) = fs::read_dir(dir.join(DIR)) else { return };
    let mut files: Vec<(std::time::SystemTime, PathBuf)> = entries.flatten()
        .filter(|entry| entry.file_name().to_str().is_some_and(cover_name))
        .filter_map(|entry| Some((entry.metadata().ok()?.modified().ok()?, entry.path()))).collect();
    if files.len() <= keep { return; }
    files.sort();
    for (_, path) in &files[..files.len() - keep] { let _ = fs::remove_file(path); }
}

#[derive(Serialize, Debug, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct Stream { kind: String, codec: String, detail: String, bitrate: u64, language: String }

#[derive(Serialize, Debug)]
#[serde(rename_all = "camelCase")]
pub struct Details { file: String, bytes: u64, duration: f64, container: String, bitrate: u64,
    title: String, artist: String, album: String, tags: BTreeMap<String, String>, streams: Vec<Stream>, chapters: usize }

fn number(value: &Value) -> u64 { value.as_u64().or_else(|| value.as_str().and_then(|v| v.parse().ok())).unwrap_or(0) }
fn clean(text: &str, limit: usize) -> String {
    text.chars().filter(|c| !c.is_control() || *c == '\n').take(limit).collect::<String>().trim().to_owned()
}

pub(crate) fn describe(file: &Path, info: &Value) -> Details {
    let format = &info["format"];
    let streams = info["streams"].as_array().cloned().unwrap_or_default();
    // Ogg and Opus keep their tags on the sound itself, the others on the file.
    let mut tags = BTreeMap::new();
    let sources = streams.iter().filter(|s| s["codec_type"] == "audio").map(|s| &s["tags"]).chain([&format["tags"]]);
    for (key, value) in sources.filter_map(|tags| tags.as_object()).flatten() {
        let (key, value) = (clean(&key.to_lowercase(), 60), clean(value.as_str().unwrap_or_default(), 6000));
        // Technical marks of the container say nothing about the song.
        let technical = ["major_brand", "minor_version", "compatible_brands", "handler_name", "vendor_id", "duration", "language"].contains(&key.as_str());
        if !key.is_empty() && !value.is_empty() && !technical && tags.len() < 60 { tags.insert(key, value); }
    }
    let tag = |keys: &[&str]| keys.iter().find_map(|key| tags.get(*key)).cloned().unwrap_or_default();
    let (title, artist, album) = (tag(&["title"]), tag(&["artist", "album_artist"]), tag(&["album"]));
    let streams = streams.iter().filter(|s| !is_cover(s)).filter_map(|s| {
        let kind = s["codec_type"].as_str().filter(|kind| ["video", "audio", "subtitle"].contains(kind))?;
        let detail = match kind {
            "video" => {
                let (up, down) = s["avg_frame_rate"].as_str().and_then(|v| v.split_once('/')).unwrap_or(("0", "1"));
                let rate = up.parse::<f64>().unwrap_or(0.0) / down.parse::<f64>().unwrap_or(1.0);
                let size = format!("{}×{}", number(&s["width"]), number(&s["height"]));
                if rate.is_finite() && rate > 0.0 { format!("{size}, {} fps", (rate * 100.0).round() / 100.0) } else { size }
            }
            "audio" => format!("{} kHz, {} ch", number(&s["sample_rate"]) as f64 / 1000.0, number(&s["channels"])),
            _ => String::new(),
        };
        Some(Stream { kind: kind.into(), codec: clean(s["codec_name"].as_str().unwrap_or_default(), 40), detail,
            bitrate: number(&s["bit_rate"]), language: clean(s["tags"]["language"].as_str().unwrap_or_default(), 20) })
    }).take(40).collect();
    Details {
        file: file.file_name().unwrap_or_default().to_string_lossy().into(),
        bytes: file.metadata().map(|m| m.len()).unwrap_or(0),
        duration: format["duration"].as_str().and_then(|v| v.parse().ok()).filter(|v: &f64| v.is_finite()).unwrap_or(0.0),
        container: clean(format["format_long_name"].as_str().unwrap_or_default(), 80),
        bitrate: number(&format["bit_rate"]), title, artist, album, tags, streams,
        chapters: info["chapters"].as_array().map_or(0, Vec::len),
    }
}

/// The name of the file's cover picture (served by music-art as library-<name>), or nothing when it has none.
#[tauri::command]
pub async fn library_cover(id: u64, engine: tauri::State<'_, Engine>) -> Result<Option<String>, String> {
    let engine = engine.inner().clone();
    tauri::async_runtime::spawn_blocking(move || {
        static SWEPT: std::sync::Once = std::sync::Once::new();
        SWEPT.call_once(|| sweep(&engine.dir, MAX_COVERS_KEPT));
        Ok(cover(&engine.dir, &completed_media(&engine, id)?))
    }).await.map_err(|e| e.to_string())?
}

#[tauri::command]
pub async fn library_details(id: u64, engine: tauri::State<'_, Engine>) -> Result<Details, String> {
    let engine = engine.inner().clone();
    tauri::async_runtime::spawn_blocking(move || {
        let file = completed_media(&engine, id)?;
        Ok(describe(&file, &probe(&file)?))
    }).await.map_err(|e| e.to_string())?
}

#[cfg(test)]
mod tests {
    use super::*;

    fn make(args: &[&str], file: &Path) {
        let ffmpeg = crate::binary("ffmpeg").unwrap();
        assert!(crate::command(&ffmpeg).args(["-hide_banner", "-loglevel", "error", "-nostdin"]).args(args).arg(file).status().unwrap().success());
    }

    #[test]
    fn a_songs_own_cover_and_tags_are_read_once_and_follow_the_file() {
        let dir = tempfile::tempdir().unwrap();
        let (art, song) = (dir.path().join("cover.png"), dir.path().join("song.mp3"));
        make(&["-f", "lavfi", "-i", "color=c=red:s=64x64", "-frames:v", "1"], &art);
        make(&["-f", "lavfi", "-i", "sine=duration=1", "-i", art.to_str().unwrap(), "-map", "0:a", "-map", "1:v", "-c:v", "png",
            "-disposition:v", "attached_pic", "-metadata", "title=Song", "-metadata", "artist=Singer", "-metadata", "genre=Pop"], &song);
        let name = cover(dir.path(), &song).unwrap();
        assert!(read_cover(dir.path(), &name).unwrap().starts_with(&[255, 216]));
        assert_eq!(cover(dir.path(), &song), Some(name.clone()));
        let details = describe(&song, &probe(&song).unwrap());
        assert_eq!((details.title.as_str(), details.artist.as_str(), details.tags["genre"].as_str()), ("Song", "Singer", "Pop"));
        assert_eq!(details.streams.len(), 1, "the cover is not listed as a video");
        assert_eq!(details.streams[0].codec, "mp3");
        fs::write(&song, b"changed").unwrap();
        assert_ne!(cover_key(&song).map(|key| format!("{key}.jpg")), Some(name));
    }

    #[test]
    fn a_video_shows_a_frame_and_a_bare_song_has_no_cover() {
        let dir = tempfile::tempdir().unwrap();
        let (video, bare) = (dir.path().join("clip.mp4"), dir.path().join("bare.wav"));
        make(&["-f", "lavfi", "-i", "testsrc=duration=1:size=320x180:rate=10", "-pix_fmt", "yuv420p"], &video);
        make(&["-f", "lavfi", "-i", "sine=duration=1"], &bare);
        assert!(cover(dir.path(), &video).is_some());
        assert_eq!(describe(&video, &probe(&video).unwrap()).streams[0].detail, "320×180, 10 fps");
        assert_eq!(cover(dir.path(), &bare), None);
        assert_eq!(cover(dir.path(), &bare), None);
    }

    #[test]
    fn only_cover_names_are_served_and_the_oldest_covers_go_first() {
        let dir = tempfile::tempdir().unwrap();
        for bad in ["../state.json", "a.jpg", &format!("{}.png", "a".repeat(64)), &format!("{}.jpg", "G".repeat(64))] {
            assert!(!cover_name(bad), "{bad}");
            assert!(read_cover(dir.path(), bad).is_none());
        }
        fs::create_dir(dir.path().join(DIR)).unwrap();
        for n in 0..5u64 {
            let file = fs::File::create(dir.path().join(DIR).join(format!("{n:064x}.jpg"))).unwrap();
            file.set_modified(UNIX_EPOCH + std::time::Duration::from_secs(1000 + n)).unwrap();
        }
        sweep(dir.path(), 2);
        let left: Vec<u64> = (0..5).filter(|n| dir.path().join(DIR).join(format!("{n:064x}.jpg")).exists()).collect();
        assert_eq!(left, [3, 4]);
    }
}
