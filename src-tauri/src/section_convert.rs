//! The converter for the Qt player: any video, sound or photo becomes another format, and a short try
//! shows beforehand how it will look and what it will take. The source file is never changed.
use crate::convert::{self, Conversion, Converter, MediaFile};
use crate::{binary, command, ffmpeg_command, library_card, muxer_for, section_cut, video_encoder, writing_path};
use serde::Deserialize;
use serde_json::{json, Value};
use std::collections::{HashMap, HashSet};
use std::path::{Path, PathBuf};
use std::process::Command;
use std::sync::atomic::{AtomicU32, AtomicUsize, Ordering};
use std::sync::{Arc, LazyLock, Mutex, OnceLock};

const PHOTOS: [&str; 11] = ["jpg", "jpeg", "png", "webp", "bmp", "heic", "heif", "avif", "tif", "tiff", "jxl"];
const MOST: usize = 500;
const DIR: &str = "convert";
const MAX_GIF: f64 = 60.5;

/// What runs now, each under its own name, so that one can be stopped without the others.
static JOBS: LazyLock<Mutex<HashMap<String, Arc<Converter>>>> = LazyLock::new(Mutex::default);
/// Names already promised to files on their way: a.wav and a.flac both want to be a.mp3.
static TAKEN: LazyLock<Mutex<HashSet<PathBuf>>> = LazyLock::new(Mutex::default);

struct Running(String, Arc<Converter>);
impl Running {
    fn begin(id: &str) -> Self {
        let state = Arc::new(Converter::default());
        // A new try ends the one before it.
        if let Some(old) = JOBS.lock().unwrap().insert(id.to_owned(), state.clone()) { convert::cancel(&old); }
        Self(id.to_owned(), state)
    }
}
impl Drop for Running {
    fn drop(&mut self) { let mut jobs = JOBS.lock().unwrap(); if jobs.get(&self.0).is_some_and(|one| Arc::ptr_eq(one, &self.1)) { jobs.remove(&self.0); } }
}
struct Name(PathBuf);
impl Name {
    fn claim(source: &Path, folder: &str, name: &str, format: &str) -> Result<Self, String> {
        let mut taken = TAKEN.lock().unwrap();
        let stem = source.file_stem().unwrap_or_default().to_string_lossy().into_owned();
        let wanted = if name.trim().is_empty() { &stem } else { name };
        let first = section_cut::output(source, folder, wanted, format)?;
        if taken.insert(first.clone()) { return Ok(Self(first)); }
        let stem = first.file_stem().unwrap_or_default().to_string_lossy().into_owned();
        for n in 2..10_000 {
            let path = first.with_file_name(format!("{stem} {n}.{format}"));
            if !path.exists() && taken.insert(path.clone()) { return Ok(Self(path)); }
        }
        Err("Could not pick a name for the new file".into())
    }
}
impl Drop for Name { fn drop(&mut self) { TAKEN.lock().unwrap().remove(&self.0); } }

fn stop(id: &str) { for (name, job) in JOBS.lock().unwrap().iter() { if id.is_empty() || id == name { convert::cancel(job); } } }
/// The program is closing: what is unfinished goes with its files.
pub fn close() {
    stop("");
    for _ in 0..40 { if JOBS.lock().unwrap().is_empty() { break; } std::thread::sleep(std::time::Duration::from_millis(50)); }
}

fn ending(path: &Path) -> String { path.extension().and_then(|one| one.to_str()).unwrap_or("").to_ascii_lowercase() }
fn is_photo(path: &Path) -> bool { PHOTOS.contains(&ending(path).as_str()) }

// ---- What was brought

fn gather(path: &Path, deep: usize, out: &mut Vec<PathBuf>) {
    if out.len() >= MOST { return; }
    if !path.is_dir() { out.push(path.to_path_buf()); return; }
    let mut inside: Vec<_> = std::fs::read_dir(path).into_iter().flatten().flatten().map(|one| one.path()).collect();
    inside.sort();
    for one in inside {
        if one.is_dir() { if deep > 0 { gather(&one, deep - 1, out); } }
        else if out.len() < MOST && (is_photo(&one) || convert::MEDIA.contains(&ending(&one).as_str())) { out.push(one); }
    }
}

fn photo(path: &Path) -> Result<Value, String> {
    let output = command(&binary("ffprobe")?).args(["-v", "error", "-show_entries", "stream=codec_name,width,height,pix_fmt,disposition:stream_side_data=rotation:stream_group=nb_streams:stream_group_components=width,height", "-of", "json"]).arg(path).output().map_err(|e| e.to_string())?;
    let info: Value = serde_json::from_slice(&output.stdout).unwrap_or_default();
    // A phone's photo may be a mosaic; its own size is told apart from the size of the tiles.
    let whole = info["stream_groups"].as_array().into_iter().flatten().flat_map(|group| group["components"].as_array().into_iter().flatten()).find(|one| one["width"].as_u64().is_some());
    let stream = info["streams"].as_array().and_then(|all| all.iter().max_by_key(|one| one["width"].as_u64().unwrap_or(0))).ok_or("This picture could not be read")?;
    let size = |name: &str| whole.unwrap_or(stream)[name].as_u64().or_else(|| stream[name].as_u64()).unwrap_or(0);
    let (mut width, mut height) = (size("width"), size("height"));
    if width == 0 || height == 0 { return Err("This picture could not be read".into()); }
    let turned = stream["side_data_list"].as_array().into_iter().flatten().filter_map(|side| side["rotation"].as_f64()).any(|angle| (angle.abs() as u32) % 180 == 90);
    if turned { std::mem::swap(&mut width, &mut height); }
    let pixels = stream["pix_fmt"].as_str().unwrap_or("");
    Ok(json!({"kind": "photo", "width": width, "height": height, "videoCodec": stream["codec_name"], "clear": clear(pixels)}))
}
/// The picture has see-through places.
fn clear(pixels: &str) -> bool { pixels.contains("rgba") || pixels.contains("argb") || pixels.contains("abgr") || pixels.contains("bgra") || pixels.starts_with("yuva") || pixels.starts_with("ya") || pixels == "pal8" }

