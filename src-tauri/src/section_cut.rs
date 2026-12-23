//! Devil Cut for the Qt player: what the editor's timeline shows of a file, and saving the edited video.
//! Clips name files of the library by key ("o12", "d12"); nothing outside the library is read.
use crate::section_library::file_of;
use crate::{binary, command, export_base, hevc_encoder, library_card, media_has_audio, plain_folder, probe_source, render_project_tracked, save_frame, section_downloads, ProjectExport, Source};
use serde_json::{json, Value};
use std::collections::HashMap;
use std::io::Read;
use std::path::{Path, PathBuf};
use std::process::Stdio;
use std::sync::atomic::{AtomicBool, AtomicU32, Ordering};
use std::sync::Once;

const DIR: &str = "cut";
const RATE: usize = 12_000;
/// Loudness is kept a hundred times a second, in rows of this many.
const BINS: usize = 100;
const WIDE: usize = 4096;
const MOST_FRAMES: usize = 24;
const MOST_FOLDERS: usize = 60;

static BUSY: AtomicBool = AtomicBool::new(false);
static STOPPED: AtomicBool = AtomicBool::new(false);
static CHILD: AtomicU32 = AtomicU32::new(0);
struct Working;
impl Working {
    fn begin() -> Result<Self, String> {
        if BUSY.swap(true, Ordering::AcqRel) { return Err("Another video is being saved".into()); }
        STOPPED.store(false, Ordering::Release);
        CHILD.store(0, Ordering::Release);
        Ok(Self)
    }
}
impl Drop for Working { fn drop(&mut self) { CHILD.store(0, Ordering::Release); BUSY.store(false, Ordering::Release); } }

pub fn stop() {
    STOPPED.store(true, Ordering::Release);
    let child = CHILD.swap(0, Ordering::AcqRel);
    if child != 0 { crate::kill_tree(child); }
}

/// The program is closing: the encoder is stopped and its unfinished file goes too.
pub fn close() {
    stop();
    for _ in 0..40 { if !BUSY.load(Ordering::Acquire) { break; } std::thread::sleep(std::time::Duration::from_millis(50)); }
}

// ---- What a file looks like and how it sounds

/// The files' own folders in the cache; the ones untouched the longest go first.
fn folder(dir: &Path, file: &Path) -> Result<PathBuf, String> {
    static SWEPT: Once = Once::new();
    let root = dir.join(DIR);
    SWEPT.call_once(|| {
        let mut all: Vec<_> = std::fs::read_dir(&root).into_iter().flatten().flatten().filter_map(|one| Some((one.metadata().ok()?.modified().ok()?, one.path()))).filter(|one| one.1.is_dir()).collect();
        all.sort();
        for (_, old) in all.iter().take(all.len().saturating_sub(MOST_FOLDERS)) { let _ = std::fs::remove_dir_all(old); }
    });
    let folder = root.join(library_card::cover_key(file).ok_or("The file is no longer at the saved path")?);
    std::fs::create_dir_all(&folder).map_err(|e| e.to_string())?;
    Ok(folder)
}

/// Small frames at the given moments, each kept as a file. A frame that cannot be drawn is an empty string.
fn frames(dir: &Path, file: &Path, times: &[f64], rough: bool) -> Result<Vec<String>, String> {
    if times.len() > MOST_FRAMES { return Err("Too many frames requested".into()); }
    let (folder, ffmpeg) = (folder(dir, file)?, binary("ffmpeg")?);
    let draw = |second: f64| -> Option<String> {
        if !second.is_finite() || second < 0.0 { return None; }
        let path = folder.join(format!("{}{}.jpg", (second * 1000.0).round() as u64, if rough { "r" } else { "" }));
        if path.metadata().is_ok_and(|meta| meta.len() > 0) { return Some(path.to_string_lossy().into_owned()); }
        let mut cmd = command(&ffmpeg);
        cmd.args(["-hide_banner", "-loglevel", "error", "-nostdin"]);
        // From afar the nearest key frame tells as much and comes many times sooner.
        if rough { cmd.arg("-noaccurate_seek"); }
        let output = cmd.args(["-ss", &second.to_string(), "-i"]).arg(file)
            .args(["-frames:v", "1", "-vf", "scale=-2:120", "-q:v", "5", "-f", "image2pipe", "-vcodec", "mjpeg", "-"]).output().ok()?;
        if !output.status.success() || output.stdout.is_empty() { return None; }
        let mut temp = tempfile::NamedTempFile::new_in(&folder).ok()?;
        std::io::Write::write_all(&mut temp, &output.stdout).ok()?;
        temp.persist(&path).ok()?;
        Some(path.to_string_lossy().into_owned())
    };
    let next = std::sync::atomic::AtomicUsize::new(0);
    let done = std::sync::Mutex::new(vec![String::new(); times.len()]);
    std::thread::scope(|scope| for _ in 0..3 {
        scope.spawn(|| loop {
            let n = next.fetch_add(1, Ordering::Relaxed);
            let Some(second) = times.get(n) else { break };
            if let Some(path) = draw(*second) { done.lock().unwrap()[n] = path; }
        });
    });
    Ok(done.into_inner().unwrap())
}

