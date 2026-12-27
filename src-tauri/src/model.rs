use serde::{Deserialize, Serialize};
use std::{collections::HashSet, path::{Path, PathBuf}};

#[derive(Clone, Debug, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Options {
    pub folder: String,
    pub quality: String,
    #[serde(default)]
    pub profile: String,
    pub playlist: bool,
    #[serde(default)]
    pub playlist_items: String,
    #[serde(default)]
    pub split_chapters: bool,
    pub subtitles: bool,
    pub sponsorblock: bool,
    pub archive: bool,
    pub cookies: String,
    #[serde(default)]
    pub cookies_browser: String,
    // The Deviload sign-in: each link uses the saved session of its own site (see account_cookies).
    #[serde(default)]
    pub cookies_account: bool,
    pub rate_mbps: u32,
    #[serde(default)]
    pub clip_start: Option<f64>,
    #[serde(default)]
    pub clip_end: Option<f64>,
    #[serde(default)]
    pub clip_format: String,
    #[serde(default)]
    pub folder_rule: String,
    #[serde(default)]
    pub name_rule: String,
    #[serde(default)]
    pub format_id: String,
    #[serde(default)]
    pub format_has_audio: bool,
    #[serde(default)]
    pub audio_format_id: String,
    #[serde(default)]
    pub audio_language: String,
    #[serde(default = "default_subtitle_languages")]
    pub subtitle_languages: Vec<String>,
    #[serde(default = "default_subtitle_auto")]
    pub subtitle_auto: bool,
    // A preview estimate belongs to this URL, never to a portable profile.
    #[serde(default)]
    pub source_size: Option<crate::download_details::SourceSize>,
    // The file a video lands in: MP4 plays everywhere, MKV keeps the best streams as they are,
    // WebM is the open format of browsers.
    #[serde(default = "default_container")]
    pub container: String,
    // Gallery jobs are explicit. Missing fields keep older video/music jobs unchanged.
    #[serde(default)]
    pub download_engine: String,
    #[serde(default)]
    pub gallery_items: Vec<u32>,
    #[serde(default)]
    pub gallery_fingerprint: String,
    // The library collection the finished files belong to; not part of what makes two downloads the same.
    #[serde(default)]
    pub collection: String,
}

fn default_container() -> String { "mp4".into() }
fn default_subtitle_languages() -> Vec<String> { vec!["ru".into(), "en".into()] }
fn default_subtitle_auto() -> bool { true }

pub fn valid_format_id(value: &str) -> bool {
    value.len() <= 80 && !value.starts_with('-') && value.chars().all(|c| c.is_ascii_alphanumeric() || "._-".contains(c))
}
pub fn valid_language(value: &str) -> bool {
    !value.is_empty() && value.len() <= 32 && value.bytes().next().is_some_and(|b| b.is_ascii_alphabetic()) &&
        value.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'-' || b == b'_')
}

// The system Downloads folder. Linux reports it only when the XDG user folders are
// set up, so a minimal system falls back to ~/Downloads.
pub fn download_dir() -> PathBuf {
    dirs::download_dir().or_else(|| dirs::home_dir().map(|home| home.join("Downloads"))).unwrap_or_else(std::env::temp_dir)
}

// The archive without the entries in `gone`; None when nothing changes.
pub fn prune_archive(text: &str, gone: &HashSet<String>) -> Option<String> {
    let kept: Vec<&str> = text.lines().filter(|line| !gone.contains(line.trim())).collect();
    if kept.len() == text.lines().count() { return None; }
    Some(kept.iter().map(|line| format!("{line}\n")).collect())
}

impl Default for Options {
    fn default() -> Self {
        Self {
            folder: download_dir().to_string_lossy().into(),
            quality: "1080".into(), profile: "custom".into(), playlist: false, playlist_items: String::new(),
            split_chapters: false, subtitles: false, sponsorblock: false, archive: true,
            cookies: String::new(), cookies_browser: String::new(), cookies_account: false, rate_mbps: 0,
            clip_start: None, clip_end: None, clip_format: "source".into(),
            folder_rule: "manual".into(), name_rule: "title".into(),
            format_id: String::new(), format_has_audio: false, container: default_container(),
            audio_format_id: String::new(), audio_language: String::new(),
            subtitle_languages: default_subtitle_languages(), subtitle_auto: true, source_size: None,
            download_engine: String::new(), gallery_items: vec![], gallery_fingerprint: String::new(), collection: String::new(),
        }
    }
}