fn look(path: &Path) -> Value {
    let found = if is_photo(path) { photo(path) } else {
        convert::probe_with_state(path, None).and_then(|file| {
            let kind = if file.video { "video" } else { "audio" };
            let mut out = serde_json::to_value(file).map_err(|e| e.to_string())?;
            out["kind"] = json!(kind);
            Ok(out)
        })
    };
    let mut out = found.unwrap_or_else(|error| json!({"error": error, "kind": "none"}));
    out["path"] = json!(path);
    out["name"] = json!(path.file_name().unwrap_or_default().to_string_lossy());
    out["bytes"] = json!(path.metadata().map(|meta| meta.len()).unwrap_or(0));
    out
}
fn look_all(paths: Vec<PathBuf>) -> Vec<Value> {
    let mut files = vec![];
    for path in paths { gather(&path, 4, &mut files); }
    let (next, done) = (AtomicUsize::new(0), Mutex::new(vec![Value::Null; files.len()]));
    std::thread::scope(|scope| for _ in 0..4 { scope.spawn(|| loop {
        let n = next.fetch_add(1, Ordering::Relaxed);
        let Some(path) = files.get(n) else { break };
        let found = look(path);
        done.lock().unwrap()[n] = found;
    }); });
    done.into_inner().unwrap()
}

// ---- What it becomes

#[derive(Deserialize, Default, Clone)]
#[serde(rename_all = "camelCase", default)]
struct Job {
    path: String, name: String, folder: String,
    format: String, codec: String, grade: String,
    /// The short side at most; 0 keeps the size. Frames a second at most; 0 keeps them.
    size: u32, fps: u32,
    /// Megabytes at most; 0 is no limit.
    limit: u32,
    /// Only the wrapping changes, what is inside is taken as it is.
    copy: bool,
    /// The video card does the work.
    fast: bool,
    /// All sounds equally loud.
    level: bool,
    video_track: Option<u32>, audio_tracks: Option<Vec<u32>>, subtitle_tracks: Option<Vec<u32>>,
}
impl Job {
    fn grade(&self) -> Result<usize, String> { ["light", "normal", "high", "best"].iter().position(|one| *one == self.grade).ok_or_else(|| "Unknown conversion quality".into()) }
    fn sound_only(&self) -> bool { ["mp3", "m4a", "opus", "wav", "flac"].contains(&self.format.as_str()) }
    fn check(&self) -> Result<(), String> {
        let codecs: &[&str] = match self.format.as_str() {
            "mp4" => &["h264", "h265", "av1"], "mov" => &["h264", "h265", "prores"], "mkv" => &["h264", "h265", "av1", "vp9"], "webm" => &["vp9", "av1"],
            "gif" | "mp3" | "m4a" | "opus" | "wav" | "flac" | "jpg" | "png" | "webp" | "avif" => &[],
            _ => return Err("Unknown conversion".into()),
        };
        if !codecs.is_empty() && !codecs.contains(&self.codec.as_str()) { return Err("Unknown video codec".into()); }
        if ![0, 24, 25, 30, 50, 60].contains(&self.fps) { return Err("Unknown frame rate".into()); }
        self.grade().map(|_| ())
    }
    fn scale(&self, automatic: Option<u32>) -> Result<String, String> { convert::scale_filter(&if self.size == 0 { String::new() } else { self.size.to_string() }, automatic) }
}