/// The loudness of every hundredth of a second, and how much of it is new there: a drum is new, a held note is not.
struct Heard { peaks: Vec<f32>, power: Vec<f32>, news: Vec<f32> }

fn hear(mut sound: impl Read) -> Heard {
    let step = RATE / BINS;
    let mut heard = Heard { peaks: vec![], power: vec![], news: vec![] };
    let (mut bytes, mut low, mut middle, mut last) = (vec![0u8; step * 2], 0f32, 0f32, [0f32; 3]);
    let slow = |hertz: f32| 1.0 - (-2.0 * std::f32::consts::PI * hertz / RATE as f32).exp();
    let (a, b) = (slow(150.0), slow(1800.0));
    loop {
        let mut filled = 0;
        while filled < bytes.len() { match sound.read(&mut bytes[filled..]) { Ok(0) | Err(_) => break, Ok(n) => filled += n } }
        if filled < 2 { break; }
        let (mut peak, mut all, mut bands) = (0f32, 0f32, [0f32; 3]);
        for pair in bytes[..filled / 2 * 2].chunks_exact(2) {
            let x = i16::from_le_bytes([pair[0], pair[1]]) as f32 / 32768.0;
            low += (x - low) * a;
            middle += (x - middle) * b;
            for (band, part) in bands.iter_mut().zip([low, middle - low, x - middle]) { *band += part * part; }
            peak = peak.max(x.abs());
            all += x * x;
        }
        let count = (filled / 2) as f32;
        let mut new = 0.0;
        for n in 0..3 {
            let level = (1.0 + 300.0 * (bands[n] / count).sqrt()).ln();
            new += (level - last[n]).max(0.0) * [1.4, 0.8, 1.0][n];
            last[n] = level;
        }
        heard.peaks.push(peak);
        heard.power.push((all / count).sqrt());
        heard.news.push(new);
        if filled < bytes.len() { break; }
    }
    heard
}

