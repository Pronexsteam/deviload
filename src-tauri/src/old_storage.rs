//! What Deviload's own window remembered (likes, playlists, queue, looks), for the player that takes its place.
//! The window kept it in the browser engine's storage. The files are only read, and only the named entries leave here:
//! sign-ins live elsewhere and are not touched.
use serde_json::{json, Value};
use std::collections::HashMap;
use std::path::{Path, PathBuf};

const WANTED: &[&str] = &["deviload-music-v1", "deviload-music-taste-v1", "deviload-music-session-v1", "deviload-lang", "deviload-theme", "deviload-custom-theme",
    "deviload-lyrics-offsets-v1", "deviload-music-searches", "deviload-music-voice-dj", "deviload-music-smart-share", "deviload-music-hide-ai", "deviload-discord-presence",
    "deviload-music-yield", "deviload-music-clip-quality", "deviload-cinema-positions-v1", "deviload-cinema-volume", "deviload-music-tempo", "deviload-os-notify"];
const LARGEST: u64 = 256 * 1024 * 1024;

fn varint(bytes: &[u8], at: &mut usize) -> Option<u64> {
    let mut value = 0u64;
    for shift in (0..64).step_by(7) { let byte = *bytes.get(*at)?; *at += 1; value |= u64::from(byte & 127) << shift; if byte < 128 { return Some(value); } }
    None
}
fn cut<'a>(bytes: &'a [u8], at: &mut usize, size: usize) -> Option<&'a [u8]> { let part = bytes.get(*at..at.checked_add(size)?)?; *at += size; Some(part) }

fn unsnap(bytes: &[u8]) -> Option<Vec<u8>> {
    let mut at = 0;
    let whole = varint(bytes, &mut at)? as usize;
    if whole > 64 * 1024 * 1024 { return None; }
    let mut out = Vec::with_capacity(whole);
    while at < bytes.len() {
        let tag = usize::from(bytes[at]); at += 1;
        let little = |part: &[u8]| part.iter().rev().fold(0usize, |sum, byte| sum << 8 | usize::from(*byte));
        let (size, back) = match tag & 3 {
            0 => {
                let mut size = tag >> 2;
                if size >= 60 { size = little(cut(bytes, &mut at, size - 59)?); }
                out.extend_from_slice(cut(bytes, &mut at, size.checked_add(1)?)?);
                continue;
            }
            1 => ((tag >> 2 & 7) + 4, (tag >> 5) << 8 | little(cut(bytes, &mut at, 1)?)),
            2 => ((tag >> 2) + 1, little(cut(bytes, &mut at, 2)?)),
            _ => ((tag >> 2) + 1, little(cut(bytes, &mut at, 4)?)),
        };
        if back == 0 || back > out.len() || out.len() + size > whole { return None; }
        for _ in 0..size { out.push(out[out.len() - back]); }
    }
    (out.len() == whole).then_some(out)
}

/// The newest word about every entry: its number, and the value or None when it was taken away.
type Found = HashMap<Vec<u8>, (u64, Option<Vec<u8>>)>;
fn note(found: &mut Found, key: &[u8], number: u64, value: Option<&[u8]>) {
    if found.get(key).is_none_or(|old| old.0 <= number) { found.insert(key.to_vec(), (number, value.map(<[u8]>::to_vec))); }
}