impl Options {
    pub fn validate(&self) -> Result<(), String> {
        if !["", "yt-dlp", "gallery-dl"].contains(&self.download_engine.as_str()) { return Err("Unknown download engine".into()); }
        if self.download_engine == "gallery-dl" {
            if self.gallery_items.is_empty() || self.gallery_items.len() > 200 || self.gallery_items.iter().any(|&index| index == 0 || index > 200) ||
                self.gallery_items.iter().collect::<HashSet<_>>().len() != self.gallery_items.len() {
                return Err("Choose from 1 to 200 gallery items".into());
            }
            if self.gallery_fingerprint.len() != 64 || !self.gallery_fingerprint.bytes().all(|byte| byte.is_ascii_hexdigit()) {
                return Err("Read the gallery again before downloading".into());
            }
            if self.playlist || self.clip_start.is_some() || self.clip_end.is_some() || self.split_chapters || self.subtitles || self.sponsorblock ||
                !self.format_id.is_empty() || !self.audio_format_id.is_empty() || !self.audio_language.is_empty() {
                return Err("Video conversion settings do not apply to galleries".into());
            }
        } else if !self.gallery_items.is_empty() || !self.gallery_fingerprint.is_empty() {
            return Err("Gallery choices require the gallery download engine".into());
        }
        if !["best", "1080", "720", "480", "mp3", "opus", "flac", "wav"].contains(&self.quality.as_str()) {
            return Err("Unknown format".into());
        }
        if !["", "custom", "music", "archive", "mobile", "maximum"].contains(&self.profile.as_str()) { return Err("Unknown download profile".into()); }
        if self.collection.chars().count() > 60 || self.collection.chars().any(char::is_control) { return Err("A collection name is up to 60 characters".into()); }
        if !PathBuf::from(&self.folder).is_absolute() {
            return Err("Enter the full path to the save folder".into());
        }
        if !self.cookies.is_empty() && !PathBuf::from(&self.cookies).is_file() {
            return Err("The cookies file was not found".into());
        }
        if !self.playlist && !self.playlist_items.trim().is_empty() {
            return Err("Turn on the playlist to pick track numbers".into());
        }
        let spec = self.playlist_items.trim();
        if spec.len() > 80 || (!spec.is_empty() && spec.split(',').any(|item| {
            let parts: Vec<_> = item.split('-').collect();
            parts.is_empty() || parts.len() > 2 || parts.iter().any(|part| part.is_empty() || part.parse::<u32>().is_err() || part.parse::<u32>().unwrap_or(0) == 0)
        })) {
            return Err("Playlist items: a number or a range, for example 2 or 1-10,15".into());
        }
        if !self.cookies_browser.is_empty() && !["chrome", "edge", "firefox", "brave", "safari"].contains(&self.cookies_browser.as_str()) {
            return Err("Unknown browser for cookies".into());
        }
        if !self.cookies_browser.is_empty() && !self.cookies.is_empty() {
            return Err("Choose one cookies source: a browser or a file".into());
        }
        if self.rate_mbps > 1000 { return Err("Speed limit: 0–1000 MB/s".into()); }
        self.validate_selection()?;
        if !["mp4", "mkv", "webm"].contains(&self.container.as_str()) { return Err("Unknown video container".into()); }
        if !["", "source", "gif"].contains(&self.clip_format.as_str()) {
            return Err("Unknown clip format".into());
        }
        if !["", "manual", "media", "source", "server", "author", "date", "playlist"].contains(&self.folder_rule.as_str()) ||
            !["", "title", "date", "channel", "playlist"].contains(&self.name_rule.as_str()) {
            return Err("Unknown save rule".into());
        }
        match (self.clip_start, self.clip_end) {
            (None, None) if self.clip_format != "gif" => {},
            (Some(start), Some(end)) if start.is_finite() && end.is_finite() &&
                start >= 0.0 && end > start && end - start >= 0.1 && end - start <= 14400.0 => {
                    if self.playlist { return Err("A time clip works for a single link, not a playlist".into()); }
                    if self.clip_format == "gif" && (end - start > 60.0 ||
                        !["best","1080","720","480"].contains(&self.quality.as_str())) {
                        return Err("GIF: pick a video clip of up to 60 seconds".into());
                    }
                },
            _ => return Err("Enter the clip start and end in seconds (up to 4 hours)".into()),
        }
        Ok(())
    }

    pub fn validate_selection(&self) -> Result<(), String> {
        if !valid_format_id(&self.format_id) || !valid_format_id(&self.audio_format_id) { return Err("Invalid source format ID".into()); }
        if !self.audio_language.is_empty() && !valid_language(&self.audio_language) { return Err("Invalid audio language".into()); }
        if self.subtitle_languages.len() > 12 || self.subtitle_languages.iter().any(|lang| !valid_language(lang)) {
            return Err("Choose up to 12 subtitle languages".into());
        }
        if self.subtitles && !self.audio_only() && self.subtitle_languages.is_empty() { return Err("Choose at least one subtitle language".into()); }
        if !self.audio_only() && self.format_has_audio && !self.format_id.is_empty() && (!self.audio_format_id.is_empty() || !self.audio_language.is_empty()) {
            return Err("Choose a video-only stream to select separate audio".into());
        }
        if self.source_size.as_ref().is_some_and(|s| s.bytes > 1_000_000_000_000 || s.url.len() > 8192) { return Err("Invalid download size estimate".into()); }
        Ok(())
    }

    pub fn format_selector(&self) -> String {
        let preferred_audio = !self.audio_format_id.is_empty() || !self.audio_language.is_empty();
        let audio = if !self.audio_format_id.is_empty() { self.audio_format_id.clone() }
            else if !self.audio_language.is_empty() { format!("(bestaudio[language={}]/bestaudio[language^={}-])", self.audio_language, self.audio_language) }
            else { "bestaudio".into() };
        if self.audio_only() {
            return if !self.audio_format_id.is_empty() || !self.audio_language.is_empty() { audio }
                else if !self.format_id.is_empty() { self.format_id.clone() }
                // An Opus stream goes into the file as it is; only a site without one is converted.
                else if self.quality == "opus" { "bestaudio[acodec^=opus]/bestaudio/best".into() } else { "bestaudio/best".into() };
        }
        if !self.format_id.is_empty() {
            return if self.format_has_audio { self.format_id.clone() }
                else if preferred_audio { format!("{}+{audio}", self.format_id) }
                else { format!("{}+bestaudio/best", self.format_id) };
        }
        if preferred_audio {
            return if self.quality == "best" { format!("bestvideo+{audio}") }
                else { format!("bestvideo[height<={}]+{audio}", self.quality) };
        }
        if self.quality == "best" { "bv*+ba/b".into() }
        else { format!("bv*[height<={}]+ba/b[height<={}]/b", self.quality, self.quality) }
    }

    pub fn format_sort(&self) -> &str {
        match if self.profile == "mobile" { "mp4" } else { self.container.as_str() } {
            "mp4" => "res,vcodec:h264,acodec:m4a", "webm" => "res,acodec:opus", _ => "",
        }
    }