/// The beats of a song, by Ellis's method: the pace the whole song keeps, then the row of moments that is both even and loud.
fn beats(news: &[f32]) -> (Vec<f64>, f64) {
    let count = news.len().min(BINS * 60 * 20);
    if count < BINS * 4 { return (vec![], 0.0); }
    // Only what stands out of its own second counts.
    let mut sums = vec![0f64; count + 1];
    for n in 0..count { sums[n + 1] = sums[n] + news[n] as f64; }
    let hits: Vec<f64> = (0..count).map(|n| {
        let (from, to) = (n.saturating_sub(BINS / 2), (n + BINS / 2).min(count));
        (news[n] as f64 - (sums[to] - sums[from]) / (to - from) as f64).max(0.0)
    }).collect();
    let spread = (hits.iter().map(|x| x * x).sum::<f64>() / count as f64).sqrt();
    if spread < 1e-4 { return (vec![], 0.0); }
    // A hit is blurred a little: nobody plays to a hundredth of a second.
    let soft: Vec<f64> = (0..count).map(|n| (-3i64..=3).map(|d| { let at = n as i64 + d; if at < 0 || at >= count as i64 { 0.0 } else { hits[at as usize] / spread * (-(d * d) as f64 / 4.0).exp() } }).sum()).collect();
    let alike = |lag: usize| (lag..count).map(|n| soft[n] * soft[n - lag]).sum::<f64>() / (count - lag) as f64;
    let pace = (30..=110).map(|lag| {
        let octaves = (lag as f64 / 50.0).log2() / 0.9;
        (lag, (alike(lag) + 0.5 * alike(lag * 2)) * (-0.5 * octaves * octaves).exp())
    }).max_by(|a, b| a.1.total_cmp(&b.1)).unwrap().0 as f64;
    let (mut score, mut from) = (soft.clone(), vec![usize::MAX; count]);
    let (near, far) = ((pace / 2.0).round() as usize, (pace * 2.0).round() as usize);
    let price: Vec<f64> = (0..=far).map(|gap| if gap == 0 { 0.0 } else { let off = (gap as f64 / pace).ln(); 100.0 * off * off }).collect();
    for n in near..count {
        let mut best = (f64::NEG_INFINITY, usize::MAX);
        for gap in near..=far.min(n) { let one = score[n - gap] - price[gap]; if one > best.0 { best = (one, n - gap); } }
        if best.0 > 0.0 { score[n] = soft[n] + best.0; from[n] = best.1; }
    }
    let Some(mut at) = (count.saturating_sub(far)..count).max_by(|a, b| score[*a].total_cmp(&score[*b])) else { return (vec![], 0.0) };
    let mut found = vec![at];
    while from[at] != usize::MAX { at = from[at]; found.push(at); }
    found.reverse();
    // The silence before the first note and after the last one has no beats.
    let loud = |n: usize| news[n.saturating_sub(4)..(n + 5).min(count)].iter().any(|x| *x as f64 > spread * 0.3);
    let first = found.iter().position(|n| loud(*n)).unwrap_or(found.len());
    let last = found.iter().rposition(|n| loud(*n)).map_or(0, |n| n + 1);
    if last <= first + 3 { return (vec![], 0.0); }
    // The middle of the bin; the pace is the usual distance between the beats found.
    let times: Vec<f64> = found[first..last].iter().map(|n| (*n as f64 + 0.5) / BINS as f64).collect();
    let bpm = 60.0 * (times.len() - 1) as f64 / (times[times.len() - 1] - times[0]);
    (times, bpm)
}

/// Pauses in the speech: quiet beside the loud parts of the same file, and long enough to be worth cutting.
fn pauses(power: &[f32]) -> Vec<[f64; 2]> {
    let mut order = power.to_vec();
    order.sort_by(f32::total_cmp);
    let Some(loud) = order.get(order.len() * 9 / 10).copied().filter(|loud| *loud > 0.002) else { return vec![] };
    let floor = (loud * 0.06).max(0.0015);
    let (mut out, mut from) = (vec![], None);
    for n in 0..=power.len() {
        // One click inside a pause does not end it.
        let quiet = n < power.len() && (power[n] < floor || power[n.saturating_sub(3)..(n + 4).min(power.len())].iter().filter(|x| **x >= floor).count() <= 2);
        match (quiet, from) {
            (true, None) => from = Some(n),
            (false, Some(start)) => {
                from = None;
                // The breath around the words stays.
                let (a, b) = (if start == 0 { 0.0 } else { start as f64 / BINS as f64 + 0.15 }, if n == power.len() { n as f64 / BINS as f64 } else { n as f64 / BINS as f64 - 0.15 });
                if b - a >= 0.35 && out.len() < 2000 { out.push([a, b]); }
            }
            _ => {}
        }
    }
    out
}

