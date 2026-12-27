mod cinema;
mod cinema_embed;
mod convert;
mod gallery;
mod gallery_install;
mod quick_cut;
mod download_details;
mod cookies;
mod library_index;
mod library_files;
mod library_card;
#[cfg(any(target_os = "linux", test))]
mod linux_compat;
#[cfg(any(target_os = "linux", test))]
mod window_geometry;
mod window_ui;
mod music_beats;
mod music;
mod music_discovery;
mod music_audio;
mod music_engine;
#[cfg(debug_assertions)]
pub use music_engine::{music_cache as preview_music_cache, music_engine_update as preview_music_engine_update};
mod music_controls;
mod music_mini;
mod lyrics_overlay;
mod lyric_card;
mod window_tone;
mod other_audio;
mod music_remote;
mod music_sync;
mod music_control_api;
mod music_account_import;
#[cfg(feature = "music-core")]
mod account_window;
mod music_spotify_account;
mod music_recognize;
mod music_cast;
mod music_room;
mod music_presence;
mod music_lighting;
mod music_profile;
mod music_backup;
mod music_import;
mod music_playlist_import;
#[cfg(debug_assertions)]
pub use music_playlist_import::read_public_playlist as preview_spotify_playlist;
mod music_offline;
mod music_local;
mod music_lyrics;
mod music_segments;
mod music_scrobble;
mod music_word_lyrics;
#[cfg(feature = "music-core")]
pub mod music_core;
#[cfg(feature = "music-core")]
mod section_downloads;
#[cfg(feature = "music-core")]
mod section_library;
#[cfg(feature = "music-core")]
mod section_convert;
#[cfg(feature = "music-core")]
mod section_cinema;
#[cfg(feature = "music-core")]
mod film_account;
#[cfg(feature = "music-core")]
mod section_cut;
mod music_translate;
mod music_pinyin;
mod music_ai_artists;
mod child_job;
mod leftovers;
mod custom_background;
mod music_motion;

#[cfg(debug_assertions)]
pub use music::{catalog_page as preview_music_catalog, stream as preview_music_stream};
#[cfg(debug_assertions)]
pub use music_lyrics::lyrics as preview_music_lyrics;
#[cfg(debug_assertions)]
pub use music::{prepare_engine as preview_music_prepare, stream_request as preview_music_stream_request, stream_request_with_origin as preview_music_stream_with_origin, catalog_page_for_recovery as preview_music_recovery_catalog, music_recovery_allowed as preview_music_recovery_allowed, music_cancel_stream as preview_music_cancel_stream};
mod engine_update;
#[cfg(feature = "music-core")]
mod app_update;
#[cfg(feature = "music-core")]
mod old_storage;
mod download_recovery;
mod lanes;
mod heal;
mod media_server;
mod model;
mod power;
mod share;
mod watch;
mod settings_backup;
use model::{Job, Options};
use serde::{Deserialize, Serialize};
use std::{
    collections::{HashMap, HashSet, VecDeque}, fs, io::{BufRead, BufReader, Read, Write}, path::{Path, PathBuf},
    process::{Command, Stdio}, sync::{Arc, Mutex, OnceLock, atomic::{AtomicBool, Ordering}, mpsc},
    thread, time::Duration,
};
use tauri::{Emitter, Manager};
use base64::Engine as _;

#[derive(Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
struct Snapshot {
    jobs: Vec<Job>,
    #[serde(default)]
    next_id: u64,
    options: Options,
    parallel: usize,
    #[serde(default)]
    warning: String,
    // Where new downloads go when the app starts; empty means the last used folder.
    #[serde(default)]
    default_folder: String,
    // Jellyfin, Emby or Plex to notify after downloads laid out for it.
    #[serde(default)]
    media_server: media_server::MediaServer,
    // Shared website cooldowns survive restart; absent in older queue files.
    #[serde(default)]
    rate_limits: Vec<download_recovery::HostCooldown>,
}
impl Default for Snapshot {
    fn default() -> Self {
        Self { jobs: vec![], next_id: 1, options: Options::default(), parallel: 2, warning: String::new(), default_folder: String::new(),
            media_server: media_server::MediaServer::default(), rate_limits: vec![] }
    }
}

#[derive(Clone)]
struct Engine {
    data: Arc<Mutex<Snapshot>>,
    dir: PathBuf,
    shutdown: Arc<AtomicBool>,
}

// IDs survive queue cleanup and are shared by downloads, imports and library files.
fn allocate_id(data: &mut Snapshot) -> u64 {
    let id = data.next_id.max(data.jobs.iter().map(|j| j.id).max().unwrap_or(0) + 1);
    data.next_id = id + 1;
    id
}

// Keep the original task ID for its final file, so existing editor projects keep working.
// Additional playlist files have independent records and can be played, shared or removed.
fn index_library(data: &mut Snapshot) {
    library_index::index_library(&mut data.jobs, &mut data.next_id, cfg!(windows));
}

fn save(dir: &Path, data: &Snapshot) -> Result<(), String> {
    let mut tmp = tempfile::NamedTempFile::new_in(dir).map_err(|e| e.to_string())?;
    tmp.write_all(&serde_json::to_vec_pretty(data).map_err(|e| e.to_string())?).map_err(|e| e.to_string())?;
    tmp.as_file().sync_all().map_err(|e| e.to_string())?;
    tmp.persist(dir.join("queue.json")).map_err(|e| e.to_string())?;
    Ok(())
}

fn command(program: &Path) -> Command {
    let mut c = Command::new(program);
    #[cfg(windows)] {
        use std::os::windows::process::CommandExt;
        c.creation_flags(0x08000000);
    }
    let mut paths = program.parent().map(|p| vec![p.to_path_buf()]).unwrap_or_default();
    paths.extend(std::env::split_paths(&std::env::var_os("PATH").unwrap_or_default()));
    #[cfg(target_os = "macos")] {
        paths.push("/opt/homebrew/bin".into());
        paths.push("/usr/local/bin".into());
    }
    if let Ok(path) = std::env::join_paths(paths) { c.env("PATH", path); }
    c
}

// The proxy from the settings applies to every yt-dlp run that goes online.
static PROXY: Mutex<String> = Mutex::new(String::new());

fn ytdlp_command(exe: &Path) -> Command {
    let proxy = PROXY.lock().unwrap().clone();
    ytdlp_command_with(exe, &proxy)
}

// UTF-8 output keeps Windows error messages readable in any system language.
fn ytdlp_command_with(exe: &Path, proxy: &str) -> Command {
    let mut c = command(exe);
    c.args(["--encoding", "utf-8"]);
    if !proxy.is_empty() { c.args(["--proxy", proxy]); }
    c
}

fn binary(name: &str) -> Result<PathBuf, String> {
    let filename = if cfg!(windows) { format!("{name}.exe") } else { name.into() };
    let mut dirs: Vec<PathBuf> = vec![];
    if let Ok(exe) = std::env::current_exe() {
        if let Some(p) = exe.parent() {
            dirs.push(p.into());
            dirs.push(p.join("bin"));
            // The Qt player keeps this helper in a folder of its own, beside Deviload's engines.
            #[cfg(feature = "music-core")]
            if let Some(above) = p.parent() { dirs.push(above.join("bin")); }
            // A macOS app keeps the bundled engines in Contents/Resources/bin.
            #[cfg(target_os = "macos")]
            if let Some(contents) = p.parent() { dirs.push(contents.join("Resources").join("bin")); }
            // The Linux packages put them in usr/lib/<product>/bin next to usr/bin.
            #[cfg(all(unix, not(target_os = "macos")))]
            if let Some(usr) = p.parent() {
                if let Ok(entries) = fs::read_dir(usr.join("lib")) {
                    dirs.extend(entries.flatten().filter(|entry| entry.file_name().to_string_lossy().to_ascii_lowercase().contains("deviload"))
                        .map(|entry| entry.path().join("bin")));
                }
            }
        }
    }
    // Development builds also look in the checkout's bin folder.
    #[cfg(debug_assertions)]
    dirs.push(PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../bin"));
    dirs.extend(std::env::split_paths(&std::env::var_os("PATH").unwrap_or_default()));
    #[cfg(target_os = "macos")] {
        dirs.push("/opt/homebrew/bin".into()); dirs.push("/usr/local/bin".into());
    }
    let found = dirs.into_iter().map(|d| d.join(&filename)).find(|p| p.is_file())
        .ok_or_else(|| format!("{filename} not found. Install yt-dlp, FFmpeg and Deno, then restart the app."))?;
    #[cfg(unix)]
    return runnable(found);
    #[cfg(not(unix))]
    Ok(found)
}

// A package can lose the executable bit of a bundled engine, and an AppImage is
// read-only; such an engine runs from a copy in the app's data folder.
#[cfg(unix)]
fn runnable(path: PathBuf) -> Result<PathBuf, String> {
    use std::os::unix::fs::PermissionsExt;
    let meta = fs::metadata(&path).map_err(|e| e.to_string())?;
    if meta.permissions().mode() & 0o111 != 0 { return Ok(path); }
    let folder = dirs::data_local_dir().ok_or("No folder for the engines")?.join("com.deviload.desktop").join("engines");
    let copy = folder.join(path.file_name().unwrap_or_default());
    if fs::metadata(&copy).is_ok_and(|existing| existing.len() == meta.len() && existing.permissions().mode() & 0o111 != 0) { return Ok(copy); }
    fs::create_dir_all(&folder).map_err(|e| e.to_string())?;
    fs::copy(&path, &copy).map_err(|e| format!("Could not prepare {}: {e}", path.display()))?;
    fs::set_permissions(&copy, fs::Permissions::from_mode(0o755)).map_err(|e| e.to_string())?;
    Ok(copy)
}

// The engines' locations go before the "--" that ends the options.
fn download_args(job: &Job, dir: &Path) -> Result<Vec<String>, String> {
    let ffmpeg = binary("ffmpeg")?;
    binary("ffprobe")?;
    let deno = binary("deno")?;
    let mut job = job.clone();
    job.options = resolve_auth(job.options, &job.url, dir);
    let mut args = job.options.args(&job.url, dir);
    let tail = args.split_off(args.len() - 2);
    args.extend(["--ffmpeg-location".into(), ffmpeg.parent().unwrap().to_string_lossy().into(),
        "--js-runtimes".into(), format!("deno:{}", deno.display())]);
    args.extend(tail);
    Ok(args)
}

fn quote_arg(arg: &str) -> String {
    if !arg.is_empty() && !arg.chars().any(|c| c.is_whitespace() || "\"&|<>^%(),;'`$".contains(c)) { return arg.into(); }
    format!("\"{}\"", arg.replace('"', "\\\""))
}

// The exact yt-dlp call for a task, for bug reports and for running it by hand.
#[tauri::command]
fn job_command(id: u64, engine: tauri::State<Engine>) -> Result<String, String> {
    let job = engine.data.lock().unwrap().jobs.iter().find(|j| j.id == id).cloned().ok_or("Task not found")?;
    if job.options.download_engine == "gallery-dl" {
        return Err("Gallery tasks use a temporary selection file. Read the gallery again in Deviload to repeat this download.".into());
    }
    let exe = binary("yt-dlp")?;
    let command = ytdlp_command(&exe);
    let mut parts = vec![quote_arg(&exe.to_string_lossy())];
    parts.extend(command.get_args().map(|arg| quote_arg(&arg.to_string_lossy())));
    parts.extend(download_args(&job, &engine.dir)?.iter().map(|arg| quote_arg(arg)));
    Ok(parts.join(" "))
}

// Text files with links, one or many per line; only the text is returned.
#[tauri::command]
fn read_link_list(path: String) -> Result<String, String> {
    let size = fs::metadata(&path).map_err(|e| e.to_string())?.len();
    if size > 2_000_000 { return Err("The file is larger than 2 MB".into()); }
    let bytes = fs::read(&path).map_err(|e| e.to_string())?;
    Ok(String::from_utf8_lossy(&bytes).trim_start_matches('\u{feff}').to_owned())
}

#[tauri::command]
fn autostart_status(app: tauri::AppHandle) -> bool {
    use tauri_plugin_autostart::ManagerExt;
    app.autolaunch().is_enabled().unwrap_or(false)
}

#[tauri::command]
fn set_autostart(enabled: bool, app: tauri::AppHandle) -> Result<bool, String> {
    use tauri_plugin_autostart::ManagerExt;
    let manager = app.autolaunch();
    if enabled { manager.enable() } else { manager.disable() }.map_err(|e| format!("Could not change the start with Windows: {e}"))?;
    manager.is_enabled().map_err(|e| e.to_string())
}

fn kill_tree(pid: u32) {
    #[cfg(windows)] {
        let _ = command(Path::new("taskkill.exe")).args(["/PID", &pid.to_string(), "/T", "/F"]).output();
    }
    // Not every tool is started in a group of its own; then the tool itself is ended.
    #[cfg(unix)] unsafe { if libc::kill(-(pid as i32), libc::SIGKILL) != 0 { libc::kill(pid as i32, libc::SIGKILL); } }
}

/// The queue as it was left; a damaged one is set aside.
fn open_engine(dir: PathBuf) -> Result<Engine, Box<dyn std::error::Error>> {
    let queue = dir.join("queue.json");
    let mut data = if queue.exists() {
        match serde_json::from_slice::<Snapshot>(&fs::read(&queue)?) {
            Ok(d) => d,
            Err(e) => {
                let backup = dir.join(format!("queue-corrupt-{}.json", std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH)?.as_millis()));
                fs::copy(&queue, backup)?;
                Snapshot { warning: format!("The damaged queue was saved separately: {e}"), ..Snapshot::default() }
            }
        }
    } else { Snapshot::default() };
    // Legacy projects may refer to IDs already removed from old queue files.
    // Start new IDs above the old sequential range without changing existing IDs.
    data.next_id = data.next_id.max(now_seconds() * 1000);
    index_library(&mut data);
    data.parallel = data.parallel.clamp(1, 8);
    download_recovery::restore(&mut data.rate_limits, now_seconds(), download_recovery::clock());
    // Never restart downloads silently when the app is opened.
    for job in &mut data.jobs {
        if ["running", "cancelling", "pausing"].contains(&job.status.as_str()) || (job.status == "queued" && job.scheduled_at.is_none()) { job.status = "interrupted".into(); }
    }
    save(&dir, &data).map_err(std::io::Error::other)?;
    Ok(Engine { data: Arc::new(Mutex::new(data)), dir, shutdown: Arc::new(AtomicBool::new(false)) })
}

/// Starts what is due, a few at a time, until the engine is stopped. `observe` hears whether anything is left to do.
fn run_queue(engine: &Engine, observe: impl Fn(bool)) {
    loop {
        if engine.shutdown.load(Ordering::Relaxed) { break; }
        // While yt-dlp waits to be replaced, no new download starts.
        let clock_now = download_recovery::clock();
        let utc_now = now_seconds();
        let updating = heal::engine_update_pending(clock_now);
        let (id, busy, active) = {
            let mut d = engine.data.lock().unwrap();
            let active = d.jobs.iter().filter(|j| ["running", "cancelling", "pausing"].contains(&j.status.as_str())).count();
            // A due task waiting for its website still counts as busy;
            // after-download shutdown must not fire during this wait.
            let waiting = d.jobs.iter().any(|j| ready_to_run(j, utc_now));
            let id = if active < d.parallel && !updating {
                let next = d.jobs.iter().position(|j| ready_to_download(j, &d.rate_limits, utc_now, clock_now));
                if let Some(index) = next {
                    let j = &mut d.jobs[index];
                    j.completed_at = 0; j.status = "running".into(); j.scheduled_at = None; j.archived = 0; j.forget_recording();
                    j.consume(download_recovery::ATTEMPT_STARTED);
                    let id = j.id; engine.persist(&mut d); Some(id)
                } else { None }
            } else { None };
            (id, active > 0 || waiting || updating, active)
        };
        if updating && active == 0 { heal::update_engine_when_idle(|| update_engine().map(|_| ()), clock_now); }
        observe(busy);
        if let Some(id) = id {
            let worker = engine.clone(); thread::spawn(move || worker.run_job(id));
        }
        thread::sleep(Duration::from_millis(150));
    }
}

/// What tells one list from another: the site's own mark when the link has it, and the link itself otherwise.
fn list_mark(link: &str) -> String {
    url::Url::parse(link).ok().and_then(|url| url.query_pairs().find(|(name, _)| name == "list").map(|(_, id)| id.into_owned())).unwrap_or_else(|| link.trim_end_matches('/').to_owned())
}

/// The ending the folder's name needs, "" is never answered: None when the plain name is free or already this list's.
fn own_folder(plain: &Path, taken: &[(bool, PathBuf)]) -> Option<String> {
    let same = |a: &Path, b: &Path| if cfg!(windows) { a.to_string_lossy().replace('/', "\\").eq_ignore_ascii_case(&b.to_string_lossy().replace('/', "\\")) } else { a == b };
    let ending = |n: usize| if n == 1 { String::new() } else { format!(" ({n})") };
    let folder = |n: usize| { let mut name = plain.as_os_str().to_owned(); name.push(ending(n)); PathBuf::from(name) };
    let whose = |n: usize| { let mut all = taken.iter().filter(|(_, dir)| same(dir, &folder(n))).map(|(mine, _)| *mine).peekable(); all.peek().is_some().then(|| all.any(|mine| mine)) };
    let n = (1..100).find(|&n| whose(n) == Some(true)).or_else(|| (1..100).find(|&n| whose(n).is_none()))?;
    (n > 1).then(|| ending(n))
}

fn rename_list(args: &mut [String], ending: &str) {
    for arg in args { if arg.contains("%(playlist_title)s/") { *arg = arg.replace("%(playlist_title)s/", &format!("%(playlist_title)s{ending}/")); } }
}

/// One yt-dlp of a download: a whole link, or a part of a playlist.
struct Lane { lane: usize, args: Vec<String>, child: std::process::Child, lines: mpsc::Receiver<String>, readers: Vec<thread::JoinHandle<()>> }

impl Lane {
    fn start(exe: &Path, lane: usize, args: Vec<String>) -> Result<Self, String> {
        let mut cmd = ytdlp_command(exe);
        cmd.args(&args).stdin(Stdio::null()).stdout(Stdio::piped()).stderr(Stdio::piped());
        #[cfg(unix)] {
            use std::os::unix::process::CommandExt;
            cmd.process_group(0);
        }
        let mut child = cmd.spawn().map_err(|e| e.to_string())?;
        crate::child_job::bind(&child);
        let (tx, lines) = mpsc::sync_channel::<String>(256);
        let tx_err = tx.clone();
        let (stdout, stderr) = (child.stdout.take().unwrap(), child.stderr.take().unwrap());
        let readers = vec![
            thread::spawn(move || for line in BufReader::new(stdout).lines().map_while(Result::ok) { if tx.send(line).is_err() { break; } }),
            thread::spawn(move || for line in BufReader::new(stderr).lines().map_while(Result::ok) { if tx_err.send(line).is_err() { break; } }),
        ];
        Ok(Self { lane, args, child, lines, readers })
    }
    fn join(&mut self) { for reader in self.readers.drain(..) { let _ = reader.join(); } }
    /// Stops it now. What it still says is let go, so that nobody waits for a full pipe.
    fn end(&mut self) {
        kill_tree(self.child.id());
        let _ = self.child.kill(); let _ = self.child.wait();
        for _ in self.lines.iter() {}
        self.join();
    }
}

impl Engine {
    fn persist(&self, d: &mut Snapshot) {
        if let Err(e) = save(&self.dir, d) { d.warning = format!("Could not save the queue: {e}"); }
    }
    fn run_job(&self, id: u64) {
        let job = {
            let d = self.data.lock().unwrap();
            match d.jobs.iter().find(|j| j.id == id) { Some(j) => j.clone(), None => return }
        };
        let result = self.download(&job).and_then(|_| self.finish_clip_gif(&job)).map(|_| self.finish_media_server(&job));
        self.unarchive_recording(id);
        let mut d = self.data.lock().unwrap();
        let Snapshot { jobs, rate_limits, .. } = &mut *d;
        if let Some(j) = jobs.iter_mut().find(|j| j.id == id) {
            j.pid = None; j.pids.clear();
            if j.status == "pausing" { j.status = "paused".into(); }
            else if j.status == "cancelling" || self.shutdown.load(Ordering::Relaxed) { j.status = "cancelled".into(); }
            else {
                match result {
                    Ok(()) => {
                        j.status = if j.file.is_empty() && j.archived > 0 { "skipped" } else if j.file.is_empty() { "error" } else { "done" }.into();
                        if j.status == "error" { j.consume("No output file was produced. Open the task log for details."); }
                        j.completed_at = if j.status == "done" { completion_time() } else { 0 };
                        j.percent = 100.0; j.scheduled_at = None;
                    }
                    Err(e) => {
                        j.consume(&e);
                        let cookies = session_file(&self.dir);
                        #[cfg(feature = "music-core")]
                        account_window::for_download(&SITES[0], &self.dir);
                        recover_download(j, rate_limits, &cookies, now_seconds(), download_recovery::clock());
                    }
                }
            }
        }
        // A daily recording that ended, well or not, queues tomorrow's run and hands the repeat on.
        let next_id = allocate_id(&mut d);
        if let Some(j) = d.jobs.iter_mut().find(|j| j.id == id && queues_next_recording(j)) {
            let next = next_recording(j, next_id, now_seconds());
            j.repeat_at = 0;
            d.jobs.push(next);
        }
        index_library(&mut d);
        self.persist(&mut d);
        // When the last download for the media server is done, ask it to scan.
        let server = d.media_server.clone();
        let batch_done = !d.jobs.iter().any(|j| j.options.folder_rule == "server" && (["running", "cancelling", "pausing"].contains(&j.status.as_str()) || ready_to_run(j, now_seconds())));
        let finished = d.jobs.iter().any(|j| j.id == id && j.status == "done");
        drop(d);
        // Publish completion as soon as the output is ready. Library enrichment
        // must not hold the task at 100% or occupy a download slot.
        if finished {
            self.measure(id);
            let mut d = self.data.lock().unwrap();
            self.persist(&mut d);
        }
        if job.options.folder_rule == "server" && finished && batch_done && !server.kind.is_empty() {
            let engine = self.clone();
            thread::spawn(move || {
                if let Err(error) = media_server::refresh(&server) {
                    let mut d = engine.data.lock().unwrap();
                    if let Some(j) = d.jobs.iter_mut().find(|j| j.id == id) { j.consume(&format!("Deviload: {error}")); }
                    engine.persist(&mut d);
                }
            });
        }
    }
    // Size and length of the finished file for the library.
    fn measure(&self, id: u64) {
        let file = self.data.lock().unwrap().jobs.iter().find(|j| j.id == id).map(|j| PathBuf::from(&j.file));
        let Some((bytes, duration, tagged)) = file.and_then(|file| measure_file(&file)) else { return };
        if let Some(j) = self.data.lock().unwrap().jobs.iter_mut().find(|j| j.id == id) {
            j.bytes = bytes;
            j.duration = duration;
            if j.channel.is_empty() { j.channel = tagged; }
        }
    }
    // A live recording that was stopped, reached its limit or went off the air keeps what was
    // recorded; None when there is nothing to keep and the run ends as usual.
    fn keep_recording(&self, id: u64) -> Option<Result<(), String>> {
        // Closing Deviload leaves the recording for the next start (see save_cut_recordings).
        if self.shutdown.load(Ordering::Relaxed) { return None; }
        let target = {
            let mut d = self.data.lock().unwrap();
            let j = d.jobs.iter_mut().find(|j| j.id == id && j.live && !j.recording.is_empty() && !["cancelling", "pausing"].contains(&j.status.as_str()))?;
            j.stop_requested = true;
            PathBuf::from(&j.recording)
        };
        let saved = save_recording(&target)?;
        let mut d = self.data.lock().unwrap();
        let j = d.jobs.iter_mut().find(|j| j.id == id)?;
        Some(saved.map(|file| {
            j.consume(&format!("Deviload: the recording was saved as {}", file.display()));
            j.file = file.to_string_lossy().into_owned();
        }))
    }
    // Recordings cut off when Deviload closed or crashed are saved at the next start.
    fn save_cut_recordings(&self) {
        let cut: Vec<(u64, PathBuf)> = self.data.lock().unwrap().jobs.iter()
            .filter(|j| j.live && j.status == "interrupted" && !j.recording.is_empty())
            .map(|j| (j.id, PathBuf::from(&j.recording))).collect();
        for (id, target) in cut {
            let Some(saved) = save_recording(&target) else { continue };
            {
                let mut d = self.data.lock().unwrap();
                let Some(j) = d.jobs.iter_mut().find(|j| j.id == id && j.status == "interrupted") else { continue };
                match saved {
                    Ok(file) => {
                        j.consume(&format!("Deviload: the recording stopped when Deviload closed and was saved as {}", file.display()));
                        j.file = file.to_string_lossy().into_owned();
                        j.status = "done".into();
                        j.completed_at = completion_time();
                        j.percent = 100.0;
                        j.stop_requested = false;
                    }
                    Err(error) => j.consume(&format!("Deviload: {error}")),
                }
            }
            self.measure(id);
            let mut d = self.data.lock().unwrap();
            self.persist(&mut d);
        }
    }
    // A live stream can go on the air again under the same ID, so a recording does not
    // stay in the download archive to be skipped next time.
    fn unarchive_recording(&self, id: u64) {
        let (path, keys) = {
            let d = self.data.lock().unwrap();
            let Some(job) = d.jobs.iter().find(|j| j.id == id && j.live && j.options.archive && !j.options.playlist) else { return };
            // Another download of this format may be appending to the same archive right now.
            if d.jobs.iter().any(|j| j.id != id && j.status == "running" && j.options.archive_path(&self.dir) == job.options.archive_path(&self.dir)) { return; }
            let keys: HashSet<String> = job.downloads.iter().map(|[key, _]| key.clone()).collect();
            (job.options.archive_path(&self.dir), keys)
        };
        if keys.is_empty() { return; }
        if let Some(kept) = fs::read_to_string(&path).ok().and_then(|text| model::prune_archive(&text, &keys)) {
            let _ = fs::write(&path, kept);
        }
    }
    // Details for Jellyfin and Plex; a failure here is noted in the log but keeps the download.
    fn finish_media_server(&self, job: &Job) {
        if job.options.folder_rule != "server" || job.options.audio_only() { return; }
        let errors = media_server::describe_all(Path::new(&job.options.folder));
        if errors.is_empty() { return; }
        let mut d = self.data.lock().unwrap();
        if let Some(j) = d.jobs.iter_mut().find(|j| j.id == job.id) {
            for error in errors { j.consume(&format!("Deviload: no details for the media server: {error}")); }
        }
    }
    fn finish_clip_gif(&self, job: &Job) -> Result<(), String> {
        if job.options.clip_format != "gif" { return Ok(()); }
        let file = {
            let mut d = self.data.lock().unwrap();
            let current = d.jobs.iter_mut().find(|item| item.id == job.id).ok_or("Task not found")?;
            current.consume("Creating a GIF from the downloaded clip…");
            PathBuf::from(&current.file)
        };
        if !file.is_file() { return Err("The downloaded clip for the GIF was not found".into()); }
        let source = probe_source(&file)?;
        let project = ProjectExport { clips: vec![ProjectClip { job_id: job.id, start: 0.0, end: source.duration, look: ClipLook::default(), photo: false, hold: None }],
            canvas: "source".into(), format: "gif".into(), quality: 480, ..ProjectExport::default() };
        let output = new_output_path(&file, "GIF", "gif")?;
        render_project(&[source], &project, None, &[], &output, &|_| {})?;
        let mut d = self.data.lock().unwrap();
        if let Some(current) = d.jobs.iter_mut().find(|item| item.id == job.id) {
            current.file = output.to_string_lossy().into_owned();
        }
        Ok(())
    }
    // yt-dlp skips what its archive lists even after the file was deleted. Before a
    // download, entries whose files are all gone are dropped, so they download again.
    fn forget_deleted(&self, job: &Job) {
        let gone: HashSet<String> = {
            let d = self.data.lock().unwrap();
            // Another download of this format may be appending to the same archive right now.
            if d.jobs.iter().any(|j| j.id != job.id && j.status == "running" && j.options.archive_path(&self.dir) == job.options.archive_path(&self.dir)) { return; }
            let mut present: HashMap<&str, bool> = HashMap::new();
            for [key, file] in d.jobs.iter().filter(|j| j.options.archive_path(&self.dir) == job.options.archive_path(&self.dir)).flat_map(|j| &j.downloads) {
                if !file.is_empty() { *present.entry(key.as_str()).or_insert(false) |= Path::new(file).exists(); }
            }
            present.into_iter().filter(|(_, there)| !there).map(|(key, _)| key.to_owned()).collect()
        };
        if gone.is_empty() { return; }
        let path = job.options.archive_path(&self.dir);
        if let Some(kept) = fs::read_to_string(&path).ok().and_then(|text| model::prune_archive(&text, &gone)) {
            let _ = fs::write(&path, kept);
        }
    }
    /// Two different lists can have one name ("Greatest Hits"). The second one gets a folder of its own, "Greatest Hits (2)",
    /// and keeps it. None while the plain name serves. The site is asked only when there is somebody to be mistaken for.
    fn list_folder(&self, job: &Job, exe: &Path, args: &[String]) -> Option<String> {
        if !job.options.playlist || job.options.folder_rule == "server" { return None; }
        let own = list_mark(&job.url);
        let taken: Vec<(bool, PathBuf)> = self.data.lock().unwrap().jobs.iter().filter(|j| j.options.playlist && j.options.folder == job.options.folder)
            .flat_map(|j| { let mine = list_mark(&j.url) == own; j.downloads.iter().filter_map(move |[_, file]| Path::new(file).parent().map(|dir| (mine, dir.to_path_buf()))) })
            .collect::<HashSet<_>>().into_iter().collect();
        if !taken.iter().any(|(mine, _)| !mine) { return None; }
        let name = args.iter().rposition(|arg| arg == "-o").and_then(|at| args.get(at + 1))?;
        let mut cmd = ytdlp_command(exe);
        cmd.args(["--ignore-config", "--flat-playlist", "--playlist-items", "1", "--skip-download", "--no-warnings", "-O", "filename", "-P", &job.options.folder, "-o", name]);
        apply_auth(&mut cmd, job.options.clone(), &job.url, &self.dir);
        let said = engine_update::json_output_large(cmd.arg("--").arg(&job.url), Duration::from_secs(60)).ok()?;
        let plain = PathBuf::from(String::from_utf8_lossy(&said.stdout).lines().next()?.trim()).parent()?.to_path_buf();
        own_folder(&plain, &taken)
    }
    fn download(&self, job: &Job) -> Result<(), String> {
        if job.options.download_engine == "gallery-dl" { return gallery::download(self, job); }
        if job.options.archive && job.options.clip_start.is_none() { self.forget_deleted(job); }
        let exe = binary("yt-dlp")?;
        let mut args = download_args(job, &self.dir)?;
        if let Some(folder) = self.list_folder(job, &exe, &args) { rename_list(&mut args, &folder); }
        let auth = resolve_auth(job.options.clone(), &job.url, &self.dir);
        if url::Url::parse(&job.url).ok().and_then(|url| url.host_str().map(str::to_owned)).is_some_and(|host| SITES[1].matches(&host)) && !auth.cookies.is_empty() {
            if let Ok(text) = fs::read_to_string(&auth.cookies) {
                if !has_cookie_session(&text, &SITES[1], now_seconds()) {
                    let mut data = self.data.lock().unwrap();
                    if let Some(current) = data.jobs.iter_mut().find(|j| j.id == job.id) {
                        current.consume("Deviload: the selected cookies file contains no active Instagram session.");
                    }
                }
            }
        }
        fs::create_dir_all(&job.options.folder).map_err(|e| e.to_string())?;
        // A playlist runs in lanes; anything else is one lane with its arguments as they are.
        let share = || {
            let d = self.data.lock().unwrap();
            let clock_now = download_recovery::clock();
            let busy: Vec<&Job> = d.jobs.iter().filter(|j| j.id != job.id && (["running", "cancelling", "pausing"].contains(&j.status.as_str()) || ready_to_download(j, &d.rate_limits, now_seconds(), clock_now))).collect();
            let lists = busy.iter().filter(|j| j.options.playlist).count();
            lanes::allowed(d.parallel, busy.len() - lists, lists + 1)
        };
        let of = if job.options.playlist { share() } else { 1 };
        let mut waiting: VecDeque<(usize, Vec<String>)> = if of == 1 { [(0, args)].into() }
            else { (0..of).filter_map(|lane| lanes::items(&job.options.playlist_items, lane, of).map(|items| (lane, lanes::narrowed(&args, items)))).collect() };
        let mut courses = vec![lanes::Course::default(); of];
        let mut running: Vec<Lane> = vec![];
        let mut failed: Option<Option<i32>> = None;
        let hear = |courses: &mut Vec<lanes::Course>, lane: usize, line: &str| {
            let mut d = self.data.lock().unwrap();
            if let Some(j) = d.jobs.iter_mut().find(|j| j.id == job.id) { if job.options.playlist { lanes::hear(j, courses, lane, line); } else { j.consume(line); } }
        };
        let note = |running: &[Lane]| {
            let mut d = self.data.lock().unwrap();
            if let Some(j) = d.jobs.iter_mut().find(|j| j.id == job.id) { j.pid = running.first().map(|one| one.child.id()); j.pids = running.iter().skip(1).map(|one| one.child.id()).collect(); }
        };
        let mut ticked = 0;
        let mut stopping = false;
        let mut shared = (of, std::time::Instant::now());
        loop {
            if of > 1 && shared.1.elapsed() > Duration::from_secs(1) { shared = (share(), std::time::Instant::now()); }
            while !stopping && running.len() < shared.0 {
                let Some((lane, args)) = waiting.pop_front() else { break };
                match Lane::start(&exe, lane, args) {
                    Ok(one) => { courses[lane].started(); running.push(one); note(&running); }
                    Err(error) => { for one in &mut running { one.end(); } note(&[]); return Err(error); }
                }
            }
            // Another download waits: a lane gives its place up and goes on later from where it was.
            if !stopping && running.len() > shared.0 {
                if let Some(mut one) = running.pop() { one.end(); courses[one.lane].ended(false); waiting.push_front((one.lane, one.args)); note(&running); }
            }
            // Bound each drain so noisy children cannot starve cancellation.
            for one in &running { for line in one.lines.try_iter().take(256) { hear(&mut courses, one.lane, &line); } }
            let now = now_seconds();
            stopping = self.shutdown.load(Ordering::Relaxed) || {
                let mut d = self.data.lock().unwrap();
                d.jobs.iter_mut().find(|j| j.id == job.id).is_some_and(|j| {
                    if j.live && now != ticked { ticked = now; track_recording(j, now); }
                    ["cancelling", "pausing"].contains(&j.status.as_str()) || j.stop_requested
                })
            };
            if stopping { waiting.clear(); for one in &mut running { kill_tree(one.child.id()); let _ = one.child.kill(); } }
            let mut at = 0;
            while at < running.len() {
                match running[at].child.try_wait() {
                    Ok(None) => at += 1,
                    Ok(Some(status)) => {
                        let mut one = running.remove(at);
                        // Read through EOF before deciding success; FFmpeg errors can be the last line.
                        for line in one.lines.iter() { hear(&mut courses, one.lane, &line); }
                        one.join();
                        courses[one.lane].ended(status.success());
                        if !status.success() { failed = Some(status.code()); }
                        note(&running);
                    }
                    Err(e) => { for one in &mut running { one.end(); } note(&[]); return Err(e.to_string()); }
                }
            }
            if running.is_empty() && waiting.is_empty() { break; }
            thread::sleep(Duration::from_millis(100));
        }
        let Some(code) = failed else { return Ok(()) };
        let stopped = self.data.lock().unwrap().jobs.iter().any(|j| j.id == job.id && j.live && j.stop_requested);
        if let Some(saved) = self.keep_recording(job.id) { return saved; }
        if stopped {
            // Stopped before the stream sent anything: there is nothing to keep, and nothing went wrong.
            let mut d = self.data.lock().unwrap();
            if let Some(j) = d.jobs.iter_mut().find(|j| j.id == job.id) {
                j.consume("Deviload: the recording was stopped before anything was recorded");
                j.status = "cancelling".into();
            }
            return Err("stopped before anything was recorded".into());
        }
        let code = code.map_or_else(|| "?".to_string(), |code| code.to_string());
        Err(format!("yt-dlp exited with code {code}. See the task log for details."))
    }
    fn stop(&self) {
        self.shutdown.store(true, Ordering::Relaxed);
        let pids = {
            let mut d = self.data.lock().unwrap();
            let mut pids = vec![];
            for j in &mut d.jobs {
                if let Some(pid) = j.pid { pids.push(pid); pids.append(&mut j.pids); j.status = "interrupted".into(); }
            }
            self.persist(&mut d);
            pids
        };
        for pid in pids { kill_tree(pid); }
    }
}