fn block(file: &[u8], handle: &[u8], at: &mut usize) -> Option<Vec<u8>> {
    let (from, size) = (varint(handle, at)? as usize, varint(handle, at)? as usize);
    let body = file.get(from..from.checked_add(size)?)?;
    match file.get(from + size)? { 0 => Some(body.to_vec()), 1 => unsnap(body), _ => None }
}
fn entries(block: &[u8], mut each: impl FnMut(&[u8], &[u8])) -> Option<()> {
    let count = u32::from_le_bytes(block.get(block.len().checked_sub(4)?..)?.try_into().ok()?) as usize;
    let end = block.len().checked_sub(count.checked_mul(4)?.checked_add(4)?)?;
    let (mut at, mut key) = (0, Vec::new());
    while at < end {
        let (same, more, size) = (varint(block, &mut at)? as usize, varint(block, &mut at)? as usize, varint(block, &mut at)? as usize);
        if same > key.len() { return None; }
        key.truncate(same); key.extend_from_slice(cut(block, &mut at, more)?);
        each(&key, cut(block, &mut at, size)?);
    }
    Some(())
}
fn table(file: &[u8], found: &mut Found) -> Option<()> {
    let foot = file.get(file.len().checked_sub(48)?..)?;
    let mut at = 0;
    varint(foot, &mut at)?; varint(foot, &mut at)?;
    let mut parts = Vec::new();
    entries(&block(file, foot, &mut at)?, |_, handle| parts.push(handle.to_vec()))?;
    for handle in parts {
        let Some(part) = block(file, &handle, &mut 0) else { continue };
        entries(&part, |key, value| if let Some(split) = key.len().checked_sub(8) {
            let mark = u64::from_le_bytes(key[split..].try_into().unwrap_or_default());
            note(found, &key[..split], mark >> 8, (mark & 255 == 1).then_some(value));
        });
    }
    Some(())
}
fn journal(file: &[u8], found: &mut Found) {
    let mut whole: Vec<u8> = Vec::new();
    for page in file.chunks(32768) {
        let mut at = 0;
        while at + 7 <= page.len() {
            let (size, kind) = (usize::from(u16::from_le_bytes([page[at + 4], page[at + 5]])), page[at + 6]);
            at += 7;
            let Some(part) = cut(page, &mut at, size) else { break };
            match kind { 1 | 2 => { whole.clear(); whole.extend_from_slice(part) } 3 | 4 => whole.extend_from_slice(part), _ => break }
            if kind == 1 || kind == 4 { let _ = batch(&whole, found); }
        }
    }
}
fn batch(bytes: &[u8], found: &mut Found) -> Option<()> {
    let mut number = u64::from_le_bytes(bytes.get(..8)?.try_into().ok()?);
    let count = u32::from_le_bytes(bytes.get(8..12)?.try_into().ok()?);
    let mut at = 12;
    for _ in 0..count {
        let kind = *bytes.get(at)?; at += 1;
        let size = varint(bytes, &mut at)? as usize; let key = cut(bytes, &mut at, size)?;
        if kind == 1 { let size = varint(bytes, &mut at)? as usize; note(found, key, number, Some(cut(bytes, &mut at, size)?)); } else { note(found, key, number, None); }
        number += 1;
    }
    Some(())
}
fn text(value: &[u8]) -> Option<String> {
    let (kind, rest) = value.split_first()?;
    if *kind == 1 { return Some(rest.iter().map(|byte| char::from(*byte)).collect()); }
    String::from_utf16(&rest.chunks_exact(2).map(|pair| u16::from_le_bytes([pair[0], pair[1]])).collect::<Vec<_>>()).ok()
}
/// Chromium's storage (Windows): a LevelDB folder. Every file is read and the newest number of an entry wins.
fn chromium(dir: &Path) -> HashMap<String, String> {
    let mut found = Found::new();
    for entry in std::fs::read_dir(dir).into_iter().flatten().flatten() {
        let path = entry.path();
        if entry.metadata().map_or(true, |meta| meta.len() > LARGEST) { continue; }
        match path.extension().and_then(|end| end.to_str()) {
            Some("ldb" | "sst") => if let Ok(file) = std::fs::read(&path) { let _ = table(&file, &mut found); },
            Some("log") => if let Ok(file) = std::fs::read(&path) { journal(&file, &mut found) },
            _ => {}
        }
    }
    let mut out: HashMap<String, (u64, String)> = HashMap::new();
    for (key, (number, value)) in found {
        let (Some(value), Some(rest)) = (value, key.strip_prefix(b"_")) else { continue };
        let Some(split) = rest.iter().position(|byte| *byte == 0) else { continue };
        // The window's own pages only, not a site opened in it.
        if !matches!(&rest[..split], b"http://tauri.localhost" | b"https://tauri.localhost" | b"tauri://localhost") { continue; }
        let Some(name) = text(&rest[split + 1..]).filter(|name| WANTED.contains(&name.as_str())) else { continue };
        if out.get(&name).is_none_or(|old| old.0 < number) { if let Some(value) = text(&value) { out.insert(name, (number, value)); } }
    }
    out.into_iter().map(|(name, (_, value))| (name, value)).collect()
}
fn place() -> Option<PathBuf> {
    std::env::var_os("DEVILMUSIC_DEVILOAD").map(|dir| PathBuf::from(dir).join("window"))
        .or_else(|| dirs::data_local_dir().map(|dir| dir.join("com.deviload.desktop").join("EBWebView").join("Default").join("Local Storage").join("leveldb")))
        .filter(|dir| dir.is_dir())
}
pub fn read() -> Value { place().map_or(Value::Null, |dir| json!(chromium(&dir))) }