/// The sound of a file as a grey picture: a dot for each hundredth of a second, row after row.
fn wave(dir: &Path, file: &Path) -> Result<Value, String> {
    let folder = folder(dir, file)?;
    let (picture, about) = (folder.join("wave.pgm"), folder.join("wave1.json"));
    if let Some(known) = std::fs::read(&about).ok().and_then(|bytes| serde_json::from_slice::<Value>(&bytes).ok()) {
        if known["bins"] == 0 || picture.is_file() { return Ok(known); }
    }
    let mut heard = Heard { peaks: vec![], power: vec![], news: vec![] };
    if media_has_audio(file)? {
        let mut child = command(&binary("ffmpeg")?).args(["-hide_banner", "-loglevel", "quiet", "-nostdin", "-i"]).arg(file)
            .args(["-map", "0:a:0", "-ac", "1", "-ar", &RATE.to_string(), "-f", "s16le", "-"])
            .stdin(Stdio::null()).stdout(Stdio::piped()).stderr(Stdio::null()).spawn().map_err(|e| e.to_string())?;
        crate::child_job::bind(&child);
        heard = hear(std::io::BufReader::with_capacity(1 << 16, child.stdout.take().unwrap()));
        let _ = child.wait();
    }
    let bins = heard.peaks.len();
    if bins > 0 {
        let rows = bins.div_ceil(WIDE);
        let top = heard.peaks.iter().copied().fold(0.05f32, f32::max);
        let mut dots = format!("P5\n{WIDE} {rows}\n255\n").into_bytes();
        dots.extend(heard.peaks.iter().map(|peak| ((peak / top).sqrt() * 255.0).round() as u8));
        dots.resize(dots.len() + rows * WIDE - bins, 0);
        std::fs::write(&picture, dots).map_err(|e| e.to_string())?;
    }
    let (beats, bpm) = beats(&heard.news);
    let known = json!({"file": if bins > 0 { picture.to_string_lossy().into_owned() } else { String::new() }, "bins": bins, "rate": BINS, "wide": WIDE, "rows": bins.div_ceil(WIDE),
        "beats": beats, "bpm": bpm, "quiet": pauses(&heard.power)});
    std::fs::write(&about, known.to_string()).map_err(|e| e.to_string())?;
    Ok(known)
}

// ---- Saving