#[tauri::command]
fn snapshot(engine: tauri::State<Engine>) -> Snapshot {
    let mut snapshot = engine.data.lock().unwrap().clone();
    snapshot.rate_limits = download_recovery::public_records(&snapshot.rate_limits, download_recovery::clock(), now_seconds());
    snapshot
}

#[tauri::command]
fn set_media_server(server: media_server::MediaServer, engine: tauri::State<Engine>) -> Result<(), String> {
    let server = media_server::MediaServer { kind: server.kind, url: server.url.trim().into(), token: server.token.trim().into() };
    server.validate()?;
    let mut d = engine.data.lock().unwrap();
    let old = d.clone();
    d.media_server = server;
    if let Err(e) = save(&engine.dir, &d) { *d = old; return Err(e); }
    Ok(())
}

// Asks the saved server to scan now; the settings use it to check the address and the key.
#[tauri::command]
async fn check_media_server(engine: tauri::State<'_, Engine>) -> Result<(), String> {
    let server = engine.data.lock().unwrap().media_server.clone();
    if server.kind.is_empty() { return Err("Choose a media server first".into()); }
    tauri::async_runtime::spawn_blocking(move || media_server::refresh(&server)).await.map_err(|e| e.to_string())?
}

// An empty folder goes back to the last used one.
#[tauri::command]
fn set_default_folder(folder: String, engine: tauri::State<Engine>) -> Result<String, String> {
    let folder = if folder.trim().is_empty() { PathBuf::new() } else { plain_folder(&folder) };
    if !folder.as_os_str().is_empty() && (!folder.is_absolute() || !folder.is_dir()) {
        return Err("Pick an existing folder".into());
    }
    let mut d = engine.data.lock().unwrap();
    let old = d.clone();
    d.default_folder = folder.to_string_lossy().into_owned();
    if !d.default_folder.is_empty() { d.options.folder = d.default_folder.clone(); }
    if let Err(e) = save(&engine.dir, &d) { *d = old; return Err(e); }
    Ok(d.default_folder.clone())
}

#[tauri::command]
fn common_folders() -> Vec<(String, String)> {
    [("downloads", Some(model::download_dir())), ("music", dirs::audio_dir()),
     ("desktop", dirs::desktop_dir())].into_iter()
        .filter_map(|(name, path)| path.map(|p| (name.into(), p.to_string_lossy().into())))
        .collect()
}

pub(crate) const YOUTUBE_SIGNED_IN: &[&str] = &["LOGIN_INFO"];
const YOUTUBE_SIGN_IN: &str = "https://accounts.google.com/ServiceLogin?service=youtube&continue=https%3A%2F%2Fwww.youtube.com%2F";
const SESSION_URLS: [&str; 4] = ["https://www.youtube.com/", "https://music.youtube.com/", "https://accounts.google.com/", "https://www.google.com/"];

fn session_file(dir: &Path) -> PathBuf { dir.join("youtube-cookies.txt") }

fn save_download_auth(engine: &Engine, mode: &str, path: &str) -> Result<Option<usize>, String> {
    let count = match mode {
        "file" => Some(cookies::validate_file(Path::new(path), now_seconds())?),
        "account" | "none" | "firefox" | "chrome" | "edge" | "brave" | "safari" => None,
        _ => return Err("Unknown browser for cookies".into()),
    };
    let mut data = engine.data.lock().unwrap();
    let mut next = data.clone();
    next.options.cookies = if mode == "file" { path.into() } else { String::new() };
    next.options.cookies_account = mode == "account";
    next.options.cookies_browser = if ["account", "none", "file"].contains(&mode) { String::new() } else { mode.into() };
    save(&engine.dir, &next)?;
    *data = next;
    Ok(count)
}

#[tauri::command]
async fn apply_download_auth(mode: String, path: String, engine: tauri::State<'_, Engine>) -> Result<Option<usize>, String> {
    let engine = engine.inner().clone();
    tauri::async_runtime::spawn_blocking(move || save_download_auth(&engine, &mode, path.trim())).await.map_err(|e| e.to_string())?
}

// Sites with a Deviload sign-in. Each keeps its own window profile and cookie file, and a link
// is downloaded with the session of its own site only.
struct Site { key: &'static str, name: &'static str, sign_in: &'static str, hosts: &'static [&'static str], signed_in: &'static [&'static str] }

impl Site {
    fn matches(&self, host: &str) -> bool { self.hosts.iter().any(|known| host == *known || host.ends_with(&format!(".{known}"))) }
}

static SITES: [Site; 4] = [
    // Only YouTube's own LOGIN_INFO proves a YouTube session: a Google SID or the third-party cookies remain after
    // YouTube signs a stale session out, and saving that set would replace a working sign-in with a dead one.
    Site { key: "youtube", name: "YouTube", sign_in: YOUTUBE_SIGN_IN, hosts: &["youtube.com", "youtu.be", "google.com"], signed_in: YOUTUBE_SIGNED_IN },
    Site { key: "instagram", name: "Instagram", sign_in: "https://www.instagram.com/accounts/login/", hosts: &["instagram.com"], signed_in: &["sessionid"] },
    Site { key: "tiktok", name: "TikTok", sign_in: "https://www.tiktok.com/login", hosts: &["tiktok.com"], signed_in: &["sessionid"] },
    Site { key: "x", name: "X", sign_in: "https://x.com/i/flow/login", hosts: &["x.com", "twitter.com"], signed_in: &["auth_token"] },
];

fn find_site(key: &str) -> Result<&'static Site, String> {
    SITES.iter().find(|site| site.key == key && site.key != "youtube").ok_or_else(|| "Unknown site".to_string())
}

fn site_cookie_file(dir: &Path, site: &Site) -> PathBuf {
    if site.key == "youtube" { session_file(dir) } else { dir.join(format!("{}-cookies.txt", site.key)) }
}

fn has_cookie_session(text: &str, site: &Site, now: u64) -> bool {
    text.lines().any(|line| {
        let line = line.strip_prefix("#HttpOnly_").unwrap_or(line);
        if line.starts_with('#') { return false; }
        let fields: Vec<_> = line.split('\t').collect();
        fields.len() == 7 && site.matches(fields[0].trim_start_matches('.')) && site.signed_in.contains(&fields[5])
            && !fields[6].trim().is_empty() && fields[4].parse::<u64>().is_ok_and(|expiry| expiry == 0 || expiry > now)
    })
}

fn site_profile(app: &tauri::AppHandle, site: &Site) -> Result<PathBuf, String> {
    app.path().app_local_data_dir().map(|dir| dir.join(format!("{}-session", site.key))).map_err(|e| e.to_string())
}

// With the Deviload sign-in, each link uses the saved session of its own site, if there is one.
fn resolve_auth(mut options: Options, url: &str, dir: &Path) -> Options {
    if options.cookies_account || (!options.cookies.is_empty() && Path::new(&options.cookies) == session_file(dir)) {
        options.cookies = account_cookies(url, dir).map(|p| p.to_string_lossy().into_owned()).unwrap_or_default();
        options.cookies_browser.clear();
    }
    // The player has no choice of account in its downloads: a site the listener has signed in to simply gets its sign-in.
    // YouTube gets it only when it asks (heal.rs), so ordinary downloads stay nameless.
    #[cfg(feature = "music-core")]
    if options.cookies.is_empty() && options.cookies_browser.is_empty() && url::Url::parse(url).ok().and_then(|url| url.host_str().map(str::to_ascii_lowercase)).is_some_and(|host| !SITES[0].matches(&host)) {
        options.cookies = account_cookies(url, dir).map(|p| p.to_string_lossy().into_owned()).unwrap_or_default();
    }
    options
}

fn apply_auth(cmd: &mut Command, options: Options, url: &str, dir: &Path) {
    let options = resolve_auth(options, url, dir);
    if !options.cookies.is_empty() { cmd.args(["--cookies", &options.cookies]); }
    if !options.cookies_browser.is_empty() { cmd.args(["--cookies-from-browser", &options.cookies_browser]); }
}

fn account_cookies(url: &str, dir: &Path) -> Option<PathBuf> {
    let host = url::Url::parse(url).ok()?.host_str()?.to_ascii_lowercase();
    let site = SITES.iter().find(|site| site.matches(&host))?;
    #[cfg(feature = "music-core")]
    return account_window::for_download(site, dir);
    #[cfg(not(feature = "music-core"))]
    Some(site_cookie_file(dir, site)).filter(|file| file.is_file())
}

fn write_private(path: &Path, content: &str) -> Result<(), String> {
    let dir = path.parent().ok_or("No folder for the saved sign-in")?;
    let mut temp = tempfile::NamedTempFile::new_in(dir).map_err(|e| e.to_string())?;
    temp.write_all(content.as_bytes()).map_err(|e| e.to_string())?;
    temp.as_file().sync_all().map_err(|e| e.to_string())?;
    temp.persist(path).map_err(|e| e.to_string())?;
    #[cfg(unix)] {
        use std::os::unix::fs::PermissionsExt;
        fs::set_permissions(path, fs::Permissions::from_mode(0o600)).map_err(|e| e.to_string())?;
    }
    Ok(())
}

// The YouTube window keeps its own WebView profile, so signing out never
// touches the main window's storage.
fn youtube_profile(app: &tauri::AppHandle) -> Result<PathBuf, String> {
    app.path().app_local_data_dir().map(|dir| dir.join("youtube-session")).map_err(|e| e.to_string())
}

fn cookie_file_content(cookies: &[tauri::webview::Cookie<'static>], site: &Site) -> Option<String> {
    let mut out = format!("# Netscape HTTP Cookie File\n# Deviload {} session; keep this file private.\n\n", site.name);
    let mut seen = HashSet::new();
    let mut signed_in = false;
    for cookie in cookies {
        let Some(domain) = cookie.domain() else { continue; };
        let host = domain.trim_start_matches('.').to_ascii_lowercase();
        if !site.matches(&host) { continue; }
        let path = cookie.path().unwrap_or("/");
        let name = cookie.name();
        let value = cookie.value();
        if [domain, path, name, value].iter().any(|part| part.contains(['\t', '\r', '\n'])) { continue; }
        let expiry = cookie.expires_datetime().map(|d| d.unix_timestamp().max(0)).unwrap_or(0);
        if expiry > 0 && expiry <= now_seconds() as i64 { continue; }
        if !seen.insert((host.clone(), path.to_owned(), name.to_owned())) { continue; }
        signed_in |= site.signed_in.contains(&name) && !value.is_empty();
        out.push_str(&format!(".{}\tTRUE\t{}\t{}\t{}\t{}\t{}\n", host,
            path,
            if cookie.secure().unwrap_or(false) { "TRUE" } else { "FALSE" }, expiry, name, value));
    }
    signed_in.then_some(out)
}

// Returns true when the window holds a signed-in session and the file was written.
fn save_session(window: &tauri::WebviewWindow, dir: &Path) -> Result<bool, String> {
    let mut cookies = Vec::new();
    for url in SESSION_URLS {
        cookies.extend(window.cookies_for_url(url.parse().unwrap()).map_err(|e| e.to_string())?);
    }
    let Some(content) = cookie_file_content(&cookies, &SITES[0]) else { return Ok(false); };
    write_private(&session_file(dir), &content)?;
    Ok(true)
}

// The same for the other sites: their cookies from the sign-in window, once the site set its session cookie.
fn save_site_session(window: &tauri::WebviewWindow, dir: &Path, site: &Site) -> Result<bool, String> {
    let mut cookies = Vec::new();
    for host in site.hosts {
        for address in [format!("https://www.{host}/"), format!("https://{host}/")] {
            let Ok(url) = address.parse() else { continue };
            cookies.extend(window.cookies_for_url(url).map_err(|e| e.to_string())?);
        }
    }
    let Some(content) = cookie_file_content(&cookies, site) else { return Ok(false); };
    write_private(&site_cookie_file(dir, site), &content)?;
    Ok(true)
}

// A sign-in window for Instagram, TikTok or X; it closes by itself once the session is saved.
#[tauri::command]
async fn site_sign_in(app: tauri::AppHandle, engine: tauri::State<'_, Engine>, site: String) -> Result<(), String> {
    let site = find_site(&site)?;
    let label = format!("signin-{}", site.key);
    if let Some(window) = app.get_webview_window(&label) { return window.set_focus().map_err(|e| e.to_string()); }
    let url = site.sign_in.parse().map_err(|e| format!("Invalid sign-in address: {e}"))?;
    let dir = engine.dir.clone();
    let builder = tauri::WebviewWindowBuilder::new(&app, &label, tauri::WebviewUrl::External(url))
        .title(format!("{} · Deviload", site.name))
        .inner_size(1000.0, 760.0)
        .min_inner_size(520.0, 540.0)
        .on_page_load(move |window, payload| {
            if payload.event() != tauri::webview::PageLoadEvent::Finished { return; }
            let host = payload.url().host_str().unwrap_or("").to_ascii_lowercase();
            if !site.matches(&host) { return; }
            // A session cookie can appear before the account challenge has been completed.
            let path = payload.url().path();
            if ["/accounts/", "/challenge", "/checkpoint", "/login", "/i/flow/"].iter().any(|prefix| path.starts_with(prefix)) { return; }
            let dir = dir.clone();
            // Reading cookies on the page-load thread deadlocks WebView2.
            thread::spawn(move || {
                if let Ok(true) = save_site_session(&window, &dir, site) {
                    let _ = window.app_handle().emit("site-session", site.key);
                    let _ = window.close();
                }
            });
        });
    #[cfg(not(target_os = "macos"))]
    let builder = builder.data_directory(site_profile(&app, site)?);
    builder.build().map(|_| ()).map_err(|e| format!("Could not open the sign-in window: {e}"))
}

#[tauri::command]
async fn site_sessions(engine: tauri::State<'_, Engine>) -> Result<Vec<&'static str>, String> {
    let dir = engine.dir.clone();
    tauri::async_runtime::spawn_blocking(move || {
        SITES.iter().filter(|site| site.key != "youtube" && cookies::has_saved_session_file(
            &site_cookie_file(&dir, site), site.hosts, site.signed_in, now_seconds()))
            .map(|site| site.key).collect()
    }).await.map_err(|e| e.to_string())
}

#[tauri::command]
async fn site_sign_out(app: tauri::AppHandle, engine: tauri::State<'_, Engine>, site: String) -> Result<(), String> {
    let site = find_site(&site)?;
    #[cfg(target_os = "macos")]
    clear_site_cookies(&app, site).await?;
    if let Some(window) = app.get_webview_window(&format!("signin-{}", site.key)) { let _ = window.destroy(); }
    let file = site_cookie_file(&engine.dir, site);
    if file.exists() { fs::remove_file(&file).map_err(|e| format!("Could not remove the saved sign-in: {e}"))?; }
    let profile = site_profile(&app, site)?;
    tauri::async_runtime::spawn_blocking(move || {
        // WebView2 can hold the profile for a moment after the window closes.
        for _ in 0..20 {
            if !profile.exists() || fs::remove_dir_all(&profile).is_ok() { return; }
            thread::sleep(Duration::from_millis(250));
        }
    }).await.map_err(|e| e.to_string())?;
    Ok(())
}

// A Google page other than the sign-in itself: the account or one of its checks, reached once signed in.
fn after_google_sign_in(host: &str) -> bool {
    (host == "google.com" || host.ends_with(".google.com")) && host != "accounts.google.com"
}

#[tauri::command]
async fn open_youtube(app: tauri::AppHandle, engine: tauri::State<'_, Engine>, sign_in: bool) -> Result<(), String> {
    if let Some(window) = app.get_webview_window("youtube") {
        if sign_in { window.navigate(YOUTUBE_SIGN_IN.parse().unwrap()).map_err(|e| e.to_string())?; }
        window.set_focus().map_err(|e| e.to_string())?;
        return Ok(());
    }
    let address = if sign_in { YOUTUBE_SIGN_IN } else { "https://www.youtube.com/" };
    // Once per window, so a Google page that keeps returning cannot loop.
    let redirected = Arc::new(AtomicBool::new(false));
    let url = address.parse().map_err(|e| format!("Invalid YouTube address: {e}"))?;
    let dir = engine.dir.clone();
    let builder = tauri::WebviewWindowBuilder::new(&app, "youtube", tauri::WebviewUrl::External(url))
        .title("YouTube · Deviload")
        .inner_size(1100.0, 760.0)
        .min_inner_size(720.0, 540.0)
        .on_page_load(move |window, payload| {
            if payload.event() != tauri::webview::PageLoadEvent::Finished { return; }
            let host = payload.url().host_str().unwrap_or("").to_ascii_lowercase();
            // After the password Google may show its own pages (a security checkup, recovery details) instead of
            // returning to YouTube. Those are past the sign-in: continue to YouTube, which saves it and closes.
            if sign_in && after_google_sign_in(&host) && !redirected.swap(true, Ordering::Relaxed) { let _ = window.navigate(YOUTUBE_SIGN_IN.parse().unwrap()); return; }
            if host != "youtube.com" && !host.ends_with(".youtube.com") { return; }
            let dir = dir.clone();
            // Reading cookies on the page-load thread deadlocks WebView2.
            thread::spawn(move || {
                if let Ok(true) = save_session(&window, &dir) {
                    let _ = window.app_handle().emit("youtube-session", true);
                    if sign_in { let _ = window.close(); }
                }
            });
        });
    #[cfg(not(target_os = "macos"))]
    let builder = builder.data_directory(youtube_profile(&app)?);
    builder.build().map(|_| ()).map_err(|e| format!("Could not open YouTube: {e}"))
}

#[tauri::command]
async fn youtube_login_status(engine: tauri::State<'_, Engine>) -> Result<Option<String>, String> {
    let path = session_file(&engine.dir);
    tauri::async_runtime::spawn_blocking(move || {
        cookies::has_saved_session_file(&path, SITES[0].hosts, SITES[0].signed_in, now_seconds())
            .then(|| path.to_string_lossy().into_owned())
    }).await.map_err(|e| e.to_string())
}

#[tauri::command]
async fn youtube_sign_out(app: tauri::AppHandle, engine: tauri::State<'_, Engine>) -> Result<(), String> {
    #[cfg(target_os = "macos")]
    clear_site_cookies(&app, &SITES[0]).await?;
    if let Some(window) = app.get_webview_window("youtube") { let _ = window.destroy(); }
    // The profile folder may stay locked a while; its sign-in cookies go now, so the next sign-in can choose another account.
    #[cfg(not(target_os = "macos"))]
    { let _ = clear_profile_cookies(&app, "youtube", youtube_profile(&app)?, SITES[0].hosts).await; }
    let file = session_file(&engine.dir);
    if file.exists() { fs::remove_file(&file).map_err(|e| format!("Could not remove the saved sign-in: {e}"))?; }
    let profile = youtube_profile(&app)?;
    tauri::async_runtime::spawn_blocking(move || {
        // WebView2 can hold the profile for a moment after the window closes.
        for _ in 0..20 {
            if !profile.exists() || fs::remove_dir_all(&profile).is_ok() { return; }
            thread::sleep(Duration::from_millis(250));
        }
        let _ = fs::write(profile.with_extension("delete"), b"");
    }).await.map_err(|e| e.to_string())?;
    let _ = app.emit("youtube-session", false);
    Ok(())
}

// Deletes a sign-in profile's cookies for the given sites through WebView2 itself, which works while the profile
// folder is still in use and cannot be removed. Without it a new sign-in finds the old account and closes at once.
#[cfg(not(target_os = "macos"))]
pub(crate) async fn clear_profile_cookies(app: &tauri::AppHandle, key: &str, profile: PathBuf, hosts: &[&str]) -> Result<(), String> {
    let window = tauri::WebviewWindowBuilder::new(app, format!("signout-{key}"), tauri::WebviewUrl::External("about:blank".parse().unwrap()))
        .visible(false).data_directory(profile).build().map_err(|e| e.to_string())?;
    let hosts: Vec<String> = hosts.iter().map(|h| h.to_string()).collect();
    let result = tauri::async_runtime::spawn_blocking({ let window = window.clone(); move || {
        for host in &hosts {
            for address in [format!("https://{host}/"), format!("https://www.{host}/"), format!("https://accounts.{host}/"), format!("https://music.{host}/"), format!("https://open.{host}/"), format!("https://myaccount.{host}/")] {
                let Ok(url) = address.parse() else { continue };
                for cookie in window.cookies_for_url(url).map_err(|e| e.to_string())? { let _ = window.delete_cookie(cookie); }
            }
        }
        Ok::<(), String>(())
    }}).await.map_err(|e| e.to_string());
    let _ = window.destroy();
    result?
}

// Older macOS versions share WKWebsiteDataStore. Delete only this site's cookies,
// never the shared store containing the main window's preferences and projects.
#[cfg(target_os = "macos")]
async fn clear_site_cookies(app: &tauri::AppHandle, site: &'static Site) -> Result<(), String> {
    let label = if site.key == "youtube" { "youtube".to_string() } else { format!("signin-{}", site.key) };
    if let Some(window) = app.get_webview_window(&label) { window.destroy().map_err(|e| e.to_string())?; }
    let window = tauri::WebviewWindowBuilder::new(app, format!("signout-{}", site.key),
        tauri::WebviewUrl::External("about:blank".parse().unwrap())).visible(false).build().map_err(|e| e.to_string())?;
    let result = tauri::async_runtime::spawn_blocking({ let window = window.clone(); move || {
        for host in site.hosts {
            for url in [format!("https://{host}/"), format!("https://www.{host}/")] {
                for cookie in window.cookies_for_url(url.parse().unwrap()).map_err(|e| e.to_string())? {
                    window.delete_cookie(cookie).map_err(|e| e.to_string())?;
                }
            }
        }
        Ok::<(), String>(())
    }}).await.map_err(|e| e.to_string());
    let _ = window.destroy();
    result?
}

#[tauri::command]
async fn diagnostics() -> Result<Vec<(String, bool)>, String> {
    // On Linux binary() may prepare a writable executable copy. Never do that
    // disk work on the native UI dispatcher.
    tauri::async_runtime::spawn_blocking(|| {
        ["yt-dlp", "ffmpeg", "ffprobe", "deno"].iter().map(|s| (s.to_string(), binary(s).is_ok())).collect()
    }).await.map_err(|e| e.to_string())
}

fn ytdlp_version(exe: &Path) -> Result<String, String> {
    let output = engine_update::output(command(exe).args(["--ignore-config", "--version"]), Duration::from_secs(15))?;
    let version = String::from_utf8_lossy(&output.stdout).trim().to_owned();
    if !output.status.success() || version.is_empty() { return Err("Could not read the yt-dlp version. Try the update again.".into()); }
    Ok(version)
}

#[tauri::command]
async fn ytdlp_info() -> Result<String, String> {
    tauri::async_runtime::spawn_blocking(|| ytdlp_version(&binary("yt-dlp")?)).await.map_err(|e| e.to_string())?
}

// Library tags, Devil Cut projects and player positions, kept next to the queue.
const STORE_SECTIONS: [&str; 4] = ["library", "projects", "positions", "downloadProfiles"];
static STORE_LOCK: Mutex<()> = Mutex::new(());

fn read_store(dir: &Path) -> serde_json::Map<String, serde_json::Value> {
    fs::read(dir.join("library.json")).ok()
        .and_then(|bytes| serde_json::from_slice::<serde_json::Value>(&bytes).ok())
        .and_then(|value| value.as_object().cloned())
        .unwrap_or_default()
}

#[tauri::command]
async fn ui_store(engine: tauri::State<'_, Engine>) -> Result<serde_json::Value, String> {
    let dir = engine.dir.clone();
    tauri::async_runtime::spawn_blocking(move || {
        let _guard = STORE_LOCK.lock().unwrap();
        serde_json::Value::Object(read_store(&dir))
    }).await.map_err(|e| e.to_string())
}

#[tauri::command]
fn save_ui_store(section: String, value: serde_json::Value, engine: tauri::State<Engine>) -> Result<(), String> {
    if !STORE_SECTIONS.contains(&section.as_str()) || !value.is_object() { return Err("Unknown library section".into()); }
    if serde_json::to_vec(&value).map_err(|e| e.to_string())?.len() > 4_000_000 { return Err("Library data is too large".into()); }
    let _guard = STORE_LOCK.lock().unwrap();
    let mut store = read_store(&engine.dir);
    store.insert(section, value);
    write_store(&engine.dir, &store)
}

fn write_store(dir: &Path, store: &serde_json::Map<String, serde_json::Value>) -> Result<(), String> {
    let mut temp = tempfile::NamedTempFile::new_in(dir).map_err(|e| e.to_string())?;
    temp.write_all(&serde_json::to_vec_pretty(store).map_err(|e| e.to_string())?).map_err(|e| e.to_string())?;
    temp.as_file().sync_all().map_err(|e| e.to_string())?;
    temp.persist(dir.join("library.json")).map_err(|e| e.to_string())?;
    Ok(())
}

#[tauri::command]
async fn export_download_profiles(app: tauri::AppHandle, text: String) -> Result<bool, String> {
    use tauri_plugin_dialog::DialogExt;
    if text.len() > 256_000 { return Err("Profile file is too large".into()); }
    let data: serde_json::Value = serde_json::from_str(&text).map_err(|_| "Invalid profile file")?;
    if data["format"] != "deviload-profiles" || data["version"] != 1 ||
        !data["profiles"].as_array().is_some_and(|items| items.len() <= 32) {
        return Err("Unsupported profile file".into());
    }
    tauri::async_runtime::spawn_blocking(move || {
        let Some(file) = app.dialog().file().add_filter("Download profiles", &["json"])
            .set_file_name("deviload-profiles.json").blocking_save_file() else { return Ok(false); };
        let path = file.into_path().map_err(|e| e.to_string())?;
        let parent = path.parent().ok_or("Choose a local folder")?;
        let mut temporary = tempfile::NamedTempFile::new_in(parent).map_err(|e| e.to_string())?;
        temporary.write_all(text.as_bytes()).map_err(|e| e.to_string())?;
        temporary.as_file().sync_all().map_err(|e| e.to_string())?;
        temporary.persist(&path).map_err(|e| e.to_string())?;
        Ok(true)
    }).await.map_err(|e| e.to_string())?
}

// Every music request asks for the proxy; the settings file is parsed again only when it changed on disk.
fn stored_proxy(dir: &Path) -> String {
    static CACHE: Mutex<Option<(PathBuf, Option<std::time::SystemTime>, u64, String)>> = Mutex::new(None);
    let file = dir.join("library.json");
    let stamp = fs::metadata(&file).ok().map(|m| (m.modified().ok(), m.len()));
    let (modified, len) = stamp.unwrap_or((None, 0));
    if let Some((path, at, size, proxy)) = CACHE.lock().unwrap().as_ref() {
        if *path == file && *at == modified && *size == len && modified.is_some() { return proxy.clone(); }
    }
    let proxy = read_store(dir).get("network").and_then(|network| network["proxy"].as_str())
        .and_then(|proxy| model::parse_proxy(proxy).ok()).unwrap_or_default();
    *CACHE.lock().unwrap() = Some((file, modified, len, proxy.clone()));
    proxy
}

#[tauri::command]
fn set_proxy(proxy: String, engine: tauri::State<Engine>) -> Result<String, String> { keep_proxy(&proxy, &engine.dir) }

fn keep_proxy(proxy: &str, dir: &Path) -> Result<String, String> {
    let proxy = model::parse_proxy(proxy)?;
    {
        let _guard = STORE_LOCK.lock().unwrap();
        let mut store = read_store(dir);
        store.insert("network".into(), serde_json::json!({"proxy": proxy}));
        write_store(dir, &store)?;
    }
    *PROXY.lock().unwrap() = proxy.clone();
    Ok(proxy)
}

// Devil Cut projects are saved one at a time, so the editor window and the
// main window never overwrite each other's changes. `None` deletes.
#[tauri::command]
fn save_ui_project(id: String, project: Option<serde_json::Value>, engine: tauri::State<Engine>, app: tauri::AppHandle) -> Result<(), String> {
    if id.is_empty() || id.len() > 40 || !id.chars().all(|c| c.is_ascii_alphanumeric() || "-_".contains(c)) {
        return Err("Unknown library section".into());
    }
    if let Some(value) = &project {
        if !value.is_object() || serde_json::to_vec(value).map_err(|e| e.to_string())?.len() > 1_000_000 {
            return Err("Library data is too large".into());
        }
    }
    {
        let _guard = STORE_LOCK.lock().unwrap();
        let mut store = read_store(&engine.dir);
        let projects = store.entry("projects").or_insert_with(|| serde_json::json!({}));
        if !projects.is_object() { *projects = serde_json::json!({}); }
        let map = projects.as_object_mut().unwrap();
        match project { Some(value) => { map.insert(id, value); } None => { map.remove(&id); } }
        write_store(&engine.dir, &store)?;
    }
    let _ = app.emit("devilcut-projects", ());
    Ok(())
}

// Devil Cut lives in its own window; later calls focus it and pass the request on.
#[tauri::command]
async fn open_devil_cut(app: tauri::AppHandle, job: Option<u64>, project: Option<String>) -> Result<(), String> {
    let query = match (job, project) {
        (Some(id), _) => format!("job={id}"),
        (None, Some(id)) if !id.is_empty() && id.len() <= 40 && id.chars().all(|c| c.is_ascii_alphanumeric() || "-_".contains(c)) => format!("project={id}"),
        _ => String::new(),
    };
    if let Some(window) = app.get_webview_window("devilcut") {
        let _ = window.unminimize();
        window.set_focus().map_err(|e| e.to_string())?;
        if !query.is_empty() { app.emit_to("devilcut", "devilcut-open", query).map_err(|e| e.to_string())?; }
        return Ok(());
    }
    let page = if query.is_empty() { "cut.html".to_owned() } else { format!("cut.html?{query}") };
    let window = tauri::WebviewWindowBuilder::new(&app, "devilcut", tauri::WebviewUrl::App(page.into()))
        .title("Devil Cut · Deviload")
        .inner_size(1360.0, 860.0)
        .min_inner_size(980.0, 640.0)
        .theme(Some(tauri::Theme::Dark))
        .build().map_err(|e| format!("Could not open Devil Cut: {e}"))?;
    if let Ok(icon) = tauri::image::Image::from_bytes(include_bytes!("../icons/window.png")) { let _ = window.set_icon(icon); }
    let _ = window.maximize();
    Ok(())
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct EngineUpdate { before: String, after: String }

// YouTube changes often; the nightly channel gets fixes first.
#[tauri::command]
async fn update_ytdlp() -> Result<EngineUpdate, String> {
    tauri::async_runtime::spawn_blocking(update_engine).await.map_err(|e| e.to_string())?
}

fn update_engine() -> Result<EngineUpdate, String> {
    static UPDATE_LOCK: Mutex<()> = Mutex::new(());
    let _guard = UPDATE_LOCK.try_lock().map_err(|_| "A yt-dlp update is already running. Please wait.".to_owned())?;
    let exe = binary("yt-dlp")?;
    let before = ytdlp_version(&exe)?;
    let output = engine_update::output(
        ytdlp_command(&exe).args(["--ignore-config", "--socket-timeout", "20", "--update-to", "nightly"]),
        Duration::from_secs(120),
    )?;
    if !output.status.success() {
        let detail = String::from_utf8_lossy(&output.stderr);
        let detail = detail.lines().rev().find(|line| !line.trim().is_empty()).unwrap_or("").trim();
        return Err(format!("yt-dlp could not update itself: {}", detail.chars().take(280).collect::<String>()));
    }
    Ok(EngineUpdate { before, after: ytdlp_version(&exe)? })
}

fn completion_time() -> u64 {
    std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).unwrap_or_default().as_millis() as u64
}

#[tauri::command]
fn now_seconds() -> u64 {
    std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH)
        .unwrap_or_default().as_secs()
}

fn ready_to_run(job: &Job, now: u64) -> bool {
    job.status == "queued" && job.scheduled_at.is_none_or(|when| when <= now)
}
fn ready_to_download(job: &Job, rate_limits: &[download_recovery::HostCooldown], utc_now: u64, clock_now: u64) -> bool {
    ready_to_run(job, utc_now) && download_recovery::remaining(rate_limits, &job.url, clock_now) == 0
}
fn transient_download_error(log: &[String]) -> bool {
    download_recovery::classify(log) == download_recovery::FailureKind::Network
}
fn schedule_retry_at(job: &mut Job, now: u64) -> bool {
    if !job.auto_retry || job.retry_attempts >= 2 || !transient_download_error(&job.log) {
        return false;
    }
    let wait = if job.retry_attempts == 0 { 30 } else { 120 };
    job.retry_attempts += 1;
    job.scheduled_at = Some(now.saturating_add(wait));
    job.status = "queued".into();
    job.percent = 0.0;
    job.speed.clear();
    job.file.clear();
    job.consume(&format!("Auto-retry in {wait} seconds (attempt {}/2)", job.retry_attempts));
    true
}

fn recover_download(job: &mut Job, rate_limits: &mut Vec<download_recovery::HostCooldown>, cookies: &Path, utc_now: u64, clock_now: u64) {
    if download_recovery::classify(&job.log) == download_recovery::FailureKind::RateLimited {
        let shared = download_recovery::defer_host(rate_limits, &job.url, clock_now).is_some();
        if !job.healed.iter().any(|fix| fix == "wait") {
            heal::apply(job, &heal::Fix::Wait, cookies, utc_now);
            // The shared host gate uses monotonic elapsed time. Do not overload
            // scheduledAt, which belongs to user schedules and real UTC.
            if shared { job.scheduled_at = None; }
        } else {
            job.status = "error".into();
            job.consume("Deviload: the site is still limiting requests; the automatic retry has stopped. Try again later.");
        }
        return;
    }
    if !schedule_retry_at(job, utc_now) {
        match heal::plan(job, cookies.is_file(), clock_now) {
            Some(fix) => heal::apply(job, &fix, cookies, utc_now),
            None => job.status = "error".into(),
        }
    }
}
#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct Preflight {
    ready: bool,
    blockers: Vec<String>,
    warnings: Vec<String>,
    available_bytes: Option<u64>,
    estimated_bytes: Option<u64>,
    queue_bytes: u64,
    unknown_items: usize,
    required_bytes: u64,
    approximate: bool,
}

fn check_preflight(text: &str, options: &Options, estimated_bytes: Option<u64>, jobs: &[Job]) -> Result<Preflight, String> {
    options.validate()?;
    let urls = model::parse_urls(text)?;
    let mut blockers = Vec::new();
    let mut warnings = Vec::new();
    if (!options.format_id.is_empty() || !options.audio_format_id.is_empty()) && urls.len() != 1 {
        blockers.push("The selected stream fits only a single link.".into());
    }
    for name in if options.download_engine == "gallery-dl" { &[][..] } else { &["yt-dlp", "ffmpeg", "ffprobe", "deno"][..] } {
        if binary(name).is_err() { blockers.push(format!("{name} was not found next to the app or in PATH.")); }
    }
    let folder = PathBuf::from(&options.folder);
    let _ = fs::create_dir_all(&folder);
    let current_size = if urls.len() == 1 { download_details::matching_size(options,&urls[0]) } else { None };
    let estimated_bytes = current_size.map(|size| size.bytes).or(estimated_bytes.filter(|_| urls.len() == 1 && !options.playlist));
    let mut unknown_items = if current_size.is_some_and(|size| size.complete) { 0 } else { urls.len() };
    let mut approximate = current_size.is_none_or(|size| size.approximate);
    let mut queue_bytes = 0u64;
    for job in jobs.iter().filter(|job| ["running","queued","paused","interrupted"].contains(&job.status.as_str()) &&
        download_details::same_volume(&folder,Path::new(&job.options.folder))) {
        let size = model::parse_urls(&job.url).ok().and_then(|urls| urls.first().and_then(|url| download_details::matching_size(&job.options,url)));
        if let Some(size) = size { queue_bytes = queue_bytes.saturating_add(size.bytes); approximate |= size.approximate; }
        if size.is_none_or(|size| !size.complete) { unknown_items += 1; }
    }
    // Sources and a conservative extra copy for muxing can coexist. Transcodes may need more;
    // unknown data is explicitly reported, never presented as a guaranteed total.
    let required_bytes = estimated_bytes.unwrap_or(0).saturating_add(queue_bytes).saturating_mul(2).saturating_add(256 * 1024 * 1024);
    if unknown_items > 0 { warnings.push("Some items have unknown size. Playlist totals and live recordings are not scanned.".into()); }
    if options.audio_only() || options.profile == "mobile" || options.clip_start.is_some() || options.split_chapters {
        warnings.push("Conversion and clip output sizes are unknown; this is a budget for known source data.".into());
    }
    let mut available_bytes = None;
    match fs::create_dir_all(&folder) {
        Ok(()) => {
            match tempfile::Builder::new().prefix(".deviload-preflight-").tempfile_in(&folder) {
                Ok(_) => {},
                Err(error) => blockers.push(format!("The save folder is not writable: {error}")),
            }
            if let Ok(free) = fs2::available_space(&folder) {
                available_bytes = Some(free);
                if free < 256 * 1024 * 1024 { blockers.push("Less than 256 MB free on the disk.".into()); }
                else if free < 1024 * 1024 * 1024 { warnings.push("Less than 1 GB free on the disk.".into()); }
                if required_bytes > free {
                    blockers.push("Known downloads and working space exceed the free disk space.".into());
                }
            } else { warnings.push("Could not determine the free disk space.".into()); }
        },
        Err(error) => blockers.push(format!("Could not open the save folder: {error}")),
    }
    let duplicates = urls.iter().filter(|url| jobs.iter().any(|job| job.url == **url &&
        ["queued", "running", "paused", "done"].contains(&job.status.as_str()))).count();
    if duplicates > 0 { warnings.push(format!("Already in the history or the queue: {duplicates} links.")); }
    if estimated_bytes.is_none() { warnings.push("Size unknown: the source may report it only during the download.".into()); }
    Ok(Preflight { ready: blockers.is_empty(), blockers, warnings, available_bytes, estimated_bytes, queue_bytes, unknown_items, required_bytes, approximate })
}

#[tauri::command]
fn preflight_download(text: String, options: Options, estimated_bytes: Option<u64>, engine: tauri::State<'_, Engine>) -> Result<Preflight, String> {
    let jobs = engine.data.lock().unwrap().jobs.clone();
    if options.download_engine == "gallery-dl" { gallery::executable(&engine.dir)?; }
    check_preflight(&text, &options, estimated_bytes.filter(|size| *size <= 1_000_000_000_000), &jobs)
}

// Links already waiting or downloading are not added twice.
fn same_download(a: &Options, b: &Options) -> bool {
    let gallery = |o: &Options| o.download_engine == "gallery-dl";
    if gallery(a) != gallery(b) { return false; }
    // The player offers the sound of a video that is still coming, or a piece of it: those are other files.
    #[cfg(feature = "music-core")]
    if a.quality != b.quality || a.clip_start != b.clip_start || a.clip_end != b.clip_end || a.clip_format != b.clip_format { return false; }
    // Different track selections of one playlist are different downloads (a watched playlist queues its new videos that way).
    if !gallery(a) { return a.playlist_items.trim() == b.playlist_items.trim(); }
    let mut left = a.gallery_items.clone();let mut right = b.gallery_items.clone();left.sort_unstable();right.sort_unstable();
    a.gallery_fingerprint == b.gallery_fingerprint && left == right && a.folder == b.folder
}

fn queue_urls(d: &mut Snapshot, urls: Vec<String>, options: &Options, scheduled_at: Option<u64>, auto_retry: bool) -> usize {
    let mut count = 0;
    for url in urls {
        if d.jobs.iter().any(|j| j.url == url && same_download(&j.options,options) && ["queued", "running", "cancelling", "pausing", "paused"].contains(&j.status.as_str())) { continue; }
        let next_id = allocate_id(d);
        d.jobs.push(Job { id: next_id, url, options: options.clone(), status: "queued".into(),
            percent: 0.0, speed: String::new(), file: String::new(), log: vec![], scheduled_at, auto_retry, retry_attempts: 0, archived: 0, healed: vec![], downloads: vec![], bytes: 0, duration: 0.0, channel: String::new(), live: false, live_since: 0, live_limit: 0, recording: String::new(), stop_requested: false, repeat_at: 0, pid: None, pids: vec![], hidden_in_queue: false, hidden_in_library: false, library_parent: None, completed_at: 0, eta: 0, stage: String::new() });
        count += 1;
    }
    count
}

#[tauri::command]
#[allow(clippy::too_many_arguments)]
fn enqueue(text: String, options: Options, parallel: usize, scheduled_at: Option<u64>, auto_retry: bool, live_limit: Option<u64>, repeat_daily: Option<bool>, preserve_options: Option<bool>, engine: tauri::State<Engine>) -> Result<usize, String> { enqueue_in(text, options, parallel, scheduled_at, auto_retry, live_limit, repeat_daily, preserve_options, &engine) }
#[allow(clippy::too_many_arguments)]
fn enqueue_in(text: String, options: Options, parallel: usize, scheduled_at: Option<u64>, auto_retry: bool, live_limit: Option<u64>, repeat_daily: Option<bool>, preserve_options: Option<bool>, engine: &Engine) -> Result<usize, String> {
    options.validate()?;
    // A live stream can be given its length in advance, and a daily repeat needs one.
    let live_limit = live_limit.unwrap_or(0);
    if live_limit > 7 * 86400 { return Err("A recording limit is up to 7 days".into()); }
    let repeat = repeat_daily.unwrap_or(false);
    if repeat && live_limit == 0 { return Err("A daily recording needs a recording length".into()); }
    let urls = model::parse_urls(&text)?;
    if (!options.format_id.is_empty() || !options.audio_format_id.is_empty()) && urls.len() != 1 {
        return Err("The selected stream belongs to one link. For several links choose a standard quality.".into());
    }
    if !(1..=8).contains(&parallel) { return Err("Parallel downloads: from 1 to 8".into()); }
    if scheduled_at.is_some_and(|when| when > now_seconds() + 365 * 24 * 3600) {
        return Err("Scheduling is limited to one year ahead".into());
    }
    // Fail before accepting tasks when the environment is incomplete.
    if options.download_engine == "gallery-dl" {
        if urls.len() != 1 || live_limit != 0 || repeat { return Err("Gallery downloads need one link and cannot record live streams.".into()); }
        gallery::validate_source(&urls[0])?;
        gallery::executable(&engine.dir)?;
    } else { for name in ["yt-dlp", "ffmpeg", "ffprobe", "deno"] { binary(name)?; } }
    let mut d = engine.data.lock().unwrap();
    let old = d.clone();
    let first_new = d.jobs.iter().map(|j| j.id).max().unwrap_or(0) + 1;
    let count = queue_urls(&mut d, urls, &options, scheduled_at, auto_retry);
    for job in d.jobs.iter_mut().filter(|j| j.id >= first_new) {
        job.live_limit = live_limit;
        if repeat { job.repeat_at = scheduled_at.unwrap_or_else(now_seconds); }
    }
    if options.download_engine != "gallery-dl" && !preserve_options.unwrap_or(false) { d.options = options; d.parallel = parallel; }
    if let Err(e) = save(&engine.dir, &d) { *d = old; return Err(e); }
    Ok(count)
}

#[tauri::command]
async fn gallery_info(engine: tauri::State<'_, Engine>) -> Result<gallery::GalleryInfo,String> {
    let dir=engine.dir.clone();tauri::async_runtime::spawn_blocking(move||gallery::info(&dir)).await.map_err(|e|e.to_string())
}
#[tauri::command]
async fn gallery_install(engine: tauri::State<'_, Engine>) -> Result<gallery::GalleryInfo,String> {
    let dir=engine.dir.clone();tauri::async_runtime::spawn_blocking(move||gallery_install::install(&dir)).await.map_err(|e|e.to_string())?
}
#[tauri::command]
async fn gallery_inspect(source: String, options: Options, engine: tauri::State<'_, Engine>) -> Result<gallery::GalleryPreview,String> {
    options.validate()?;
    let dir=engine.dir.clone();tauri::async_runtime::spawn_blocking(move||gallery::inspect(&source,&options,&dir)).await.map_err(|e|e.to_string())?
}

// Deviload 1.x was a portable PowerShell app that kept its history, settings and
// download archive next to its own files. Cookies are never carried over.
#[derive(Serialize, Default, Debug, PartialEq)]
#[serde(rename_all = "camelCase")]
struct LegacyImport { files: usize, settings: bool, archive: usize, language: String }

fn read_legacy_json(path: &Path) -> Option<serde_json::Value> {
    let bytes = fs::read(path).ok()?;
    let text = String::from_utf8_lossy(&bytes);
    serde_json::from_str(text.trim_start_matches('\u{feff}')).ok()
}

fn is_legacy_folder(dir: &Path) -> bool {
    dir.join("YT-Downloader.ps1").is_file()
        && (dir.join("history.json").is_file() || dir.join("ui-settings.json").is_file())
}

fn legacy_quality(file: &str) -> &'static str {
    match Path::new(file).extension().and_then(|e| e.to_str()).map(str::to_ascii_lowercase).as_deref() {
        Some("mp3") => "mp3", Some("flac") => "flac", Some("wav") => "wav", _ => "best",
    }
}