/// The video card's encoder for this codec, tried once on a tiny picture: being listed is not yet being able.
fn card(codec: &str) -> Option<&'static str> {
    static FOUND: OnceLock<Vec<&'static str>> = OnceLock::new();
    let names = FOUND.get_or_init(|| {
        let Ok(ffmpeg) = binary("ffmpeg") else { return vec![] };
        std::thread::scope(|scope| {
            let tries: Vec<_> = ["h264", "hevc", "av1"].into_iter().map(|codec| { let ffmpeg = &ffmpeg; scope.spawn(move || {
                let all: [&'static str; 3] = match codec { "h264" => ["h264_nvenc", "h264_qsv", "h264_amf"], "hevc" => ["hevc_nvenc", "hevc_qsv", "hevc_amf"], _ => ["av1_nvenc", "av1_qsv", "av1_amf"] };
                all.into_iter().find(|name| command(ffmpeg).args(["-v", "error", "-nostdin", "-f", "lavfi", "-i", "color=s=320x240:r=25:d=0.2", "-pix_fmt", "yuv420p", "-c:v", name, "-f", "null", "-"]).output().is_ok_and(|done| done.status.success()))
            }) }).collect();
            tries.into_iter().filter_map(|one| one.join().ok().flatten()).collect()
        })
    });
    let start = match codec { "h264" => "h264_", "h265" => "hevc_", "av1" => "av1_", _ => return None };
    names.iter().copied().find(|name| name.starts_with(start))
}
fn card_args(name: &'static str, codec: &str, grade: usize) -> Vec<&'static str> {
    let level = match codec { "av1" => ["42", "34", "27", "20"], "h265" => ["32", "27", "23", "19"], _ => ["30", "24", "20", "16"] }[grade];
    let mut args = vec!["-c:v", name];
    if name.ends_with("nvenc") { args.extend(["-preset", "p5", "-tune", "hq", "-rc", "vbr", "-cq", level, "-b:v", "0", "-spatial-aq", "1"]); }
    else if name.ends_with("qsv") { args.extend(["-global_quality", level]); }
    else { args.extend(["-rc", "cqp", "-qp_i", level, "-qp_p", level]); }
    args
}

pub(crate) const FLAT: &str = "zscale=t=linear:npl=203,format=gbrpf32le,zscale=p=bt709,tonemap=tonemap=mobius:desat=0,zscale=t=bt709:m=bt709:r=tv";
/// The way from the source's picture to the new one. HDR stays itself where the format can hold it, and is brought to usual colours where not.
fn picture(job: &Job, file: &MediaFile, automatic: Option<u32>) -> Result<(String, &'static str), String> {
    let mut chain = vec![];
    if job.fps > 0 && file.fps > job.fps as f64 + 0.5 { chain.push(format!("fps={}", job.fps)); }
    let deep = file.hdr && ["h265", "av1"].contains(&job.codec.as_str()) && job.limit == 0;
    if file.hdr && !deep { chain.push(FLAT.into()); }
    chain.push(job.scale(automatic)?);
    Ok((chain.join(","), if job.codec == "prores" { "yuv422p10le" } else if deep { "yuv420p10le" } else { "yuv420p" }))
}
const LEVEL: &str = "loudnorm=I=-14:TP=-1.5:LRA=11,aresample=48000";

/// Everything FFmpeg is told about a sound or a video after its input.
fn encode(cmd: &mut Command, job: &Job, file: &MediaFile, hard: Option<&'static str>, whole: bool) -> Result<(), String> {
    let grade = job.grade()?;
    let sounds = convert::selected_tracks(file, &job.audio_tracks, "audio")?;
    let rate = |all: [&'static str; 4]| all[grade];
    if job.sound_only() {
        let sound = *sounds.first().ok_or("This file has no sound")?;
        convert::map_tracks(cmd, &[sound]);
        // The cover inside a song goes on with it.
        if let Some(cover) = file.cover.filter(|_| whole && !file.video && ["mp3", "m4a", "flac"].contains(&job.format.as_str())) { cmd.args(["-map", &format!("0:{cover}"), "-c:v", "copy", "-disposition:v", "attached_pic"]); } else { cmd.arg("-vn"); }
        if job.level { cmd.args(["-af", LEVEL]); }
        let deep = file.bits > 16;
        cmd.args(match job.format.as_str() {
            "mp3" => vec!["-c:a", "libmp3lame", "-b:a", rate(["128k", "192k", "256k", "320k"]), "-id3v2_version", "3"],
            "m4a" => vec!["-c:a", "aac", "-b:a", rate(["128k", "192k", "256k", "320k"]), "-movflags", "+faststart"],
            "opus" => vec!["-c:a", "libopus", "-b:a", rate(["64k", "96k", "128k", "192k"])],
            "wav" => vec!["-c:a", if deep { "pcm_s24le" } else { "pcm_s16le" }],
            _ => if job.level && !deep { vec!["-c:a", "flac", "-sample_fmt", "s16"] } else { vec!["-c:a", "flac"] },
        }).args(["-map_metadata", "0"]);
        return Ok(());
    }
    let video = match job.video_track { Some(index) => file.tracks.iter().find(|track| track.index == index && track.kind == "video").ok_or("A selected media track is no longer available. Read the file again.")?.index, None => file.video_index };
    if !file.video { return Err("This file has no picture".into()); }
    cmd.args(["-map", &format!("0:{video}")]);
    if job.format == "gif" {
        let (fps, wide) = [(8, 360), (12, 480), (15, 640), (20, 800)][grade];
        let flat = if file.hdr { format!("{FLAT},") } else { String::new() };
        cmd.args(["-an", "-vf", &format!("{flat}fps={fps},scale='min({wide},iw)':-2:flags=lanczos,split[a][b];[a]palettegen[p];[b][p]paletteuse"), "-loop", "0"]);
        return Ok(());
    }
    convert::map_tracks(cmd, &sounds);
    let (chain, pixels) = picture(job, file, None)?;
    cmd.args(["-vf", &chain]);
    cmd.args(match hard { Some(name) => card_args(name, &job.codec, grade), None => video_encoder(&job.codec, grade) });
    cmd.args(["-pix_fmt", if hard.is_some() && pixels == "yuv420p10le" { "p010le" } else { pixels }]);
    if job.codec == "h265" && job.format != "mkv" { cmd.args(["-tag:v", "hvc1"]); }
    // Sound the new file can hold is not squeezed a second time. In a short piece it is: copied, it would start before the picture.
    let fits: &[&str] = match job.format.as_str() { "webm" => &["opus"], "mkv" => &["aac", "opus"], _ => &["aac"] };
    if whole && !job.level && grade > 0 && job.codec != "prores" && sounds.iter().all(|track| fits.contains(&track.codec.as_str())) { cmd.args(["-c:a", "copy"]); }
    else {
        if job.level { cmd.args(["-af", LEVEL]); }
        cmd.args(match (job.format.as_str(), job.codec.as_str()) {
            (_, "prores") => vec!["-c:a", "pcm_s16le"],
            ("webm", _) => vec!["-c:a", "libopus", "-b:a", rate(["96k", "128k", "160k", "256k"])],
            _ => vec!["-c:a", "aac", "-b:a", rate(["128k", "192k", "256k", "320k"])],
        });
    }
    if whole {
        let words = convert::selected_tracks(file, &job.subtitle_tracks, "subtitle")?;
        if !words.is_empty() {
            if job.format != "mkv" && words.iter().any(|track| !convert::text_subtitle(track)) { return Err("Picture subtitles fit only into MKV".into()); }
            convert::map_tracks(cmd, &words);
            cmd.args(["-c:s", match job.format.as_str() { "mkv" if words.iter().all(|track| convert::copy_compatible("mkv", track)) => "copy", "mkv" => "srt", "webm" => "webvtt", _ => "mov_text" }]);
        }
        cmd.args(["-map_metadata", "0", "-map_chapters", "0"]);
        if job.format == "mp4" || job.format == "mov" { cmd.args(["-movflags", "+faststart"]); }
    }
    Ok(())
}

/// A photo into another format. Where nothing can be see-through, white lies under it.
fn develop(cmd: &mut Command, job: &Job, see_through: bool) -> Result<(), String> {
    let grade = job.grade()?;
    let flat = see_through && ["jpg", "avif"].contains(&job.format.as_str());
    let scale = if job.size == 0 { "null".to_owned() } else { let short = job.size; format!("scale=w='trunc(iw*min(1,{short}/min(iw,ih)))':h='trunc(ih*min(1,{short}/min(iw,ih)))':flags=lanczos") };
    let even = if job.format == "avif" { ",crop=trunc(iw/2)*2:trunc(ih/2)*2:0:0" } else { "" };
    let ground = if flat { "format=rgba,split[a][b];[a]lutrgb=r=255:g=255:b=255:a=255[w];[w][b]overlay=format=rgb," } else { "" };
    let pixels = match (job.format.as_str(), grade) { ("jpg", 0 | 1) => ",format=yuvj420p", ("jpg", _) => ",format=yuvj444p", ("avif", _) => ",format=yuv420p", _ => "" };
    cmd.args(["-frames:v", "1", "-vf", &format!("{ground}{scale}{even}{pixels}"), "-map_metadata", "0"]);
    cmd.args(match job.format.as_str() {
        "jpg" => vec!["-c:v", "mjpeg", "-q:v", ["8", "4", "2", "1"][grade], "-qmin", "1", "-update", "1", "-f", "image2"],
        "png" => vec!["-c:v", "png", "-compression_level", "9", "-pred", "mixed", "-update", "1", "-f", "image2"],
        "webp" => vec!["-c:v", "libwebp", "-quality", ["62", "80", "90", "97"][grade], "-compression_level", "5", "-update", "1", "-f", "image2"],
        "avif" => vec!["-c:v", "libaom-av1", "-still-picture", "1", "-crf", ["36", "27", "20", "13"][grade], "-b:v", "0", "-cpu-used", "6", "-row-mt", "1", "-f", "avif"],
        _ => return Err("Choose JPG, PNG, WebP or AVIF for a photo".into()),
    });
    Ok(())
}

fn make(id: &str, job: &Job, progress: &dyn Fn(f64)) -> Result<PathBuf, String> {
    job.check()?;
    let running = Running::begin(id);
    let (state, source) = (&*running.1, PathBuf::from(&job.path));
    let _busy = convert::begin(state)?;
    if !source.is_file() { return Err("The file was not found".into()); }
    if is_photo(&source) {
        let about = photo(&source)?;
        let name = Name::claim(&source, &job.folder, &job.name, &job.format)?;
        let mut cmd = ffmpeg_command()?;
        cmd.arg("-i").arg(&source);
        develop(&mut cmd, job, about["clear"] == true)?;
        let part = writing_path(&name.0);
        let _ = std::fs::remove_file(&part);
        cmd.arg(&part);
        convert::run(state, cmd, 0.0, Some(&part), progress)?;
        return convert::publish(&part, &name.0);
    }
    if ["jpg", "png", "webp", "avif"].contains(&job.format.as_str()) { return Err("Choose another format for this file".into()); }
    let file = convert::probe_with_state(&source, Some(state))?;
    if job.format == "gif" && file.duration > MAX_GIF { return Err("A GIF can be up to 60 seconds".into()); }
    // The two old ways do their work under a name of their own, and the file gets the wanted one at the end.
    if job.copy || job.limit > 0 {
        let sounds = job.audio_tracks.clone();
        let old = if job.copy && job.sound_only() { Conversion { preset: "audio".into(), audio_tracks: sounds.map(|all| all.into_iter().take(1).collect()), ..Conversion::default() } }
            else if job.copy { Conversion { preset: "remux".into(), container: job.format.clone(), video_track: job.video_track, audio_tracks: sounds, subtitle_tracks: job.subtitle_tracks.clone(), ..Conversion::default() } }
            else { Conversion { preset: "size".into(), megabytes: job.limit, resolution: if job.size == 0 { String::new() } else { job.size.to_string() }, video_track: job.video_track, audio_tracks: sounds.map(|all| all.into_iter().take(1).collect()), ..Conversion::default() } };
        let folder = if job.folder.trim().is_empty() { String::new() } else { crate::plain_folder(&job.folder).to_string_lossy().into_owned() };
        let made = convert::convert(state, &Conversion { path: job.path.clone(), folder, ..old }, progress)?;
        let name = Name::claim(&source, &job.folder, &job.name, &ending(&made))?;
        return convert::publish(&made, &name.0);
    }
    let name = Name::claim(&source, &job.folder, &job.name, &job.format)?;
    let part = writing_path(&name.0);
    convert::check_space(&name.0, 0)?;
    let attempt = |hard: Option<&'static str>| -> Result<(), String> {
        let mut cmd = ffmpeg_command()?;
        cmd.arg("-i").arg(&source);
        encode(&mut cmd, job, &file, hard, true)?;
        let _ = std::fs::remove_file(&part);
        cmd.args(["-f", muxer_for(&name.0)]).arg(&part);
        convert::run(state, cmd, file.duration, Some(&part), progress)
    };
    let hard = if job.fast && !job.sound_only() && job.format != "gif" { card(&job.codec) } else { None };
    match attempt(hard) {
        // A video card refuses some sizes and has only so many hands; the processor takes anything.
        Err(error) if hard.is_some() && !error.contains("was stopped") => attempt(None)?,
        other => other?,
    }
    convert::publish(&part, &name.0)
}

// ---- The try: a few short pieces with the same choices

fn shot(input: &Path, second: f64, chain: &str, output: &Path) -> bool {
    let Ok(ffmpeg) = binary("ffmpeg") else { return false };
    let mut cmd = command(&ffmpeg);
    cmd.args(["-hide_banner", "-loglevel", "error", "-nostdin", "-y"]);
    if second > 0.0 { cmd.args(["-ss", &format!("{second:.3}")]); }
    cmd.arg("-i").arg(input).args(["-frames:v", "1", "-update", "1", "-vf", chain, "-f", "image2"]);
    // A see-through picture has to stay see-through here as well.
    cmd.args(if ending(output) == "png" { ["-c:v", "png"] } else { ["-c:v", "mjpeg"] }).args(["-q:v", "2"]).arg(output).output().is_ok_and(|done| done.status.success()) && output.is_file()
}

/// "brief": the size is known already, only another moment is wanted.
fn attempt(dir: &Path, job: &Job, second: Option<f64>, brief: bool) -> Result<Value, String> {
    static TURN: AtomicU32 = AtomicU32::new(0);
    job.check()?;
    let running = Running::begin("try");
    let state = &*running.1;
    let _busy = convert::begin(state)?;
    let source = PathBuf::from(&job.path);
    // The last few stay: the window may still show them.
    let root = dir.join(DIR);
    std::fs::create_dir_all(&root).map_err(|e| e.to_string())?;
    let mut old: Vec<_> = std::fs::read_dir(&root).into_iter().flatten().flatten().filter_map(|one| Some((one.metadata().ok()?.modified().ok()?, one.path()))).collect();
    old.sort();
    for (_, path) in old.iter().take(old.len().saturating_sub(3)) { let _ = std::fs::remove_dir_all(path); }
    let here = root.join(format!("{}-{}", std::process::id(), TURN.fetch_add(1, Ordering::Relaxed)));
    std::fs::create_dir_all(&here).map_err(|e| e.to_string())?;
    let most = "scale='min(1920,iw)':-2:flags=lanczos";
    if is_photo(&source) {
        let see_through = photo(&source)?["clear"] == true;
        let made = here.join(format!("made.{}", job.format));
        let mut cmd = ffmpeg_command()?;
        cmd.arg("-i").arg(&source);
        develop(&mut cmd, job, see_through)?;
        cmd.arg(&made);
        convert::run(state, cmd, 0.0, Some(&made), &|_| {})?;
        let kind = if see_through { "png" } else { "jpg" };
        let (before, after) = (here.join(format!("before.{kind}")), here.join(format!("after.{kind}")));
        let done = std::thread::scope(|scope| { let first = scope.spawn(|| shot(&source, 0.0, most, &before)); let second = shot(&made, 0.0, most, &after); first.join().unwrap_or(false) && second });
        return Ok(json!({"bytes": made.metadata().map(|meta| meta.len()).unwrap_or(0), "before": done.then_some(before), "after": done.then_some(after)}));
    }
    let file = convert::probe_with_state(&source, Some(state))?;
    if job.format == "gif" && file.duration > MAX_GIF { return Err("A GIF can be up to 60 seconds".into()); }
    let hard = if job.fast { card(&job.codec) } else { None };
    // The middle piece is the one that is shown; the others only make the sum true.
    let piece = if job.sound_only() { 4.0 } else { 2.0 };
    let middle = second.unwrap_or(file.duration * 0.5).clamp(0.0, (file.duration - 0.2).max(0.0));
    let starts: Vec<f64> = if file.duration < piece * 4.0 { vec![0.0] } else if brief { vec![(middle - piece / 2.0).clamp(0.0, file.duration - piece)] } else { vec![(middle - piece / 2.0).clamp(0.0, file.duration - piece), file.duration * 0.18, file.duration * 0.8] };
    let lasts = if file.duration < piece * 4.0 { file.duration } else { piece };
    let (mut bytes, mut seconds) = (0u64, 0.0);
    for (n, start) in starts.iter().enumerate() {
        if job.limit > 0 && n > 0 { break; }
        let made = here.join(format!("piece{n}.{}", if job.sound_only() || job.format == "gif" { &job.format } else { "mkv" }));
        let build = |hard: Option<&'static str>| -> Result<(), String> {
            let mut cmd = ffmpeg_command()?;
            cmd.args(["-ss", &format!("{start:.3}"), "-t", &format!("{lasts:.3}"), "-i"]).arg(&source);
            if job.limit > 0 && file.video {
                let (video, _, tall) = convert::squeeze(convert::budget_kbps(job.limit, file.duration), file.audio)?;
                let (chain, pixels) = picture(job, &file, Some(tall))?;
                cmd.args(["-map", &format!("0:{}", job.video_track.unwrap_or(file.video_index)), "-an", "-vf", &chain, "-c:v", "libx264", "-preset", "medium", "-b:v", &format!("{video}k"), "-maxrate", &format!("{}k", video * 1.5), "-bufsize", &format!("{}k", video * 2.0), "-pix_fmt", pixels]);
            } else { encode(&mut cmd, job, &file, hard, false)?; }
            cmd.args(["-f", muxer_for(&made)]).arg(&made);
            convert::run(state, cmd, lasts, Some(&made), &|_| {})
        };
        match build(hard) { Err(error) if hard.is_some() && !error.contains("was stopped") => build(None)?, other => other? }
        bytes += made.metadata().map(|meta| meta.len()).unwrap_or(0);
        seconds += lasts;
    }
    let mut out = json!({"bytes": if job.limit > 0 { job.limit as u64 * 1_000_000 } else { (bytes as f64 / seconds.max(0.01) * file.duration) as u64 }});
    if file.video && !job.sound_only() {
        let made = here.join(if job.format == "gif" { "piece0.gif" } else { "piece0.mkv" });
        let inside = (middle - starts[0]).clamp(0.0, lasts);
        let (before, after) = (here.join("before.jpg"), here.join("after.jpg"));
        let show = if file.hdr { format!("{FLAT},{most}") } else { most.to_owned() };
        // The new picture is HDR too when the format can hold it.
        let kept = file.hdr && ["h265", "av1"].contains(&job.codec.as_str()) && job.limit == 0 && job.format != "gif";
        let done = std::thread::scope(|scope| { let first = scope.spawn(|| shot(&source, middle, &show, &before)); let second = shot(&made, inside, if kept { &show } else { most }, &after); first.join().unwrap_or(false) && second });
        if done { out["before"] = json!(before); out["after"] = json!(after); }
        out["second"] = json!(middle);
    }
    Ok(out)
}