    // Every value is a separate argv element. No shell, interpolation or escaping.
    pub fn args(&self, url: &str, archive: &std::path::Path) -> Vec<String> {
        let mut a: Vec<String> = [
            "--ignore-config", "--no-simulate", "--no-quiet", "--newline", "--no-colors", "--encoding", "utf-8",
            "--progress", "--progress-template", "download:DEVI_PROGRESS:%(progress)j",
            "--progress-delta", "0.2",
            "--print", "after_move:DEVI_KEY:%(extractor_key)s %(id)s",
            "--print", "after_move:DEVI_CHANNEL:%(channel,uploader,artist|)s",
            "--print", "after_move:DEVI_FILE:%(filepath)j",
            "--print", "before_dl:DEVI_LIVE:%(is_live)s %(filename)j",
            "--retries", "5", "--fragment-retries", "5", "--socket-timeout", "30",
            "--concurrent-fragments", "8", "--continue", "--no-overwrites",
        ].iter().map(|s| s.to_string()).collect();
        a.push(if self.playlist { "--yes-playlist" } else { "--no-playlist" }.into());
        if self.playlist && !self.playlist_items.trim().is_empty() {
            let spec = self.playlist_items.trim();
            let selection = if spec.chars().all(|c| c.is_ascii_digit()) { format!("1:{spec}") } else { spec.into() };
            a.extend(["--playlist-items".into(), selection]);
        }
        if self.split_chapters {
            a.extend(["--split-chapters".into(), "-o".into(),
                "chapter:%(title)s - %(section_number)02d %(section_title)s.%(ext)s".into()]);
        }
        match self.quality.as_str() {
            "mp3" | "opus" | "flac" | "wav" => {
                a.extend(["-x".into(), "--audio-format".into(), self.quality.clone(), "--add-metadata".into()]);
                if self.quality == "mp3" { a.extend(["--audio-quality".into(), "320K".into()]); }
                if ["mp3", "opus", "flac"].contains(&self.quality.as_str()) { a.push("--embed-thumbnail".into()); }
                ()
            }
            _ => (),
        };
        a.extend(["-f".into(), self.format_selector()]);
        if !self.audio_only() {
            let container = if self.profile == "mobile" { "mp4" } else { self.container.as_str() };
            // Apply the container even when the source already has both streams. Incompatible codecs produce an explicit FFmpeg error.
            a.extend(["--merge-output-format".into(), container.into(), "--remux-video".into(), container.into()]);
            // Among streams of the same size, the ones the container plays best come first:
            // H.264 and AAC for an MP4 that plays on phones, TVs and editors, Opus for WebM.
            let sort = self.format_sort();
            if !sort.is_empty() && self.format_id.is_empty() { a.extend(["-S".into(), sort.into()]); }
            if self.profile == "mobile" { a.extend(["--recode-video".into(), "mp4".into()]); }
            if self.subtitles {
                a.extend(["--write-subs".into(), "--sub-langs".into(), self.subtitle_languages.join(","), "--embed-subs".into()]);
                if self.subtitle_auto { a.push("--write-auto-subs".into()); }
            }
        }
        if self.sponsorblock { a.extend(["--sponsorblock-remove".into(), "sponsor,selfpromo".into()]); }
        if self.archive && self.clip_start.is_none() {
            // Separate archives per output preset: an MP3 should not suppress a later video download.
            a.extend(["--download-archive".into(),
                self.archive_path(archive).to_string_lossy().into()]);
        }
        if !self.cookies.is_empty() { a.extend(["--cookies".into(), self.cookies.clone()]); }
        if !self.cookies_browser.is_empty() { a.extend(["--cookies-from-browser".into(), self.cookies_browser.clone()]); }
        if self.rate_mbps > 0 { a.extend(["--limit-rate".into(), format!("{}M", self.rate_mbps)]); }
        if let (Some(start), Some(end)) = (self.clip_start, self.clip_end) {
            a.extend(["--download-sections".into(), format!("*{start:.3}-{end:.3}")]);
        }
        let clip_suffix = match (self.clip_start, self.clip_end) {
            (Some(start), Some(end)) => format!(" - clip {start:.1}-{end:.1}"),
            _ => String::new(),
        };
        let name = if self.folder_rule == "server" { self.server_name() } else {
            let folder_prefix = match self.folder_rule.as_str() {
                "media" => if self.audio_only() { "Music/" } else { "Video/" },
                "source" => "%(extractor_key)s/",
                "author" => "%(uploader,channel|Unknown author)s/",
                "date" => "%(upload_date>%Y-%m|Unknown date)s/",
                "playlist" if !self.playlist => "%(playlist_title|Single videos)s/",
                _ => "",
            };
            let base = match self.name_rule.as_str() {
                "date" => "%(upload_date)s - %(title)s [%(id)s]",
                "channel" => "%(uploader)s - %(title)s [%(id)s]",
                _ => "%(title)s [%(id)s]",
            };
            let playlist_prefix = if self.playlist { "%(playlist_title)s/%(playlist_index)03d - " } else { "" };
            format!("{folder_prefix}{playlist_prefix}{base}")
        };
        if self.folder_rule == "server" && self.audio_only() {
            // Albums: the playlist is the album, its order the track numbers; the cover becomes square.
            a.extend(["--parse-metadata".into(), "%(artist,uploader)s:%(artist)s".into(),
                "--parse-metadata".into(), r"release_year:(?P<meta_date>\d{4})".into()]);
            if self.playlist {
                a.extend(["--parse-metadata".into(), "%(album,playlist_title)s:%(album)s".into(),
                    "--parse-metadata".into(), "%(playlist_index)s:%(track_number)s".into()]);
            }
            if self.quality != "wav" {
                a.extend(["--convert-thumbnails".into(), "jpg".into(), "--ppa".into(),
                    "ThumbnailsConvertor+FFmpeg_o:-c:v mjpeg -vf crop=\"'if(gt(ih,iw),iw,ih)':'if(gt(iw,ih),ih,iw)'\"".into()]);
            }
        }
        if self.folder_rule == "server" && !self.audio_only() {
            // A picture and the video's details next to the file; Deviload turns them into what Jellyfin and Plex read.
            a.extend(["--write-thumbnail".into(), "--convert-thumbnails".into(), "jpg".into(), "--write-info-json".into(),
                "--no-write-playlist-metafiles".into(),
                "-o".into(), format!("thumbnail:{name}{clip_suffix}-thumb.%(ext)s")]);
        }
        a.extend(["-P".into(), self.folder.clone(), "-o".into(), format!("{name}{clip_suffix}.%(ext)s"), "--".into(), url.into()]);
        a
    }