fn import_legacy_into(legacy: &Path, data: &mut Snapshot, archive_dir: &Path) -> Result<LegacyImport, String> {
    if !is_legacy_folder(legacy) { return Err("This folder does not contain Deviload 1.x".into()); }
    let mut result = LegacyImport::default();
    if let Some(saved) = read_legacy_json(&legacy.join("ui-settings.json")) {
        let index = |key: &str| saved[key].as_u64().map(|value| value as usize);
        let options = &mut data.options;
        if let Some(folder) = saved["folder"].as_str().filter(|folder| Path::new(folder).is_absolute() && Path::new(folder).is_dir()) {
            options.folder = folder.into();
        }
        if let Some(quality) = index("quality").and_then(|i| ["best", "1080", "720", "480", "mp3", "flac"].get(i)) {
            options.quality = (*quality).into();
        }
        if let Some(value) = saved["playlist"].as_bool() { options.playlist = value; }
        if let Some(value) = saved["splitChapters"].as_bool() { options.split_chapters = value; }
        if let Some(value) = saved["sponsorblock"].as_bool() { options.sponsorblock = value; }
        if let Some(value) = saved["subsOn"].as_bool() { options.subtitles = value; }
        if let Some(value) = saved["archive"].as_bool() { options.archive = value; }
        if let Some(rate) = index("rate").and_then(|i| [0, 1, 3, 5, 10].get(i)) { options.rate_mbps = *rate; }
        if let Some(parallel) = index("parallel").filter(|i| *i < 3) { data.parallel = parallel + 1; }
        result.language = saved["lang"].as_str().filter(|lang| ["ru", "en"].contains(lang)).unwrap_or_default().into();
        result.settings = true;
    }
    if let Some(history) = read_legacy_json(&legacy.join("history.json")) {
        let items = match history { serde_json::Value::Array(items) => items, item @ serde_json::Value::Object(_) => vec![item], _ => vec![] };
        // Newest first in the old file; the newest item gets the highest id here.
        for item in items.iter().rev() {
            let Some(file) = item["path"].as_str().filter(|file| Path::new(file).is_file()) else { continue };
            if data.jobs.iter().any(|job| job.file == file) { continue; }
            let url = item["url"].as_str().and_then(|url| model::parse_urls(url).ok())
                .and_then(|urls| urls.into_iter().next()).unwrap_or_default();
            let options = Options { quality: legacy_quality(file).into(), archive: false, ..data.options.clone() };
            let next_id = allocate_id(data);
            let mut job = Job { id: next_id, url, options, status: "done".into(), percent: 100.0, speed: String::new(),
                file: file.into(), log: vec![], scheduled_at: None, auto_retry: false, retry_attempts: 0, archived: 0, healed: vec![], downloads: vec![], bytes: 0, duration: 0.0, channel: String::new(), live: false, live_since: 0, live_limit: 0, recording: String::new(), stop_requested: false, repeat_at: 0, pid: None, pids: vec![], hidden_in_queue: false, hidden_in_library: false, library_parent: None, completed_at: 0, eta: 0, stage: String::new() };
            job.log.push("Moved from Deviload 1.x".into());
            data.jobs.push(job);

            result.files += 1;
        }
    }
    if let Ok(text) = fs::read_to_string(legacy.join("download-archive.txt")) {
        let target = archive_dir.join(format!("archive-{}.txt", data.options.quality));
        let known: HashSet<String> = fs::read_to_string(&target).unwrap_or_default().lines().map(str::to_owned).collect();
        let fresh: Vec<&str> = text.lines().map(str::trim)
            .filter(|line| line.split(' ').count() == 2 && line.len() <= 200 && !known.contains(*line))
            .collect::<std::collections::BTreeSet<_>>().into_iter().collect();
        if !fresh.is_empty() {
            let mut file = fs::OpenOptions::new().create(true).append(true).open(&target).map_err(|e| e.to_string())?;
            let mut chunk = fresh.join("\n");
            chunk.push('\n');
            file.write_all(chunk.as_bytes()).map_err(|e| e.to_string())?;
            result.archive = fresh.len();
        }
    }
    Ok(result)
}

fn legacy_candidates() -> Vec<PathBuf> {
    // Deviload 1.x ran on Windows only. Elsewhere the search finds nothing, and on macOS looking
    // into Downloads, Desktop and Documents makes the system ask for access at every start.
    if !cfg!(windows) { return vec![]; }
    let mut roots: Vec<PathBuf> = [dirs::download_dir(), dirs::desktop_dir(), dirs::document_dir(), dirs::home_dir()]
        .into_iter().flatten().collect();
    if let Some(exe_dir) = std::env::current_exe().ok().and_then(|exe| exe.parent().map(Path::to_path_buf)) {
        if let Some(parent) = exe_dir.parent() { roots.push(parent.to_path_buf()); }
        roots.push(exe_dir);
    }
    let mut found = vec![];
    for dir in roots {
        if is_legacy_folder(&dir) { found.push(dir.clone()); }
        for entry in fs::read_dir(&dir).into_iter().flatten().flatten().take(400) {
            let path = entry.path();
            if path.is_dir() && is_legacy_folder(&path) { found.push(path); }
        }
    }
    found.dedup();
    found
}

#[tauri::command]
async fn find_legacy() -> Option<String> {
    tauri::async_runtime::spawn_blocking(|| legacy_candidates().into_iter().next().map(|p| p.to_string_lossy().into_owned()))
        .await.ok().flatten()
}

#[tauri::command]
fn import_legacy(folder: String, engine: tauri::State<Engine>) -> Result<LegacyImport, String> {
    let mut d = engine.data.lock().unwrap();
    let old = d.clone();
    let result = import_legacy_into(Path::new(&folder), &mut d, &engine.dir)?;
    if let Err(e) = save(&engine.dir, &d) { *d = old; return Err(e); }
    Ok(result)
}

// The length at which a live recording stops by itself; 0 records until stopped.
#[tauri::command]
fn set_recording_limit(id: u64, seconds: u64, engine: tauri::State<Engine>) -> Result<(), String> {
    if seconds > 7 * 86400 { return Err("A recording limit is up to 7 days".into()); }
    let mut d = engine.data.lock().unwrap();
    let j = d.jobs.iter_mut().find(|j| j.id == id && j.live && j.status == "running").ok_or("The recording has already finished")?;
    j.live_limit = seconds;
    engine.persist(&mut d);
    Ok(())
}

#[tauri::command]
fn change_job(id: u64, action: String, auth: Option<Options>, engine: tauri::State<Engine>) -> Result<(), String> { change_job_in(id, action, auth, &engine) }
fn change_job_in(id: u64, action: String, auth: Option<Options>, engine: &Engine) -> Result<(), String> {
    let mut d = engine.data.lock().unwrap();
    let old = d.clone();
    // A repeat must not repoint a media record already used by an editor project.
    if action == "again" {
        let previous = d.jobs.iter().find(|j| j.id == id).ok_or("Task not found")?.clone();
        if previous.status == "done" && previous.archived > 0 && !previous.file.is_empty() {
            let mut next = previous.clone();
            next.completed_at = 0;
            next.id = allocate_id(&mut d); next.status = "queued".into(); next.percent = 0.0;
            next.file.clear(); next.downloads.clear(); next.log.clear(); next.stage.clear(); next.speed.clear();
            next.options.archive = false; next.archived = 0; next.healed.clear(); next.scheduled_at = None;
            next.hidden_in_queue = false; next.hidden_in_library = false; next.library_parent = None;
            d.jobs.push(next);
            if let Err(error) = save(&engine.dir, &d) { *d = old; return Err(error); }
            return Ok(());
        }
    }
    let j = d.jobs.iter_mut().find(|j| j.id == id).ok_or("Task not found")?;
    match action.as_str() {
        "use-account" if ["error", "cancelled", "interrupted"].contains(&j.status.as_str()) => {
            j.options.cookies_account = true;
            j.options.cookies.clear(); j.options.cookies_browser.clear();
        }
        "pause" if j.status == "queued" => j.status = "paused".into(),
        "pause" if j.status == "running" && !j.live => j.status = "pausing".into(),
        // A live recording stops and keeps what was recorded.
        "stop" if j.status == "running" && j.live => j.stop_requested = true,
        "resume" if j.status == "paused" => { j.completed_at = 0; j.status = "queued".into(); j.percent = 0.0; j.speed.clear(); },
        "cancel" if j.status == "paused" => j.status = "cancelled".into(),
        "cancel" if j.status == "queued" => j.status = "cancelled".into(),
        "cancel" if j.status == "running" => j.status = "cancelling".into(),
        "retry" if ["error", "cancelled", "interrupted"].contains(&j.status.as_str()) => {
            if let Some(auth) = auth {
                let mut options = j.options.clone();
                options.cookies = auth.cookies;
                options.cookies_browser = auth.cookies_browser;
                options.cookies_account = auth.cookies_account;
                options.validate()?;
                j.options = options;
            }
            j.completed_at = 0; j.status = "queued".into(); j.percent = 0.0; j.log.clear(); j.speed.clear(); j.file.clear(); j.scheduled_at = None; j.retry_attempts = 0;
            j.healed.clear(); j.archived = 0;
        }
        // Without the archive yt-dlp fetches what it skipped; files still on the disk are not downloaded twice.
        "again" if ["done", "skipped"].contains(&j.status.as_str()) && j.archived > 0 => {
            j.completed_at = 0; j.status = "queued".into(); j.percent = 0.0; j.log.clear(); j.speed.clear(); j.file.clear(); j.scheduled_at = None;
            j.retry_attempts = 0; j.archived = 0; j.options.archive = false; j.healed.clear();
        }
        _ => return Err("This action is not available in the current state".into()),
    }
    if let Err(e) = save(&engine.dir, &d) { *d = old; return Err(e); }
    Ok(())
}

#[tauri::command]
fn move_job(id: u64, direction: String, engine: tauri::State<Engine>) -> Result<(), String> { move_job_in(id, direction, &engine) }
fn move_job_in(id: u64, direction: String, engine: &Engine) -> Result<(), String> {
    let mut data = engine.data.lock().unwrap();
    let old = data.clone();
    let from = data.jobs.iter().position(|job| job.id == id).ok_or("Task not found")?;
    if !["queued", "paused"].contains(&data.jobs[from].status.as_str()) {
        return Err("Only waiting tasks can be moved".into());
    }
    let target = match direction.as_str() {
        "up" => (0..from).rev().find(|&index| ["queued", "paused"].contains(&data.jobs[index].status.as_str())),
        "down" => ((from + 1)..data.jobs.len()).find(|&index| ["queued", "paused"].contains(&data.jobs[index].status.as_str())),
        _ => return Err("Unknown direction".into()),
    };
    if let Some(to) = target {
        data.jobs.swap(from, to);
        if let Err(error) = save(&engine.dir, &data) { *data = old; return Err(error); }
    }
    Ok(())
}
#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct EditorInfo {
    file_name: String,
    duration: f64,
    thumbnails: Vec<String>,
}

fn completed_video(engine: &Engine, id: u64) -> Result<PathBuf, String> {
    let file = {
        let d = engine.data.lock().unwrap();
        let job = d.jobs.iter().find(|j| j.id == id).ok_or("Task not found")?;
        if job.status != "done" || job.file.is_empty() { return Err("Finish downloading the video first".into()); }
        PathBuf::from(&job.file)
    };
    let ext = file.extension().and_then(|s| s.to_str()).unwrap_or("").to_ascii_lowercase();
    if !["mkv", "mp4", "mov", "webm", "m4v"].contains(&ext.as_str()) {
        return Err("Devil Cut works with MKV, MP4, MOV and WebM video files for now".into());
    }
    if !file.is_file() { return Err("The video is no longer at the saved path".into()); }
    Ok(file)
}

fn completed_media(engine: &Engine, id: u64) -> Result<PathBuf, String> {
    let file = {
        let d = engine.data.lock().unwrap();
        let job = d.jobs.iter().find(|j| j.id == id).ok_or("Task not found")?;
        if job.status != "done" || job.file.is_empty() { return Err("The file is not ready yet".into()); }
        PathBuf::from(&job.file)
    };
    let ext = file.extension().and_then(|s| s.to_str()).unwrap_or("").to_ascii_lowercase();
    if !["mkv", "mp4", "mov", "webm", "m4v", "mp3", "flac", "wav", "m4a", "ogg", "opus", "aac", "gif"].contains(&ext.as_str()) {
        return Err("The built-in player does not support this file format".into());
    }
    file.canonicalize().map_err(|_| "The file is no longer at the saved path".into())
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct PlayerChapter { start: f64, title: String }

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct PlayerMetadata {
    chapters: Vec<PlayerChapter>,
    subtitles: Option<String>,
    subtitle_language: Option<String>,
}

fn read_player_metadata(file: &Path) -> Result<PlayerMetadata, String> {
    let probe = binary("ffprobe")?;
    let output = command(&probe).args(["-v", "error", "-show_chapters", "-show_streams", "-of", "json"])
        .arg(file).output().map_err(|e| e.to_string())?;
    if !output.status.success() { return Err("FFprobe could not read chapters and subtitles".into()); }
    let info: serde_json::Value = serde_json::from_slice(&output.stdout).map_err(|e| e.to_string())?;
    let chapters = info["chapters"].as_array().into_iter().flatten().filter_map(|entry| {
        let start = entry["start_time"].as_str()?.parse::<f64>().ok()?;
        if !start.is_finite() || start < 0.0 { return None; }
        let title = entry["tags"]["title"].as_str().unwrap_or("").to_owned();
        Some(PlayerChapter { start, title })
    }).take(300).collect();
    let streams = info["streams"].as_array();
    let subtitle = streams.into_iter().flatten().find(|entry| {
        entry["codec_type"].as_str() == Some("subtitle") &&
            !["hdmv_pgs_subtitle", "dvd_subtitle", "dvb_subtitle", "xsub"]
                .contains(&entry["codec_name"].as_str().unwrap_or(""))
    });
    let mut result = PlayerMetadata { chapters, subtitles: None, subtitle_language: None };
    let ffmpeg = binary("ffmpeg")?;
    if let Some(stream) = subtitle {
        if let Some(index) = stream["index"].as_u64() {
            let output = command(&ffmpeg).args(["-hide_banner", "-loglevel", "error", "-i"])
                .arg(file).args(["-map", &format!("0:{index}"), "-f", "webvtt", "-"])
                .output().map_err(|e| e.to_string())?;
            if output.status.success() && !output.stdout.is_empty() && output.stdout.len() <= 2_000_000 {
                result.subtitles = Some("data:text/vtt;base64,".to_owned() +
                    &base64::engine::general_purpose::STANDARD.encode(output.stdout));
                result.subtitle_language = stream["tags"]["language"].as_str().map(str::to_owned);
            }
        }
    }
    if result.subtitles.is_none() {
        let stem = file.file_stem().unwrap_or_default().to_string_lossy();
        if let Some(parent) = file.parent() {
            if let Ok(entries) = fs::read_dir(parent) {
                for entry in entries.flatten().take(500) {
                    let path = entry.path();
                    let name = path.file_name().unwrap_or_default().to_string_lossy();
                    if !name.starts_with(&format!("{stem}.")) ||
                        !["vtt", "srt"].contains(&path.extension().and_then(|value| value.to_str()).unwrap_or("").to_ascii_lowercase().as_str()) {
                        continue;
                    }
                    if path.metadata().map_or(true, |metadata| metadata.len() > 2_000_000) { continue; }
                    let output = command(&ffmpeg).args(["-hide_banner", "-loglevel", "error", "-i"])
                        .arg(&path).args(["-f", "webvtt", "-"]).output().map_err(|e| e.to_string())?;
                    if output.status.success() && !output.stdout.is_empty() && output.stdout.len() <= 2_000_000 {
                        result.subtitles = Some("data:text/vtt;base64,".to_owned() +
                            &base64::engine::general_purpose::STANDARD.encode(output.stdout));
                        result.subtitle_language = subtitle_file_language(&stem, &name);
                        break;
                    }
                }
            }
        }
    }
    Ok(result)
}

fn subtitle_file_language(stem: &str, name: &str) -> Option<String> {
    let middle = name.strip_prefix(stem)?.strip_prefix('.')?;
    let language = middle.rsplit_once('.')?.0;
    (!language.is_empty() && language.len() <= 12 && language.chars().all(|c| c.is_ascii_alphanumeric() || c == '-'))
        .then(|| language.to_owned())
}

#[tauri::command]
async fn player_metadata(id: u64, engine: tauri::State<'_, Engine>) -> Result<PlayerMetadata, String> {
    let engine = engine.inner().clone();
    tauri::async_runtime::spawn_blocking(move || read_player_metadata(&completed_video(&engine, id)?))
        .await.map_err(|e| e.to_string())?
}

#[tauri::command]
fn media_source(id: u64, engine: tauri::State<'_, Engine>, app: tauri::AppHandle) -> Result<String, String> {
    let file = completed_media(&engine, id)?;
    app.asset_protocol_scope().allow_file(&file).map_err(|e| e.to_string())?;
    Ok(file.to_string_lossy().into_owned())
}
#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct AudioInfo {
    file_name: String,
    duration: Option<f64>,
    title: String,
    artist: String,
    album: String,
    track: String,
}