/// A name every file system takes, and never one that is there already.
pub(crate) fn output(first: &Path, folder: &str, name: &str, format: &str) -> Result<PathBuf, String> {
    let base = export_base(first, &if folder.trim().is_empty() { String::new() } else { plain_folder(folder).to_string_lossy().into_owned() })?;
    let ending = format!(".{format}");
    let name = name.trim();
    let name = name.char_indices().rev().nth(ending.len() - 1).filter(|(at, _)| name[*at..].eq_ignore_ascii_case(&ending)).map_or(name, |(at, _)| &name[..at]);
    let clean: String = name.chars().map(|c| if c.is_control() || r#"<>:"/\|?*"#.contains(c) { ' ' } else { c }).take(120).collect();
    let clean = clean.split_whitespace().collect::<Vec<_>>().join(" ").trim_matches('.').trim().to_owned();
    let stem = if clean.is_empty() { "Devil Cut" } else { &clean };
    (1..10_000).map(|n| base.with_file_name(if n == 1 { format!("{stem}.{format}") } else { format!("{stem} {n}.{format}") }))
        .find(|path| !path.exists() && !crate::writing_path(path).exists()).ok_or_else(|| "Could not pick a name for the new file".into())
}

/// The editor's project in the renderer's words: a file is known there by a number.
fn translated(project: &Value, find: &dyn Fn(&str) -> Result<PathBuf, String>) -> Result<(ProjectExport, Vec<PathBuf>), String> {
    let mut files: Vec<PathBuf> = vec![];
    let mut known: HashMap<String, usize> = HashMap::new();
    let mut place = |one: &Value| -> Result<Value, String> {
        let key = one["key"].as_str().unwrap_or("");
        let at = match known.get(key) { Some(at) => *at, None => { files.push(find(key)?); known.insert(key.to_owned(), files.len() - 1); files.len() - 1 } };
        let mut out = one.clone();
        out["jobId"] = json!(at);
        Ok(out)
    };
    let mut out = project.clone();
    for (from, to) in [("clips", "clips"), ("sounds", "audio")] {
        out[to] = Value::Array(project[from].as_array().into_iter().flatten().map(&mut place).collect::<Result<_, _>>()?);
    }
    out["music"] = if project["music"].is_object() { place(&project["music"])? } else { Value::Null };
    Ok((serde_json::from_value(out).map_err(|e| e.to_string())?, files))
}

fn render(project: &Value, find: &dyn Fn(&str) -> Result<PathBuf, String>, progress: &dyn Fn(f64)) -> Result<PathBuf, String> {
    let _working = Working::begin()?;
    let (export, files) = translated(project, find)?;
    let mut seen: HashMap<u64, Source> = HashMap::new();
    let mut source = |id: u64| -> Result<Source, String> {
        let path = &files[id as usize];
        if !seen.contains_key(&id) { seen.insert(id, probe_source(path)?); }
        let one = &seen[&id];
        Ok(Source { path: one.path.clone(), duration: one.duration, has_audio: one.has_audio, width: one.width, height: one.height })
    };
    let clips = export.clips.iter().map(|clip| source(clip.job_id)).collect::<Result<Vec<_>, _>>()?;
    let sound = |id: u64| -> Result<Source, String> {
        let path = files[id as usize].clone();
        Ok(Source { has_audio: media_has_audio(&path)?, duration: crate::video_duration(&path)?, path, width: 0, height: 0 })
    };
    let sounds = export.audio.iter().map(|piece| sound(piece.job_id)).collect::<Result<Vec<_>, _>>()?;
    let music = export.music.as_ref().map(|music| sound(music.job_id)).transpose()?;
    let first = &clips.first().ok_or("A project needs from 1 to 60 clips")?.path;
    let output = output(first, &export.folder, project["name"].as_str().unwrap_or(""), &export.format)?;
    let result = render_project_tracked(&clips, &export, music.as_ref(), &sounds, &output, progress, &|child| {
        CHILD.store(child, Ordering::Release);
        // "Stop" may have come between the click and the start.
        if STOPPED.load(Ordering::Acquire) { crate::kill_tree(child); }
    });
    if STOPPED.load(Ordering::Acquire) && result.is_err() { return Err("Cancelled".into()); }
    result.map(|_| output)
}

pub fn call(name: &str, args: &Value, dir: &Path, deviload: Option<&Path>, say: fn(&str, Value)) -> Result<Value, String> {
    if name == "cutStop" { stop(); return Ok(Value::Null); }
    let engine = section_downloads::engine(dir, say)?;
    let text = |name: &str| args[name].as_str().unwrap_or("").to_owned();
    let number = |name: &str| args[name].as_f64().unwrap_or(0.0);
    let find = |key: &str| file_of(key, &engine, deviload);
    let share = |event: &'static str| { let last = AtomicU32::new(u32::MAX); move |part: f64| { let now = (part * 500.0) as u32; if last.swap(now, Ordering::Relaxed) != now { say(event, json!(part)); } } };
    match name {
        "cutInfo" => {
            let source = probe_source(&find(&text("key"))?)?;
            Ok(json!({"duration": source.duration, "width": source.width, "height": source.height, "audio": source.has_audio}))
        }
        "cutFrames" => frames(dir, &find(&text("key"))?, &args["times"].as_array().into_iter().flatten().filter_map(Value::as_f64).collect::<Vec<_>>(), args["rough"] == true).map(|all| json!(all)),
        "cutWave" => wave(dir, &find(&text("key"))?),
        "cutOptions" => Ok(json!({"hevc": hevc_encoder().is_some()})),
        "cutRender" => render(&args["project"], &find, &share("cut-part")).map(|file| json!(file)),
        "cutPicture" => save_frame(&find(&text("key"))?, number("second")).map(|file| json!(file)),
        // Projects made in Deviload; they stay as they are there.
        "cutOld" => Ok(deviload.and_then(|dir| std::fs::read(dir.join("library.json")).ok()).and_then(|bytes| serde_json::from_slice::<Value>(&bytes).ok()).map_or(Value::Null, |mut store| store["projects"].take())),
        _ => Err("Unknown command".into()),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// A drum every `gap` seconds over a quiet hum, as 16-bit sound.
    fn drum(gap: f64, seconds: f64, first: f64) -> Vec<u8> {
        (0..(seconds * RATE as f64) as usize).flat_map(|n| {
            let t = n as f64 / RATE as f64;
            let since = if t < first { 9.0 } else { (t - first) % gap };
            let x = 0.02 * (t * 220.0 * 6.283).sin() + 0.8 * (-since * 30.0).exp() * (since * 90.0 * 6.283).sin();
            ((x * 32767.0) as i16).to_le_bytes()
        }).collect()
    }

    #[test]
    fn music_beats_are_found_where_the_drum_is() {
        for (gap, first) in [(0.5, 0.73), (0.6, 0.2), (0.4286, 0.31)] {
            let heard = hear(&drum(gap, 30.0, first)[..]);
            let (found, bpm) = beats(&heard.news);
            assert!((bpm - 60.0 / gap).abs() < 1.5, "{bpm} for {gap}");
            let off = found.iter().map(|t| { let part = (t - first).rem_euclid(gap); part.min(gap - part) }).fold(0.0, f64::max);
            assert!(off < 0.035, "{off} for {gap}: {found:?}");
            assert!(found.len() as f64 > 28.0 / gap - 3.0);
        }
        assert!(beats(&vec![0.0; 3000]).0.is_empty() && beats(&[1.0; 10]).0.is_empty());
    }

    #[test]
    fn music_pauses_leave_the_breath_around_words() {
        let mut power = vec![0.2f32; 200];
        power.extend([0.0005; 150]);
        power.extend([0.2; 100]);
        power.extend([0.0005; 30]);
        power.extend([0.2; 100]);
        let found = pauses(&power);
        assert_eq!(found.len(), 1, "{found:?}");
        assert!((found[0][0] - 2.15).abs() < 0.05 && (found[0][1] - 3.35).abs() < 0.05, "{found:?}");
        assert!(pauses(&[0.0; 500]).is_empty());
    }

    #[test]
    fn music_projects_name_files_once_and_names_never_clash() {
        let find = |key: &str| if key == "o9" { Err("Task not found".into()) } else { Ok(PathBuf::from(key)) };
        let project = json!({"clips": [{"key": "o1", "start": 0.0, "end": 2.0}, {"key": "d1", "start": 0.0, "end": 1.0, "look": {"warmth": 0.5}}, {"key": "o1", "start": 2.0, "end": 3.0}],
            "sounds": [{"key": "d1", "start": 0.0, "end": 1.0, "at": 0.5}], "music": {"key": "o3", "volume": 0.4, "start": 12.5}, "fps": 60});
        let (export, files) = translated(&project, &find).unwrap();
        assert_eq!(files, [PathBuf::from("o1"), PathBuf::from("d1"), PathBuf::from("o3")]);
        assert_eq!(export.clips.iter().map(|clip| clip.job_id).collect::<Vec<_>>(), [0, 1, 0]);
        assert_eq!((export.audio[0].job_id, export.music.as_ref().unwrap().job_id, export.music.unwrap().start, export.fps), (1, 2, 12.5, 60));
        assert!(translated(&json!({"clips": [{"key": "o9", "start": 0.0, "end": 2.0}]}), &find).is_err());
        let dir = tempfile::tempdir().unwrap();
        let source = dir.path().join("a.mp4");
        let one = output(&source, "", " Мой: клип? ", "mp4").unwrap();
        assert!(one.ends_with("Мой клип.mp4"), "{one:?}");
        std::fs::write(&one, "x").unwrap();
        assert!(output(&source, "", "Мой клип", "mp4").unwrap().ends_with("Мой клип 2.mp4"));
        assert!(output(&source, "", "", "gif").unwrap().ends_with("Devil Cut.gif"));
        // A name typed with the ending keeps only one of them, and a file already there is never replaced.
        assert!(output(&source, "", "Отпуск.MP4", "mp4").unwrap().ends_with("Отпуск.mp4"));
        assert!(output(&source, "", "Отпуск v1.5", "mp4").unwrap().ends_with("Отпуск v1.5.mp4"));
    }

    #[test]
    #[ignore = "requires FFmpeg and FFprobe; uses only generated local files"]
    fn music_cut_draws_hears_saves_and_stops() {
        let root = tempfile::tempdir().unwrap();
        let (video, song) = (root.path().join("v.mp4"), root.path().join("s.wav"));
        let make = |args: &[&str], out: &Path| assert!(command(&binary("ffmpeg").unwrap()).args(["-hide_banner", "-loglevel", "error"]).args(args).arg(out).status().unwrap().success());
        make(&["-f", "lavfi", "-i", "testsrc2=s=320x180:r=30:d=4", "-f", "lavfi", "-i", "sine=frequency=440:duration=4", "-c:v", "libx264", "-pix_fmt", "yuv420p", "-c:a", "aac", "-shortest"], &video);
        make(&["-f", "lavfi", "-i", "sine=frequency=220:duration=3"], &song);
        let drawn = frames(root.path(), &video, &[0.5, 2.0, -1.0], false).unwrap();
        assert!(Path::new(&drawn[0]).is_file() && Path::new(&drawn[1]).is_file() && drawn[2].is_empty());
        let heard = wave(root.path(), &video).unwrap();
        assert!((heard["bins"].as_u64().unwrap() as i64 - 400).abs() < 12, "{heard}");
        assert_eq!(std::fs::metadata(heard["file"].as_str().unwrap()).unwrap().len(), (WIDE + "P5\n4096 1\n255\n".len()) as u64);
        let find = |key: &str| Ok(if key == "s" { song.clone() } else { video.clone() });
        let project = json!({"name": "Проба", "canvas": "9:16", "fit": "blur", "quality": 480, "format": "mp4", "codec": "h264", "fps": 60, "music": {"key": "s", "volume": 0.5, "start": 2.0},
            "clips": [{"key": "v", "start": 0.0, "end": 2.0, "look": {"warmth": 0.6, "caption": "Да", "captionSize": 1.4}}, {"key": "v", "start": 1.0, "end": 3.0, "look": {"transition": "fadewhite"}}, {"key": "v", "start": 0.0, "end": 1.0, "look": {"transition": "slideup"}}]});
        let parts = std::sync::Mutex::new(vec![]);
        let made = render(&project, &find, &|part| parts.lock().unwrap().push(part)).unwrap();
        let about = probe_source(&made).unwrap();
        assert!((about.duration - 4.0).abs() < 0.2 && about.has_audio && about.width == 480 && about.height == 854, "{}", about.duration);
        assert!(parts.lock().unwrap().len() > 1);
        // Every format and codec of the save window makes a file that reads back.
        let mut tried: Vec<(&str, &str)> = vec![("mov", "h264"), ("mov", "prores"), ("mkv", "h265"), ("mkv", "vp9"), ("webm", "vp9"), ("webm", "av1"), ("mp4", "av1"), ("mp4", "h265"), ("gif", "h264")];
        tried.extend([("mp3", "h264"), ("m4a", "h264"), ("wav", "h264"), ("flac", "h264")]);
        for (n, (format, codec)) in tried.into_iter().enumerate() {
            let grade = ["light", "high", "best"][n % 3];
            let one = json!({"name": "Вид", "quality": 360, "format": format, "codec": codec, "fps": 25, "grade": grade, "clips": [{"key": "v", "start": 0.0, "end": 1.0}]});
            let made = render(&one, &find, &|_| {}).unwrap_or_else(|error| panic!("{format} {codec}: {error}"));
            assert_eq!(made.extension().unwrap(), format);
            assert!((crate::video_duration(&made).unwrap() - 1.0).abs() < 0.15, "{format} {codec}");
            if n < 8 { assert_eq!(probe_source(&made).unwrap().height, 360); }
        }
        assert!(render(&json!({"format": "webm", "codec": "h264", "clips": [{"key": "v", "start": 0.0, "end": 1.0}]}), &find, &|_| {}).is_err());
        // A long one is stopped at its first sign of life and leaves nothing behind.
        let long = json!({"name": "Долго", "quality": 2160, "clips": vec![json!({"key": "v", "start": 0.0, "end": 4.0, "look": {"speed": 0.5}}); 30]});
        std::thread::scope(|scope| {
            let work = scope.spawn(|| render(&long, &find, &|_| {}));
            while CHILD.load(Ordering::Acquire) == 0 { std::thread::sleep(std::time::Duration::from_millis(20)); }
            std::thread::sleep(std::time::Duration::from_millis(500));
            stop();
            assert_eq!(work.join().unwrap().unwrap_err(), "Cancelled");
        });
        assert!(!std::fs::read_dir(root.path()).unwrap().flatten().any(|one| one.file_name().to_string_lossy().starts_with("Долго")));
    }
}
