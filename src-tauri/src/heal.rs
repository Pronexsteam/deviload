// Self-healing downloads: when yt-dlp fails in a way Deviload knows how to fix, the
// task is changed and queued again instead of ending in an error. Each fix is tried
// once per task, so a download never loops.
use crate::{download_recovery::{self, FailureKind}, model::Job};
use std::{
    path::Path, sync::atomic::{AtomicBool, AtomicU64, Ordering},
};

// Set when a task waits for a fresh yt-dlp; no new downloads start until it is done,
// because the executable cannot be replaced while it runs.
static UPDATE_WANTED: AtomicBool = AtomicBool::new(false);
static UPDATING: AtomicBool = AtomicBool::new(false);
static UPDATED_AT: AtomicU64 = AtomicU64::new(0);
static UPDATE_FAILED_AT: AtomicU64 = AtomicU64::new(0);
static UPDATE_STARTED: AtomicU64 = AtomicU64::new(0);
const UPDATE_EVERY: u64 = 6 * 3600;
const UPDATE_FAILURE_BACKOFF: u64 = 5 * 60;
// An update that hangs (no network, say) must not hold the queue for good.
const UPDATE_GIVES_UP: u64 = 180;
const WAIT_AFTER_LIMIT: u64 = 600;

#[derive(Debug, PartialEq)]
pub enum Fix {
    // Retry with the account signed in through Deviload.
    SignIn,
    // Retry with the standard quality choice instead of an exact stream.
    AnyFormat,
    // Update yt-dlp, then retry.
    UpdateEngine,
    // The site asked to slow down: retry once, later.
    Wait,
}

impl Fix {
    fn key(&self) -> &'static str {
        match self { Fix::SignIn => "sign-in", Fix::AnyFormat => "format", Fix::UpdateEngine => "update", Fix::Wait => "wait" }
    }
}

fn update_allowed(now: u64, last_success: u64, last_failure: u64) -> bool {
    now.saturating_sub(last_success) >= UPDATE_EVERY &&
        (last_failure == 0 || now.saturating_sub(last_failure) >= UPDATE_FAILURE_BACKOFF)
}

// What to try for a failed task, if anything. `signed_in` tells whether a Deviload sign-in exists.
pub fn plan(job: &Job, signed_in: bool, now: u64) -> Option<Fix> {
    if job.options.download_engine == "gallery-dl" { return None; }
    let log = download_recovery::attempt_detail(&job.log);
    let tried = |fix: &Fix| job.healed.iter().any(|key| key == fix.key());
    let has = |words: &[&str]| words.iter().any(|word| log.contains(word));
    let own_cookies = !job.options.cookies.is_empty() || !job.options.cookies_browser.is_empty();
    // A site that wants a signed-in account: a newer yt-dlp does not help, and the Deviload
    // sign-in holds YouTube cookies only. yt-dlp ends most errors with "please report this
    // issue" and "yt-dlp -U", so those words alone must not start an update.
    let needs_account = has(&["--cookies-from-browser or --cookies", "use --cookies", "empty media response", "login required", "log in to", "authentication"]);
    let youtube = url::Url::parse(&job.url).ok().and_then(|url| url.host_str().map(str::to_ascii_lowercase))
        .is_some_and(|host| host == "youtu.be" || host == "youtube.com" || host.ends_with(".youtube.com"));
    let failure = download_recovery::classify(&job.log);
    // Known rate/account/availability errors must never fall through to the
    // generic "please report this issue" update hint after their one fix failed.
    if failure == FailureKind::RateLimited { return (!tried(&Fix::Wait)).then_some(Fix::Wait); }
    if failure == FailureKind::Authentication {
        return (has(&["sign in to confirm", "confirm your age", "login required", "members-only", "join this channel", "private video"])
            && youtube && signed_in && !own_cookies && !tried(&Fix::SignIn)).then_some(Fix::SignIn);
    }
    if matches!(failure, FailureKind::Unavailable | FailureKind::Unsupported | FailureKind::Permission | FailureKind::Network) { return None; }
    let fixes = [
        (has(&["requested format is not available"]) && !job.options.format_id.is_empty(), Fix::AnyFormat),
        (has(&["unable to extract", "signature extraction failed", "n challenge solving failed", "nsig extraction failed",
            "http error 403", "requested format is not available", "please report this issue", "po token"])
            && !(needs_account && !youtube) && update_allowed(now,
                UPDATED_AT.load(Ordering::Relaxed), UPDATE_FAILED_AT.load(Ordering::Relaxed)), Fix::UpdateEngine),
    ];
    fixes.into_iter().find(|(applies, fix)| *applies && !tried(fix)).map(|(_, fix)| fix)
}