#[derive(Deserialize)]
struct AudioTags { title: String, artist: String, album: String, track: String }

fn audio_file(engine: &Engine, id: u64) -> Result<PathBuf, String> {
    let file = completed_media(engine, id)?;
    let ext = file.extension().and_then(|s| s.to_str()).unwrap_or("").to_ascii_lowercase();
    if !["mp3", "flac", "wav"].contains(&ext.as_str()) {
        return Err("Audio tools support MP3, FLAC and WAV".into());
    }
    Ok(file)
}

fn read_audio_info(file: &Path) -> Result<AudioInfo, String> {
    let probe = binary("ffprobe")?;
    let output = command(&probe).args(["-v", "error", "-show_entries",
        "format=duration:format_tags=title,artist,album,track", "-of", "json"])
        .arg(file).output().map_err(|e| e.to_string())?;
    if !output.status.success() { return Err("Could not read the audio tags".into()); }
    let value: serde_json::Value = serde_json::from_slice(&output.stdout).map_err(|e| e.to_string())?;
    let format = &value["format"];
    let tags = &format["tags"];
    let tag = |key: &str| tags.get(key).and_then(|v| v.as_str()).unwrap_or("").to_owned();
    Ok(AudioInfo {
        file_name: file.file_name().unwrap_or_default().to_string_lossy().into(),
        duration: format["duration"].as_str().and_then(|v| v.parse().ok()),
        title: tag("title"), artist: tag("artist"), album: tag("album"), track: tag("track"),
    })
}

fn checked_tag(value: &str) -> Result<String, String> {
    let value = value.trim();
    if value.chars().count() > 200 || value.chars().any(char::is_control) {
        return Err("A tag must not contain control characters or be longer than 200 characters".into());
    }
    Ok(value.to_owned())
}

fn save_audio_tags(file: &Path, tags: AudioTags) -> Result<PathBuf, String> {
    let title = checked_tag(&tags.title)?;
    let artist = checked_tag(&tags.artist)?;
    let album = checked_tag(&tags.album)?;
    let track = checked_tag(&tags.track)?;
    let ext = file.extension().and_then(|s| s.to_str()).unwrap_or("mp3");
    let output = new_output_path(file, "Tagged", ext)?;
    let ffmpeg = binary("ffmpeg")?;
    let mut cmd = command(&ffmpeg);
    cmd.args(["-hide_banner", "-loglevel", "error", "-nostdin", "-n", "-i"])
        .arg(file).args(["-map", "0", "-c", "copy", "-metadata", &format!("title={title}"),
            "-metadata", &format!("artist={artist}"), "-metadata", &format!("album={album}"),
            "-metadata", &format!("track={track}")]);
    let part = write_to(&mut cmd, &output);
    let result = cmd.output().map_err(|e| e.to_string())?;
    if !result.status.success() {
        let _ = fs::remove_file(&part);
        return Err(format!("Could not save the tags: {}", String::from_utf8_lossy(&result.stderr).chars().take(400).collect::<String>()));
    }
    finish_part(&part, &output)?;
    Ok(output)
}

fn normalize_audio(file: &Path) -> Result<PathBuf, String> {
    let ext = file.extension().and_then(|s| s.to_str()).unwrap_or("").to_ascii_lowercase();
    let codec = match ext.as_str() {
        "mp3" => "libmp3lame", "flac" => "flac", "wav" => "pcm_s16le",
        _ => return Err("Normalization supports MP3, FLAC and WAV".into()),
    };
    let output = new_output_path(file, "Normalized", &ext)?;
    let ffmpeg = binary("ffmpeg")?;
    let mut cmd = command(&ffmpeg);
    cmd.args(["-hide_banner", "-loglevel", "error", "-nostdin", "-n", "-i"])
        .arg(file).args(["-map", "0:a:0", "-map_metadata", "0", "-af",
            "loudnorm=I=-16:TP=-1.5:LRA=11", "-c:a", codec]);
    let part = write_to(&mut cmd, &output);
    let result = cmd.output().map_err(|e| e.to_string())?;
    if !result.status.success() {
        let _ = fs::remove_file(&part);
        return Err(format!("Could not normalize the audio: {}", String::from_utf8_lossy(&result.stderr).chars().take(400).collect::<String>()));
    }
    finish_part(&part, &output)?;
    Ok(output)
}

#[tauri::command]
async fn audio_info(id: u64, engine: tauri::State<'_, Engine>) -> Result<AudioInfo, String> {
    let engine = engine.inner().clone();
    tauri::async_runtime::spawn_blocking(move || read_audio_info(&audio_file(&engine, id)?))
        .await.map_err(|e| e.to_string())?
}

#[tauri::command]
async fn audio_save_tags(id: u64, tags: AudioTags, engine: tauri::State<'_, Engine>) -> Result<String, String> {
    let engine = engine.inner().clone();
    tauri::async_runtime::spawn_blocking(move || {
        save_audio_tags(&audio_file(&engine, id)?, tags).map(|p| p.to_string_lossy().into_owned())
    }).await.map_err(|e| e.to_string())?
}

#[tauri::command]
async fn audio_normalize(id: u64, engine: tauri::State<'_, Engine>) -> Result<String, String> {
    let engine = engine.inner().clone();
    tauri::async_runtime::spawn_blocking(move || {
        normalize_audio(&audio_file(&engine, id)?).map(|p| p.to_string_lossy().into_owned())
    }).await.map_err(|e| e.to_string())?
}
// A daily recording repeats after it ended, well or not, and after it was stopped by hand,
// even when it was stopped before anything was recorded.
fn queues_next_recording(job: &Job) -> bool {
    job.repeat_at > 0 && (["done", "error"].contains(&job.status.as_str()) || job.status == "cancelled" && job.stop_requested)
}
// The next run of a daily recording: the same link, settings and length a day later,
// or several days later when Deviload was closed in between.
fn next_recording(job: &Job, id: u64, now: u64) -> Job {
    let mut at = job.repeat_at + 86400;
    while at <= now { at += 86400; }
    Job { id, url: job.url.clone(), options: job.options.clone(), status: "queued".into(), percent: 0.0, speed: String::new(),
        file: String::new(), log: vec![], scheduled_at: Some(at), auto_retry: job.auto_retry, retry_attempts: 0, archived: 0, healed: vec![],
        downloads: vec![], bytes: 0, duration: 0.0, channel: String::new(), live: false, live_since: 0, live_limit: job.live_limit,
        recording: String::new(), stop_requested: false, repeat_at: at, pid: None, pids: vec![], hidden_in_queue: false, hidden_in_library: false, library_parent: None, completed_at: 0, eta: 0, stage: String::new() }
}

// Once a second while a live stream records: when it began, how much is on the disk
// and whether its time is up.
fn track_recording(job: &mut Job, now: u64) {
    if job.live_since == 0 { job.live_since = now; }
    if job.live_limit > 0 && now.saturating_sub(job.live_since) >= job.live_limit { job.stop_requested = true; }
    if let Ok(meta) = fs::metadata(recording_part(Path::new(&job.recording))) { job.bytes = meta.len(); }
}

fn recording_part(target: &Path) -> PathBuf {
    let mut part = target.as_os_str().to_owned();
    part.push(".part");
    PathBuf::from(part)
}

// Turns what yt-dlp recorded so far into a normal file next to it; None when nothing was
// recorded. A live recording is MPEG-TS or Matroska, which stay readable when yt-dlp is
// stopped mid-write, so FFmpeg only copies it into a proper container.
fn save_recording(target: &Path) -> Option<Result<PathBuf, String>> {
    let part = recording_part(target);
    if fs::metadata(&part).ok().filter(|meta| meta.is_file() && meta.len() > 0).is_none() { return None; }
    let extension = if target.extension().is_some_and(|ext| ext.eq_ignore_ascii_case("mp4")) { "mp4" } else { "mkv" };
    Some(free_path(target, extension).and_then(|output| {
        let copied = binary("ffmpeg").ok().and_then(|ffmpeg| {
            let mut cmd = command(&ffmpeg);
            cmd.args(["-hide_banner", "-loglevel", "error", "-nostdin", "-n", "-i"]).arg(&part).args(["-map", "0:v?", "-map", "0:a?", "-c", "copy"]);
            let writing = write_to(&mut cmd, &output);
            let done = cmd.output().ok().is_some_and(|result| result.status.success()) && finish_part(&writing, &output).is_ok();
            if !done { let _ = fs::remove_file(&writing); }
            Some(done)
        }).unwrap_or(false);
        if copied {
            let _ = fs::remove_file(&part);
            return Ok(output);
        }
        // FFmpeg could not copy it; the raw recording still plays under its real type.
        let mut head = [0u8; 1];
        let raw_type = if fs::File::open(&part).and_then(|mut file| std::io::Read::read_exact(&mut file, &mut head)).is_ok() && head[0] == 0x47 { "ts" } else { "mkv" };
        let raw = free_path(target, raw_type)?;
        fs::rename(&part, &raw).map_err(|e| format!("Could not save the recording: {e}"))?;
        Ok(raw)
    }))
}

// The target with another extension, numbered when that name is taken.
fn free_path(target: &Path, extension: &str) -> Result<PathBuf, String> {
    let stem = target.file_stem().unwrap_or_default().to_string_lossy();
    (1..10000).map(|index| target.with_file_name(if index == 1 { format!("{stem}.{extension}") } else { format!("{stem} {index}.{extension}") }))
        .find(|path| !path.exists()).ok_or_else(|| "Could not pick a name for the recording".into())
}

// Bytes, seconds and the artist or uploader tag of a media file; images and files
// FFprobe cannot read get no length.
fn measure_file(file: &Path) -> Option<(u64, f64, String)> {
    let bytes = fs::metadata(file).ok().filter(|meta| meta.is_file())?.len();
    let probe = binary("ffprobe").ok()?;
    let output = command(&probe).args(["-v", "error", "-show_entries", "format=duration:format_tags", "-of", "json"]).arg(file).output().ok()?;
    let info: serde_json::Value = serde_json::from_slice(&output.stdout).unwrap_or_default();
    let duration = info["format"]["duration"].as_str().and_then(|value| value.parse::<f64>().ok()).filter(|value| value.is_finite() && *value > 0.0).unwrap_or(0.0);
    Some((bytes, duration, channel_from_tags(&info["format"]["tags"])))
}

// Tag names differ by container and case: "artist" in MP3, "ARTIST" in MKV.
fn channel_from_tags(tags: &serde_json::Value) -> String {
    let Some(tags) = tags.as_object() else { return String::new() };
    ["album_artist", "artist", "uploader", "channel"].iter()
        .find_map(|name| tags.iter().find(|(key, _)| key.eq_ignore_ascii_case(name)).and_then(|(_, value)| value.as_str()))
        .map(|value| value.trim().chars().take(120).collect()).unwrap_or_default()
}

// Files finished before sizes were recorded are measured once, a batch at a time.
#[tauri::command]
async fn measure_library(engine: tauri::State<'_, Engine>) -> Result<usize, String> {
    let engine = engine.inner().clone();
    tauri::async_runtime::spawn_blocking(move || Ok(measure_in(&engine))).await.map_err(|e| e.to_string())?
}
fn measure_in(engine: &Engine) -> usize {
        let todo: Vec<(u64, PathBuf)> = engine.data.lock().unwrap().jobs.iter()
            .filter(|j| j.status == "done" && !j.file.is_empty() && j.bytes == 0)
            .take(300).map(|j| (j.id, PathBuf::from(&j.file))).collect();
        let measured: Vec<(u64, u64, f64, String)> = todo.into_iter()
            .map(|(id, file)| measure_file(&file).map_or((id, 1, 0.0, String::new()), |(bytes, duration, tagged)| (id, bytes, duration, tagged))).collect();
        let mut d = engine.data.lock().unwrap();
        for (id, bytes, duration, tagged) in &measured {
            if let Some(j) = d.jobs.iter_mut().find(|j| j.id == *id) {
                j.bytes = *bytes;
                j.duration = *duration;
                if j.channel.is_empty() { j.channel = tagged.clone(); }
            }
        }
        engine.persist(&mut d);
        measured.len()
}

fn video_duration(file: &Path) -> Result<f64, String> {
    let probe = binary("ffprobe")?;
    let output = command(&probe).args(["-v", "error", "-show_entries", "format=duration",
        "-of", "default=noprint_wrappers=1:nokey=1"]).arg(file).output().map_err(|e| e.to_string())?;
    if !output.status.success() { return Err("FFprobe could not read the video duration".into()); }
    let duration: f64 = String::from_utf8_lossy(&output.stdout).trim().parse()
        .map_err(|_| "Could not determine the video duration".to_string())?;
    if !duration.is_finite() || duration <= 0.0 { return Err("Invalid video duration".into()); }
    Ok(duration)
}

#[tauri::command]
async fn relink_media(id: u64, path: String, engine: tauri::State<'_, Engine>) -> Result<(), String> {
    if id == 0 || id > 9_007_199_254_740_990 { return Err("Task not found".into()); }
    let file = PathBuf::from(path).canonicalize().map_err(|_| "The file is no longer at the saved path".to_string())?;
    let probe = file.clone();
    tauri::async_runtime::spawn_blocking(move || probe_source(&probe)).await.map_err(|e| e.to_string())??;
    let mut d = engine.data.lock().unwrap();
    let old = d.clone();
    if let Some(job) = d.jobs.iter_mut().find(|j| j.id == id) {
        if job.status != "done" { return Err("Stop the task before removing it".into()); }
        let previous = job.file.clone();
        job.file = file.to_string_lossy().into_owned();
        for entry in &mut job.downloads { if entry[1] == previous { entry[1] = job.file.clone(); } }
        job.bytes = 0; job.duration = 0.0;
    } else {
        d.jobs.push(Job { id, file: file.to_string_lossy().into_owned(), status: "done".into(),
            hidden_in_queue: true, hidden_in_library: true, ..Job::default() });
        d.next_id = d.next_id.max(id + 1);
    }
    if let Err(error) = save(&engine.dir, &d) { *d = old; return Err(error); }
    Ok(())
}

#[tauri::command]
async fn editor_info(id: u64, frames: Option<u32>, engine: tauri::State<'_, Engine>) -> Result<EditorInfo, String> {
    let engine = engine.inner().clone();
    let count = frames.unwrap_or(4).clamp(4, 16);
    tauri::async_runtime::spawn_blocking(move || {
        let file = completed_video(&engine, id)?;
        let duration = video_duration(&file)?;
        let ffmpeg = binary("ffmpeg")?;
        let mut thumbnails = Vec::new();
        for index in 0..count {
            let fraction = (index as f64 + 0.5) / count as f64;
            let second = (duration * fraction).min((duration - 0.05).max(0.0));
            let output = command(&ffmpeg).args(["-hide_banner", "-loglevel", "error", "-ss", &second.to_string(), "-i"])
                .arg(&file).args(["-frames:v", "1", "-vf", "scale=200:-2", "-f", "image2pipe", "-vcodec", "mjpeg", "-"])
                .output().map_err(|e| e.to_string())?;
            if output.status.success() && !output.stdout.is_empty() && output.stdout.len() < 1_000_000 {
                thumbnails.push("data:image/jpeg;base64,".to_owned() + &base64::engine::general_purpose::STANDARD.encode(output.stdout));
            }
        }
        Ok(EditorInfo { file_name: file.file_name().unwrap_or_default().to_string_lossy().into(), duration, thumbnails })
    }).await.map_err(|e| e.to_string())?
}

// A picture of the sound for the timeline; empty when the file has no audio.
#[tauri::command]
async fn editor_waveform(id: u64, engine: tauri::State<'_, Engine>) -> Result<String, String> {
    let engine = engine.inner().clone();
    tauri::async_runtime::spawn_blocking(move || {
        let file = completed_media(&engine, id)?;
        if !media_has_audio(&file)? { return Ok(String::new()); }
        let output = command(&binary("ffmpeg")?).args(["-hide_banner", "-loglevel", "error", "-i"]).arg(&file)
            .args(["-filter_complex", "aformat=channel_layouts=mono,showwavespic=s=1600x72:colors=0xffb08f:scale=sqrt",
                "-frames:v", "1", "-f", "image2pipe", "-vcodec", "png", "-"])
            .output().map_err(|e| e.to_string())?;
        if !output.status.success() || output.stdout.is_empty() || output.stdout.len() > 2_000_000 { return Ok(String::new()); }
        Ok("data:image/png;base64,".to_owned() + &base64::engine::general_purpose::STANDARD.encode(output.stdout))
    }).await.map_err(|e| e.to_string())?
}

fn new_output_path(file: &Path, suffix: &str, extension: &str) -> Result<PathBuf, String> {
    let stem = file.file_stem().unwrap_or_default().to_string_lossy();
    for index in 1..10000 {
        let number = if index == 1 { String::new() } else { format!(" {index}") };
        let path = file.with_file_name(format!("{stem} - Devil Cut {suffix}{number}.{extension}"));
        if !path.exists() { return Ok(path); }
    }
    Err("Could not pick a name for the new file".into())
}

fn caption_font() -> Option<PathBuf> {
    let mut candidates: Vec<PathBuf> = Vec::new();
    #[cfg(windows)] {
        let fonts = PathBuf::from(std::env::var_os("WINDIR").unwrap_or_else(|| "C:\\Windows".into())).join("Fonts");
        candidates.extend(["segoeuib.ttf", "arialbd.ttf", "arial.ttf"].map(|name| fonts.join(name)));
    }
    #[cfg(target_os = "macos")]
    candidates.extend(["/System/Library/Fonts/Supplemental/Arial Bold.ttf", "/Library/Fonts/Arial Bold.ttf",
        "/System/Library/Fonts/Supplemental/Arial.ttf"].map(PathBuf::from));
    #[cfg(all(unix, not(target_os = "macos")))]
    candidates.extend(["/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf", "/usr/share/fonts/TTF/DejaVuSans-Bold.ttf"].map(PathBuf::from));
    candidates.into_iter().find(|path| path.is_file())
}

// Filter option values: quote the path and escape the option separator.
fn filter_path(path: &Path) -> String {
    let text = path.to_string_lossy().replace('\\', "/").replace(':', "\\:").replace('\'', "'\\''");
    format!("'{text}'")
}

// Runs FFmpeg with -progress on stdout and reports the finished share of `seconds`.
// `started` hears the process id, so another command can stop it.
fn run_ffmpeg_tracked(mut cmd: Command, seconds: f64, fed: bool, progress: &dyn Fn(f64), started: &dyn Fn(u32)) -> Result<(), String> {
    if !fed { cmd.stdin(Stdio::null()); }
    cmd.stdout(Stdio::piped()).stderr(Stdio::piped());
    let mut child = cmd.spawn().map_err(|e| e.to_string())?;crate::child_job::bind(&child);
    // Our copy of the drawing's pipe goes away with the command: otherwise nobody would learn that FFmpeg is gone.
    drop(cmd);
    started(child.id());
    let stderr = child.stderr.take().unwrap();
    let errors = thread::spawn(move || {
        let mut text = String::new();
        let _ = BufReader::new(stderr).read_to_string(&mut text);
        text
    });
    for line in BufReader::new(child.stdout.take().unwrap()).lines().map_while(Result::ok) {
        let value = line.strip_prefix("out_time_us=").or_else(|| line.strip_prefix("out_time_ms="));
        if let Some(micros) = value.and_then(|value| value.trim().parse::<f64>().ok()) {
            if seconds > 0.0 { progress((micros / 1_000_000.0 / seconds).clamp(0.0, 1.0)); }
        }
    }
    let status = child.wait().map_err(|e| e.to_string())?;
    let detail = errors.join().unwrap_or_default();
    if status.success() {
        progress(1.0);
        return Ok(());
    }
    let tail: Vec<char> = detail.trim().chars().collect();
    Err(tail[tail.len().saturating_sub(600)..].iter().collect())
}

fn ffmpeg_command() -> Result<Command, String> {
    let mut cmd = command(&binary("ffmpeg")?);
    cmd.args(["-hide_banner", "-loglevel", "error", "-nostdin", "-progress", "pipe:1", "-nostats", "-n"]);
    Ok(cmd)
}

// A Devil Cut project: clips in order, each with its own look, one canvas,
// optional music, rendered by FFmpeg in a single pass.
#[derive(Clone, Deserialize)]
#[serde(rename_all = "camelCase", default)]
struct ClipLook {
    speed: f64,
    volume: f64,
    fade_in: bool,
    fade_out: bool,
    rotate: u16,
    flip: bool,
    brightness: f64,
    contrast: f64,
    saturation: f64,
    // Red up and blue down, or the other way round: -1 is cold, 1 is warm.
    warmth: f64,
    caption: String,
    caption_position: String,
    caption_style: String,
    caption_size: f64,
    // How this clip enters from the previous one; ignored on the first clip.
    transition: String,
    // How long that takes, in seconds.
    joint: f64,
    // Speech without the hum and the noise of the room.
    clean: bool,
}

const TRANSITIONS: [&str; 8] = ["none", "fade", "fadeblack", "slideleft", "wipeleft", "circleopen", "fadewhite", "slideup"];
// These have no twin in FFmpeg: the player draws them itself.
const DRAWN_TRANSITIONS: [&str; 8] = ["zoom", "whip", "spin", "blur", "glitch", "pixel", "diag", "burn"];

impl Default for ClipLook {
    fn default() -> Self {
        Self { speed: 1.0, volume: 1.0, fade_in: false, fade_out: false, rotate: 0, flip: false,
            brightness: 0.0, contrast: 1.0, saturation: 1.0, warmth: 0.0, caption: String::new(),
            caption_position: "bottom".into(), caption_style: "outline".into(), caption_size: 1.0, transition: "none".into(), joint: 0.5, clean: false }
    }
}

impl ClipLook {
    fn validate(&self) -> Result<(), String> {
        if ![0.5, 0.75, 1.0, 1.25, 1.5, 2.0, 3.0].contains(&self.speed) { return Err("Unknown playback speed".into()); }
        if !self.volume.is_finite() || !(0.0..=2.0).contains(&self.volume) { return Err("Volume must be between 0 and 200%".into()); }
        if ![0, 90, 180, 270].contains(&self.rotate) { return Err("Rotation must be 0, 90, 180 or 270 degrees".into()); }
        let color = [(self.brightness, -0.5, 0.5), (self.contrast, 0.5, 2.0), (self.saturation, 0.0, 3.0), (self.warmth, -1.0, 1.0), (self.caption_size, 0.5, 2.0), (self.joint, 0.1, 3.0)];
        if color.iter().any(|(value, low, high)| !value.is_finite() || value < low || value > high) {
            return Err("Color settings are out of range".into());
        }
        if self.caption.chars().count() > 120 || self.caption.chars().any(|c| c.is_control() && c != '\n') {
            return Err("A caption must be up to 120 characters without control characters".into());
        }
        if !["top", "center", "bottom"].contains(&self.caption_position.as_str()) { return Err("Unknown caption position".into()); }
        if !["outline", "box"].contains(&self.caption_style.as_str()) { return Err("Unknown caption style".into()); }
        if !TRANSITIONS.contains(&self.transition.as_str()) && !DRAWN_TRANSITIONS.contains(&self.transition.as_str()) { return Err("Unknown transition".into()); }
        Ok(())
    }
}

#[derive(Clone, Deserialize)]
#[serde(rename_all = "camelCase")]
struct ProjectClip { job_id: u64, start: f64, end: f64, #[serde(default)] look: ClipLook,
    // A photo, or one moment of a video that stands still: no sound, and only the player can draw them.
    #[serde(default)] photo: bool, #[serde(default)] hold: Option<f64> }
impl ProjectClip { fn still(&self) -> bool { self.photo || self.hold.is_some() } }

#[derive(Clone, Deserialize)]
#[serde(rename_all = "camelCase")]
struct ProjectMusic { job_id: u64, #[serde(default = "default_music_volume")] volume: f64, #[serde(default)] start: f64,
    // Quieter while somebody speaks in the clips.
    #[serde(default)] under: bool }
fn default_music_volume() -> f64 { 0.35 }

// Sound taken off a clip: a part of a file that plays from `at` seconds of the project.
#[derive(Clone, Deserialize)]
#[serde(rename_all = "camelCase")]
struct ProjectAudio {
    job_id: u64,
    start: f64,
    end: f64,
    at: f64,
    #[serde(default = "unit")] speed: f64,
    #[serde(default = "unit")] volume: f64,
    #[serde(default)] fade_in: bool,
    #[serde(default)] fade_out: bool,
}
fn unit() -> f64 { 1.0 }
const MAX_AUDIO_PIECES: usize = 80;

#[derive(Clone, Deserialize)]
#[serde(rename_all = "camelCase", default)]
struct ProjectExport { clips: Vec<ProjectClip>, canvas: String, fit: String, music: Option<ProjectMusic>, audio: Vec<ProjectAudio>, format: String, quality: u32, codec: String, fps: u32, grade: String, folder: String }

impl Default for ProjectExport {
    fn default() -> Self {
        Self { clips: vec![], canvas: "16:9".into(), fit: "fit".into(), music: None, audio: vec![], format: "mp4".into(), quality: 1080, codec: "h264".into(), fps: 30, grade: "normal".into(), folder: String::new() }
    }
}

// The H.265 encoder this FFmpeg has: x265 in the usual builds, Apple's hardware encoder
// on a Mac build without it. Asked once per run.
fn hevc_encoder() -> Option<&'static str> {
    static FOUND: OnceLock<Option<&'static str>> = OnceLock::new();
    *FOUND.get_or_init(|| {
        let output = command(&binary("ffmpeg").ok()?).args(["-hide_banner", "-encoders"]).output().ok()?;
        let list = String::from_utf8_lossy(&output.stdout);
        ["libx265", "hevc_videotoolbox"].into_iter().find(|name| list.split_whitespace().any(|word| word == *name))
    })
}

/// How a picture is encoded, from "light" (0) to "best" (3).
pub(crate) fn video_encoder(codec: &str, grade: usize) -> Vec<&'static str> {
    let pick = |all: [&'static str; 4]| all[grade];
    match (codec, hevc_encoder()) {
        ("h265", Some("libx265")) => vec!["-c:v", "libx265", "-preset", "fast", "-crf", pick(["29", "24", "20", "16"])],
        ("h265", Some(_)) => vec!["-c:v", "hevc_videotoolbox", "-q:v", pick(["50", "65", "75", "85"])],
        ("av1", _) => vec!["-c:v", "libsvtav1", "-preset", "8", "-crf", pick(["42", "34", "27", "20"])],
        ("vp9", _) => vec!["-c:v", "libvpx-vp9", "-b:v", "0", "-crf", pick(["40", "33", "26", "19"]), "-row-mt", "1", "-tile-columns", "2", "-deadline", "good", "-cpu-used", "5"],
        ("prores", _) => vec!["-c:v", "prores_ks", "-profile:v", pick(["0", "1", "2", "3"]), "-vendor", "apl0"],
        _ => vec!["-c:v", "libx264", "-preset", "fast", "-crf", pick(["27", "20", "17", "13"])],
    }
}

#[derive(Serialize)]
struct ExportOptions { hevc: bool }

#[tauri::command]
async fn export_options() -> Result<ExportOptions, String> {
    tauri::async_runtime::spawn_blocking(|| ExportOptions { hevc: hevc_encoder().is_some() }).await.map_err(|e| e.to_string())
}

// FFmpeg writes a new file as "<name>.part" and it takes its real name only once complete, so a
// crash, a cancel or a full disk never leaves a half-written file that looks finished.
fn muxer_for(output: &Path) -> &'static str {
    match output.extension().and_then(|ext| ext.to_str()).map(str::to_ascii_lowercase).as_deref() {
        Some("gif") => "gif", Some("mp3") => "mp3", Some("mkv" | "mka") => "matroska", Some("webm") => "webm", Some("mov") => "mov", Some("aac") => "adts",
        Some("m4a") => "ipod", Some("flac") => "flac", Some("wav") => "wav", Some("ogg") => "ogg", Some("opus") => "opus",
        Some("ts") => "mpegts", _ => "mp4",
    }
}

// Where Devil Cut and the converter put a result: the export folder the person chose, or next to
// the source when none is set. The name still comes from the source file.
pub(crate) fn export_base(source: &Path, folder: &str) -> Result<PathBuf, String> {
    let folder = folder.trim();
    if folder.is_empty() { return Ok(source.to_path_buf()); }
    let dir = PathBuf::from(folder);
    if !dir.is_absolute() || !dir.is_dir() { return Err("The export folder was not found. Choose it again or save next to the source file.".into()); }
    Ok(dir.join(source.file_name().unwrap_or_default()))
}

// "<name>.deviload.part": plainly unfinished, and never the ".part" yt-dlp keeps a recording in.
pub(crate) fn writing_path(output: &Path) -> PathBuf {
    let mut part = output.as_os_str().to_owned();
    part.push(".deviload.part");
    PathBuf::from(part)
}

// Points FFmpeg at the unfinished name, with the container the real name asks for.
pub(crate) fn write_to(cmd: &mut Command, output: &Path) -> PathBuf {
    let part = writing_path(output);
    let _ = fs::remove_file(&part);
    cmd.args(["-f", muxer_for(output)]).arg(&part);
    part
}

pub(crate) fn finish_part(part: &Path, output: &Path) -> Result<(), String> {
    let renamed = fs::rename(part, output);
    if renamed.is_err() { let _ = fs::remove_file(part); }
    renamed.map_err(|e| format!("Could not save the file: {e}"))
}

struct Source { path: PathBuf, duration: f64, has_audio: bool, width: u32, height: u32 }

fn probe_source(path: &Path) -> Result<Source, String> {
    let probe = binary("ffprobe")?;
    let output = command(&probe).args(["-v", "error", "-show_entries", "stream=codec_type,width,height:stream_side_data=rotation:format=duration", "-of", "json"])
        .arg(path).output().map_err(|e| e.to_string())?;
    if !output.status.success() { return Err("FFprobe could not read the video duration".into()); }
    let info: serde_json::Value = serde_json::from_slice(&output.stdout).map_err(|e| e.to_string())?;
    let streams = info["streams"].as_array().cloned().unwrap_or_default();
    let video = streams.iter().find(|stream| stream["codec_type"] == "video").ok_or("The file has no video track")?;
    let duration: f64 = info["format"]["duration"].as_str().and_then(|value| value.parse().ok())
        .ok_or("Could not determine the video duration")?;
    let (mut width, mut height) = (video["width"].as_u64().unwrap_or(1280) as u32, video["height"].as_u64().unwrap_or(720) as u32);
    // A phone writes an upright video lying on its side; FFmpeg turns the frames by itself.
    let turned = video["side_data_list"].as_array().into_iter().flatten().filter_map(|side| side["rotation"].as_f64()).any(|angle| (angle.abs() as u32) % 180 == 90);
    if turned { std::mem::swap(&mut width, &mut height); }
    Ok(Source {
        path: path.to_path_buf(), duration,
        has_audio: streams.iter().any(|stream| stream["codec_type"] == "audio"),
        width, height,
    })
}