    pub fn archive_path(&self, dir: &Path) -> PathBuf {
        // A stable FNV-1a fingerprint separates output contracts and destinations across app versions.
        let mut contract = format!("{}|{}|{}|{}|{}|{}|{}|{}|{}|{}", self.folder, self.quality,
            if self.profile == "mobile" { "mp4" } else { &self.container }, self.format_id,
            self.folder_rule, self.name_rule, self.split_chapters, self.subtitles, self.sponsorblock, self.profile);
        // Keep old archive paths exactly for the legacy default contract.
        if !self.audio_language.is_empty() || !self.audio_format_id.is_empty() {
            contract.push_str(&format!("|audio:{}:{}", self.audio_language, self.audio_format_id));
        }
        let mut languages = self.subtitle_languages.clone(); languages.sort(); languages.dedup();
        if self.subtitles && (languages != ["en", "ru"] || !self.subtitle_auto) {
            contract.push_str(&format!("|subs:{}:{}", languages.join(","), self.subtitle_auto));
        }
        let hash = contract.bytes().fold(0xcbf29ce484222325u64, |hash, byte| (hash ^ byte as u64).wrapping_mul(0x100000001b3));
        dir.join(format!("archive-v2-{hash:016x}.txt"))
    }

    pub fn audio_only(&self) -> bool { ["mp3", "opus", "flac", "wav"].contains(&self.quality.as_str()) }

    // The layout media servers recognise: a video is an episode of its channel, dated
    // and grouped by year; music goes by artist and album.
    fn server_name(&self) -> String {
        if self.audio_only() {
            let number = if self.playlist { "%(playlist_index&{:02d} - |)s" } else { "" };
            return format!("%(artist,creator,uploader|Unknown artist)s/%(album,playlist_title|Singles)s/{number}%(track,title)s");
        }
        let channel = "%(channel,uploader|Unknown channel)s";
        format!("{channel}/Season %(upload_date>%Y|0000)s/{channel} - %(upload_date>%Y-%m-%d|0000-00-00)s - %(title)s [%(id)s]")
    }
}

fn proxy_error<T>() -> Result<T, String> {
    Err("Proxy: an address like socks5://127.0.0.1:1080 or http://host:8080".into())
}

// An empty value turns the proxy off. The login part is allowed for proxies that need one.
pub fn parse_proxy(text: &str) -> Result<String, String> {
    let value = text.trim();
    if value.is_empty() { return Ok(String::new()); }
    if value.len() > 200 || value.chars().any(char::is_whitespace) { return proxy_error(); }
    let parsed = url::Url::parse(value).or_else(|_| proxy_error())?;
    if !["http", "https", "socks4", "socks4a", "socks5", "socks5h"].contains(&parsed.scheme())
        || parsed.host_str().is_none() || parsed.port_or_known_default().is_none()
        || !matches!(parsed.path(), "" | "/") || parsed.query().is_some() || parsed.fragment().is_some() {
        return proxy_error();
    }
    Ok(value.trim_end_matches('/').to_string())
}

pub fn parse_urls(text: &str) -> Result<Vec<String>, String> {
    let mut seen = HashSet::new();
    let mut urls = Vec::new();
    for raw in text.split_whitespace() {
        let value = if raw.contains("://") { raw.to_string() } else { format!("https://{raw}") };
        let parsed = url::Url::parse(&value).map_err(|_| format!("Invalid link: {raw}"))?;
        if !["http", "https"].contains(&parsed.scheme()) || parsed.host_str().is_none()
            || !parsed.username().is_empty() || parsed.password().is_some() {
            return Err(format!("An HTTP/HTTPS link without a login and password is required: {raw}"));
        }
        let value = parsed.to_string();
        if seen.insert(value.clone()) { urls.push(value); }
    }
    if urls.is_empty() { return Err("Add at least one link".into()); }
    if urls.len() > 500 { return Err("No more than 500 links at a time".into()); }
    Ok(urls)
}