// Changes the task for the fix and queues it again.
pub fn apply(job: &mut Job, fix: &Fix, cookies: &Path, now: u64) {
    job.healed.push(fix.key().into());
    let note = match fix {
        Fix::SignIn => { job.options.cookies = cookies.to_string_lossy().into_owned(); "YouTube asked to sign in; trying again with your account" }
        Fix::AnyFormat => { job.options.format_id.clear(); job.options.format_has_audio = false; job.options.source_size = None; "that stream is gone; trying again with the usual quality choice" }
        Fix::UpdateEngine => { UPDATE_WANTED.store(true, Ordering::Relaxed); "yt-dlp looks outdated; updating it and trying again" }
        Fix::Wait => { job.scheduled_at = Some(now.saturating_add(WAIT_AFTER_LIMIT)); "The site asked to slow down; trying again in 10 minutes" }
    };
    job.status = "queued".into();
    job.percent = 0.0;
    job.speed.clear();
    job.file.clear();
    job.consume(&format!("Deviload: {note}"));
}

// True while new downloads must wait for yt-dlp to be replaced.
pub fn engine_update_pending(now: u64) -> bool {
    if UPDATING.load(Ordering::Relaxed) && now.saturating_sub(UPDATE_STARTED.load(Ordering::Relaxed)) > UPDATE_GIVES_UP {
        UPDATE_WANTED.store(false, Ordering::Relaxed);
        UPDATING.store(false, Ordering::Relaxed);
    }
    UPDATE_WANTED.load(Ordering::Relaxed) || UPDATING.load(Ordering::Relaxed)
}