fn even(value: f64) -> u32 { ((value / 2.0).round() as u32).max(1) * 2 }

fn canvas_size(canvas: &str, quality: u32, first: &Source) -> Result<(u32, u32), String> {
    // 0 keeps the first clip's own size: its short side, up to 4K.
    let quality = if quality == 0 { even(first.width.min(first.height).clamp(240, 2160) as f64) } else { quality };
    let short = quality as f64;
    Ok(match canvas {
        "16:9" => (even(short * 16.0 / 9.0), quality),
        "9:16" => (quality, even(short * 16.0 / 9.0)),
        "1:1" => (quality, quality),
        "4:5" => (quality, even(short * 5.0 / 4.0)),
        "source" => {
            let (width, height) = (first.width.max(2) as f64, first.height.max(2) as f64);
            let scale = (short / width.min(height)).min(1.0);
            (even(width * scale), even(height * scale))
        }
        _ => return Err("Unknown canvas format".into()),
    })
}

fn tempo(speed: f64) -> String {
    if speed > 2.0 { format!("atempo=2,atempo={}", speed / 2.0) } else { format!("atempo={speed}") }
}

// `pieces` are the files of `project.audio`, in the same order.
fn render_project(sources: &[Source], project: &ProjectExport, music: Option<&Source>, pieces: &[Source], output: &Path, progress: &dyn Fn(f64)) -> Result<(), String> {
    render_project_tracked(sources, project, music, pieces, None, output, progress, &|_| {})
}

/// Frames that somebody else has drawn, one after another as they come: RGBA of this size. FFmpeg only packs them.
struct Drawn { input: Stdio, width: u32, height: u32,
    /// Asked when FFmpeg is ready: a drawing that broke off would look like a short video.
    whole: Box<dyn FnOnce() -> Result<(), String>> }

// The same, telling `started` the process id so another command can stop it.
#[allow(clippy::too_many_arguments)]
fn render_project_tracked(sources: &[Source], project: &ProjectExport, music: Option<&Source>, pieces: &[Source], drawn: Option<Drawn>, output: &Path, progress: &dyn Fn(f64), started: &dyn Fn(u32)) -> Result<(), String> {
    if sources.is_empty() || sources.len() > 60 || sources.len() != project.clips.len() {
        return Err("A project needs from 1 to 60 clips".into());
    }
    if project.audio.len() > MAX_AUDIO_PIECES || pieces.len() != project.audio.len() {
        return Err("The project holds too many separate sounds".into());
    }
    let format = project.format.as_str();
    let codecs: &[&str] = match format {
        "mp4" => &["h264", "h265", "av1"], "mov" => &["h264", "h265", "prores"], "mkv" => &["h264", "h265", "av1", "vp9"], "webm" => &["vp9", "av1"],
        "gif" | "mp3" | "m4a" | "wav" | "flac" => &[],
        _ => return Err("Unknown export format".into()),
    };
    let grade = ["light", "normal", "high", "best"].iter().position(|one| *one == project.grade).ok_or("Unknown export quality")?;
    if ![0, 360, 480, 720, 1080, 1440, 2160].contains(&project.quality) { return Err("Unknown export resolution".into()); }
    if ![24, 25, 30, 50, 60].contains(&project.fps) { return Err("Unknown frame rate".into()); }
    if !codecs.is_empty() && !codecs.contains(&project.codec.as_str()) { return Err("Unknown video codec".into()); }
    if !codecs.is_empty() && project.codec == "h265" && hevc_encoder().is_none() {
        return Err("This FFmpeg cannot encode H.265. Choose H.264.".into());
    }
    if !["fill", "fit", "blur"].contains(&project.fit.as_str()) { return Err("Unknown fit mode".into()); }
    let (width, height) = canvas_size(&project.canvas, project.quality, &sources[0])?;
    let with_video = !codecs.is_empty() || format == "gif";
    let with_audio = project.format != "gif";
    let by_graph = with_video && drawn.is_none();
    let lengths: Vec<f64> = project.clips.iter().map(|clip| (clip.end - clip.start) / clip.look.speed).collect();
    let overlaps = transition_overlaps(project, &lengths);
    let mut total = 0.0;
    let mut graph = String::new();
    let mut joined = String::new();
    let mut captions = Vec::new();
    let mut cmd = ffmpeg_command()?;
    let mut input = 0;
    for (index, (clip, source)) in project.clips.iter().zip(sources).enumerate() {
        clip.look.validate()?;
        let look = &clip.look;
        if !clip.start.is_finite() || !clip.end.is_finite() || clip.start < 0.0 ||
            clip.end - clip.start < 0.1 || clip.end > if clip.still() { 3600.0 } else { source.duration + 0.05 } {
            return Err("A clip is outside its source video".into());
        }
        let length = (clip.end - clip.start) / look.speed;
        total += length;
        if total > 7200.0 { return Err("The project is longer than two hours".into()); }
        let heard = with_audio && source.has_audio && look.volume > 0.0 && !clip.still();
        // A file is opened only for what is taken from it.
        let place = input;
        if by_graph || heard {
            cmd.args(["-ss", &clip.start.to_string(), "-t", &(clip.end - clip.start).to_string(), "-i"]).arg(&source.path);
            input += 1;
        }
        let fade = (length / 4.0).min(0.5);
        if by_graph {
            if clip.still() || DRAWN_TRANSITIONS.contains(&look.transition.as_str()) { return Err("Only the player can draw this project".into()); }
            let mut chain = vec!["setpts=PTS-STARTPTS".to_owned()];
            match look.rotate { 90 => chain.push("transpose=1".into()), 180 => chain.push("hflip,vflip".into()),
                270 => chain.push("transpose=2".into()), _ => {} }
            if look.flip { chain.push("hflip".into()); }
            if look.brightness != 0.0 || look.contrast != 1.0 || look.saturation != 1.0 {
                chain.push(format!("eq=brightness={}:contrast={}:saturation={}", look.brightness, look.contrast, look.saturation));
            }
            if look.warmth != 0.0 { chain.push(format!("colorchannelmixer=rr={:.4}:bb={:.4}", 1.0 + 0.2 * look.warmth, 1.0 - 0.2 * look.warmth)); }
            if look.speed != 1.0 { chain.push(format!("setpts=PTS/{}", look.speed)); }
            let base = chain.join(",");
            let fitted = match project.fit.as_str() {
                "fill" => format!("[{place}:v]{base},scale={width}:{height}:force_original_aspect_ratio=increase,crop={width}:{height}"),
                "blur" => format!("[{place}:v]{base},split=2[bg{index}][fg{index}];[bg{index}]scale={width}:{height}:force_original_aspect_ratio=increase,crop={width}:{height},boxblur=24:2[bb{index}];[fg{index}]scale={width}:{height}:force_original_aspect_ratio=decrease[fs{index}];[bb{index}][fs{index}]overlay=(W-w)/2:(H-h)/2"),
                _ => format!("[{place}:v]{base},scale={width}:{height}:force_original_aspect_ratio=decrease,pad={width}:{height}:(ow-iw)/2:(oh-ih)/2:color=black"),
            };
            let mut finish = vec!["setsar=1".to_owned(), format!("fps={}", project.fps), "format=yuv420p".into()];
            if look.fade_in { finish.push(format!("fade=t=in:st=0:d={fade:.3}")); }
            if look.fade_out { finish.push(format!("fade=t=out:st={:.3}:d={fade:.3}", length - fade)); }
            let text = look.caption.trim();
            if !text.is_empty() {
                let mut temp = tempfile::NamedTempFile::new().map_err(|e| e.to_string())?;
                temp.write_all(text.as_bytes()).map_err(|e| e.to_string())?;
                temp.as_file().sync_all().map_err(|e| e.to_string())?;
                let font = caption_font().ok_or("No font for captions was found")?;
                let y = match look.caption_position.as_str() { "top" => "h/14", "center" => "(h-text_h)/2", _ => "h-text_h-h/14" };
                let style = if look.caption_style == "box" { "box=1:boxcolor=black@0.6:boxborderw=18" } else { "borderw=3:bordercolor=black@0.85" };
                finish.push(format!("drawtext=fontfile={}:textfile={}:fontcolor=white:fontsize={}:{style}:line_spacing=6:x=(w-text_w)/2:y={y}",
                    filter_path(&font), filter_path(temp.path()), ((width.min(height) as f64 / 13.0 * look.caption_size) as u32).max(12)));
                captions.push(temp);
            }
            // One time base for every piece, so concat and xfade can be chained freely.
            finish.push("settb=AVTB".into());
            graph.push_str(&format!("{fitted},{}[v{index}];", finish.join(",")));
            joined.push_str(&format!("[v{index}]"));
        }
        if with_audio {
            if heard {
                let mut chain = vec!["asetpts=PTS-STARTPTS".to_owned()];
                if look.clean { chain.push(CLEAN_VOICE.into()); }
                if look.speed != 1.0 { chain.push(tempo(look.speed)); }
                if look.volume != 1.0 { chain.push(format!("volume={}", look.volume)); }
                if look.fade_in { chain.push(format!("afade=t=in:st=0:d={fade:.3}")); }
                if look.fade_out { chain.push(format!("afade=t=out:st={:.3}:d={fade:.3}", length - fade)); }
                chain.push("aresample=48000".into());
                chain.push("aformat=sample_fmts=fltp:channel_layouts=stereo".into());
                graph.push_str(&format!("[{place}:a]{}[a{index}];", chain.join(",")));
            } else {
                graph.push_str(&format!("anullsrc=r=48000:cl=stereo,atrim=duration={length:.3}[a{index}];"));
            }
            joined.push_str(&format!("[a{index}]"));
        }
    }
    let count = sources.len();
    if overlaps.iter().all(|overlap| *overlap == 0.0) {
        let (v, a) = (u8::from(by_graph), u8::from(with_audio));
        let video_out = if by_graph { "[vcat]" } else { "" };
        let audio_out = if with_audio { "[acat]" } else { "" };
        if by_graph || with_audio { graph.push_str(&format!("{joined}concat=n={count}:v={v}:a={a}{video_out}{audio_out}")); }
    } else {
        // Clips with a transition start before the previous one ends, so the result is shorter.
        let mut chains = vec![];
        if by_graph { chains.push(join_with_transitions(project, &lengths, &overlaps, 'v', "vcat")); }
        if with_audio { chains.push(join_with_transitions(project, &lengths, &overlaps, 'a', "acat")); }
        graph.push_str(&chains.join(";"));
    }
    let total = total - overlaps.iter().sum::<f64>();
    let mut audio_label = "[acat]".to_owned();
    let mut layers = vec![];
    let mut clips_label = "[acat]";
    for (index, (piece, source)) in project.audio.iter().zip(pieces).enumerate() {
        if !source.has_audio { return Err("The selected file has no audio track".into()); }
        if ![0.5, 0.75, 1.0, 1.25, 1.5, 2.0, 3.0].contains(&piece.speed) { return Err("Unknown playback speed".into()); }
        if !piece.volume.is_finite() || !(0.0..=2.0).contains(&piece.volume) { return Err("Volume must be between 0 and 200%".into()); }
        if !piece.start.is_finite() || !piece.end.is_finite() || !piece.at.is_finite() || piece.start < 0.0 || piece.at < 0.0 ||
            piece.end - piece.start < 0.1 || piece.end > source.duration + 0.05 {
            return Err("A sound is outside its source file".into());
        }
        // A sound that starts after the video ends is not heard in the preview either.
        if !with_audio || piece.at >= total || piece.volume == 0.0 { continue; }
        let length = (piece.end - piece.start) / piece.speed;
        let fade = (length / 4.0).min(0.5);
        cmd.args(["-ss", &piece.start.to_string(), "-t", &(piece.end - piece.start).to_string(), "-i"]).arg(&source.path);
        let mut chain = vec!["asetpts=PTS-STARTPTS".to_owned()];
        if piece.speed != 1.0 { chain.push(tempo(piece.speed)); }
        if piece.volume != 1.0 { chain.push(format!("volume={}", piece.volume)); }
        if piece.fade_in { chain.push(format!("afade=t=in:st=0:d={fade:.3}")); }
        if piece.fade_out { chain.push(format!("afade=t=out:st={:.3}:d={fade:.3}", length - fade)); }
        chain.push("aresample=48000".into());
        chain.push("aformat=sample_fmts=fltp:channel_layouts=stereo".into());
        chain.push(format!("adelay={}:all=1", (piece.at * 1000.0).round() as u64));
        graph.push_str(&format!(";[{input}:a]{}[s{index}]", chain.join(",")));
        layers.push(format!("[s{index}]"));
        input += 1;
    }
    if let (true, Some(track), Some(settings)) = (with_audio, music, project.music.as_ref()) {
        if !track.has_audio { return Err("The selected file has no audio track".into()); }
        if !settings.start.is_finite() || settings.start < 0.0 { return Err("A sound is outside its source file".into()); }
        if !settings.volume.is_finite() || !(0.0..=2.0).contains(&settings.volume) { return Err("Volume must be between 0 and 200%".into()); }
        cmd.args(["-stream_loop", "-1", "-i"]).arg(&track.path);
        let name = if settings.under { "full" } else { "music" };
        graph.push_str(&format!(";[{input}:a]atrim=start={:.3}:duration={total:.3},asetpts=PTS-STARTPTS,volume={},afade=t=out:st={:.3}:d=1.5,aresample=48000,aformat=sample_fmts=fltp:channel_layouts=stereo[{name}]",
            settings.start, settings.volume, (total - 1.5).max(0.0)));
        input += 1;
        if settings.under {
            // The clips' own sound presses the music down while something is said in them.
            graph.push_str(";[acat]asplit[said][key];[full][key]sidechaincompress=threshold=0.015:ratio=6:attack=60:release=700:knee=4[music]");
            clips_label = "[said]";
        }
        layers.push("[music]".into());
    }
    let mut whole = None;
    if let Some(drawn) = drawn {
        cmd.args(["-f", "rawvideo", "-pix_fmt", "rgba", "-s", &format!("{}x{}", drawn.width, drawn.height), "-r", &project.fps.to_string(), "-i", "pipe:0"]).stdin(drawn.input);
        if !graph.is_empty() { graph.push(';'); }
        graph.push_str(&format!("[{input}:v]scale=out_color_matrix=bt709:out_range=tv,format={},setsar=1[vcat]", if project.codec == "prores" { "yuv422p10le" } else { "yuv420p" }));
        whole = Some(drawn.whole);
    }
    if !layers.is_empty() {
        // The joined clips come first, so the mix ends with the video.
        graph.push_str(&format!(";{clips_label}{}amix=inputs={}:duration=first:dropout_transition=0:normalize=0[amix]", layers.concat(), layers.len() + 1));
        audio_label = "[amix]".into();
    }
    match project.format.as_str() {
        "gif" => {
            // A GIF has no other way to be lighter than fewer pictures of a smaller size.
            let (rate, wide) = [(8, 360), (12, 480), (15, 640), (20, 800)][grade];
            graph.push_str(&format!(";[vcat]fps={rate},scale='min({wide},iw)':-2:flags=lanczos,split[g0][g1];[g0]palettegen[gp];[g1][gp]paletteuse[gif]"));
            cmd.args(["-filter_complex", &graph, "-map", "[gif]", "-loop", "0"]);
        }
        "mp3" | "m4a" | "wav" | "flac" => {
            cmd.args(["-filter_complex", &graph, "-map", &audio_label]);
            match format {
                "mp3" => cmd.args(["-c:a", "libmp3lame"]).args([["-b:a", "128k"], ["-q:a", "2"], ["-b:a", "256k"], ["-b:a", "320k"]][grade]),
                "m4a" => cmd.args(["-c:a", "aac", "-b:a", ["128k", "192k", "256k", "320k"][grade], "-movflags", "+faststart"]),
                "wav" => cmd.args(["-c:a", "pcm_s16le"]),
                _ => cmd.args(["-c:a", "flac"]),
            };
        }
        _ => {
            // How much is left out, from "light" to "best"; H.265 and AV1 make files about half the size.
            let pick = |all: [&'static str; 4]| all[grade];
            let mut video = video_encoder(&project.codec, grade);
            // hvc1 lets Apple devices play it.
            if project.codec == "h265" && format != "mkv" { video.extend(["-tag:v", "hvc1"]); }
            video.extend(["-pix_fmt", if project.codec == "prores" { "yuv422p10le" } else { "yuv420p" }]);
            let sound = pick(["128k", "192k", "256k", "320k"]);
            match (format, project.codec.as_str()) {
                ("webm", _) => video.extend(["-c:a", "libopus", "-b:a", pick(["96k", "128k", "160k", "256k"])]),
                (_, "prores") => video.extend(["-c:a", "pcm_s16le"]),
                _ => video.extend(["-c:a", "aac", "-b:a", sound]),
            }
            if format == "mp4" || format == "mov" { video.extend(["-movflags", "+faststart"]); }
            cmd.args(["-filter_complex", &graph, "-map", "[vcat]", "-map", &audio_label]).args(video);
        }
    }
    if whole.is_some() && !codecs.is_empty() { cmd.args(["-colorspace", "bt709", "-color_primaries", "bt709", "-color_trc", "bt709", "-color_range", "tv"]); }
    let part = write_to(&mut cmd, output);
    let drawn = whole.is_some();
    let mut result = run_ffmpeg_tracked(cmd, total, drawn, progress, started);
    // When both have failed, the one that broke off first tells more.
    if let Some(Err(why)) = whole.map(|whole| whole()) { result = Err(why); }
    drop(captions);
    if let Err(detail) = result {
        let _ = fs::remove_file(&part);
        return Err(format!("FFmpeg did not create the file: {detail}"));
    }
    finish_part(&part, output)
}

// The low hum goes, then the even noise; the speech is made evenly loud, but what is nearly silence stays so.
const CLEAN_VOICE: &str = "highpass=f=80,afftdn=nr=24:nf=-32:tn=1,dynaudnorm=f=300:g=15:p=0.85:m=5:t=0.02";

// A transition takes half a second unless another length was chosen, or less when a neighbouring clip is short.
fn transition_overlaps(project: &ProjectExport, lengths: &[f64]) -> Vec<f64> {
    project.clips.iter().enumerate().map(|(index, clip)| {
        if index == 0 || clip.look.transition == "none" { return 0.0; }
        clip.look.joint.min(lengths[index - 1] / 2.0).min(lengths[index] / 2.0)
    }).collect()
}

fn join_with_transitions(project: &ProjectExport, lengths: &[f64], overlaps: &[f64], kind: char, output: &str) -> String {
    let count = lengths.len();
    let mut steps = vec![];
    let mut current = format!("[{kind}0]");
    let mut elapsed = lengths[0];
    for index in 1..count {
        let label = if index + 1 == count { format!("[{output}]") } else { format!("[{kind}j{index}]") };
        let overlap = overlaps[index];
        let step = match (kind, overlap > 0.0) {
            ('v', true) => format!("{current}[v{index}]xfade=transition={}:duration={overlap:.3}:offset={:.3}{label}",
                project.clips[index].look.transition, elapsed - overlap),
            ('v', false) => format!("{current}[v{index}]concat=n=2:v=1:a=0,settb=AVTB{label}"),
            (_, true) => format!("{current}[a{index}]acrossfade=d={overlap:.3}:c1=tri:c2=tri{label}"),
            (_, false) => format!("{current}[a{index}]concat=n=2:v=0:a=1{label}"),
        };
        steps.push(step);
        elapsed += lengths[index] - overlap;
        current = label;
    }
    if count == 1 { steps.push(format!("[{kind}0]{}[{output}]", if kind == 'v' { "null" } else { "anull" })); }
    steps.join(";")
}

fn project_output(first: &Path, format: &str) -> Result<PathBuf, String> {
    let (suffix, extension) = match format { "gif" => ("GIF", "gif"), "mp3" => ("Audio", "mp3"), _ => ("Video", "mp4") };
    new_output_path(first, suffix, extension)
}

#[tauri::command]
async fn editor_render(project: ProjectExport, engine: tauri::State<'_, Engine>, app: tauri::AppHandle) -> Result<String, String> {
    let engine = engine.inner().clone();
    tauri::async_runtime::spawn_blocking(move || {
        let mut probed: HashMap<u64, Source> = HashMap::new();
        let mut sources = Vec::new();
        for clip in &project.clips {
            if !probed.contains_key(&clip.job_id) {
                let source = probe_source(&completed_video(&engine, clip.job_id)?)?;
                probed.insert(clip.job_id, source);
            }
            let source = &probed[&clip.job_id];
            sources.push(Source { path: source.path.clone(), duration: source.duration, has_audio: source.has_audio, width: source.width, height: source.height });
        }
        let music = match &project.music {
            Some(track) => {
                let path = completed_media(&engine, track.job_id)?;
                Some(Source { has_audio: media_has_audio(&path)?, path, duration: 0.0, width: 0, height: 0 })
            }
            None => None,
        };
        let mut pieces = Vec::new();
        for piece in project.audio.iter().take(MAX_AUDIO_PIECES + 1) {
            if !probed.contains_key(&piece.job_id) {
                let source = probe_source(&completed_video(&engine, piece.job_id)?)?;
                probed.insert(piece.job_id, source);
            }
            let source = &probed[&piece.job_id];
            pieces.push(Source { path: source.path.clone(), duration: source.duration, has_audio: source.has_audio, width: source.width, height: source.height });
        }
        let first = sources.first().ok_or("A project needs from 1 to 60 clips")?.path.clone();
        let output = project_output(&export_base(&first, &project.folder)?, &project.format)?;
        let progress = |share: f64| { let _ = app.emit("devilcut-progress", share); };
        render_project(&sources, &project, music.as_ref(), &pieces, &output, &progress)?;
        Ok(output.to_string_lossy().into_owned())
    }).await.map_err(|e| e.to_string())?
}

// Small frames at exact times for a zoomed-in timeline.
#[tauri::command]
async fn editor_thumbnails(id: u64, times: Vec<f64>, engine: tauri::State<'_, Engine>) -> Result<Vec<String>, String> {
    if times.len() > 48 { return Err("Too many frames requested".into()); }
    let engine = engine.inner().clone();
    tauri::async_runtime::spawn_blocking(move || {
        let file = completed_video(&engine, id)?;
        let ffmpeg = binary("ffmpeg")?;
        let mut frames = Vec::with_capacity(times.len());
        for second in times {
            if !second.is_finite() || second < 0.0 { frames.push(String::new()); continue; }
            let output = command(&ffmpeg).args(["-hide_banner", "-loglevel", "error", "-ss", &second.to_string(), "-i"])
                .arg(&file).args(["-frames:v", "1", "-vf", "scale=160:-2", "-q:v", "6", "-f", "image2pipe", "-vcodec", "mjpeg", "-"])
                .output().map_err(|e| e.to_string())?;
            frames.push(if output.status.success() && !output.stdout.is_empty() && output.stdout.len() < 500_000 {
                "data:image/jpeg;base64,".to_owned() + &base64::engine::general_purpose::STANDARD.encode(output.stdout)
            } else { String::new() });
        }
        Ok(frames)
    }).await.map_err(|e| e.to_string())?
}

#[tauri::command]
async fn editor_frame(id: u64, second: f64, engine: tauri::State<'_, Engine>) -> Result<String, String> {
    let engine = engine.inner().clone();
    tauri::async_runtime::spawn_blocking(move || {
        let file = completed_video(&engine, id)?;
        let duration = video_duration(&file)?;
        if !second.is_finite() || second < 0.0 || second > duration {
            return Err("The frame is outside the video".into());
        }
        let ffmpeg = binary("ffmpeg")?;
        let output = command(&ffmpeg)
            .args(["-hide_banner", "-loglevel", "error", "-ss", &second.to_string(), "-i"])
            .arg(file).args(["-frames:v", "1", "-vf", "scale=640:-2", "-f", "image2pipe", "-vcodec", "mjpeg", "-"])
            .output().map_err(|e| e.to_string())?;
        if !output.status.success() || output.stdout.is_empty() || output.stdout.len() > 2_000_000 {
            return Err("Could not show the video frame".into());
        }
        Ok("data:image/jpeg;base64,".to_owned() + &base64::engine::general_purpose::STANDARD.encode(output.stdout))
    }).await.map_err(|e| e.to_string())?
}

fn save_frame(file: &Path, second: f64) -> Result<PathBuf, String> {
    let duration = video_duration(file)?;
    if !second.is_finite() || second < 0.0 || second > duration { return Err("The frame is outside the video".into()); }
    let output = new_output_path(file, "Frame", "png")?;
    let ffmpeg = binary("ffmpeg")?;
    let result = command(&ffmpeg).args(["-hide_banner", "-loglevel", "error", "-nostdin", "-n",
        "-ss", &second.to_string(), "-i"]).arg(file).args(["-frames:v", "1"])
        .arg(&output).output().map_err(|e| e.to_string())?;
    if !result.status.success() {
        let _ = fs::remove_file(&output);
        return Err("FFmpeg could not save the frame".into());
    }
    Ok(output)
}

#[tauri::command]
async fn editor_save_frame(id: u64, second: f64, engine: tauri::State<'_, Engine>) -> Result<String, String> {
    let engine = engine.inner().clone();
    tauri::async_runtime::spawn_blocking(move || {
        let file = completed_video(&engine, id)?;
        save_frame(&file, second).map(|path| path.to_string_lossy().into())
    }).await.map_err(|e| e.to_string())?
}
fn media_has_audio(file: &Path) -> Result<bool, String> {
    let probe = binary("ffprobe")?;
    let result = command(&probe).args(["-v", "error", "-select_streams", "a:0",
        "-show_entries", "stream=index", "-of", "csv=p=0"]).arg(file)
        .output().map_err(|e| e.to_string())?;
    Ok(result.status.success() && !result.stdout.is_empty())
}

#[cfg(windows)]
fn shell_file_name(file: &Path) -> Vec<u16> {
    use std::os::windows::ffi::OsStrExt;
    // Filesystem APIs accept forward slashes, but SHParseDisplayName does not.
    // Normalize only separators; retain the exact Unicode final-file name.
    file.as_os_str().encode_wide().map(|c| if c == b'/' as u16 { b'\\' as u16 } else { c }).chain(Some(0)).collect()
}

#[cfg(windows)]
fn reveal_file_windows(file: &Path) -> Result<(), String> {
    use std::{ffi::c_void, ptr};
    #[link(name = "ole32")]
    extern "system" {
        fn CoInitializeEx(reserved: *mut c_void, mode: u32) -> i32;
        fn CoUninitialize();
        fn CoTaskMemFree(pointer: *mut c_void);
    }
    #[link(name = "shell32")]
    extern "system" {
        fn SHParseDisplayName(name: *const u16, context: *mut c_void, pidl: *mut *mut c_void, attributes: u32, result: *mut u32) -> i32;
        fn SHOpenFolderAndSelectItems(pidl: *const c_void, count: u32, items: *const *const c_void, flags: u32) -> i32;
    }
    let name = shell_file_name(file);
    unsafe {
        let initialized = CoInitializeEx(ptr::null_mut(), 2);
        if initialized < 0 { return Err(format!("Could not prepare File Explorer: {:#010X}", initialized as u32)); }
        let mut pidl = ptr::null_mut();
        let parsed = SHParseDisplayName(name.as_ptr(), ptr::null_mut(), &mut pidl, 0, ptr::null_mut());
        let result = if parsed < 0 {
            Err(format!("Could not find the file in File Explorer: {:#010X}", parsed as u32))
        } else {
            let opened = SHOpenFolderAndSelectItems(pidl, 0, ptr::null(), 0);
            if opened < 0 { Err(format!("Could not select the file in File Explorer: {:#010X}", opened as u32)) }
            else { Ok(()) }
        };
        if !pidl.is_null() { CoTaskMemFree(pidl); }
        CoUninitialize();
        result
    }
}

#[tauri::command]
async fn reveal_download(id: u64, engine: tauri::State<'_, Engine>) -> Result<(), String> {
    let file = {
        let d = engine.data.lock().unwrap();
        let job = d.jobs.iter().find(|j| j.id == id).ok_or("Task not found")?;
        if job.status != "done" || job.file.is_empty() { return Err("The finished file was not found".into()); }
        PathBuf::from(&job.file)
    };
    reveal(file).await
}

// Exports from Devil Cut are not queue tasks, so they are revealed by path.
#[tauri::command]
async fn reveal_file(path: String) -> Result<(), String> {
    reveal(PathBuf::from(path)).await
}

async fn reveal(file: PathBuf) -> Result<(), String> {
    if !file.is_file() { return Err("The file is no longer at the saved path".into()); }
    #[cfg(windows)]
    return tauri::async_runtime::spawn_blocking(move || reveal_file_windows(&file))
        .await.map_err(|e| e.to_string())?;
    #[cfg(target_os = "macos")]
    let result = Command::new("open").arg("-R").arg(&file).spawn();
    #[cfg(all(unix, not(target_os = "macos")))]
    let result = Command::new("xdg-open").arg(file.parent().unwrap_or(Path::new("."))).spawn();
    #[cfg(not(windows))]
    return result.map(|_| ()).map_err(|e| format!("Could not open the folder: {e}"));
}

// Explorer falls back to another folder when the path has forward slashes or a trailing separator.
fn plain_folder(text: &str) -> PathBuf {
    let text = text.trim();
    #[cfg(windows)] {
        let text = text.replace('/', "\\");
        let trimmed = text.trim_end_matches('\\');
        // A drive root keeps its separator.
        return PathBuf::from(if trimmed.is_empty() || trimmed.ends_with(':') { &text[..] } else { trimmed });
    }
    #[cfg(not(windows))]
    PathBuf::from(text)
}

// Opens the folder chosen in the download settings; without one, the default or the last used folder.
#[tauri::command]
fn open_downloads(folder: Option<String>, engine: tauri::State<Engine>) -> Result<(), String> {
    let folder = match folder.map(|text| plain_folder(&text)).filter(|path| path.is_absolute()) {
        Some(path) => path,
        None => {
            let d = engine.data.lock().unwrap();
            plain_folder(if d.default_folder.is_empty() { &d.options.folder } else { &d.default_folder })
        }
    };
    if !folder.is_dir() { return Err("The downloads folder does not exist yet".into()); }
    #[cfg(windows)]
    let result = Command::new("explorer.exe").arg(&folder).spawn();
    #[cfg(target_os = "macos")]
    let result = Command::new("open").arg(&folder).spawn();
    #[cfg(all(unix, not(target_os = "macos")))]
    let result = Command::new("xdg-open").arg(&folder).spawn();
    result.map(|_| ()).map_err(|e| format!("Could not open the folder: {e}"))
}

#[tauri::command]
fn clear_finished(engine: tauri::State<Engine>) -> Result<(), String> { clear_finished_in(&engine) }
fn clear_finished_in(engine: &Engine) -> Result<(), String> {
    change_records(engine, |jobs| {
        // Cancelled tasks go too: nothing more will happen to them.
        for job in jobs.iter_mut().filter(|j| ["done", "skipped", "cancelled"].contains(&j.status.as_str())) { job.hidden_in_queue = true; }
        Ok(())
    })
}

const REMOVABLE: [&str; 5] = ["done", "skipped", "error", "cancelled", "interrupted"];

// Applies a change to the task records, drops those hidden everywhere and saves.
fn change_records(engine: &Engine, change: impl FnOnce(&mut Vec<Job>) -> Result<(), String>) -> Result<(), String> {
    let mut d = engine.data.lock().unwrap();
    let old = d.clone();
    change(&mut d.jobs)?;
    // Completed records remain addressable by saved projects even when hidden in both views.
    d.jobs.retain(|j| !(j.hidden_in_queue && j.status != "done" && j.status != "skipped"));
    if let Err(e) = save(&engine.dir, &d) { *d = old; return Err(e); }
    Ok(())
}

// The files a finished task saved that are still on the disk: its file and every item of a playlist.
fn task_files(job: &Job) -> Vec<PathBuf> {
    let mut files: Vec<PathBuf> = job.downloads.iter().map(|[_, file]| file.as_str()).chain([job.file.as_str()])
        .filter(|file| !file.is_empty()).map(PathBuf::from).collect();
    files.sort();
    files.dedup();
    files.retain(|file| file.is_file());
    files
}