/// The first start in Deviload's place: its tasks, records and list of finished links become the player's own.
/// Copies are made; Deviload's files stay. False when the player already has tasks of its own.
pub fn take(from: &Path, own: &Path) -> Result<bool, String> {
    if own.join("queue.json").exists() || own.join(TAKEN).exists() { return Ok(false); }
    std::fs::create_dir_all(own).map_err(|e| e.to_string())?;
    let mut names: Vec<_> = std::fs::read_dir(from).map_err(|e| e.to_string())?.flatten().map(|entry| entry.file_name().to_string_lossy().into_owned())
        .filter(|name| name == "library.json" || (name.starts_with("archive-") && name.ends_with(".txt"))).collect();
    // The tasks go last: with them in place the move counts as made.
    if from.join("queue.json").is_file() { names.push("queue.json".into()); }
    for name in names { std::fs::copy(from.join(&name), own.join(&name)).map_err(|e| format!("Could not copy {name}: {e}"))?; }
    std::fs::write(own.join(TAKEN), b"").map_err(|e| e.to_string())?;
    Ok(true)
}
/// What stands beside the tasks and has nothing to do with whether they were taken: followed channels and the listening diary.
/// Each is copied only where the player has none; one that cannot be copied does not hold up the others.
pub fn take_beside(from: &Path, own: &Path, music: &Path) {
    let _ = std::fs::create_dir_all(own);
    for (name, to) in [("watches.json", own), ("scrobbling.json", music)] {
        let (old, new) = (from.join(name), to.join(name));
        if old.is_file() && !new.exists() { if let Err(error) = std::fs::copy(&old, &new) { eprintln!("Could not copy {name}: {error}"); } }
    }
}
const TAKEN: &str = "taken-from-deviload";
pub fn taken(own: &Path) -> bool { own.join(TAKEN).exists() }

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn snappy_copies_overlap() {
        // "abababab" : two letters and a copy of six from two back.
        assert_eq!(unsnap(&[8, 1 << 2, b'a', b'b', (6 - 4) << 2 | 1, 2]).unwrap(), b"abababab");
        assert!(unsnap(&[8, 1 << 2, b'a', b'b', (6 - 4) << 2 | 1, 9]).is_none() && unsnap(&[200]).is_none());
    }
    #[test]
    fn the_newest_word_wins_and_other_sites_stay_out() {
        let dir = tempfile::tempdir().unwrap();
        let put = |number: u64, rows: &[(&str, Option<&str>)]| {
            let mut body = number.to_le_bytes().to_vec(); body.extend((rows.len() as u32).to_le_bytes());
            for (key, value) in rows {
                body.push(u8::from(value.is_some())); body.push(key.len() as u8); body.extend(key.as_bytes());
                if let Some(value) = value { body.push(value.len() as u8 + 1); body.push(1); body.extend(value.as_bytes()); }
            }
            let mut out = vec![0; 4]; out.extend((body.len() as u16).to_le_bytes()); out.push(1); out.extend(body); out
        };
        let mut log = put(5, &[("_http://tauri.localhost\0\u{1}deviload-lang", Some("ru")), ("_https://example.com\0\u{1}deviload-theme", Some("bad"))]);
        log.extend(put(7, &[("_http://tauri.localhost\0\u{1}deviload-lang", Some("es")), ("_http://tauri.localhost\0\u{1}deviload-theme", Some("dark"))]));
        log.extend(put(9, &[("_http://tauri.localhost\0\u{1}deviload-theme", None), ("_http://tauri.localhost\0\u{1}something-else", Some("x"))]));
        std::fs::write(dir.path().join("000003.log"), log).unwrap();
        assert_eq!(chromium(dir.path()), HashMap::from([("deviload-lang".to_owned(), "es".to_owned())]));
    }
    #[test]
    fn followed_channels_come_along_and_never_replace_the_players_own() {
        let root = tempfile::tempdir().unwrap(); let (old, own) = (root.path().join("old"), root.path().join("own"));
        std::fs::create_dir_all(&old).unwrap(); std::fs::write(old.join("watches.json"), "old").unwrap();
        take_beside(&old, &own, root.path()); assert_eq!(std::fs::read_to_string(own.join("watches.json")).unwrap(), "old");
        std::fs::write(own.join("watches.json"), "mine").unwrap(); take_beside(&old, &own, root.path());
        assert_eq!(std::fs::read_to_string(own.join("watches.json")).unwrap(), "mine"); assert!(old.join("watches.json").is_file());
    }
    #[test]
    fn taking_over_copies_once_and_leaves_the_old_files() {
        let root = tempfile::tempdir().unwrap(); let (old, own) = (root.path().join("old"), root.path().join("own"));
        std::fs::create_dir_all(&old).unwrap();
        for name in ["queue.json", "library.json", "archive-v2-1.txt", "youtube-cookies.txt"] { std::fs::write(old.join(name), name).unwrap(); }
        assert!(take(&old, &own).unwrap() && taken(&own) && !take(&old, &own).unwrap());
        assert!(own.join("queue.json").is_file() && own.join("archive-v2-1.txt").is_file() && !own.join("youtube-cookies.txt").exists() && old.join("queue.json").is_file());
    }
}