#[derive(Clone, Debug, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Job {
    pub id: u64,
    pub url: String,
    pub options: Options,
    pub status: String,
    // Actual successful completion in UTC milliseconds; zero for legacy records.
    #[serde(default)]
    pub completed_at: u64,
    pub percent: f64,
    pub speed: String,
    // Seconds left in the current download, as yt-dlp estimates it; 0 when unknown.
    #[serde(default)]
    pub eta: u32,
    pub file: String,
    pub log: Vec<String>,
    #[serde(default)]
    pub scheduled_at: Option<u64>,
    #[serde(default)]
    pub auto_retry: bool,
    #[serde(default)]
    pub retry_attempts: u8,
    // Items of the last run that yt-dlp skipped because the download archive lists them.
    #[serde(default)]
    pub archived: u32,
    // Fixes Deviload already tried on this task after a failure (see heal.rs).
    #[serde(default)]
    pub healed: Vec<String>,
    // Each saved item as [download archive key, file], so an archive entry can be
    // dropped once its file is gone.
    #[serde(default)]
    pub downloads: Vec<[String; 2]>,
    // Size and length of the finished file, for sorting the library; 0 until measured.
    #[serde(default)]
    pub bytes: u64,
    #[serde(default)]
    pub duration: f64,
    // The channel or uploader, for grouping the library.
    #[serde(default)]
    pub channel: String,
    // A live stream: recorded until it is stopped, reaches its limit or goes off the air.
    #[serde(default)]
    pub live: bool,
    // When the recording began, in seconds since 1970; 0 until yt-dlp reports a live stream.
    #[serde(default)]
    pub live_since: u64,
    // The recording stops by itself at this length in seconds; 0 records until stopped.
    #[serde(default)]
    pub live_limit: u64,
    // The file yt-dlp records into, without its ".part" ending.
    #[serde(default)]
    pub recording: String,
    // Stop the recording and keep what was recorded.
    #[serde(default)]
    pub stop_requested: bool,
    // A daily recording: when this run was due, in seconds since 1970. When it ends,
    // the next run is queued for the same time a day later. 0 = no repeat.
    #[serde(default)]
    pub repeat_at: u64,
    #[serde(skip)]
    pub pid: Option<u32>,
    // The other yt-dlp processes of a playlist (see lanes.rs).
    #[serde(skip)]
    pub pids: Vec<u32>,
    // Queue and library visibility are independent. Completed records remain
    // addressable by projects; files move to the trash only on request.
    #[serde(default)]
    pub hidden_in_queue: bool,
    #[serde(default)]
    pub hidden_in_library: bool,
    #[serde(default)]
    pub library_parent: Option<u64>,
    #[serde(default)]
    pub stage: String,
}
impl Job {
    // Every run records into a new file; the last one was saved or given up.
    pub fn forget_recording(&mut self) {
        self.live = false;
        self.live_since = 0;
        self.recording.clear();
        self.stop_requested = false;
    }
    pub fn consume(&mut self, line: &str) {
        if let Some(json) = line.strip_prefix("DEVI_PROGRESS:") {
            if let Ok(p) = serde_json::from_str::<serde_json::Value>(json) {
                self.stage = if p["status"] == "finished" { "processing" } else { "downloading" }.into();
                let total = p["total_bytes"].as_f64().or_else(|| p["total_bytes_estimate"].as_f64()).unwrap_or(0.0);
                if total > 0.0 {
                    self.percent = (100.0 * p["downloaded_bytes"].as_f64().unwrap_or(0.0) / total).clamp(0.0, 100.0);
                }
                // MiB per second; the UI adds the unit.
                self.speed = p["speed"].as_f64().map(|s| format!("{:.1}", s / 1_048_576.0)).unwrap_or_default();
                self.eta = if p["status"] == "finished" { 0 } else { p["eta"].as_f64().filter(|e| e.is_finite() && *e >= 0.0).map(|e| e.min(864_000.0) as u32).unwrap_or(0) };
            }
        } else if let Some(live) = line.strip_prefix("DEVI_LIVE:") {
            // "True" and the file yt-dlp writes, for a stream that is on the air right now.
            if let Some(("True", json)) = live.split_once(' ') {
                if let Ok(file) = serde_json::from_str::<String>(json) { self.live = true; self.recording = file; }
            }
        } else if let Some(channel) = line.strip_prefix("DEVI_CHANNEL:") {
            let channel = channel.trim();
            if !channel.is_empty() && channel != "NA" { self.channel = channel.chars().take(120).collect(); }
        } else if let Some(key) = line.strip_prefix("DEVI_KEY:") {
            // The archive writes "<extractor in lower case> <id>"; the file follows on the next line.
            if let Some((extractor, id)) = key.trim().split_once(' ').filter(|_| self.downloads.len() < 5000) {
                self.downloads.push([format!("{} {id}", extractor.to_lowercase()), String::new()]);
            }
        } else if let Some(json) = line.strip_prefix("DEVI_FILE:") {
            if let Ok(file) = serde_json::from_str::<String>(json) {
                if let Some(last) = self.downloads.last_mut().filter(|entry| entry[1].is_empty()) { last[1] = file.clone(); }
                self.file = file;
            }
        } else {
            if line.starts_with("[Merger]") { self.stage = "merging".into(); }
            else if line.starts_with("[VideoRemuxer]") { self.stage = "remuxing".into(); }
            else if ["[ExtractAudio]", "[VideoConvertor]"].iter().any(|prefix| line.starts_with(prefix)) { self.stage = "converting".into(); }
            else if ["[Metadata]", "[EmbedThumbnail]", "[MoveFiles]"].iter().any(|prefix| line.starts_with(prefix)) { self.stage = "saving".into(); }
            // The archive skips a video even when its file was deleted since; the UI offers to download it again.
            if line.contains("has already been recorded in the archive") { self.archived += 1; }
            // Keep diagnostic output bounded even for long playlists.
            if self.log.len() >= 100 { self.log.remove(0); }
            self.log.push(line.chars().take(2000).collect());
        }
    }
}

#[cfg(test)]
mod tests {
    #[test]
    fn language_preferences_are_backward_compatible_and_keep_legacy_archives() {
        let options = super::Options::default();
        let mut value = serde_json::to_value(&options).unwrap();
        for key in ["audioFormatId","audioLanguage","subtitleLanguages","subtitleAuto","sourceSize"] { value.as_object_mut().unwrap().remove(key); }
        let restored: super::Options = serde_json::from_value(value).unwrap();
        assert_eq!(restored.subtitle_languages,vec!["ru","en"]);assert!(restored.subtitle_auto);
        assert!(restored.audio_language.is_empty() && restored.audio_format_id.is_empty());
        assert_eq!(restored.archive_path(std::path::Path::new(".")),options.archive_path(std::path::Path::new(".")));
    }

    #[test]
    fn requested_audio_and_subtitles_are_separate_safe_arguments() {
        let options=super::Options{audio_language:"ja".into(),format_id:"v137".into(),subtitle_languages:vec!["ja".into(),"es-419".into()],
            subtitles:true,subtitle_auto:false,..super::Options::default()};
        options.validate().unwrap();
        let args=options.args("https://example.com/video",std::path::Path::new("."));
        assert!(args.windows(2).any(|p| p[0]=="-f" && p[1]=="v137+(bestaudio[language=ja]/bestaudio[language^=ja-])"));
        assert!(args.windows(2).any(|p| p[0]=="--sub-langs" && p[1]=="ja,es-419"));
        assert!(!args.iter().any(|arg| arg=="--write-auto-subs"));
        for bad in ["--exec","en]/best","en,ru","en.*","en\nru"] {
            assert!(super::Options{audio_language:bad.into(),..super::Options::default()}.validate().is_err());
            assert!(super::Options{subtitle_languages:vec![bad.into()],..super::Options::default()}.validate().is_err());
        }
        for id in ["140+--exec","--exec"] { assert!(super::Options{audio_format_id:id.into(),..super::Options::default()}.validate().is_err()); }
    }