// Deleting from Deviload moves the files to the Recycle Bin (the Trash on macOS and Linux),
// so they can still be restored from there.
fn trash_task_files(engine: &Engine, id: u64) -> Result<(), String> {
    let files = {
        let d = engine.data.lock().unwrap();
        let job = d.jobs.iter().find(|j| j.id == id && j.status == "done").ok_or("Only a finished download has a file to delete")?;
        task_files(job)
    };
    if files.is_empty() { return Ok(()); }
    trash::delete_all(&files).map_err(|e| format!("Could not move the file to the trash: {e}"))
}

// A finished download leaves the queue but stays in the library, unless its file is deleted too.
#[tauri::command]
fn remove_job(id: u64, delete_file: Option<bool>, engine: tauri::State<Engine>) -> Result<(), String> { remove_job_in(id, delete_file, &engine) }
fn remove_job_in(id: u64, delete_file: Option<bool>, engine: &Engine) -> Result<(), String> {
    let delete_file = delete_file.unwrap_or(false);
    if delete_file { trash_task_files(engine, id)?; }
    change_records(engine, |jobs| {
        let job = jobs.iter_mut().find(|j| j.id == id).ok_or("Task not found")?;
        if !REMOVABLE.contains(&job.status.as_str()) { return Err("Stop the task before removing it".into()); }
        job.hidden_in_queue = true;
        if delete_file {
            job.hidden_in_library = true;
            for media in jobs.iter_mut().filter(|j| j.library_parent == Some(id)) { media.hidden_in_library = true; }
        }
        Ok(())
    })
}

#[tauri::command]
fn remove_from_library(id: u64, delete_file: Option<bool>, engine: tauri::State<Engine>) -> Result<(), String> { forget_in(id, delete_file, &engine) }
fn forget_in(id: u64, delete_file: Option<bool>, engine: &Engine) -> Result<(), String> {
    let delete_file = delete_file.unwrap_or(false);
    if delete_file {
        let file = engine.data.lock().unwrap().jobs.iter().find(|j| j.id == id && j.status == "done").map(|j| j.file.clone()).ok_or("Task not found")?;
        if Path::new(&file).is_file() { trash::delete(&file).map_err(|e| format!("Could not move the file to the trash: {e}"))?; }
    }
    change_records(engine, |jobs| {
        let job = jobs.iter_mut().find(|j| j.id == id && j.status == "done").ok_or("Task not found")?;
        job.hidden_in_library = true;
        if delete_file { job.hidden_in_queue = true; }
        Ok(())
    })
}

#[tauri::command]
fn clear_library(engine: tauri::State<Engine>) -> Result<(), String> {
    change_records(&engine, |jobs| {
        for job in jobs.iter_mut().filter(|j| j.status == "done") { job.hidden_in_library = true; }
        Ok(())
    })
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct SearchHit {
    title: String,
    channel: String,
    duration: Option<u64>,
    thumbnail: String,
    url: String,
}

fn search_term(query: &str, source: &str, end: usize) -> String {
    if source == "music" {
        let mut address = url::Url::parse("https://music.youtube.com/search").unwrap();
        address.query_pairs_mut().append_pair("q", query);
        address.set_fragment(Some("songs"));
        address.to_string()
    } else { format!("ytsearch{end}:{query}") }
}

#[tauri::command]
async fn search_media(query: String, source: String, offset: Option<usize>, engine: tauri::State<'_, Engine>) -> Result<SearchPage, String> {
    let query = query.trim().to_owned();
    if query.is_empty() || query.chars().count() > 120 {
        return Err("Enter a query of 1 to 120 characters".into());
    }
    let source = match source.as_str() {
        "youtube" | "music" => source,
        _ => return Err("Unknown search source".into()),
    };
    let offset = offset.unwrap_or(0);
    let end = offset.checked_add(21).ok_or("Invalid search offset")?;
    let options = engine.data.lock().unwrap().options.clone();
    let dir = engine.dir.clone();
    tauri::async_runtime::spawn_blocking(move || {
        let exe = binary("yt-dlp")?;
        let term = search_term(&query, &source, end);
        let mut command = ytdlp_command(&exe);
        apply_auth(&mut command, options, "https://www.youtube.com/", &dir);
        let output = engine_update::json_output(command
            .args(["--ignore-config", "--flat-playlist", "--dump-single-json",
                "--skip-download", "--no-warnings", "--no-colors", "--socket-timeout", "15", "--retries", "1",
                "--extractor-retries", "1", "--playlist-start", &(offset + 1).to_string(), "--playlist-end", &end.to_string(), "--"])
            .arg(term), Duration::from_secs(60))?;
        if !output.status.success() {
            let detail = String::from_utf8_lossy(&output.stderr);
            return Err(format!("Search failed: {}", detail.chars().take(280).collect::<String>()));
        }
        let data: serde_json::Value = serde_json::from_slice(&output.stdout)
            .map_err(|_| "yt-dlp returned an invalid search result".to_string())?;
        Ok(search_page(&data, offset))
    }).await.map_err(|e| e.to_string())?
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct SearchPage { hits: Vec<SearchHit>, next_offset: Option<usize> }

fn search_page(data: &serde_json::Value, offset: usize) -> SearchPage {
    let entries = data["entries"].as_array().map(Vec::as_slice).unwrap_or_default();
    let mut hits = Vec::new();
    let mut seen = HashSet::new();
    for item in entries.iter().take(20) {
        let id = item["id"].as_str().unwrap_or("");
        let valid_id = id.len() == 11 && id.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'-' || b == b'_');
        if !valid_id || !seen.insert(id) { continue; }
        hits.push(SearchHit {
            title: item["title"].as_str().unwrap_or("").to_owned(),
            channel: item["channel"].as_str().or_else(|| item["uploader"].as_str()).unwrap_or("").to_owned(),
            duration: item["duration"].as_u64(),
            thumbnail: format!("https://i.ytimg.com/vi/{id}/mqdefault.jpg"),
            url: format!("https://www.youtube.com/watch?v={id}"),
        });
    }
    SearchPage { hits, next_offset: if entries.len() > 20 { offset.checked_add(20) } else { None } }
}
#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct InspectInfo {
    title: String, channel: String, duration: Option<f64>, thumbnail: String,
    item_count: Option<u64>, chapter_count: usize, is_list: bool, live: bool,
    formats: Vec<download_details::FormatChoice>,
    subtitle_languages: Vec<download_details::SubtitleLanguage>,
    selected_format_ids: Vec<String>, source_size: Option<download_details::SourceSize>,
}

#[tauri::command]
async fn inspect_media(address: String, options: Option<Options>, engine: tauri::State<'_, Engine>) -> Result<InspectInfo, String> {
    let urls = model::parse_urls(&address)?;
    if urls.len() != 1 { return Err("Check one link at a time".into()); }
    let dir = engine.dir.clone();
    let auth = options.unwrap_or_else(|| engine.data.lock().unwrap().options.clone());
    auth.validate()?;
    tauri::async_runtime::spawn_blocking(move || inspect_now(&urls, auth, &dir)).await.map_err(|e| e.to_string())?
}
fn inspect_now(urls: &[String], auth: Options, dir: &Path) -> Result<InspectInfo, String> {
    let exe = binary("yt-dlp")?;
    let mut cmd = ytdlp_command(&exe);
    cmd.args(["--ignore-config", "--flat-playlist", "--dump-single-json", "--skip-download",
        "--playlist-items", "1", "--ignore-no-formats-error", "--no-warnings", "--no-colors", "--socket-timeout", "12", "--retries", "0", "--extractor-retries", "0"]);
    cmd.args(["-f", &auth.format_selector()]);
    if auth.format_id.is_empty() && !auth.audio_only() && !auth.format_sort().is_empty() { cmd.args(["-S",auth.format_sort()]); }
    apply_auth(&mut cmd, auth, &urls[0], dir);
    let output = cmd.arg("--").arg(&urls[0]).output().map_err(|e| e.to_string())?;
    if !output.status.success() {
        let detail = String::from_utf8_lossy(&output.stderr);
        return Err(format!("Could not check the link: {}", detail.chars().take(280).collect::<String>()));
    }
    let info: serde_json::Value = serde_json::from_slice(&output.stdout)
        .map_err(|_| "yt-dlp returned invalid metadata".to_string())?;
    Ok(inspected(&info, &urls[0]))
}
fn inspected(info: &serde_json::Value, url: &str) -> InspectInfo {
    let thumbnail = info["id"].as_str().filter(|id| id.len() == 11 &&
        id.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'-' || b == b'_'))
        .map(|id| format!("https://i.ytimg.com/vi/{id}/mqdefault.jpg")).unwrap_or_default();
    let formats = download_details::formats(info);
    let selected_format_ids = download_details::selected_ids(info);
    let source_size = download_details::source_size(info,url,&formats,&selected_format_ids);
    InspectInfo {
        title: info["title"].as_str().unwrap_or("").chars().take(500).collect(),
        channel: info["channel"].as_str().or_else(|| info["uploader"].as_str()).unwrap_or("").chars().take(200).collect(),
        duration: info["duration"].as_f64(), thumbnail,
        item_count: info["playlist_count"].as_u64().or_else(|| info["n_entries"].as_u64()),
        chapter_count: info["chapters"].as_array().map_or(0, Vec::len),
        is_list: info["_type"].as_str() == Some("playlist"), live: info["is_live"] == true, formats,
        subtitle_languages: download_details::subtitles(info), selected_format_ids, source_size,
    }
}
#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct PlaylistEntry { index: u64, title: String, duration: Option<f64> }

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct PlaylistInfo { title: String, total: Option<u64>, entries: Vec<PlaylistEntry> }

#[tauri::command]
async fn playlist_entries(address: String, options: Option<Options>, engine: tauri::State<'_, Engine>) -> Result<PlaylistInfo, String> {
    let urls = model::parse_urls(&address)?;
    if urls.len() != 1 { return Err("Give a single playlist link".into()); }
    let dir = engine.dir.clone();
    let auth = options.unwrap_or_else(|| engine.data.lock().unwrap().options.clone());
    tauri::async_runtime::spawn_blocking(move || playlist_now(&urls, auth, &dir)).await.map_err(|e| e.to_string())?
}
fn playlist_now(urls: &[String], auth: Options, dir: &Path) -> Result<PlaylistInfo, String> {
    let exe = binary("yt-dlp")?;
    let mut cmd = ytdlp_command(&exe);
    cmd.args(["--ignore-config", "--flat-playlist", "--dump-single-json", "--skip-download",
            "--playlist-end", "100", "--no-warnings", "--no-colors"]);
    apply_auth(&mut cmd, auth, &urls[0], dir);
    let output = cmd.arg("--").arg(&urls[0]).output().map_err(|e| e.to_string())?;
    if !output.status.success() {
        let detail = String::from_utf8_lossy(&output.stderr);
        return Err(format!("Could not open the playlist: {}", detail.chars().take(280).collect::<String>()));
    }
    let data: serde_json::Value = serde_json::from_slice(&output.stdout)
        .map_err(|_| "yt-dlp returned an invalid playlist".to_string())?;
    let list = data["entries"].as_array().ok_or("The link does not contain a playlist")?;
    let entries = list.iter().enumerate().filter_map(|(position, item)| {
        if item.is_null() { return None; }
        Some(PlaylistEntry {
            index: item["playlist_index"].as_u64().unwrap_or(position as u64 + 1),
            title: item["title"].as_str().unwrap_or("").to_owned(),
            duration: item["duration"].as_f64(),
        })
    }).collect();
    Ok(PlaylistInfo {
        title: data["title"].as_str().unwrap_or("").to_owned(),
        total: data["playlist_count"].as_u64().or_else(|| data["n_entries"].as_u64()),
        entries,
    })
}
#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct DuplicateGroup { bytes: u64, files: Vec<String>, ids: Vec<u64> }

fn same_content(left: &Path, right: &Path) -> Result<bool, String> {
    let left_len = fs::metadata(left).map_err(|e| e.to_string())?.len();
    if left_len != fs::metadata(right).map_err(|e| e.to_string())?.len() { return Ok(false); }
    let mut a = BufReader::new(fs::File::open(left).map_err(|e| e.to_string())?);
    let mut b = BufReader::new(fs::File::open(right).map_err(|e| e.to_string())?);
    let mut aa = [0u8; 65536];
    let mut bb = [0u8; 65536];
    let mut remaining = left_len;
    while remaining > 0 {
        let count = remaining.min(aa.len() as u64) as usize;
        a.read_exact(&mut aa[..count]).map_err(|e| e.to_string())?;
        b.read_exact(&mut bb[..count]).map_err(|e| e.to_string())?;
        if aa[..count] != bb[..count] { return Ok(false); }
        remaining -= count as u64;
    }
    Ok(true)
}

#[tauri::command]
async fn find_duplicates(engine: tauri::State<'_, Engine>) -> Result<Vec<DuplicateGroup>, String> {
    let jobs = engine.data.lock().unwrap().jobs.clone();
    tauri::async_runtime::spawn_blocking(move || duplicates_of(&jobs)).await.map_err(|e| e.to_string())?
}
fn duplicates_of(jobs: &[Job]) -> Result<Vec<DuplicateGroup>, String> {
        let mut by_size: HashMap<u64, Vec<(u64, PathBuf)>> = HashMap::new();
        for job in jobs.iter().filter(|job| job.status == "done" && !job.file.is_empty()) {
            let path = PathBuf::from(&job.file);
            if let Ok(metadata) = fs::metadata(&path) {
                if metadata.is_file() { by_size.entry(metadata.len()).or_default().push((job.id, path)); }
            }
        }
        let mut found = Vec::new();
        for (bytes, items) in by_size {
            if items.len() < 2 { continue; }
            let mut used = HashSet::new();
            for (index, (id, path)) in items.iter().enumerate() {
                if used.contains(&index) { continue; }
                let mut ids = vec![*id];
                let mut files = vec![path.to_string_lossy().into_owned()];
                for (other_index, (other_id, other_path)) in items.iter().enumerate().skip(index + 1) {
                    if used.contains(&other_index) || path == other_path { continue; }
                    if same_content(path, other_path)? {
                        used.insert(other_index);
                        ids.push(*other_id);
                        files.push(other_path.to_string_lossy().into_owned());
                    }
                }
                if ids.len() > 1 { found.push(DuplicateGroup { bytes, files, ids }); }
            }
        }
        found.sort_by(|a,b| b.bytes.cmp(&a.bytes));
        Ok(found)
}

// App updates come from the GitHub releases feed, signed with the updater key.
#[derive(Default)]
struct PendingUpdate(Mutex<Option<tauri_plugin_updater::Update>>);

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct AppUpdate { version: String, notes: String, installable: bool }

// Copies that can replace themselves: the Windows installer (it leaves an uninstaller
// next to the app), the macOS app and the AppImage. The portable zip and the .deb
// package are updated by hand.
fn self_updating() -> bool {
    if cfg!(windows) {
        return std::env::current_exe().ok().and_then(|exe| exe.parent().map(|dir| dir.join("uninstall.exe").is_file())).unwrap_or(false);
    }
    cfg!(target_os = "macos") || std::env::var_os("APPIMAGE").is_some()
}

#[tauri::command]
async fn check_app_update(app: tauri::AppHandle, pending: tauri::State<'_, PendingUpdate>) -> Result<Option<AppUpdate>, String> {
    use tauri_plugin_updater::UpdaterExt;
    let own = app.updater_builder().build().map_err(|e| e.to_string())?.check().await;
    let (update, installable) = match own {
        Ok(update) => (update, self_updating()),
        // A feed without an entry for this system still tells the version: read it from the
        // Windows entry and send the user to the releases page.
        Err(_) if !cfg!(windows) => {
            let update = app.updater_builder().target("windows-x86_64").build().map_err(|e| e.to_string())?.check().await
                .map_err(|e| format!("Could not check for updates: {e}"))?;
            (update, false)
        }
        Err(e) => return Err(format!("Could not check for updates: {e}")),
    };
    let info = update.as_ref().map(|update| AppUpdate { version: update.version.clone(),
        notes: update.body.clone().unwrap_or_default().chars().take(600).collect(), installable });
    *pending.0.lock().unwrap() = update.filter(|_| installable);
    Ok(info)
}

#[tauri::command]
async fn install_app_update(app: tauri::AppHandle, pending: tauri::State<'_, PendingUpdate>, engine: tauri::State<'_, Engine>) -> Result<(), String> {
    if !self_updating() { return Err("This copy is updated by hand. Download the new version from the releases page.".into()); }
    let update = pending.0.lock().unwrap().take().ok_or("Check for updates first")?;
    let mut received = 0u64;
    let bytes = update.download(|chunk, total| {
        received += chunk as u64;
        if let Some(total) = total.filter(|total| *total > 0) { let _ = app.emit("app-update-progress", received as f64 / total as f64); }
    }, || {}).await.map_err(|e| format!("Could not download the update: {e}"))?;
    // Running downloads become "interrupted" and can be resumed after the restart.
    engine.stop();
    // On Windows this starts the installer and closes Deviload; the macOS app and the AppImage are replaced in place.
    update.install(bytes).map_err(|e| format!("Could not install the update: {e}. Restart Deviload and try again."))?;
    app.restart();
}

#[derive(Default)]
struct CloseToTray(AtomicBool);

#[tauri::command]
fn set_close_to_tray(enabled: bool, state: tauri::State<'_, CloseToTray>) {
    state.0.store(enabled, Ordering::Relaxed);
}

// Opens one of Deviload's own pages in the default browser; the address never comes from the UI.
fn open_in_browser(url: &str) -> std::io::Result<()> {
    #[cfg(windows)]
    let result = Command::new("explorer.exe").arg(url).spawn();
    #[cfg(target_os = "macos")]
    let result = Command::new("open").arg(url).spawn();
    #[cfg(all(unix, not(target_os = "macos")))]
    let result = Command::new("xdg-open").arg(url).spawn();
    result.map(|_| ())
}

#[tauri::command]
fn open_site_browser(site: String) -> Result<(), String> {
    let site = SITES.iter().find(|entry| entry.key == site).ok_or("Unknown site")?;
    open_in_browser(site.sign_in).map_err(|e| e.to_string())
}

#[tauri::command]
fn open_releases() -> Result<(), String> {
    open_in_browser("https://github.com/Pronexsteam/deviload/releases/latest").map_err(|e| format!("Could not open the releases page: {e}"))
}

#[tauri::command]
fn open_music_import_help(service: String) -> Result<(), String> {
    let url = match service.as_str() {
        "spotify" => "https://www.spotify.com/account/privacy/",
        "youtube" => "https://takeout.google.com/",
        _ => return Err("Unknown site".into()),
    };
    open_in_browser(url).map_err(|_| "Could not open the export page.".to_owned())
}
#[tauri::command]
fn open_support() -> Result<(), String> {
    open_in_browser("https://ko-fi.com/pronexsteam").map_err(|e| format!("Could not open the support page: {e}"))
}

struct TrayItems {
    open: tauri::menu::MenuItem<tauri::Wry>,
    mini: tauri::menu::MenuItem<tauri::Wry>,
    quit: tauri::menu::MenuItem<tauri::Wry>,
    previous: tauri::menu::MenuItem<tauri::Wry>,
    play: tauri::menu::MenuItem<tauri::Wry>,
    next: tauri::menu::MenuItem<tauri::Wry>,
}

#[tauri::command]
fn set_tray_labels(open: String, quit: String, mini: Option<String>, items: tauri::State<'_, TrayItems>) -> Result<(), String> {
    let clean = |value: &str| value.chars().filter(|c| !c.is_control()).take(60).collect::<String>();
    items.open.set_text(clean(&open)).map_err(|e| e.to_string())?;
    if let Some(mini) = mini { items.mini.set_text(clean(&mini)).map_err(|e| e.to_string())?; }
    items.quit.set_text(clean(&quit)).map_err(|e| e.to_string())
}

// A dot on the tray icon: amber while downloading, red after a failure.
fn draw_badge(pixels: &mut [u8], width: u32, height: u32, color: [u8; 3]) {
    let radius = width as f32 * 0.2;
    let ring = radius + width as f32 * 0.06;
    let (cx, cy) = (width as f32 - ring, height as f32 - ring);
    for y in 0..height {
        for x in 0..width {
            let distance = ((x as f32 + 0.5 - cx).powi(2) + (y as f32 + 0.5 - cy).powi(2)).sqrt();
            let at = ((y * width + x) * 4) as usize;
            let paint = if distance <= radius { color } else if distance <= ring { [16, 19, 23] } else { continue };
            pixels[at..at + 3].copy_from_slice(&paint);
            pixels[at + 3] = if cfg!(target_os = "macos") && distance > radius { 0 } else { 255 };
        }
    }
}

#[tauri::command]
fn set_tray_state(state: String, tooltip: String, app: tauri::AppHandle) -> Result<(), String> {
    let tray = app.tray_by_id("main").ok_or("The tray icon is missing")?;
    let color = match state.as_str() { "working" => Some([255, 176, 64]), "error" => Some([255, 75, 59]), _ => None };
    let icon = match color {
        Some(color) => {
            let base = tray_icon().map_err(|e| e.to_string())?;
            let (width, height) = (base.width(), base.height());
            let mut pixels = base.rgba().to_vec();
            draw_badge(&mut pixels, width, height, color);
            Some(tauri::image::Image::new_owned(pixels, width, height))
        }
        None => Some(tray_icon().map_err(|e| e.to_string())?),
    };
    tray.set_icon_with_as_template(icon, cfg!(target_os = "macos")).map_err(|e| e.to_string())?;
    tray.set_tooltip(Some(tooltip.chars().filter(|c| !c.is_control()).take(120).collect::<String>())).map_err(|e| e.to_string())
}

#[tauri::command]
fn open_network_settings() -> Result<(), String> {
    #[cfg(windows)]
    return Command::new("explorer.exe").arg("ms-settings:network-status").spawn()
        .map(|_| ()).map_err(|e| format!("Could not open the network settings: {e}"));
    #[cfg(not(windows))]
    Err("Network settings can only be opened from here on Windows".into())
}

#[tauri::command]
async fn window_action(window: tauri::WebviewWindow, action: String) -> Result<(), String> {
    let result = match action.as_str() {
        "minimize" => window.minimize(),
        "toggle_maximize" => {
            if window.is_maximized().map_err(|e| e.to_string())? { window.unmaximize() }
            else { window.maximize() }
        }
        "start_dragging" => window.start_dragging(),
        "toggle_fullscreen" => {
            let full = window.is_fullscreen().map_err(|e| e.to_string())?;
            window.set_fullscreen(!full)
        }
        "enter_fullscreen" => window.set_fullscreen(true),
        "exit_fullscreen" => window.set_fullscreen(false),
        "close" => window.close(),
        _ => return Err("Unknown window action".into()),
    };
    result.map_err(|e| e.to_string())
}

// AppImages ship a matching GIO stack. Host GIO plugins may require newer GLib
// symbols, so do not load the host's extension directories into that stack.
#[cfg(target_os = "linux")]
fn configure_appimage() {
    let Some(root) = std::env::var_os("APPDIR").map(PathBuf::from).filter(|p| p.is_absolute()) else { return };
    // Match the tested AppImage renderer; allow an explicit host override.
    if std::env::var_os("WEBKIT_DISABLE_DMABUF_RENDERER").is_none() {
        std::env::set_var("WEBKIT_DISABLE_DMABUF_RENDERER", "1");
    }
    let modules = [root.join("usr/lib/gio/modules"), root.join("usr/lib/x86_64-linux-gnu/gio/modules")]
        .into_iter().find(|p| p.is_dir()).unwrap_or_else(|| root.join("usr/lib/deviload-gio-modules"));
    std::env::set_var("GIO_MODULE_DIR", modules);
    std::env::remove_var("GIO_EXTRA_MODULES");
    std::env::set_var("GIO_USE_VFS", "local");
    std::env::set_var("GSETTINGS_BACKEND", "memory");
    if let Some(cache) = dirs::cache_dir() {
        std::env::set_var("GST_REGISTRY", cache.join("deviload/gstreamer-registry.bin"));
    }
}

fn tray_icon() -> tauri::Result<tauri::image::Image<'static>> {
    tauri::image::Image::from_bytes(include_bytes!("../icons/tray.png"))
}

#[cfg(target_os = "linux")]
fn fit_linux_main_window(window: &tauri::WebviewWindow) {
    use window_geometry::{fit_initial_window, LogicalSize, WorkArea};
    let Some(monitor) = window.current_monitor().ok().flatten()
        .or_else(|| window.primary_monitor().ok().flatten()) else { return; };
    let scale = monitor.scale_factor();
    let area = monitor.work_area();
    let frame = window.outer_size().ok().zip(window.inner_size().ok())
        .filter(|_| scale.is_finite() && scale > 0.0)
        .map(|(outer, inner)| LogicalSize {
            width: outer.width.saturating_sub(inner.width) as f64 / scale,
            height: (outer.height.saturating_sub(inner.height) as f64 / scale).max(40.0),
        }).unwrap_or(LogicalSize { width: 0.0, height: 40.0 });
    let Some(fit) = fit_initial_window(WorkArea {
        x: area.position.x, y: area.position.y, width: area.size.width,
        height: area.size.height, scale_factor: scale,
    }, LogicalSize { width: 1120.0, height: 780.0 },
        LogicalSize { width: 760.0, height: 620.0 }, frame) else { return; };
    // Wayland compositors can decline positioning. Sizing is best effort and
    // must never prevent startup; lower the old minimum before fitting.
    let _ = window.set_min_size(Some(tauri::LogicalSize::new(fit.minimum_size.width, fit.minimum_size.height)));
    let _ = window.set_size(tauri::LogicalSize::new(fit.size.width, fit.size.height));
    let _ = window.set_position(tauri::PhysicalPosition::new(fit.position.0, fit.position.1));
}

fn restore_main(app: &tauri::AppHandle) {
    #[cfg(target_os = "macos")]
    if let Err(error) = app.show() { eprintln!("Could not show Deviload: {error}"); }
    if let Some(window) = app.get_webview_window("main") {
        let _ = window.show();
        let _ = window.unminimize();
        let _ = window.set_focus();
    }
}

fn isolated_test_dir(debug: bool, value: Option<std::ffi::OsString>) -> Option<PathBuf> {
    if !debug {return None;}
    value.map(PathBuf::from).filter(|path|path.is_absolute())
}

pub fn run() {
    #[cfg(target_os = "linux")]
    {
        linux_compat::configure_renderer();
        configure_appimage();
    }
    let mut builder = tauri::Builder::default()
        .register_uri_scheme_protocol("music-art", |context, request| music_local::artwork(context.app_handle(),request));
    // A second launch only brings the running window forward; two copies would share one queue.
    // A copy with its own test data shares nothing, so it may run beside the installed app.
    if isolated_test_dir(cfg!(debug_assertions),std::env::var_os("DEVILOAD_TEST_DATA_DIR")).is_none() {
        builder = builder.plugin(tauri_plugin_single_instance::init(|app, _args, _cwd| {
            restore_main(app);
        }));
    }
    builder
        .plugin(tauri_plugin_autostart::Builder::new().arg("--minimized").build())
        .plugin(tauri_plugin_dialog::init())
        .plugin(tauri_plugin_notification::init())
        .plugin(tauri_plugin_clipboard_manager::init())
        .plugin(tauri_plugin_updater::Builder::new().build())
        .manage(CloseToTray::default())
        .manage(music_controls::MusicControls::default())
        .manage(convert::Converter::default())
        .manage(quick_cut::QuickCut::default())
        .manage(power::AfterDownloads::default())
        .manage(PendingUpdate::default())
        .setup(|app| {
            // Quietly remove what earlier versions left behind, once the app has settled.
            let product = app.package_info().name.clone();
            std::thread::spawn(move || {
                std::thread::sleep(std::time::Duration::from_secs(30));
                leftovers::sweep_update_installers(&std::env::temp_dir(), &product, std::time::SystemTime::now());
                music_engine::sweep_old_engines();
            });
            #[cfg(target_os = "linux")]
            if let Some(window) = app.get_webview_window("main") { fit_linux_main_window(&window); }
            #[cfg(windows)]
            if let Some(window) = app.get_webview_window("main") {
                window.set_decorations(false)?;
                window.set_icon(tauri::image::Image::from_bytes(include_bytes!("../icons/window.png"))?)?;
                music_controls::taskbar::install(&window);
            }
            // Started with Windows: stay in the tray until the user opens the window.
            if !std::env::args().any(|arg| arg == "--minimized") {
                if let Some(window) = app.get_webview_window("main") { window.show()?; }
            }
            let open = tauri::menu::MenuItem::with_id(app, "tray-open", "Open Deviload", true, None::<&str>)?;
            let quit = tauri::menu::MenuItem::with_id(app, "tray-quit", "Quit Deviload", true, None::<&str>)?;
            // With the window closed to the tray, the mini player opens from here without bringing the window back.
            let mini = tauri::menu::MenuItem::with_id(app, "music-mini", "Mini player", true, None::<&str>)?;
            let previous = tauri::menu::MenuItem::with_id(app, "music-previous", "Previous track", false, None::<&str>)?;
            let play = tauri::menu::MenuItem::with_id(app, "music-play", "Play", false, None::<&str>)?;
            let next = tauri::menu::MenuItem::with_id(app, "music-next", "Next track", false, None::<&str>)?;
            let separator = tauri::menu::PredefinedMenuItem::separator(app)?;
            let menu = tauri::menu::Menu::with_items(app, &[&open, &mini, &previous, &play, &next, &separator, &quit])?;
            app.manage(TrayItems { open: open.clone(), mini: mini.clone(), quit: quit.clone(), previous, play, next });
            tauri::tray::TrayIconBuilder::with_id("main")
                .icon(tray_icon()?)
                .icon_as_template(cfg!(target_os = "macos"))
                .tooltip("Deviload")
                .menu(&menu)
                .show_menu_on_left_click(!cfg!(windows))
                .on_menu_event(|app, event| match event.id().as_ref() {
                    "tray-open" => {
                        restore_main(app);
                    }
                    "tray-quit" => app.exit(0),
                    "music-previous" => music_controls::dispatch(app, "previous"),
                    "music-play" => music_controls::dispatch(app, "play"),
                    "music-next" => music_controls::dispatch(app, "next"),
                    "music-mini" => { let _ = app.emit_to("main", "music-control", "mini"); }
                    _ => {}
                })
                .on_tray_icon_event(|tray, event| {
                    match event {
                        tauri::tray::TrayIconEvent::Click { button: tauri::tray::MouseButton::Left, button_state: tauri::tray::MouseButtonState::Up, .. }
                        | tauri::tray::TrayIconEvent::DoubleClick { button: tauri::tray::MouseButton::Left, .. } => restore_main(tray.app_handle()),
                        _ => {}
                    }
                })
                .build(app)?;
            // Debug builds can use disposable state for native UI checks.
            let dir = isolated_test_dir(cfg!(debug_assertions),std::env::var_os("DEVILOAD_TEST_DATA_DIR"))
                .unwrap_or(app.path().app_data_dir()?);
            fs::create_dir_all(&dir)?;
            *PROXY.lock().unwrap() = stored_proxy(&dir);
            if let Ok(profile) = youtube_profile(app.handle()) {
                let marker = profile.with_extension("delete");
                if marker.exists() && fs::remove_dir_all(&profile).map_or_else(|_| !profile.exists(), |_| true) {
                    let _ = fs::remove_file(marker);
                }
            }
            music::set_account_session(session_file(&dir));
            music_control_api::restore(app.handle(), &dir);
            let engine = open_engine(dir)?;
            app.manage(engine.clone());
            let saver = engine.clone();
            thread::spawn(move || saver.save_cut_recordings());
            app.manage(share::ShareState::default());
            watch::start(app.handle().clone());
            let handle = app.handle().clone();
            thread::spawn(move || run_queue(&engine, |busy| power::observe(&handle, busy)));
            Ok(())
        })
        .on_window_event(|window, event| {
            if matches!(event, tauri::WindowEvent::Destroyed) {
                if window.label() == "music-mini" { let _ = window.emit_to("main", "music-mini-closed", ());restore_main(window.app_handle()); }
                if window.label() == "main" { for label in ["music-mini", "lyrics-overlay"] { if let Some(child) = window.app_handle().get_webview_window(label) { let _ = child.close(); } } }
            }
            if window.label() == "main" {
                if let tauri::WindowEvent::CloseRequested { api, .. } = event {
                    if window.state::<CloseToTray>().0.load(Ordering::Relaxed) {
                        api.prevent_close();
                        let _ = window.hide();
                    }
                }
            }
        })
        .invoke_handler(tauri::generate_handler![lyric_card::save_lyric_card, lyric_card::copy_lyric_card, lyric_card::save_lyric_story, lyrics_overlay::lyrics_overlay_open, lyrics_overlay::lyrics_overlay_close, lyrics_overlay::lyrics_line_update, lyrics_overlay::lyrics_overlay_action, window_tone::window_background, other_audio::other_audio_watch, music_engine::music_loudness, cinema_embed::cinema_embed, cinema_embed::cinema_open_youtube, cinema::cinema_search, cinema::cinema_cancel_search, cinema::cinema_entries, cinema::cinema_stream, cinema::cinema_prepare, cinema::cinema_cancel, gallery_info, gallery_install, gallery_inspect, quick_cut::quick_cut_plan, quick_cut::quick_cut_export, quick_cut::quick_cut_stop, settings_backup::settings_backup_data, settings_backup::inspect_settings_backup, settings_backup::restore_settings_backup, settings_backup::export_settings_backup, set_close_to_tray, set_tray_labels, open_network_settings, update_ytdlp, open_site_browser, open_releases, open_support, window_action, apply_download_auth, snapshot, diagnostics, common_folders, open_youtube, youtube_sign_out, ytdlp_info, ui_store, save_ui_store, export_download_profiles, save_ui_project, set_proxy, find_legacy, import_legacy, check_app_update, install_app_update, job_command, read_link_list, autostart_status, set_autostart, set_tray_state, watch::watch_list, watch::watch_add, watch::watch_remove, watch::watch_check, watch::watch_sync, open_devil_cut, preflight_download, youtube_login_status, site_sign_in, site_sign_out, site_sessions, music::music_catalog, music::music_home_feed, music::music_suggestions, music_discovery::music_discovery, music::music_prepare, music_engine::music_cache, music_engine::music_clip_stream, custom_background::custom_background_choose, custom_background::custom_background_allow, custom_background::custom_background_clear, music_engine::music_engine_update, music_engine::music_diagnostics, music_engine::export_music_diagnostics, music_local::music_local_choose, music_local::music_local_scan, music_local::music_local_list, music_local::music_local_lyrics, music_local::equivalent::music_local_equivalent, music_local::exact::music_local_exact, music_offline::music_downloaded, music_offline::music_offline_source, music_lyrics::music_lyrics, music_segments::music_skip_segments, music_scrobble::scrobble_status, music_scrobble::scrobble_connect_listenbrainz, music_scrobble::scrobble_lastfm_begin, music_scrobble::scrobble_lastfm_finish, music_scrobble::scrobble_disconnect, music_scrobble::scrobble_open_help, music_scrobble::scrobble_now_playing, music_scrobble::scrobble_listen, music_word_lyrics::music_word_lyrics, music_translate::music_translate_lyrics, music_pinyin::music_pinyin, music_ai_artists::music_ai_artists, music_motion::music_motion, music_motion::sources::music_canvas_source, music::music_stream, music::music_recovery_allowed, music::music_cancel_stream, music_controls::set_music_controls, music_remote::music_remote_start, music_remote::music_remote_update, music_remote::music_remote_stop, music_sync::music_sync_start, music_sync::music_sync_stop, music_control_api::music_control_api_status, music_control_api::music_control_api_set, music_account_import::music_import_youtube_account, music_account_import::music_youtube_liked, music_spotify_account::spotify_account_status, music_spotify_account::spotify_sign_in, music_spotify_account::spotify_sign_out, music_spotify_account::music_import_spotify_account, music_recognize::music_recognize, music_recognize::music_capture_output, music_recognize::music_recognize_file, music_cast::music_cast_devices, music_cast::music_cast_start, music_cast::music_cast_load, music_cast::music_cast_control, music_cast::music_cast_status, music_room::music_room_create, music_room::music_room_update, music_room::music_room_poll, music_room::music_room_stop, music_mini::music_mini_open, music_mini::music_mini_update, music_mini::music_mini_state, music_mini::music_mini_action, music_mini::music_mini_queue, music_presence::music_presence, music_lighting::music_lighting_start, music_lighting::music_lighting_set, music_lighting::music_lighting_stop, music_lighting::music_lighting_choose_openrgb, music_lighting::music_lighting_get_openrgb, music_profile::export_music_profile, music_profile::export_music_library, music_backup::music_backup_save, music_backup::music_backup_list, music_backup::music_backup_read, music_import::read_music_import, music_playlist_import::music_import_spotify_playlist, open_music_import_help, search_media, inspect_media, playlist_entries, enqueue, change_job, set_recording_limit, move_job, clear_finished, remove_job, remove_from_library, clear_library, reveal_download, reveal_file, open_downloads, set_default_folder, convert::open_converter, convert::convert_pending, convert::convert_probe, convert::convert_file, convert::convert_stop, power::set_after_downloads, power::cancel_power, set_media_server, check_media_server, measure_library, relink_media, window_ui::set_taskbar_progress, window_ui::set_ui_scale, music_beats::music_beat_grid, library_card::library_cover, library_card::library_details, library_files::library_missing, library_files::library_refetch, library_files::library_locate, library_files::move_downloads, editor_info, editor_frame, editor_thumbnails, editor_waveform, editor_render, export_options, editor_save_frame, media_source, audio_info, audio_save_tags, audio_normalize, find_duplicates, player_metadata, share::phone_start, share::phone_send, share::phone_status, share::phone_answer, share::phone_stop, share::phone_forget])
        .build(context()).expect("failed to start Deviload")
        .run(|app, event| {
            #[cfg(target_os = "macos")]
            if let tauri::RunEvent::Reopen { .. } = event { restore_main(app); }
            if let tauri::RunEvent::ExitRequested { .. } = event { music_room::stop(); music_lighting::stop(); app.state::<Engine>().stop(); }
        });
}