pub fn call(name: &str, args: &Value, dir: &Path, say: fn(&str, Value)) -> Result<Value, String> {
    let text = |name: &str| args[name].as_str().unwrap_or("").to_owned();
    let job = || serde_json::from_value::<Job>(args["job"].clone()).map_err(|e| e.to_string());
    match name {
        "convertStop" => { stop(&text("id")); Ok(Value::Null) }
        "convertCan" => Ok(json!({"h264": card("h264").is_some(), "h265": card("h265").is_some(), "av1": card("av1").is_some(), "hevc": crate::hevc_encoder().is_some()})),
        "convertLook" => Ok(json!(look_all(args["paths"].as_array().into_iter().flatten().filter_map(Value::as_str).map(PathBuf::from).filter(|path| path.is_absolute()).collect()))),
        "convertCover" => Ok(json!(library_card::cover_file(dir, Path::new(&text("path"))))),
        "convertTry" => attempt(dir, &job()?, args["second"].as_f64(), args["brief"] == true),
        "convertMake" => {
            let (id, last) = (text("id"), AtomicU32::new(u32::MAX));
            let file = make(&id, &job()?, &|part| { let now = (part * 500.0) as u32; if last.swap(now, Ordering::Relaxed) != now { say("convert-part", json!({"id": id, "part": part})); } })?;
            Ok(json!({"bytes": file.metadata().map(|meta| meta.len()).unwrap_or(0), "file": file}))
        }
        _ => Err("Unknown command".into()),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn paint(args: &[&str], to: &Path) { assert!(command(&binary("ffmpeg").unwrap()).args(["-v", "error", "-nostdin", "-y"]).args(args).arg(to).status().unwrap().success(), "{to:?}"); }
    fn job(path: &Path, format: &str, codec: &str, more: Value) -> Job {
        let mut all = json!({"path": path, "format": format, "codec": codec, "grade": "normal"});
        for (name, value) in more.as_object().unwrap() { all[name] = value.clone(); }
        serde_json::from_value(all).unwrap()
    }

    #[test]
    fn convert_names_never_meet() {
        let dir = tempfile::tempdir().unwrap();
        let (one, two) = (dir.path().join("a.wav"), dir.path().join("a.flac"));
        let first = Name::claim(&one, "", "", "mp3").unwrap();
        let second = Name::claim(&two, "", "", "mp3").unwrap();
        assert!(first.0.ends_with("a.mp3") && second.0.ends_with("a 2.mp3"));
        drop(first);
        assert!(Name::claim(&one, "", "", "mp3").unwrap().0.ends_with("a.mp3"));
        assert!(clear("rgba") && clear("pal8") && !clear("yuvj420p") && !clear("rgb24"));
    }

    #[test]
    #[ignore = "needs ffmpeg"]
    fn convert_makes_every_format() {
        let dir = tempfile::tempdir().unwrap();
        let at = |name: &str| dir.path().join(name);
        let (film, song, face) = (at("Фильм.mkv"), at("Песня.flac"), at("Лицо.png"));
        std::fs::write(at("words.srt"), "1\n00:00:00,000 --> 00:00:01,000\nПривет\n").unwrap();
        paint(&["-f", "lavfi", "-i", "testsrc2=s=1280x720:r=60:d=3", "-f", "lavfi", "-i", "sine=d=3", "-i", at("words.srt").to_str().unwrap(), "-map", "0", "-map", "1", "-map", "2", "-c:v", "libx264", "-preset", "ultrafast", "-c:a", "aac", "-c:s", "srt"], &film);
        paint(&["-f", "lavfi", "-i", "testsrc=s=300x300:d=1", "-frames:v", "1"], &at("cover.jpg"));
        paint(&["-f", "lavfi", "-i", "sine=d=3", "-i", at("cover.jpg").to_str().unwrap(), "-map", "0", "-map", "1", "-c:v", "copy", "-disposition:v", "attached_pic", "-metadata", "title=Имя"], &song);
        paint(&["-f", "lavfi", "-i", "color=red@0.0:s=640x480,format=rgba,drawbox=x=100:y=100:w=200:h=200:color=blue@1:t=fill:replace=1", "-frames:v", "1"], &face);
        let seen = look_all(vec![dir.path().to_path_buf()]);
        let about = |name: &str| seen.iter().find(|one| one["name"] == name).unwrap().clone();
        assert_eq!((about("Фильм.mkv")["kind"].as_str(), about("Песня.flac")["kind"].as_str(), about("Лицо.png")["clear"].as_bool()), (Some("video"), Some("audio"), Some(true)));
        assert!((about("Фильм.mkv")["fps"].as_f64().unwrap() - 60.0).abs() < 0.1);

        for (format, codec) in [("mp4", "h264"), ("mp4", "h265"), ("mp4", "av1"), ("mov", "h264"), ("mov", "prores"), ("mkv", "h264"), ("mkv", "vp9"), ("webm", "vp9"), ("webm", "av1"), ("gif", ""), ("mp3", ""), ("m4a", ""), ("opus", ""), ("wav", ""), ("flac", "")] {
            let made = make("every", &job(&film, format, codec, json!({"size": 360, "fps": 30, "subtitleTracks": if ["gif", "mp3", "m4a", "opus", "wav", "flac"].contains(&format) || codec == "prores" { json!(null) } else { json!([2]) }})), &|_| {}).unwrap_or_else(|error| panic!("{format} {codec}: {error}"));
            let out = convert::probe_with_state(&made, None).unwrap();
            assert!((out.duration - 3.0).abs() < 0.2 && ending(&made) == format, "{format} {codec} {}", out.duration);
            if out.video && format != "gif" { assert_eq!((out.height, out.fps.round() as u32), (360, 30), "{format} {codec}"); }
            if ["mp4", "mkv", "webm"].contains(&format) { assert!(out.tracks.iter().any(|track| track.kind == "subtitle"), "{format} {codec}"); }
            std::fs::remove_file(made).unwrap();
        }
        // The cover goes with the song, and so does its title.
        for format in ["mp3", "m4a", "flac"] {
            let made = make("every", &job(&song, format, "", json!({"name": "Новая"})), &|_| {}).unwrap();
            assert!(made.ends_with(format!("Новая.{format}")) && convert::probe_with_state(&made, None).unwrap().cover.is_some(), "{format}");
        }
        assert!(make("every", &job(&song, "mp3", "", json!({"level": true})), &|_| {}).is_ok());
        assert!(make("every", &job(&song, "mp4", "h264", json!({})), &|_| {}).is_err());
        for format in ["jpg", "png", "webp", "avif"] {
            let made = make("every", &job(&face, format, "", json!({"size": 360, "name": "вид"})), &|_| {}).unwrap_or_else(|error| panic!("{format}: {error}"));
            let out = photo(&made).unwrap();
            assert_eq!((out["width"].as_u64(), out["height"].as_u64()), (Some(480), Some(360)), "{format}");
        }
        // See-through turns white in a JPG, not black.
        let pixel = command(&binary("ffmpeg").unwrap()).args(["-v", "error", "-i"]).arg(at("вид.jpg")).args(["-vf", "crop=2:2:4:4,format=rgb24", "-f", "rawvideo", "-"]).output().unwrap().stdout;
        assert!(pixel[0] > 245 && pixel[1] > 245 && pixel[2] > 245, "{pixel:?}");
        // Only the wrapping: the picture inside stays as it was.
        let made = make("every", &job(&film, "mov", "h264", json!({"copy": true, "name": "как есть"})), &|_| {}).unwrap();
        let out = convert::probe_with_state(&made, None).unwrap();
        assert!(made.ends_with("как есть.mov") && out.height == 720 && out.fps > 59.0);
        assert!(film.is_file());
    }

    #[test]
    #[ignore = "needs ffmpeg"]
    fn convert_tries_limits_and_colours() {
        let dir = tempfile::tempdir().unwrap();
        let film = dir.path().join("a.mkv");
        paint(&["-f", "lavfi", "-i", "testsrc2=s=1280x720:r=30:d=12", "-f", "lavfi", "-i", "sine=d=12", "-c:v", "libx264", "-preset", "ultrafast", "-c:a", "aac"], &film);
        // What the try says is close to what comes out.
        let choice = job(&film, "mp4", "h264", json!({"grade": "light"}));
        let said = attempt(dir.path(), &choice, None, false).unwrap();
        let real = make("one", &choice, &|_| {}).unwrap().metadata().unwrap().len() as f64;
        let part = said["bytes"].as_f64().unwrap() / real;
        assert!((0.6..1.6).contains(&part), "{part}");
        assert!(Path::new(said["before"].as_str().unwrap()).is_file() && Path::new(said["after"].as_str().unwrap()).is_file());
        // Before and after are the same moment, with copied sound in the choice as well.
        for (codec, fast) in [("h264", false), ("h264", true), ("h265", true)] {
            let said = attempt(dir.path(), &job(&film, "mp4", codec, json!({"fast": fast})), Some(7.3), fast).unwrap();
            let told = command(&binary("ffmpeg").unwrap()).args(["-hide_banner", "-nostdin", "-i", said["before"].as_str().unwrap(), "-i", said["after"].as_str().unwrap(), "-lavfi", "psnr", "-f", "null", "-"]).output().unwrap();
            let text = String::from_utf8_lossy(&told.stderr).into_owned();
            let close: f64 = text.split("average:").nth(1).and_then(|rest| rest.split_whitespace().next()).map(|one| one.parse().unwrap_or(99.0)).unwrap();
            assert!(close > 27.0, "{codec} {fast} {close}");
        }
        let small = make("one", &job(&film, "mp4", "h264", json!({"limit": 1, "name": "мал"})), &|_| {}).unwrap();
        assert!(small.metadata().unwrap().len() <= 1_000_000 && small.ends_with("мал.mp4"));
        // HDR stays HDR in H.265 and becomes usual in H.264.
        let bright = dir.path().join("hdr.mp4");
        paint(&["-f", "lavfi", "-i", "testsrc2=s=640x360:r=30:d=1", "-vf", "format=yuv420p10le,setparams=color_primaries=bt2020:color_trc=arib-std-b67:colorspace=bt2020nc:range=tv", "-c:v", "libx265", "-x265-params", "log-level=error"], &bright);
        let told = |codec: &str| convert::probe_with_state(&make("one", &job(&bright, "mp4", codec, json!({"name": codec})), &|_| {}).unwrap(), None).unwrap().hdr;
        assert!(told("h265") && !told("h264"));
        // Stopping leaves nothing behind.
        let long = dir.path().join("long.mkv");
        paint(&["-f", "lavfi", "-i", "testsrc2=s=1920x1080:r=30:d=20", "-c:v", "libx264", "-preset", "ultrafast"], &long);
        std::thread::scope(|scope| {
            let one = scope.spawn(|| make("slow", &job(&long, "webm", "vp9", json!({"name": "долго"})), &|_| {}));
            std::thread::sleep(std::time::Duration::from_millis(1500));
            stop("slow");
            assert!(one.join().unwrap().unwrap_err().contains("stopped"));
        });
        assert!(!std::fs::read_dir(dir.path()).unwrap().flatten().any(|one| one.file_name().to_string_lossy().starts_with("долго")));
        // The video card, where there is one, makes the same kind of file.
        for codec in ["h264", "h265", "av1"] { if card(codec).is_some() { assert!(make("one", &job(&film, "mp4", codec, json!({"fast": true, "name": "карта"})), &|_| {}).is_ok(), "{codec}"); } }
    }
}