    #[test]
    fn language_contracts_and_exact_audio_separate_archives_without_estimate_pollution() {
        let base=super::Options::default();let dir=std::path::Path::new(".");
        let original=base.archive_path(dir);
        assert_ne!(original,super::Options{audio_language:"ja".into(),..base.clone()}.archive_path(dir));
        assert_ne!(original,super::Options{audio_format_id:"a140".into(),..base.clone()}.archive_path(dir));
        let mut changed=base.clone();changed.source_size=Some(crate::download_details::SourceSize{url:"https://example.com".into(),bytes:42,approximate:true,complete:true});
        assert_eq!(original,changed.archive_path(dir));
        let audio=super::Options{quality:"mp3".into(),audio_format_id:"a140".into(),..base};assert_eq!(audio.format_selector(),"a140");
    }
    use super::*;
    #[test] fn smart_folders_preserve_playlist_grouping() {
        for (rule, prefix) in [("author", "%(uploader,channel|Unknown author)s/"), ("date", "%(upload_date>%Y-%m|Unknown date)s/"), ("playlist", "%(playlist_title|Single videos)s/")] {
            let options = Options { folder_rule: rule.into(), ..Default::default() };
            options.validate().unwrap();
            let args = options.args("https://example.com/video", Path::new("/tmp"));
            assert!(args.iter().any(|arg| arg.starts_with(prefix)));
        }
        let options = Options { folder_rule: "playlist".into(), playlist: true, ..Default::default() };
        let args = options.args("https://example.com/list", Path::new("/tmp"));
        let template = args.iter().find(|arg| arg.contains("%(playlist_index)")).unwrap();
        assert_eq!(template.matches("%(playlist_title)").count(), 1);
    }
    #[test] fn progress_keeps_the_time_left_until_the_file_is_finished() {
        let mut job = Job { status: "running".into(), ..Job::default() };
        job.consume(r#"DEVI_PROGRESS:{"status":"downloading","downloaded_bytes":50,"total_bytes":100,"speed":1048576,"eta":42}"#);
        assert_eq!((job.percent.round() as u32, job.eta), (50, 42));
        job.consume(r#"DEVI_PROGRESS:{"status":"finished","downloaded_bytes":100,"total_bytes":100}"#);
        assert_eq!(job.eta, 0);
    }
    #[test] fn saved_items_remember_their_archive_key() {
        let mut job = Job { id: 1, url: String::new(), options: Options::default(), status: "running".into(), percent: 0.0, speed: String::new(),
            file: String::new(), log: vec![], scheduled_at: None, auto_retry: false, retry_attempts: 0, archived: 0, healed: vec![], downloads: vec![], bytes: 0, duration: 0.0, channel: String::new(), live: false, live_since: 0, live_limit: 0, recording: String::new(), stop_requested: false, repeat_at: 0, pid: None, pids: vec![],
            hidden_in_queue: false, hidden_in_library: false, library_parent: None, completed_at: 0, eta: 0, stage: String::new() };
        job.consume("DEVI_CHANNEL:jawed");
        job.consume("DEVI_CHANNEL:");
        assert_eq!(job.channel, "jawed");
        job.consume("DEVI_KEY:Youtube abc");
        job.consume(r#"DEVI_FILE:"/music/One.mp3""#);
        job.consume("DEVI_KEY:Youtube def");
        job.consume(r#"DEVI_FILE:"/music/Two.mp3""#);
        assert_eq!(job.downloads, [["youtube abc".to_string(), "/music/One.mp3".to_string()], ["youtube def".to_string(), "/music/Two.mp3".to_string()]]);
        assert_eq!(job.file, "/music/Two.mp3");
        let gone: HashSet<String> = ["youtube abc".to_string()].into();
        assert_eq!(prune_archive("youtube abc\nyoutube def\n", &gone).as_deref(), Some("youtube def\n"));
        assert_eq!(prune_archive("youtube def\n", &gone), None);
    }
    #[test] fn live_streams_name_the_file_they_record_into() {
        let a = Options::default().args("https://example.com/live", std::path::Path::new("/tmp"));
        assert!(a.iter().any(|arg| arg == "before_dl:DEVI_LIVE:%(is_live)s %(filename)j"));
        let mut job = Job { id: 1, url: String::new(), options: Options::default(), status: "running".into(), percent: 0.0, speed: String::new(),
            file: String::new(), log: vec![], scheduled_at: None, auto_retry: false, retry_attempts: 0, archived: 0, healed: vec![], downloads: vec![], bytes: 0, duration: 0.0, channel: String::new(), live: false, live_since: 0, live_limit: 0, recording: String::new(), stop_requested: false, repeat_at: 0, pid: None, pids: vec![],
            hidden_in_queue: false, hidden_in_library: false, library_parent: None, completed_at: 0, eta: 0, stage: String::new() };
        job.consume(r#"DEVI_LIVE:False "/video/clip.mp4""#);
        job.consume(r#"DEVI_LIVE:NA "/video/clip.mp4""#);
        assert!(!job.live && job.recording.is_empty());
        job.consume(r#"DEVI_LIVE:True "/video/Channel 2 Live  2026-09-25 19_18 [playlist].mp4""#);
        assert!(job.live);
        assert_eq!(job.recording, "/video/Channel 2 Live  2026-09-25 19_18 [playlist].mp4");
        assert!(job.log.is_empty());
        job.live_since = 5;
        job.stop_requested = true;
        job.forget_recording();
        assert!(!job.live && job.recording.is_empty() && job.live_since == 0 && !job.stop_requested);
    }
    #[test] fn archive_skips_are_counted() {
        let mut job = Job { id: 1, url: String::new(), options: Options::default(), status: "running".into(), percent: 0.0, speed: String::new(),
            file: String::new(), log: vec![], scheduled_at: None, auto_retry: false, retry_attempts: 0, archived: 0, healed: vec![], downloads: vec![], bytes: 0, duration: 0.0, channel: String::new(), live: false, live_since: 0, live_limit: 0, recording: String::new(), stop_requested: false, repeat_at: 0, pid: None, pids: vec![],
            hidden_in_queue: false, hidden_in_library: false, library_parent: None, completed_at: 0, eta: 0, stage: String::new() };
        job.consume("[download] Song one has already been recorded in the archive");
        job.consume("[download] Downloading item 2 of 2");
        job.consume("[download] Song two has already been recorded in the archive");
        assert_eq!(job.archived, 2);
        assert!(job.file.is_empty());
    }
    #[test] fn proxy_accepts_known_schemes_only() {
        assert_eq!(parse_proxy("  ").unwrap(), "");
        assert_eq!(parse_proxy("socks5://127.0.0.1:1080/").unwrap(), "socks5://127.0.0.1:1080");
        assert_eq!(parse_proxy("http://user:pass@proxy.example:8080").unwrap(), "http://user:pass@proxy.example:8080");
        for bad in ["127.0.0.1:1080", "ftp://proxy:21", "socks5://", "http://proxy:8080/path", "http://proxy:8080?x=1", "socks5://host:1080 --exec x"] {
            assert!(parse_proxy(bad).is_err(), "{bad}");
        }
    }
    #[test] fn urls_deduplicate_without_losing_case() {
        assert_eq!(parse_urls("example.com/A https://example.com/A https://example.com/a").unwrap().len(), 2);
        assert!(parse_urls("file:///tmp/a").is_err());
        assert!(parse_urls("").is_err());
        assert!(parse_urls("https://user:pass@example.com").is_err());
    }
    #[test] fn args_preserve_spaces_and_metacharacters() {
        let o = Options { folder: "/tmp/my media & clips".into(), quality: "wav".into(), ..Default::default() };
        let a = o.args("https://example.com/?a=1&b=2", std::path::Path::new("/tmp"));
        assert!(a.contains(&o.folder));
        assert!(a.contains(&"wav".into()));
        assert_eq!(&a[a.len()-2], "--");
        assert_eq!(&a[a.len()-1], "https://example.com/?a=1&b=2");
    }
    #[test] fn archive_is_per_format() {
        let o = Options::default();
        let dir = Path::new("/tmp");
        let archive = o.archive_path(dir);
        let args = o.args("https://example.com", dir);
        assert!(args.windows(2).any(|a| a[0] == "--download-archive" && a[1] == archive.to_string_lossy()));
        assert!(args.contains(&"--no-quiet".to_string()));
        assert_ne!(archive, Options { container: "mkv".into(), ..o.clone() }.archive_path(dir));
        assert_ne!(archive, Options { folder: "/another".into(), ..o.clone() }.archive_path(dir));
        assert_ne!(archive, Options { subtitles: true, ..o.clone() }.archive_path(dir));
        assert_eq!(archive, Options { cookies: "private.txt".into(), rate_mbps: 10, ..o }.archive_path(dir));
    }
    #[test] fn playlist_items_chapters_and_browser_cookies_are_argv_values() {
        let o = Options { playlist: true, playlist_items: "2".into(), split_chapters: true,
            cookies_browser: "firefox".into(), ..Default::default() };
        o.validate().unwrap();
        let a = o.args("https://music.youtube.com/playlist?list=abc", std::path::Path::new("/tmp"));
        assert!(a.windows(2).any(|v| v == ["--playlist-items", "1:2"]));
        assert!(a.contains(&"--split-chapters".into()));
        assert!(a.windows(2).any(|v| v == ["--cookies-from-browser", "firefox"]));
        assert!(!a.contains(&"--cookies".into()));
        let selected = Options { playlist_items: "1-10,15".into(), ..o.clone() };
        assert!(selected.args("https://example.com", std::path::Path::new("/tmp")).contains(&"1-10,15".into()));
        // A single place written as a range stays that one place (a watched playlist's new video), not "the first N".
        let one = Options { playlist_items: "37-37".into(), ..o.clone() };
        one.validate().unwrap();
        assert!(one.args("https://example.com", std::path::Path::new("/tmp")).windows(2).any(|v| v == ["--playlist-items", "37-37"]));
    }
    #[test] fn invalid_playlist_and_mixed_cookie_sources_are_rejected() {
        let o = Options { playlist: true, playlist_items: "1-2;--exec".into(), ..Default::default() };
        assert!(o.validate().is_err());
        let o = Options { cookies: "cookies.txt".into(), cookies_browser: "chrome".into(), ..Default::default() };
        assert!(o.validate().is_err());
    }
    #[test] fn old_options_load_with_new_fields_disabled() {
        let json = r#"{"folder":"/tmp","quality":"mp3","playlist":false,"subtitles":false,"sponsorblock":false,"archive":false,"cookies":"","rateMbps":0}"#;
        let o: Options = serde_json::from_str(json).unwrap();
        assert!(o.playlist_items.is_empty());
        assert!(!o.split_chapters);
        assert!(o.cookies_browser.is_empty());
        assert!(o.download_engine.is_empty() && o.gallery_items.is_empty() && o.gallery_fingerprint.is_empty());
    }
    #[test] fn gallery_selections_are_explicit_bounded_and_cannot_inherit_video_operations() {
        let o=Options{download_engine:"gallery-dl".into(),gallery_items:vec![2,1],gallery_fingerprint:"a".repeat(64),..Default::default()};
        o.validate().unwrap();
        for items in [vec![],vec![0],vec![201],vec![1,1]] { assert!(Options{gallery_items:items,..o.clone()}.validate().is_err()); }
        assert!(Options{gallery_fingerprint:"not-a-preview".into(),..o.clone()}.validate().is_err());
        assert!(Options{download_engine:String::new(),..o.clone()}.validate().is_err());
        assert!(Options{playlist:true,..o.clone()}.validate().is_err());
        assert!(Options{format_id:"137".into(),..o.clone()}.validate().is_err());
        assert!(Options{download_engine:"arbitrary-program".into(),..o}.validate().is_err());
    }
    #[test] fn mobile_profile_reencodes_video_to_mp4() {
        let mkv = Options { container: "mkv".into(), ..Default::default() }.args("https://example.com/v", std::path::Path::new("/tmp"));
        assert!(mkv.windows(2).any(|pair| pair == ["--merge-output-format", "mkv"]) && !mkv.contains(&"-S".to_string()));
        let mp4 = Options::default().args("https://example.com/v", std::path::Path::new("/tmp"));
        assert!(mp4.windows(2).any(|pair| pair == ["--merge-output-format", "mp4"]));
        assert!(mp4.windows(2).any(|pair| pair == ["-S", "res,vcodec:h264,acodec:m4a"]));
        let webm = Options { container: "webm".into(), ..Default::default() }.args("https://example.com/v", std::path::Path::new("/tmp"));
        assert!(webm.windows(2).any(|pair| pair == ["--merge-output-format", "webm"]));
        assert!(webm.windows(2).any(|pair| pair == ["-S", "res,acodec:opus"]));
        assert!(Options { container: "avi".into(), ..Default::default() }.validate().is_err());
        let o = Options { profile: "mobile".into(), quality: "720".into(), ..Default::default() };
        o.validate().unwrap();
        let args = o.args("https://example.com/video", std::path::Path::new("/tmp"));
        assert!(args.windows(2).any(|pair| pair == ["--merge-output-format", "mp4"]));
        assert!(args.windows(2).any(|pair| pair == ["--recode-video", "mp4"]));
    }
    #[test] fn exact_format_uses_selected_video_and_audio() {
        let o = Options { format_id: "137".into(), format_has_audio: false, ..Default::default() };
        o.validate().unwrap();
        let args = o.args("https://example.com/video", std::path::Path::new("/tmp"));
        assert!(args.windows(2).any(|part| part == ["-f", "137+bestaudio/best"]));
        let audio = Options { quality: "mp3".into(), format_id: "251".into(), ..Default::default() };
        assert!(audio.args("https://example.com/video", std::path::Path::new("/tmp"))
            .windows(2).any(|part| part == ["-f", "251"]));
        assert!(Options { format_id: "bad;echo".into(), ..o }.validate().is_err());
    }
    #[test] fn opus_takes_the_sites_own_stream_with_tags_and_cover() {
        let o = Options { quality: "opus".into(), ..Default::default() };
        o.validate().unwrap();
        assert!(o.audio_only());
        let args = o.args("https://example.com/video", std::path::Path::new("/tmp"));
        assert!(args.windows(2).any(|part| part == ["-f", "bestaudio[acodec^=opus]/bestaudio/best"]));
        assert!(args.windows(2).any(|part| part == ["--audio-format", "opus"]));
        assert!(args.iter().any(|part| part == "--embed-thumbnail"));
        assert!(!args.iter().any(|part| part == "--audio-quality" || part == "--merge-output-format"));
        assert_eq!(Options { format_id: "251".into(), ..o }.format_selector(), "251");
    }
    #[test] fn clip_and_organization_arguments_are_validated() {
        let o = Options { clip_start: Some(12.5), clip_end: Some(27.0), clip_format: "gif".into(),
            folder_rule: "source".into(), name_rule: "date".into(), ..Default::default() };
        o.validate().unwrap();
        let args = o.args("https://example.com/video", std::path::Path::new("/tmp"));
        assert!(args.windows(2).any(|pair| pair == ["--download-sections", "*12.500-27.000"]));
        assert!(args.iter().any(|part| part.contains("%(extractor_key)s/") && part.contains("clip 12.5-27.0")));
        assert!(!args.iter().any(|part| part == "--download-archive"));
        assert!(Options { clip_end: Some(80.0), ..o.clone() }.validate().is_err());
        assert!(Options { playlist: true, ..o.clone() }.validate().is_err());
        assert!(Options { quality: "mp3".into(), ..o }.validate().is_err());
    }
    #[test] fn the_default_folder_is_always_a_full_path() {
        assert!(download_dir().is_absolute());
        assert!(Options::default().validate().is_ok());
    }
    #[test] fn media_server_layout() {
        let video = Options { folder_rule: "server".into(), ..Default::default() };
        video.validate().unwrap();
        let args = video.args("https://example.com/video", std::path::Path::new("/tmp"));
        let output = args.windows(2).filter(|pair| pair[0] == "-o").map(|pair| pair[1].clone()).collect::<Vec<_>>();
        assert!(output[1].starts_with("%(channel,uploader|Unknown channel)s/Season %(upload_date>%Y|0000)s/"), "{output:?}");
        assert!(output[1].ends_with(" - %(title)s [%(id)s].%(ext)s"));
        assert_eq!(output[0], format!("thumbnail:{}-thumb.%(ext)s", output[1].trim_end_matches(".%(ext)s")));
        assert!(args.iter().any(|part| part == "--write-info-json"));
        let music = Options { folder_rule: "server".into(), quality: "mp3".into(), playlist: true, ..Default::default() };
        let args = music.args("https://example.com/album", std::path::Path::new("/tmp"));
        assert!(args.iter().any(|part| part == "%(artist,creator,uploader|Unknown artist)s/%(album,playlist_title|Singles)s/%(playlist_index&{:02d} - |)s%(track,title)s.%(ext)s"));
        assert!(!args.iter().any(|part| part == "--write-info-json"));
        assert!(args.windows(2).any(|pair| pair == ["--parse-metadata", "%(playlist_index)s:%(track_number)s"]));
        assert!(args.iter().any(|part| part.starts_with("ThumbnailsConvertor+FFmpeg_o:") && part.contains("crop=")));
    }
    #[test] fn progress_is_not_completion() {
        let mut j = Job { id: 1, url: String::new(), options: Options::default(), status: "running".into(),
            percent: 0.0, speed: String::new(), file: String::new(), log: vec![], scheduled_at: None, auto_retry: false, retry_attempts: 0, archived: 0, healed: vec![], downloads: vec![], bytes: 0, duration: 0.0, channel: String::new(), live: false, live_since: 0, live_limit: 0, recording: String::new(), stop_requested: false, repeat_at: 0, pid: None, pids: vec![], hidden_in_queue: false, hidden_in_library: false, library_parent: None, completed_at: 0, eta: 0, stage: String::new() };
        j.consume(r#"DEVI_PROGRESS:{"downloaded_bytes":100,"total_bytes":100,"speed":1048576}"#);
        assert_eq!(j.percent, 100.0);
        assert_eq!(j.status, "running");
        j.consume(r#"DEVI_FILE:"/tmp/a b.mkv""#);
        assert_eq!(j.file, "/tmp/a b.mkv");
        for _ in 0..150 { j.consume("diagnostic"); }
        assert_eq!(j.log.len(), 100);
    }
}