// Called by the queue worker when nothing is downloading; runs the update once.
pub fn update_engine_when_idle(update: impl FnOnce() -> Result<(), String> + Send + 'static, now: u64) {
    if !UPDATE_WANTED.load(Ordering::Relaxed) || UPDATING.swap(true, Ordering::Relaxed) { return; }
    UPDATE_STARTED.store(now, Ordering::Relaxed);
    std::thread::spawn(move || {
        // A failed update still lets the task try once more with the old yt-dlp.
        if update().is_ok() {
            UPDATED_AT.store(now, Ordering::Relaxed);
            UPDATE_FAILED_AT.store(0, Ordering::Relaxed);
        } else {
            // A transient network failure is not a successful engine update.
            // Still back off briefly so separate failed tasks cannot storm it.
            UPDATE_FAILED_AT.store(now.max(1), Ordering::Relaxed);
        }
        UPDATE_WANTED.store(false, Ordering::Relaxed);
        UPDATING.store(false, Ordering::Relaxed);
    });
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::model::Options;

    fn failed(lines: &[&str]) -> Job {
        Job { id: 1, url: "https://www.youtube.com/watch?v=x".into(), options: Options::default(), status: "running".into(), percent: 40.0,
            speed: "2.0".into(), file: String::new(), log: lines.iter().map(|line| line.to_string()).collect(), scheduled_at: None,
            auto_retry: false, retry_attempts: 0, archived: 0, healed: vec![], downloads: vec![], bytes: 0, duration: 0.0, channel: String::new(), live: false, live_since: 0, live_limit: 0, recording: String::new(), stop_requested: false, repeat_at: 0, pid: None, pids: vec![], hidden_in_queue: false, hidden_in_library: false, library_parent: None, completed_at: 0, eta: 0, stage: String::new() }
    }

    #[test]
    fn a_site_asking_for_an_account_is_not_healed_with_youtube_cookies_or_an_update() {
        // The Instagram error from a real report: it names cookies and ends with "please report this issue".
        let mut job = failed(&["ERROR: [Instagram] DdnoZIluWmN: Instagram sent an empty media response. Check if this post is accessible in your browser without being logged-in. If it is not, then use --cookies-from-browser or --cookies for the authentication. Otherwise, if the post is accessible in browser without being logged-in, please report this issue on  https://github.com/yt-dlp/yt-dlp/issues?q= , filling out the appropriate issue template. Confirm you are on the latest version using  yt-dlp -U"]);
        job.url = "https://www.instagram.com/p/DdnoZIluWmN/".into();
        assert_eq!(plan(&job, true, UPDATE_EVERY), None);
        // A YouTube failure with the same closing words still gets the update.
        let youtube = failed(&["ERROR: [youtube] x: nsig extraction failed; please report this issue. Confirm you are on the latest version using yt-dlp -U"]);
        assert_eq!(plan(&youtube, true, UPDATE_EVERY), Some(Fix::UpdateEngine));
    }

    #[test]
    fn sign_in_is_used_once_and_only_when_it_exists() {
        let mut job = failed(&["ERROR: [youtube] x: Sign in to confirm you're not a bot. Use --cookies"]);
        assert_eq!(plan(&job, false, 0), None);
        assert_eq!(plan(&job, true, 0), Some(Fix::SignIn));
        apply(&mut job, &Fix::SignIn, Path::new("/data/youtube-cookies.txt"), 0);
        assert_eq!((job.status.as_str(), job.options.cookies.as_str()), ("queued", "/data/youtube-cookies.txt"));
        assert!(job.log.last().unwrap().starts_with("Deviload: "));
        // The same failure again: nothing more to try.
        job.log.push("ERROR: Sign in to confirm you're not a bot".into());
        assert_eq!(plan(&job, true, 0), None);
        // Cookies the user chose are left alone.
        let mut own = failed(&["Sign in to confirm your age"]);
        own.options.cookies_browser = "firefox".into();
        assert_eq!(plan(&own, true, 0), None);
    }

    #[test]
    fn a_missing_stream_falls_back_then_updates_the_engine() {
        let mut job = failed(&["ERROR: [youtube] x: Requested format is not available. Use --list-formats"]);
        job.options.format_id = "137".into();
        assert_eq!(plan(&job, false, UPDATE_EVERY), Some(Fix::AnyFormat));
        apply(&mut job, &Fix::AnyFormat, Path::new(""), 0);
        assert!(job.options.format_id.is_empty());
        assert_eq!(plan(&job, false, UPDATE_EVERY), Some(Fix::UpdateEngine));
        job.healed.push("update".into());
        assert_eq!(plan(&job, false, UPDATE_EVERY), None);
    }

    #[test]
    fn rate_limits_wait_and_unknown_errors_stay_errors() {
        let mut job = failed(&["ERROR: unable to download video data: HTTP Error 429: Too Many Requests"]);
        assert_eq!(plan(&job, true, 0), Some(Fix::Wait));
        apply(&mut job, &Fix::Wait, Path::new(""), 1000);
        assert_eq!(job.scheduled_at, Some(1000 + WAIT_AFTER_LIMIT));
        assert_eq!(plan(&failed(&["ERROR: Unsupported URL: https://example.com"]), true, UPDATE_EVERY), None);
        assert_eq!(plan(&failed(&["ERROR: [youtube] x: Video unavailable"]), true, UPDATE_EVERY), None);
    }

    #[test]
    fn a_failed_update_has_a_short_backoff_without_consuming_the_success_window() {
        let now = 100_000;
        assert!(update_allowed(now, 0, 0));
        assert!(!update_allowed(now + 299, 0, now));
        assert!(update_allowed(now + 300, 0, now));
        assert!(!update_allowed(now + 300, now, 0));
        assert!(update_allowed(now + UPDATE_EVERY, now, 0));
        assert!(!update_allowed(now - 1, 0, now));
    }

    #[test]
    fn facebook_rate_limit_does_not_claim_the_site_was_youtube() {
        let mut job = failed(&["ERROR: HTTP Error 429: Too Many Requests"]);
        job.url = "https://www.facebook.com/reel/1578198251014489".into();
        assert_eq!(plan(&job, false, 1000), Some(Fix::Wait));
        apply(&mut job, &Fix::Wait, Path::new(""), 1000);
        assert_eq!(job.scheduled_at, Some(1600));
        assert!(job.log.last().unwrap().contains("The site asked to slow down"));
        assert!(!job.log.last().unwrap().contains("YouTube"));
    }

    #[test]
    fn a_known_failure_never_falls_through_to_an_engine_update_hint() {
        for line in ["HTTP Error 429: Too Many Requests", "Sign in to confirm your age", "Unsupported URL", "Video unavailable", "No space left on device"] {
            let mut job = failed(&[&format!("ERROR: {line}; please report this issue")]);
            job.healed = vec!["wait".into(), "sign-in".into()];
            assert_eq!(plan(&job, true, UPDATE_EVERY), None, "{line}");
        }
    }

    #[test]
    fn earlier_attempts_do_not_override_the_latest_failure() {
        let job = failed(&["ERROR: HTTP Error 429: Too Many Requests", download_recovery::ATTEMPT_STARTED,
            "ERROR: [youtube] nsig extraction failed; please report this issue"]);
        assert_eq!(plan(&job, false, UPDATE_EVERY), Some(Fix::UpdateEngine));
    }
}