#[cfg(test)]
mod engine_tests {
    #[test]
    fn test_profile_isolation_cannot_disable_release_single_instance() {
        let absolute=std::env::temp_dir().join("deviload-cinema-review").into_os_string();
        assert!(super::isolated_test_dir(false,Some(absolute.clone())).is_none());
        assert!(super::isolated_test_dir(true,Some("relative-profile".into())).is_none());
        assert!(super::isolated_test_dir(true,Some(absolute)).is_some());
    }
    use super::*;
    #[test] fn galleries_deduplicate_by_selection_without_blocking_video_jobs() {
        let mut data=Snapshot::default();let url="https://example.com/album".to_string();
        let a=Options{download_engine:"gallery-dl".into(),gallery_items:vec![1,3],gallery_fingerprint:"b".repeat(64),..Options::default()};
        assert_eq!(queue_urls(&mut data,vec![url.clone()],&a,None,true),1);
        assert_eq!(queue_urls(&mut data,vec![url.clone()],&Options{gallery_items:vec![3,1],..a.clone()},None,true),0);
        assert_eq!(queue_urls(&mut data,vec![url.clone()],&Options{gallery_items:vec![2],..a},None,true),1);
        assert_eq!(queue_urls(&mut data,vec![url.clone()],&Options::default(),None,true),1);
        assert_eq!(queue_urls(&mut data,vec![url],&Options::default(),None,true),0);
    }

    #[test]
    fn applying_cookies_persists_without_queuing_a_download_and_invalid_files_keep_previous_settings() {
        let dir = tempfile::tempdir().unwrap();
        let engine = Engine { data: Arc::new(Mutex::new(Snapshot::default())), dir: dir.path().into(), shutdown: Arc::new(AtomicBool::new(false)) };
        let file = dir.path().join("session.txt");
        fs::write(&file, "# Netscape HTTP Cookie File\n.youtube.com\tTRUE\t/\tTRUE\t0\tSID\ttest\n").unwrap();
        assert_eq!(save_download_auth(&engine, "file", file.to_str().unwrap()).unwrap(), Some(1));
        let saved: Snapshot = serde_json::from_slice(&fs::read(dir.path().join("queue.json")).unwrap()).unwrap();
        assert_eq!(saved.options.cookies, file.to_str().unwrap());
        assert!(!saved.options.cookies_account);
        assert!(saved.jobs.is_empty());
        assert!(save_download_auth(&engine, "file", dir.path().join("missing").to_str().unwrap()).is_err());
        assert_eq!(engine.data.lock().unwrap().options.cookies, saved.options.cookies);
        save_download_auth(&engine, "firefox", "").unwrap();
        let saved: Snapshot = serde_json::from_slice(&fs::read(dir.path().join("queue.json")).unwrap()).unwrap();
        assert_eq!(saved.options.cookies_browser, "firefox");
        assert!(saved.options.cookies.is_empty());
    }

    #[test]
    fn search_pages_keep_the_lookahead_and_skip_non_video_entries() {
        let entries: Vec<_> = (0..21).map(|id| serde_json::json!({"id":format!("{id:011}"),"title":format!("Video {id}")})).collect();
        let page = search_page(&serde_json::json!({"entries": entries}), 20);
        assert_eq!(page.hits.len(), 20);
        assert_eq!(page.next_offset, Some(40));
        assert!(page.hits[19].url.ends_with("00000000019"));
        let last = search_page(&serde_json::json!({"entries":[{"id":"playlist"}, {"id":"00000000020"}, {"id":"00000000020"}]}), 40);
        assert_eq!(last.hits.len(), 1);
        assert_eq!(last.next_offset, None);
        assert!(search_page(&serde_json::json!({}), 0).hits.is_empty());
    }

    #[test]
    fn music_search_uses_the_paginated_songs_section() {
        let address = url::Url::parse(&search_term("Bach & cello #1", "music", 41)).unwrap();
        assert_eq!(address.fragment(), Some("songs"));
        assert_eq!(address.query_pairs().collect::<Vec<_>>(), [("q".into(), "Bach & cello #1".into())]);
        assert_eq!(search_term("Bach & cello #1", "youtube", 41), "ytsearch41:Bach & cello #1");
    }
    #[test]
    fn legacy_import_moves_history_settings_and_archive() {
        let legacy = tempfile::tempdir().unwrap();
        let data_dir = tempfile::tempdir().unwrap();
        let old = legacy.path();
        let video = old.join("Clip [abc].mkv");
        let song = old.join("Song.mp3");
        fs::write(&video, b"v").unwrap();
        fs::write(&song, b"a").unwrap();
        assert!(import_legacy_into(old, &mut Snapshot::default(), data_dir.path()).is_err());
        fs::write(old.join("YT-Downloader.ps1"), "").unwrap();
        // PowerShell 5.1 writes UTF-8 with a byte order mark.
        let history = serde_json::json!([
            {"title": "Song", "url": "https://www.youtube.com/watch?v=song", "path": song, "time": "01.09.2026 10:00", "thumb": ""},
            {"title": "Clip", "url": "", "path": video, "time": "31.08.2026 09:00", "thumb": ""},
            {"title": "Gone", "url": "https://example.com/x", "path": old.join("missing.mp4"), "time": "", "thumb": ""},
        ]);
        fs::write(old.join("history.json"), format!("\u{feff}{history}")).unwrap();
        fs::write(old.join("ui-settings.json"), format!("\u{feff}{}", serde_json::json!({
            "folder": old, "quality": 4, "cookies": 2, "playlist": false, "splitChapters": true, "sponsorblock": true,
            "subsOn": true, "parallel": 2, "rate": 3, "archive": true, "lang": "ru"}))).unwrap();
        fs::write(old.join("download-archive.txt"), "youtube song\nyoutube clip\nbroken\nyoutube song\n").unwrap();
        fs::write(data_dir.path().join("archive-mp3.txt"), "youtube clip\n").unwrap();
        let mut data = Snapshot::default();
        let result = import_legacy_into(old, &mut data, data_dir.path()).unwrap();
        assert_eq!(result, LegacyImport { files: 2, settings: true, archive: 1, language: "ru".into() });
        assert_eq!(data.options.folder, old.to_string_lossy());
        assert_eq!((data.options.quality.as_str(), data.options.rate_mbps, data.parallel), ("mp3", 5, 3));
        assert!(data.options.split_chapters && data.options.sponsorblock && data.options.subtitles);
        assert!(data.options.cookies.is_empty() && data.options.cookies_browser.is_empty());
        assert_eq!(data.jobs.len(), 2);
        assert_eq!((data.jobs[0].file.as_str(), data.jobs[0].url.as_str(), data.jobs[0].options.quality.as_str()), (video.to_str().unwrap(), "", "best"));
        assert_eq!((data.jobs[1].url.as_str(), data.jobs[1].options.quality.as_str(), data.jobs[1].status.as_str()), ("https://www.youtube.com/watch?v=song", "mp3", "done"));
        assert_eq!(fs::read_to_string(data_dir.path().join("archive-mp3.txt")).unwrap(), "youtube clip\nyoutube song\n");
        // A second import adds nothing new.
        assert_eq!(import_legacy_into(old, &mut data, data_dir.path()).unwrap().files, 0);
        assert_eq!(data.jobs.len(), 2);
    }
    #[test]
    fn queue_and_library_forget_files_independently() {
        let dir = tempfile::tempdir().unwrap();
        let job = |id: u64, status: &str| Job { id, url: String::new(), options: Options::default(), status: status.into(),
            percent: 0.0, speed: String::new(), file: format!("file{id}.mp4"), log: vec![], scheduled_at: None, auto_retry: false,
            retry_attempts: 0, archived: 0, healed: vec![], downloads: vec![], bytes: 0, duration: 0.0, channel: String::new(), live: false, live_since: 0, live_limit: 0, recording: String::new(), stop_requested: false, repeat_at: 0, pid: None, pids: vec![], hidden_in_queue: false, hidden_in_library: false, library_parent: None, completed_at: 0, eta: 0, stage: String::new() };
        let engine = Engine { dir: dir.path().into(), data: Arc::new(Mutex::new(Snapshot {
            jobs: vec![job(1, "done"), job(2, "done"), job(3, "error"), job(4, "running")], ..Snapshot::default() })),
            shutdown: Arc::new(AtomicBool::new(false)) };
        let ids = |engine: &Engine| engine.data.lock().unwrap().jobs.iter().map(|j| j.id).collect::<Vec<_>>();
        // Leaving the queue keeps a finished file in the library; a failed task just goes.
        change_records(&engine, |jobs| { for j in jobs.iter_mut().filter(|j| [1, 3].contains(&j.id)) { j.hidden_in_queue = true; } Ok(()) }).unwrap();
        assert_eq!(ids(&engine), [1, 2, 4]);
        assert!(engine.data.lock().unwrap().jobs[0].hidden_in_queue);
        // Hidden media remains addressable by saved projects.
        change_records(&engine, |jobs| { jobs[0].hidden_in_library = true; Ok(()) }).unwrap();
        assert_eq!(ids(&engine), [1, 2, 4]);
        // Hidden only in the library, it stays in the queue.
        change_records(&engine, |jobs| { jobs[1].hidden_in_library = true; Ok(()) }).unwrap();
        assert_eq!(ids(&engine), [1, 2, 4]);
        let saved: Snapshot = serde_json::from_slice(&fs::read(dir.path().join("queue.json")).unwrap()).unwrap();
        assert!(saved.jobs[0].hidden_in_library && saved.jobs[0].hidden_in_queue);
        assert!(saved.jobs[1].hidden_in_library && !saved.jobs[1].hidden_in_queue);
        // A running task refuses to be removed.
        let error = change_records(&engine, |jobs| {
            let running = jobs.iter_mut().find(|j| j.id == 4).unwrap();
            if !REMOVABLE.contains(&running.status.as_str()) { return Err("busy".into()); }
            Ok(())
        });
        assert!(error.is_err());
        assert_eq!(ids(&engine), [1, 2, 4]);
    }
    #[test]
    fn ids_survive_empty_queues_and_reload() {
        let dir = tempfile::tempdir().unwrap();
        let mut data = Snapshot::default();
        queue_urls(&mut data, vec!["https://example.com/first".into()], &Options::default(), None, false);
        let old_id = data.jobs[0].id;
        data.jobs.clear();
        save(dir.path(), &data).unwrap();
        let mut loaded: Snapshot = serde_json::from_slice(&fs::read(dir.path().join("queue.json")).unwrap()).unwrap();
        queue_urls(&mut loaded, vec!["https://example.com/second".into()], &Options::default(), None, false);
        assert!(loaded.jobs[0].id > old_id);
    }

    #[test]
    fn completion_stamp_survives_reload_and_playlist_index_without_retimestamping() {
        let dir = tempfile::tempdir().unwrap();
        let mut data = Snapshot::default();
        data.jobs.push(Job { id: 1, status: "done".into(), file: "/last.mp4".into(), completed_at: 2000,
            downloads: vec![["a".into(), "/first.mp4".into()], ["b".into(), "/last.mp4".into()]], ..Job::default() });
        data.jobs.push(Job { id: 2, status: "done".into(), completed_at: 1000, ..Job::default() });
        index_library(&mut data);
        save(dir.path(), &data).unwrap();
        let mut loaded: Snapshot = serde_json::from_slice(&fs::read(dir.path().join("queue.json")).unwrap()).unwrap();
        index_library(&mut loaded);
        assert_eq!(loaded.jobs.iter().map(|j| j.completed_at).collect::<Vec<_>>(), [2000, 1000, 2000]);
        let mut legacy = serde_json::to_value(&data.jobs[0]).unwrap();
        legacy.as_object_mut().unwrap().remove("completedAt");
        assert_eq!(serde_json::from_value::<Job>(legacy).unwrap().completed_at, 0);
        assert_eq!(next_recording(&data.jobs[0], 10, 3000).completed_at, 0);
    }

    #[cfg(windows)]
    #[test]
    fn explorer_accepts_portable_final_paths_without_changing_unicode_names() {
        assert_eq!(shell_file_name(Path::new("C:/Media/Final song.mp4")), shell_file_name(Path::new(r"C:\Media\Final song.mp4")));
        assert_eq!(shell_file_name(Path::new("//server/share/été.mp4")), shell_file_name(Path::new(r"\\server\share\été.mp4")));
        assert_eq!(*shell_file_name(Path::new("C:/Media/final.mp4")).last().unwrap(), 0);
    }

    #[test]
    fn playlist_index_preserves_original_id_and_individual_files() {
        let mut data = Snapshot::default();
        data.jobs.push(Job { id: 7, status: "done".into(), file: "/last.mp4".into(),
            downloads: vec![["a".into(), "/first.mp4".into()], ["b".into(), "/last.mp4".into()]], ..Job::default() });
        index_library(&mut data);
        assert_eq!(data.jobs.len(), 2);
        assert_eq!((data.jobs[0].id, data.jobs[0].file.as_str()), (7, "/last.mp4"));
        let child = &mut data.jobs[1];
        assert_eq!(child.file, "/first.mp4");
        assert!(child.hidden_in_queue && child.downloads.is_empty());
        assert_eq!(child.library_parent, Some(7));
        child.hidden_in_library = true;
        index_library(&mut data);
        assert_eq!(data.jobs.len(), 2);
        assert!(data.jobs[1].hidden_in_library);
    }

    #[test]
    fn partial_playlists_keep_successful_files_without_duplicate_cards() {
        let mut data = Snapshot::default();
        data.jobs.push(Job { id: 1, status: "running".into(), pid: Some(42), live: true, repeat_at: 20, file: "/saved.mp4".into(),
            downloads: vec![["a".into(), "/saved.mp4".into()]], ..Job::default() });
        index_library(&mut data);
        assert_eq!(data.jobs[0].status, "running");
        let media_id = data.jobs[1].id;
        assert_eq!(data.jobs[1].status, "done");
        assert!(data.jobs[1].pid.is_none() && !data.jobs[1].live && data.jobs[1].repeat_at == 0);
        data.jobs.push(Job { id: 3, status: "done".into(), file: "/saved.mp4".into(), ..Job::default() });
        index_library(&mut data);
        let visible: Vec<_> = data.jobs.iter().filter(|j| j.status == "done" && !j.hidden_in_library).collect();
        assert_eq!(visible.len(), 1);
        assert_eq!(visible[0].id, media_id);
    }

    #[test]
    fn auth_source_is_shared_by_inspection_and_downloads() {
        let dir = tempfile::tempdir().unwrap();
        let instagram = dir.path().join("instagram-cookies.txt");
        fs::write(&instagram, "# Netscape HTTP Cookie File").unwrap();
        let url = "https://www.instagram.com/reel/test/";
        let account = Options { cookies_account: true, ..Options::default() };
        let resolved = resolve_auth(account.clone(), url, dir.path());
        assert_eq!(Path::new(&resolved.cookies), instagram);
        assert!(resolve_auth(account.clone(), "https://example.com/v", dir.path()).cookies.is_empty());
        let mut cmd = Command::new("yt-dlp");
        apply_auth(&mut cmd, account, url, dir.path());
        let args: Vec<_> = cmd.get_args().map(|s| s.to_string_lossy().into_owned()).collect();
        assert_eq!(args, ["--cookies", instagram.to_str().unwrap()]);
        let manual = Options { cookies_browser: "firefox".into(), ..Options::default() };
        assert_eq!(resolve_auth(manual, url, dir.path()).cookies_browser, "firefox");
        // The old window asks which account to use; the player gives a site the sign-in the listener made for it, YouTube excepted.
        #[cfg(not(feature = "music-core"))]
        assert!(resolve_auth(Options::default(), url, dir.path()).cookies.is_empty());
        #[cfg(feature = "music-core")]
        {
            assert_eq!(Path::new(&resolve_auth(Options::default(), url, dir.path()).cookies), instagram);
            fs::write(session_file(dir.path()), "# Netscape HTTP Cookie File").unwrap();
            assert!(resolve_auth(Options::default(), "https://www.youtube.com/watch?v=test", dir.path()).cookies.is_empty());
        }
    }

    #[test]
    fn instagram_session_checks_domain_value_and_expiry() {
        let site = &SITES[1];
        assert!(!has_cookie_session(".instagram.com\tTRUE\t/\tTRUE\t0\tcsrftoken\ttest", site, 100));
        assert!(!has_cookie_session(".example.com\tTRUE\t/\tTRUE\t0\tsessionid\ttest", site, 100));
        assert!(!has_cookie_session(".instagram.com\tTRUE\t/\tTRUE\t99\tsessionid\ttest", site, 100));
        assert!(!has_cookie_session(".instagram.com\tTRUE\t/\tTRUE\t0\tsessionid\t", site, 100));
        assert!(has_cookie_session("#HttpOnly_.instagram.com\tTRUE\t/\tTRUE\t200\tsessionid\ttest", site, 100));
    }

    #[test]
    fn the_tray_badge_sits_in_the_corner() {
        let (width, height) = (32u32, 32u32);
        let mut pixels = vec![7u8; (width * height * 4) as usize];
        draw_badge(&mut pixels, width, height, [255, 176, 64]);
        let at = |x: u32, y: u32| &pixels[((y * width + x) * 4) as usize..((y * width + x) * 4 + 4) as usize];
        assert_eq!(at(24, 24), [255, 176, 64, 255]);
        assert_eq!(at(4, 4), [7, 7, 7, 7], "the rest of the icon is untouched");
    }
    #[test]
    fn commands_quote_what_a_shell_would_split() {
        assert_eq!(quote_arg("--no-playlist"), "--no-playlist");
        assert_eq!(quote_arg("C:\\My Videos"), "\"C:\\My Videos\"");
        assert_eq!(quote_arg("a&b"), "\"a&b\"");
        assert_eq!(quote_arg(""), "\"\"");
        assert_eq!(quote_arg("say \"hi\""), "\"say \\\"hi\\\"\"");
    }
    #[test]
    fn proxy_is_read_from_the_store_and_passed_first() {
        let dir = tempfile::tempdir().unwrap();
        assert_eq!(stored_proxy(dir.path()), "");
        fs::write(dir.path().join("library.json"), r#"{"network":{"proxy":"socks5://127.0.0.1:1080"}}"#).unwrap();
        assert_eq!(stored_proxy(dir.path()), "socks5://127.0.0.1:1080");
        fs::write(dir.path().join("library.json"), r#"{"network":{"proxy":"not a proxy"}}"#).unwrap();
        assert_eq!(stored_proxy(dir.path()), "");
        let args: Vec<_> = ytdlp_command_with(Path::new("yt-dlp"), "http://proxy:8080").get_args()
            .map(|arg| arg.to_string_lossy().into_owned()).collect();
        assert_eq!(args, ["--encoding", "utf-8", "--proxy", "http://proxy:8080"]);
        assert_eq!(ytdlp_command_with(Path::new("yt-dlp"), "").get_args().count(), 2);
    }
    #[test]
    fn google_pages_after_the_password_lead_back_to_youtube() {
        assert!(after_google_sign_in("myaccount.google.com"));
        assert!(after_google_sign_in("gds.google.com"));
        assert!(!after_google_sign_in("accounts.google.com"), "the sign-in itself, challenges included, stays");
        assert!(!after_google_sign_in("www.youtube.com"));
        assert!(!after_google_sign_in("evilgoogle.com"));
    }
    #[test]
    fn cookie_export_keeps_only_youtube_and_google_domains() {
        let auth = tauri::webview::Cookie::build(("LOGIN_INFO", "secret"))
            .domain(".youtube.com").path("/").secure(true).build();
        let unrelated = tauri::webview::Cookie::build(("SID", "other"))
            .domain(".example.com").path("/").build();
        let content = cookie_file_content(&[auth, unrelated.clone()], &SITES[0]).unwrap();
        assert!(content.contains(".youtube.com\tTRUE\t/\tTRUE"), "{content}");
        assert!(content.contains("\tLOGIN_INFO\tsecret"));
        assert!(!content.contains("example.com"));
        assert!(cookie_file_content(&[unrelated], &SITES[0]).is_none());
        // What a signed-out YouTube window still holds: Google's SID and YouTube's third-party cookies. Not a session.
        let google = tauri::webview::Cookie::build(("SID", "g")).domain(".google.com").path("/").secure(true).build();
        let third = tauri::webview::Cookie::build(("__Secure-3PSID", "t")).domain(".youtube.com").path("/").secure(true).build();
        assert!(cookie_file_content(&[google, third], &SITES[0]).is_none());
    }
    #[test]
    fn each_site_keeps_its_own_session_and_links_use_their_own() {
        let instagram = find_site("instagram").unwrap();
        let session = tauri::webview::Cookie::build(("sessionid", "ig")).domain(".instagram.com").path("/").secure(true).build();
        let youtube = tauri::webview::Cookie::build(("SID", "yt")).domain(".youtube.com").path("/").build();
        let content = cookie_file_content(&[session, youtube.clone()], instagram).unwrap();
        assert!(content.contains("\tsessionid\tig") && !content.contains("youtube"), "{content}");
        // Signing in to Instagram is not signing in to YouTube, and a page without the session cookie saves nothing.
        assert!(cookie_file_content(&[youtube], instagram).is_none());
        assert!(find_site("youtube").is_err() && find_site("myspace").is_err());
        let dir = tempfile::tempdir().unwrap();
        fs::write(session_file(dir.path()), "yt").unwrap();
        fs::write(site_cookie_file(dir.path(), instagram), "ig").unwrap();
        let pick = |url: &str| account_cookies(url, dir.path()).map(|file| file.file_name().unwrap().to_string_lossy().into_owned());
        assert_eq!(pick("https://www.youtube.com/watch?v=x").as_deref(), Some("youtube-cookies.txt"));
        assert_eq!(pick("https://youtu.be/x").as_deref(), Some("youtube-cookies.txt"));
        assert_eq!(pick("https://www.instagram.com/p/DdnoZIluWmN/").as_deref(), Some("instagram-cookies.txt"));
        assert_eq!(pick("https://www.tiktok.com/@a/video/1"), None);
        assert_eq!(pick("https://example.com/v"), None);
        // A download in the account mode never hands the YouTube session to Instagram.
        let job = Job { id: 1, url: "https://www.tiktok.com/@a/video/1".into(), options: Options { cookies_account: true, cookies: session_file(dir.path()).to_string_lossy().into(), ..Options::default() },
            status: "queued".into(), percent: 0.0, speed: String::new(), file: String::new(), log: vec![], scheduled_at: None, auto_retry: false, retry_attempts: 0, archived: 0, healed: vec![], downloads: vec![], bytes: 0, duration: 0.0, channel: String::new(), live: false, live_since: 0, live_limit: 0, recording: String::new(), stop_requested: false, repeat_at: 0, pid: None, pids: vec![], hidden_in_queue: false, hidden_in_library: false, library_parent: None, completed_at: 0, eta: 0, stage: String::new() };
        if let Ok(args) = download_args(&job, dir.path()) { assert!(!args.contains(&"--cookies".to_string()), "{args:?}"); }
    }
    #[test]
    fn preflight_rejects_unwritable_destination_and_missing_urls() {
        let dir = tempfile::tempdir().unwrap();
        let options = Options { folder: dir.path().join("downloads").to_string_lossy().into(), ..Options::default() };
        assert!(check_preflight("", &options, None, &[]).is_err());
        let result = check_preflight("https://example.com/video", &options, None, &[]).unwrap();
        assert!(result.available_bytes.is_some());
        assert!(Path::new(&options.folder).is_dir());
        let occupied = dir.path().join("occupied");
        fs::write(&occupied, b"file").unwrap();
        let invalid_folder = Options { folder: occupied.to_string_lossy().into(), ..options.clone() };
        let invalid = check_preflight("https://example.com/video", &invalid_folder, None, &[]).unwrap();
        assert!(!invalid.ready);
        assert!(!invalid.blockers.is_empty());
        let huge = check_preflight("https://example.com/video", &options, Some(u64::MAX), &[]).unwrap();
        assert!(!huge.ready);
        let duplicate = Job { id: 1, url: "https://example.com/video".into(), options: options.clone(),
            status: "done".into(), percent: 100.0, speed: String::new(), file: String::new(),
            log: vec![], scheduled_at: None, auto_retry: false, retry_attempts: 0, archived: 0, healed: vec![], downloads: vec![], bytes: 0, duration: 0.0, channel: String::new(), live: false, live_since: 0, live_limit: 0, recording: String::new(), stop_requested: false, repeat_at: 0, pid: None, pids: vec![], hidden_in_queue: false, hidden_in_library: false, library_parent: None, completed_at: 0, eta: 0, stage: String::new() };
        let report = check_preflight("https://example.com/video", &options, None, &[duplicate]).unwrap();
        assert!(report.warnings.iter().any(|warning| warning.contains("history")));
    }
    #[test]
    fn results_go_to_the_export_folder_or_next_to_the_source() {
        let dir = tempfile::tempdir().unwrap();
        let source = Path::new("/videos/Clip [x].mp4");
        assert_eq!(export_base(source, "").unwrap(), source);
        assert_eq!(export_base(source, &dir.path().to_string_lossy()).unwrap(), dir.path().join("Clip [x].mp4"));
        assert!(export_base(source, &dir.path().join("gone").to_string_lossy()).is_err());
        assert!(export_base(source, "relative/folder").is_err());
    }
    #[test]
    fn unfinished_files_never_take_the_name_yt_dlp_records_into() {
        let target = Path::new("/v/Live [x].mp4");
        assert_eq!(writing_path(target), PathBuf::from("/v/Live [x].mp4.deviload.part"));
        assert_ne!(writing_path(target), recording_part(target));
        let mut cmd = Command::new("ffmpeg");
        let part = write_to(&mut cmd, Path::new("/v/song.mp3"));
        let args: Vec<_> = cmd.get_args().map(|arg| arg.to_string_lossy().into_owned()).collect();
        assert_eq!(args, ["-f", "mp3", &part.to_string_lossy()]);
    }
    #[test]
    fn exports_keep_their_container_while_written_as_part_files() {
        assert_eq!(muxer_for(Path::new("/v/Clip - Devil Cut Video.mp4")), "mp4");
        assert_eq!(muxer_for(Path::new("/v/a.GIF")), "gif");
        assert_eq!(muxer_for(Path::new("/v/song.mp3")), "mp3");
        assert_eq!(muxer_for(Path::new("/v/film.mkv")), "matroska");
        let first = Source { path: PathBuf::new(), duration: 1.0, has_audio: true, width: 3840, height: 2160 };
        assert_eq!(canvas_size("16:9", 0, &first).unwrap(), (3840, 2160));
        assert_eq!(canvas_size("9:16", 2160, &first).unwrap(), (2160, 3840));
        let phone = Source { width: 720, height: 1280, ..first };
        assert_eq!(canvas_size("source", 0, &phone).unwrap(), (720, 1280));
        assert_eq!(canvas_size("1:1", 0, &phone).unwrap(), (720, 720));
    }
    #[test]
    fn a_daily_recording_comes_back_at_the_same_time() {
        let mut job = Job { id: 3, url: "https://u.peg.tv/s/x".into(), options: Options::default(), status: "done".into(), percent: 100.0, speed: String::new(),
            file: "/v/rec.mp4".into(), log: vec!["x".into()], scheduled_at: None, auto_retry: true, retry_attempts: 1, archived: 0, healed: vec![], downloads: vec![], bytes: 9, duration: 9.0, channel: "AOC".into(), live: true, live_since: 5, live_limit: 3600, recording: "/v/rec.mp4".into(), stop_requested: true, repeat_at: 0, pid: None, pids: vec![],
            hidden_in_queue: false, hidden_in_library: false, library_parent: None, completed_at: 0, eta: 0, stage: String::new() };
        job.repeat_at = 1000;
        let next = next_recording(&job, 9, 500);
        assert_eq!((next.id, next.scheduled_at, next.repeat_at, next.status.as_str()), (9, Some(87_400), 87_400, "queued"));
        assert_eq!((next.live_limit, next.auto_retry, next.url.as_str()), (3600, true, "https://u.peg.tv/s/x"));
        assert!(next.file.is_empty() && next.log.is_empty() && !next.live && !next.stop_requested && next.bytes == 0);
        // Deviload was closed for two days: the run goes to the first slot still ahead.
        assert_eq!(next_recording(&job, 9, 200_000).scheduled_at, Some(260_200));
    }
    #[test]
    fn a_daily_recording_repeats_unless_it_was_cancelled() {
        let mut job = Job { id: 3, url: "https://u.peg.tv/s/x".into(), options: Options::default(), status: "done".into(), percent: 0.0, speed: String::new(),
            file: String::new(), log: vec![], scheduled_at: None, auto_retry: false, retry_attempts: 0, archived: 0, healed: vec![], downloads: vec![], bytes: 0, duration: 0.0, channel: String::new(), live: true, live_since: 5, live_limit: 0, recording: "/v/rec.mp4".into(), stop_requested: false, repeat_at: 1000, pid: None, pids: vec![],
            hidden_in_queue: false, hidden_in_library: false, library_parent: None, completed_at: 0, eta: 0, stage: String::new() };
        assert!(queues_next_recording(&job));
        job.status = "error".into();
        assert!(queues_next_recording(&job));
        // Cancelled some other way, the repeat ends; stopped by hand, even with nothing recorded, it goes on.
        job.status = "cancelled".into();
        assert!(!queues_next_recording(&job));
        job.stop_requested = true;
        assert!(queues_next_recording(&job));
        job.repeat_at = 0;
        assert!(!queues_next_recording(&job));
    }
    #[test]
    fn task_files_lists_each_saved_file_once() {
        let dir = tempfile::tempdir().unwrap();
        let (one, two) = (dir.path().join("01 - One.mp3"), dir.path().join("02 - Two.mp3"));
        fs::write(&one, b"a").unwrap();
        fs::write(&two, b"b").unwrap();
        let path = |file: &Path| file.to_string_lossy().into_owned();
        let mut job = Job { id: 1, url: String::new(), options: Options::default(), status: "done".into(), percent: 100.0, speed: String::new(),
            file: path(&two), log: vec![], scheduled_at: None, auto_retry: false, retry_attempts: 0, archived: 0, healed: vec![], downloads: vec![], bytes: 0, duration: 0.0, channel: String::new(), live: false, live_since: 0, live_limit: 0, recording: String::new(), stop_requested: false, repeat_at: 0, pid: None, pids: vec![],
            hidden_in_queue: false, hidden_in_library: false, library_parent: None, completed_at: 0, eta: 0, stage: String::new() };
        job.downloads = vec![["youtube a".into(), path(&one)], ["youtube b".into(), path(&two)], ["youtube c".into(), path(&dir.path().join("gone.mp3"))]];
        assert_eq!(task_files(&job), vec![one, two]);
    }
    #[test]
    fn a_recording_tracks_its_length_and_stops_at_the_limit() {
        let dir = tempfile::tempdir().unwrap();
        let target = dir.path().join("Live [x].mp4");
        fs::write(recording_part(&target), [0x47u8; 188 * 4]).unwrap();
        let mut job = Job { id: 1, url: String::new(), options: Options::default(), status: "running".into(), percent: 0.0, speed: String::new(),
            file: String::new(), log: vec![], scheduled_at: None, auto_retry: false, retry_attempts: 0, archived: 0, healed: vec![], downloads: vec![], bytes: 0, duration: 0.0, channel: String::new(), live: true, live_since: 0, live_limit: 60, recording: target.to_string_lossy().into_owned(), stop_requested: false, repeat_at: 0, pid: None, pids: vec![],
            hidden_in_queue: false, hidden_in_library: false, library_parent: None, completed_at: 0, eta: 0, stage: String::new() };
        track_recording(&mut job, 1000);
        assert_eq!((job.live_since, job.bytes, job.stop_requested), (1000, 752, false));
        track_recording(&mut job, 1059);
        assert!(!job.stop_requested);
        track_recording(&mut job, 1060);
        assert!(job.stop_requested);
    }
    #[test]
    fn a_recording_is_never_lost_even_when_ffmpeg_cannot_copy_it() {
        let dir = tempfile::tempdir().unwrap();
        let target = dir.path().join("Live [x].mp4");
        assert!(save_recording(&target).is_none());
        fs::write(dir.path().join("Live [x].ts"), b"taken").unwrap();
        fs::write(recording_part(&target), [0x47u8; 188 * 4]).unwrap();
        let saved = save_recording(&target).unwrap().unwrap();
        assert!(!recording_part(&target).exists());
        assert!(saved.is_file() && fs::metadata(&saved).unwrap().len() > 0);
        assert_eq!(free_path(&target, "ts").unwrap().file_name().unwrap(), if saved.extension().unwrap() == "ts" { "Live [x] 3.ts" } else { "Live [x] 2.ts" });
    }
    #[test]
    #[ignore = "requires FFmpeg and FFprobe; uses only a generated local stream"]
    fn local_live_recording_is_saved_after_a_hard_stop() {
        let dir = tempfile::tempdir().unwrap();
        let target = dir.path().join("Channel Live [id].mp4");
        let part = recording_part(&target);
        let made = command(&binary("ffmpeg").unwrap()).args(["-hide_banner", "-loglevel", "error", "-f", "lavfi", "-i", "testsrc=duration=4:size=320x180:rate=25",
            "-f", "lavfi", "-i", "sine=duration=4", "-c:v", "libx264", "-c:a", "aac", "-f", "mpegts"]).arg(&part).output().unwrap();
        assert!(made.status.success());
        // A hard stop cuts the last packet in half.
        let bytes = fs::read(&part).unwrap();
        fs::write(&part, &bytes[..bytes.len() - 100]).unwrap();
        let saved = save_recording(&target).unwrap().unwrap();
        assert_eq!(saved, target);
        assert!(!part.exists());
        let (_, duration, _) = measure_file(&saved).unwrap();
        assert!(duration > 3.0, "{duration}");
    }
    #[test]
    fn channel_comes_from_the_artist_tag_in_any_case() {
        assert_eq!(channel_from_tags(&serde_json::json!({"ARTIST": "jawed", "TITLE": "Me at the zoo"})), "jawed");
        assert_eq!(channel_from_tags(&serde_json::json!({"artist": "Adele", "album_artist": "Adele Adkins"})), "Adele Adkins");
        assert_eq!(channel_from_tags(&serde_json::json!({"title": "x"})), "");
        assert_eq!(channel_from_tags(&serde_json::Value::Null), "");
    }
    #[test]
    fn duplicate_comparison_checks_every_byte() {
        let dir = tempfile::tempdir().unwrap();
        let a = dir.path().join("a.bin");
        let b = dir.path().join("b.bin");
        let c = dir.path().join("c.bin");
        let mut bytes = vec![7u8; 150_000];
        fs::write(&a, &bytes).unwrap();
        fs::write(&b, &bytes).unwrap();
        bytes[90_000] = 8;
        fs::write(&c, &bytes).unwrap();
        assert!(same_content(&a, &b).unwrap());
        assert!(!same_content(&a, &c).unwrap());
    }
    #[test]
    fn queue_save_replaces_existing_file_atomically() {
        let dir = tempfile::tempdir().unwrap();
        let mut data = Snapshot::default();
        save(dir.path(), &data).unwrap();
        data.parallel = 3;
        save(dir.path(), &data).unwrap();
        let saved: Snapshot = serde_json::from_slice(&fs::read(dir.path().join("queue.json")).unwrap()).unwrap();
        assert_eq!(saved.parallel, 3);
        assert_eq!(fs::read_dir(dir.path()).unwrap().count(), 1);
    }

    #[test]
    #[ignore = "requires yt-dlp, FFmpeg and Deno; uses a generated local fixture only"]
    fn local_media_download_and_wav_conversion() {
        use std::io::Read;
        let dir = tempfile::tempdir().unwrap();
        let fixture = dir.path().join("fixture.mp4");
        let result = command(&binary("ffmpeg").unwrap()).args([
            "-hide_banner", "-loglevel", "error", "-f", "lavfi", "-i", "color=c=black:s=64x64:d=1",
            "-f", "lavfi", "-i", "sine=frequency=440:duration=1", "-shortest",
            "-c:v", "libx264", "-pix_fmt", "yuv420p", "-c:a", "aac",
        ]).arg(&fixture).output().unwrap();
        assert!(result.status.success(), "{}", String::from_utf8_lossy(&result.stderr));
        let bytes = fs::read(fixture).unwrap();
        let listener = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
        let port = listener.local_addr().unwrap().port();
        listener.set_nonblocking(true).unwrap();
        let finished = Arc::new(AtomicBool::new(false));
        let flag = finished.clone();
        let server = thread::spawn(move || {
            while !flag.load(Ordering::Relaxed) {
                if let Ok((mut stream, _)) = listener.accept() {
                    // Accepted sockets inherit non-blocking mode on macOS and Windows; a read before the request arrives would drop it.
                    let _ = stream.set_nonblocking(false);
                    let _ = stream.set_read_timeout(Some(Duration::from_secs(2)));
                    let mut req = [0u8; 4096];
                    if let Ok(n) = stream.read(&mut req) {
                        let request = String::from_utf8_lossy(&req[..n]);
                        let range = request.lines().find_map(|line| line.strip_prefix("Range: bytes="))
                            .and_then(|value| value.split_once('-'))
                            .and_then(|(start,end)| {
                                let start = start.parse::<usize>().ok()?;
                                let end = if end.is_empty() { bytes.len() - 1 } else { end.parse::<usize>().ok()? };
                                (start < bytes.len()).then_some((start,end.min(bytes.len() - 1)))
                            });
                        let (start,end) = range.unwrap_or((0,bytes.len() - 1));
                        let status = if range.is_some() { "206 Partial Content" } else { "200 OK" };
                        let content_range = if range.is_some() { format!("Content-Range: bytes {start}-{end}/{}\r\n", bytes.len()) } else { String::new() };
                        let headers = format!("HTTP/1.1 {status}\r\nContent-Type: video/mp4\r\nAccept-Ranges: bytes\r\n{content_range}Content-Length: {}\r\nConnection: close\r\n\r\n", end - start + 1);
                        let _ = stream.write_all(headers.as_bytes());
                        if !request.starts_with("HEAD ") { let _ = stream.write_all(&bytes[start..=end]); }
                    }
                } else { thread::sleep(Duration::from_millis(10)); }
            }
        });
        let job = Job { id: 1, url: format!("http://127.0.0.1:{port}/fixture.mp4"),
            options: Options { folder: dir.path().join("downloads").to_string_lossy().into(), quality: "wav".into(), archive: false, ..Options::default() },
            status: "running".into(), percent: 0.0, speed: String::new(), file: String::new(), log: vec![], scheduled_at: None, auto_retry: false, retry_attempts: 0, archived: 0, healed: vec![], downloads: vec![], bytes: 0, duration: 0.0, channel: String::new(), live: false, live_since: 0, live_limit: 0, recording: String::new(), stop_requested: false, repeat_at: 0, pid: None, pids: vec![], hidden_in_queue: false, hidden_in_library: false, library_parent: None, completed_at: 0, eta: 0, stage: String::new() };
        let engine = Engine { dir: dir.path().into(), data: Arc::new(Mutex::new(Snapshot { jobs: vec![job.clone()], ..Snapshot::default() })), shutdown: Arc::new(AtomicBool::new(false)) };
        engine.run_job(1);
        let mut music_job = job.clone();
        music_job.id = 80;
        music_job.options.quality = "mp3".into();
        music_job.options.profile = "music".into();
        engine.data.lock().unwrap().jobs.push(music_job);
        engine.run_job(80);
        {
            let data = engine.data.lock().unwrap();
            let result = data.jobs.iter().find(|j| j.id == 80).unwrap();
            assert_eq!(result.status, "done", "{:?}", result.log);
            assert!(result.file.ends_with(".mp3"));
            assert!(Path::new(&result.file).is_file());
        }
        let mut mobile_job = job.clone();
        mobile_job.id = 2;
        mobile_job.options = Options { folder: dir.path().join("downloads").to_string_lossy().into(),
            quality: "720".into(), profile: "mobile".into(), archive: false, ..Options::default() };
        engine.data.lock().unwrap().jobs.push(mobile_job);
        engine.run_job(2);
        let mut clip_job = job.clone();
        clip_job.id = 3;
        clip_job.options = Options { folder: dir.path().join("downloads").to_string_lossy().into(),
            quality: "720".into(), clip_start: Some(0.2), clip_end: Some(0.7),
            archive: false, ..Options::default() };
        engine.data.lock().unwrap().jobs.push(clip_job.clone());
        engine.run_job(3);
        let mut gif_job = clip_job;
        gif_job.id = 4;
        gif_job.options.clip_format = "gif".into();
        engine.data.lock().unwrap().jobs.push(gif_job);
        engine.run_job(4);
        let mut remux = job.clone();
        remux.id = 50;
        remux.options = Options { folder: dir.path().join("remux").to_string_lossy().into(), container: "mkv".into(), archive: true, ..Options::default() };
        engine.data.lock().unwrap().jobs.push(remux.clone());
        engine.run_job(50);
        {
            let d = engine.data.lock().unwrap();
            let result = d.jobs.iter().find(|j| j.id == 50).unwrap();
            assert_eq!(result.status, "done", "{:?}", result.log);
            assert!(result.file.ends_with(".mkv"));
        }
        remux.id = 51;
        engine.data.lock().unwrap().jobs.push(remux);
        engine.run_job(51);
        {
            let d = engine.data.lock().unwrap();
            let result = d.jobs.iter().find(|j| j.id == 51).unwrap();
            assert_eq!(result.status, "skipped", "{:?}", result.log);
            assert!(result.file.is_empty() && result.archived > 0);
        }
        finished.store(true, Ordering::Relaxed);
        server.join().unwrap();
        let data = engine.data.lock().unwrap();
        let result = &data.jobs[0];
        assert_eq!(result.status, "done", "{:?}", result.log);
        assert!(result.file.ends_with(".wav"), "{:?}", result);
        assert!(Path::new(&result.file).is_file());
        assert!(fs::metadata(&result.file).unwrap().len() > 1000);
        let mobile = data.jobs.iter().find(|job| job.id == 2).unwrap();
        assert_eq!(mobile.status, "done", "{:?}", mobile.log);
        assert!(mobile.file.ends_with(".mp4"), "{:?}", mobile);
        let clip = data.jobs.iter().find(|job| job.id == 3).unwrap();
        assert_eq!(clip.status, "done", "{:?}", clip.log);
        assert!(Path::new(&clip.file).is_file());
        let gif = data.jobs.iter().find(|job| job.id == 4).unwrap();
        assert_eq!(gif.status, "done", "{:?}", gif.log);
        assert!(gif.file.ends_with(".gif"), "{:?}", gif);
        assert!(Path::new(&gif.file).is_file());
    }

    #[test]
    #[ignore = "requires FFmpeg and FFprobe; uses only a generated local video"]
    fn local_editor_creates_clip_and_gif() {
        let dir = tempfile::tempdir().unwrap();
        let source = dir.path().join("sample.mp4");
        let ffmpeg = binary("ffmpeg").unwrap();
        let generated = command(&ffmpeg).args([
            "-hide_banner", "-loglevel", "error", "-f", "lavfi", "-i", "testsrc2=s=160x90:r=12:d=2",
            "-f", "lavfi", "-i", "sine=frequency=440:duration=2", "-shortest",
            "-c:v", "libx264", "-pix_fmt", "yuv420p", "-c:a", "aac",
        ]).arg(&source).output().unwrap();
        assert!(generated.status.success(), "{}", String::from_utf8_lossy(&generated.stderr));
        fs::write(dir.path().join("sample.en.vtt"), "WEBVTT\n\n00:00:00.000 --> 00:00:01.000\nHello\n").unwrap();
        let metadata = read_player_metadata(&source).unwrap();
        assert!(metadata.subtitles.as_deref().unwrap_or("").starts_with("data:text/vtt;base64,"));
        assert_eq!(metadata.subtitle_language.as_deref(), Some("en"));
        let still = save_frame(&source, 0.5).unwrap();
        assert_eq!(still.extension().and_then(|value| value.to_str()), Some("png"));
        let probed = || probe_source(&source).unwrap();
        let clip = |start: f64, end: f64, look: ClipLook| ProjectClip { job_id: 1, start, end, look, photo: false, hold: None };
        let render = |project: &ProjectExport, name: &str, music: Option<&Source>| {
            let output = dir.path().join(name);
            let sources: Vec<Source> = project.clips.iter().map(|_| probed()).collect();
            let pieces: Vec<Source> = project.audio.iter().map(|_| probed()).collect();
            render_project(&sources, project, music, &pieces, &output, &|_| {}).map(|_| output)
        };
        // Two clips, the second twice as fast with a caption and fades, on a vertical canvas.
        let styled = ClipLook { speed: 2.0, fade_in: true, fade_out: true, rotate: 90, flip: true, brightness: 0.1,
            caption: "\u{41f}\u{440}\u{438}\u{432}\u{435}\u{442} \u{b7} test".into(), caption_style: "box".into(), ..ClipLook::default() };
        let vertical = ProjectExport { clips: vec![clip(0.2, 0.8, ClipLook::default()), clip(0.0, 2.0, styled)],
            canvas: "9:16".into(), fit: "blur".into(), quality: 480, ..ProjectExport::default() };
        let shares = Mutex::new(Vec::new());
        let sources = vec![probed(), probed()];
        let video = dir.path().join("vertical.mp4");
        render_project(&sources, &vertical, None, &[], &video, &|share| shares.lock().unwrap().push(share)).unwrap();
        assert!((video_duration(&video).unwrap() - 1.6).abs() < 0.25, "{}", video_duration(&video).unwrap());
        assert_eq!(probe_source(&video).unwrap().width, 480);
        assert_eq!(probe_source(&video).unwrap().height, 854);
        assert_eq!(shares.lock().unwrap().last().copied(), Some(1.0));
        // Transitions overlap the clips: 1.0 + 1.0 + 1.0 seconds with two half-second transitions.
        let enter = |transition: &str| ClipLook { transition: transition.into(), ..ClipLook::default() };
        let blended = ProjectExport { clips: vec![clip(0.0, 1.0, enter("fade")), clip(0.5, 1.5, enter("fade")), clip(1.0, 2.0, enter("slideleft"))],
            quality: 480, ..ProjectExport::default() };
        let joined = render(&blended, "blended.mp4", None).unwrap();
        assert!((video_duration(&joined).unwrap() - 2.0).abs() < 0.25, "{}", video_duration(&joined).unwrap());
        assert!(media_has_audio(&joined).unwrap());
        // H.265 at the source's own size, written as a .part file that gets its name when done.
        if hevc_encoder().is_some() {
            let original = ProjectExport { clips: vec![clip(0.0, 1.0, ClipLook::default())], canvas: "source".into(), quality: 0, codec: "h265".into(), ..ProjectExport::default() };
            let hevc = render(&original, "original.mp4", None).unwrap();
            let codec = command(&binary("ffprobe").unwrap()).args(["-v", "error", "-select_streams", "v:0", "-show_entries", "stream=codec_name,codec_tag_string", "-of", "csv=p=0"]).arg(&hevc).output().unwrap();
            assert_eq!(String::from_utf8_lossy(&codec.stdout).trim(), "hevc,hvc1");
            assert_eq!((probe_source(&hevc).unwrap().width, probe_source(&hevc).unwrap().height), (160, 90));
            assert!(!writing_path(&hevc).exists());
        }
        let mixed_cuts = ProjectExport { clips: vec![clip(0.0, 1.0, ClipLook::default()), clip(0.0, 1.0, ClipLook::default()), clip(0.0, 1.0, enter("fadeblack"))],
            quality: 480, ..ProjectExport::default() };
        assert!((video_duration(&render(&mixed_cuts, "mixed.mp4", None).unwrap()).unwrap() - 2.5).abs() < 0.25);
        let gif_cuts = ProjectExport { format: "gif".into(), ..mixed_cuts };
        assert!(fs::metadata(render(&gif_cuts, "mixed.gif", None).unwrap()).unwrap().len() > 1000);
        assert!(ClipLook { transition: "nowhere".into(), ..ClipLook::default() }.validate().is_err());
        // Music under a muted clip, a GIF and an MP3.
        let music_file = dir.path().join("tone.mp3");
        let tone = command(&ffmpeg).args(["-hide_banner", "-loglevel", "error", "-f", "lavfi", "-i", "sine=frequency=220:duration=1", "-c:a", "libmp3lame"])
            .arg(&music_file).output().unwrap();
        assert!(tone.status.success());
        let music = Source { path: music_file, duration: 1.0, has_audio: true, width: 0, height: 0 };
        let with_music = ProjectExport { clips: vec![clip(0.0, 2.0, ClipLook { volume: 0.0, ..ClipLook::default() })],
            music: Some(ProjectMusic { job_id: 3, volume: 0.5, start: 0.0, under: false }), quality: 480, ..ProjectExport::default() };
        let mixed = render(&with_music, "music.mp4", Some(&music)).unwrap();
        assert!(media_has_audio(&mixed).unwrap());
        assert!((video_duration(&mixed).unwrap() - 2.0).abs() < 0.25);
        let gif = render(&ProjectExport { clips: vec![clip(0.3, 1.0, ClipLook::default())], canvas: "source".into(),
            format: "gif".into(), quality: 480, ..ProjectExport::default() }, "clip.gif", None).unwrap();
        assert!(fs::metadata(gif).unwrap().len() > 1000);
        let audio = render(&ProjectExport { clips: vec![clip(0.2, 0.8, ClipLook::default())], format: "mp3".into(),
            ..ProjectExport::default() }, "clip.mp3", None).unwrap();
        assert!(media_has_audio(&audio).unwrap());
        // Sound taken off a muted clip plays half a second later over the music; the result keeps the video length.
        let piece = |at: f64| ProjectAudio { job_id: 1, start: 0.0, end: 1.0, at, speed: 1.0, volume: 0.8, fade_in: true, fade_out: false };
        let detached = ProjectExport { clips: vec![clip(0.0, 2.0, ClipLook { volume: 0.0, ..ClipLook::default() })],
            audio: vec![piece(0.5), piece(5.0)], music: Some(ProjectMusic { job_id: 3, volume: 0.5, start: 0.0, under: false }), quality: 480, ..ProjectExport::default() };
        let moved = render(&detached, "detached.mp4", Some(&music)).unwrap();
        assert!(media_has_audio(&moved).unwrap());
        assert!((video_duration(&moved).unwrap() - 2.0).abs() < 0.25, "{}", video_duration(&moved).unwrap());
        let moved_audio = render(&ProjectExport { format: "mp3".into(), music: None, ..detached.clone() }, "detached.mp3", None).unwrap();
        assert!((video_duration(&moved_audio).unwrap() - 2.0).abs() < 0.25, "{}", video_duration(&moved_audio).unwrap());
        let outside = ProjectExport { audio: vec![ProjectAudio { end: 9.0, ..piece(0.0) }], ..detached.clone() };
        assert!(render(&outside, "bad-sound.mp4", Some(&music)).is_err());
        // Invalid input is rejected before FFmpeg runs.
        assert!(render(&ProjectExport { clips: vec![clip(1.5, 3.0, ClipLook::default())], ..ProjectExport::default() }, "bad.mp4", None).is_err());
        assert!(ClipLook { speed: 4.0, ..ClipLook::default() }.validate().is_err());
        assert!(ClipLook { rotate: 45, ..ClipLook::default() }.validate().is_err());
    }

    #[test]
    #[ignore = "requires FFmpeg and FFprobe; uses only generated local audio"]
    fn local_audio_tags_and_normalization() {
        let dir = tempfile::tempdir().unwrap();
        let source = dir.path().join("tone.mp3");
        let ffmpeg = binary("ffmpeg").unwrap();
        let generated = command(&ffmpeg).args([
            "-hide_banner", "-loglevel", "error", "-f", "lavfi",
            "-i", "sine=frequency=440:duration=2", "-c:a", "libmp3lame",
        ]).arg(&source).output().unwrap();
        assert!(generated.status.success(), "{}", String::from_utf8_lossy(&generated.stderr));
        let tagged = save_audio_tags(&source, AudioTags {
            title: "Test title".into(), artist: "Test artist".into(),
            album: "Test album".into(), track: "2".into(),
        }).unwrap();
        let info = read_audio_info(&tagged).unwrap();
        assert_eq!(info.title, "Test title");
        assert_eq!(info.artist, "Test artist");
        assert_eq!(info.album, "Test album");
        assert_eq!(info.track, "2");
        assert!(source.is_file());
        let normalized = normalize_audio(&tagged).unwrap();
        assert!(normalized.is_file());
        assert!(fs::metadata(&normalized).unwrap().len() > 1000);
        assert!((read_audio_info(&normalized).unwrap().duration.unwrap() - 2.0).abs() < 0.2);
        assert!(checked_tag("bad\nline").is_err());
    }

    #[test]
    fn scheduled_jobs_wait_and_transient_errors_retry() {
        let mut job = Job { id: 1, url: "https://example.com".into(), options: Options::default(),
            status: "queued".into(), percent: 0.0, speed: String::new(), file: String::new(),
            log: vec![], scheduled_at: Some(200), auto_retry: true, retry_attempts: 0, archived: 0, healed: vec![], downloads: vec![], bytes: 0, duration: 0.0, channel: String::new(), live: false, live_since: 0, live_limit: 0, recording: String::new(), stop_requested: false, repeat_at: 0, pid: None, pids: vec![], hidden_in_queue: false, hidden_in_library: false, library_parent: None, completed_at: 0, eta: 0, stage: String::new() };
        assert!(!ready_to_run(&job, 199));
        assert!(ready_to_run(&job, 200));
        job.status = "paused".into();
        assert!(!ready_to_run(&job, 300));
        let old = serde_json::json!({"id":1,"url":"https://example.com","options":job.options,
            "status":"queued","percent":0,"speed":"","file":"","log":[]});
        let restored: Job = serde_json::from_value(old).unwrap();
        assert!(ready_to_run(&restored, 0));
        assert!(!restored.auto_retry);
        assert!(transient_download_error(&["ERROR: HTTP Error 503: Service Unavailable".into()]));
        assert!(!transient_download_error(&["ERROR: Sign in to confirm your age".into()]));
        job.status = "error".into(); job.log = vec!["ERROR: HTTP Error 503: Service Unavailable".into()];
        assert!(schedule_retry_at(&mut job,now_seconds()));
        assert_eq!(job.status, "queued");
        assert_eq!(job.retry_attempts, 1);
        assert!(job.scheduled_at.unwrap() > now_seconds());
        job.retry_attempts = 2;
        assert!(!schedule_retry_at(&mut job,now_seconds()));
    }

    fn recovery_job(address: &str, auto_retry: bool) -> Job {
        serde_json::from_value(serde_json::json!({"id":1, "url":address, "options":Options::default(),
            "status":"running", "percent":40, "speed":"2.0", "file":"", "log":[], "autoRetry":auto_retry})).unwrap()
    }

    #[test]
    fn rate_limits_bypass_fast_retries_and_share_the_wait_with_new_jobs() {
        let mut job = recovery_job("https://youtu.be/a", true);
        job.log = vec!["ERROR: HTTP Error 429: Too Many Requests; please report this issue".into()];
        let mut rate_limits = vec![];
        recover_download(&mut job, &mut rate_limits, Path::new(""), 1000, 1000);
        assert_eq!(job.status, "queued");
        assert_eq!(job.retry_attempts, 0);
        assert_eq!(job.scheduled_at, None);
        assert_eq!(job.healed, ["wait"]);
        assert!(!ready_to_download(&job, &rate_limits, 1001, 1001));
        assert!(ready_to_run(&job, 1001)); // A cooldown must still prevent idle shutdown.
        let mut next = recovery_job("https://music.youtube.com/watch?v=b", false);
        next.status = "queued".into();
        assert!(!ready_to_download(&next, &rate_limits, 1001, 1001));
        next.url = "https://vimeo.com/c".into();
        assert!(ready_to_download(&next, &rate_limits, 1001, 1001));
        assert!(ready_to_download(&job, &rate_limits, 1600, 1600));
        job.status = "running".into();
        recover_download(&mut job, &mut rate_limits, Path::new(""), 1601, 1601);
        assert_eq!(job.status, "error");
        assert_eq!(job.healed, ["wait"]);
        assert!(!job.healed.iter().any(|fix| fix == "update"));
    }

    #[test]
    fn host_cooldown_respects_user_schedules_pause_cancel_and_manual_retry() {
        let mut job = recovery_job("https://www.facebook.com/reel/a", false);
        let mut limits = vec![];
        download_recovery::defer_host(&mut limits, "https://fb.watch/a", 1000);
        job.status = "queued".into(); job.scheduled_at = Some(2000);
        assert!(!ready_to_download(&job, &limits, 1600, 1600));
        assert_eq!(job.scheduled_at, Some(2000));
        for status in ["paused", "cancelled", "cancelling", "interrupted"] {
            job.status = status.into(); job.scheduled_at = None;
            assert!(!ready_to_download(&job, &limits, 2000, 2000));
        }
        job.status = "queued".into(); // The same state produced by explicit retry.
        assert!(!ready_to_download(&job, &limits, 1001, 1001));
        assert!(ready_to_download(&job, &limits, 1600, 1600));
    }

    #[test]
    fn transient_network_retries_stay_finite_and_use_their_existing_delays() {
        let mut job = recovery_job("https://example.com/a", true);
        job.log = vec!["ERROR: HTTP Error 503: Service Unavailable".into()];
        assert!(schedule_retry_at(&mut job, 1000));
        assert_eq!((job.retry_attempts, job.scheduled_at), (1, Some(1030)));
        assert!(schedule_retry_at(&mut job, 1030));
        assert_eq!((job.retry_attempts, job.scheduled_at), (2, Some(1150)));
        assert!(!schedule_retry_at(&mut job, 1150));
        job.retry_attempts = 0; job.log = vec!["ERROR: HTTP Error 429: Too Many Requests".into()];
        assert!(!schedule_retry_at(&mut job, 1000));
    }

    #[test]
    fn old_queue_files_load_without_cooldowns_and_new_cooldowns_survive_serialization() {
        let old = serde_json::json!({"jobs":[], "options":Options::default(), "parallel":2});
        let mut data: Snapshot = serde_json::from_value(old).unwrap();
        assert!(data.rate_limits.is_empty());
        download_recovery::defer_host(&mut data.rate_limits, "https://example.com/a?token=private", 1000);
        let encoded = serde_json::to_string(&data).unwrap();
        assert!(encoded.contains("rateLimits")); assert!(!encoded.contains("private"));
        let mut loaded: Snapshot = serde_json::from_str(&encoded).unwrap();
        download_recovery::restore(&mut loaded.rate_limits, 1100, 1100);
        assert_eq!(download_recovery::remaining(&loaded.rate_limits, "https://example.com/b", 1100), 500);
    }
}

#[cfg(not(feature = "music-core"))]
fn context() -> tauri::Context { tauri::generate_context!() }
// The Qt player's helper never opens Deviload itself and does not carry its pages.
#[cfg(feature = "music-core")]
fn context() -> tauri::Context { tauri::generate_context!("signin/tauri.conf.json") }
