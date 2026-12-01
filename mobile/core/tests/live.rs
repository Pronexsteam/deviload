//! One pass over the real services, as the app makes it: the home feed, a search, one song through the relay
//! and its lyrics. Ignored by default (it needs the network and asks YouTube for one song); run it by hand with
//! `cargo test --test live -- --ignored --nocapture`. Prints counts and titles only, never addresses or tokens.
use devil_music_core::*;
use std::{future::Future, sync::Arc, task::{Context, Poll, Wake, Waker}};

struct Noop;
impl Wake for Noop { fn wake(self: Arc<Self>) {} }

fn block_on<F: Future>(future: F) -> F::Output {
    let waker = Waker::from(Arc::new(Noop));
    let mut context = Context::from_waker(&waker);
    let mut future = std::pin::pin!(future);
    loop {
        if let Poll::Ready(value) = future.as_mut().poll(&mut context) { return value; }
        std::thread::sleep(std::time::Duration::from_millis(10));
    }
}

#[test]
#[ignore]
fn home_search_stream_and_lyrics() {
    let dir = tempfile_dir();
    start(dir.clone()).unwrap();
    let home = block_on(home_feed("en".into(), false)).expect("home feed");
    println!("home: {} shelves; first: {:?}", home.shelves.len(), home.shelves.first().map(|shelf| (&shelf.title, shelf.items.len())));
    assert!(!home.shelves.is_empty());

    let ideas = block_on(suggestions("daft pu".into(), "en".into())).expect("suggestions");
    println!("suggestions: {ideas:?}");

    let page = block_on(search("Daft Punk Get Lucky".into(), SearchFilter::Songs, "en".into(), None)).expect("search");
    let song = page.shelves.iter().flat_map(|shelf| &shelf.items).find(|item| item.kind == ItemKind::Song).expect("a song").clone();
    println!("song: {} / {:?} / {:?}s", song.title, song.artists, song.duration_seconds);

    let found = block_on(stream(song.id.clone(), false)).expect("stream");
    assert!(found.url.starts_with("http://127.0.0.1:"));
    let response = reqwest::blocking::Client::new().get(&found.url).header("Range", "bytes=0-1023").send().expect("relay answers");
    println!("relay: HTTP {} {:?}, loudness {:?}, length {:?} ms (catalog {:?} s)", response.status(), response.headers().get("content-type"), found.loudness_db, found.duration_ms, song.duration_seconds);
    if let (Some(ms), Some(seconds)) = (found.duration_ms, song.duration_seconds) { assert!((ms as i64 - seconds as i64 * 1000).abs() < 3000); }
    assert!(response.status().is_success());

    // Save the same song on the "phone" and find it among the downloads.
    struct Watch(std::sync::Mutex<Option<Option<String>>>, std::sync::atomic::AtomicU64);
    struct Shared(Arc<Watch>);
    impl DownloadObserver for Shared {
        fn progress(&self, _id: String, received: u64, _total: u64) { self.0.1.store(received, std::sync::atomic::Ordering::Relaxed); }
        fn finished(&self, _id: String, error: Option<String>) { *self.0.0.lock().unwrap() = Some(error); }
    }
    let watch = Arc::new(Watch(Default::default(), Default::default()));
    set_download_observer(Box::new(Shared(watch.clone())));
    assert!(block_on(download(song.clone())).expect("queued"));
    let started = std::time::Instant::now();
    while watch.0.lock().unwrap().is_none() && started.elapsed().as_secs() < 120 { std::thread::sleep(std::time::Duration::from_millis(200)); }
    let outcome = watch.0.lock().unwrap().clone();
    println!("download: {outcome:?}, {} bytes reported", watch.1.load(std::sync::atomic::Ordering::Relaxed));
    assert_eq!(outcome, Some(None));
    let saved = block_on(downloads()).unwrap();
    let entry = saved.iter().find(|entry| entry.item.id == song.id && std::path::Path::new(&entry.file_path).is_file()).expect("saved");
    println!("saved file length: {:?} ms", entry.duration_ms);
    if let (Some(file_ms), Some(stream_ms)) = (entry.duration_ms, found.duration_ms) { assert!((file_ms as i64 - stream_ms as i64).abs() < 1500); }
    assert!(block_on(offline_file(song.id.clone())).unwrap().is_some());
    assert!(block_on(remove_download(song.id.clone())).unwrap());

    let page = block_on(home_page("en".into(), false, true)).expect("home page");
    for shelf in &page.shelves { println!("home shelf {:?}: {:?} ({} cards)", shelf.kind, shelf.title, shelf.items.len()); }
    assert!(!page.shelves.iter().any(|shelf| shelf.more.as_ref().is_some_and(|link| link.id.starts_with("FEmusic_new_releases"))));

    let words = block_on(lyrics(song.title.clone(), song.artists.first().cloned().unwrap_or_default(), song.duration_seconds.unwrap_or(0) as f64)).expect("lyrics");
    println!("lyrics: {:?} lines, plain: {}", words.as_ref().map(|l| l.lines.len()), words.as_ref().is_some_and(|l| l.plain.is_some()));
}

fn tempfile_dir() -> String {
    let dir = std::env::temp_dir().join("devil-music-core-live");
    std::fs::create_dir_all(&dir).unwrap();
    dir.to_string_lossy().into_owned()
}

/// One song by search, through the same calls the app makes: `PROBE="title artist" cargo test --test live probe -- --ignored --nocapture`.
#[test]
#[ignore]
fn probe() {
    start(tempfile_dir()).unwrap();
    let query = std::env::var("PROBE").unwrap_or_else(|_| "Odnogo DJ BRATT".into());
    let page = block_on(search(query, SearchFilter::Songs, "en".into(), None)).expect("search");
    let song = page.shelves.iter().flat_map(|shelf| &shelf.items).find(|item| item.kind == ItemKind::Song).expect("a song").clone();
    println!("song: {} / {:?} / {:?}s / video {:?}", song.title, song.artists, song.duration_seconds, song.video_id);
    match block_on(stream(song.id.clone(), false)) {
        Ok(found) => {
            let response = reqwest::blocking::Client::new().get(&found.url).header("Range", "bytes=0-1023").send().expect("relay answers");
            println!("stream ok: relay HTTP {}, length {:?} ms", response.status(), found.duration_ms);
            // What AVPlayer asks first: two bytes, then the tail, then everything.
            let client = reqwest::blocking::Client::new();
            for range in ["bytes=0-1", "bytes=0-"] {
                let answer = client.get(&found.url).header("Range", range).send().expect("relay");
                let status = answer.status();
                let headers = format!("{:?} {:?} {:?}", answer.headers().get("content-range"), answer.headers().get("content-length"), answer.headers().get("accept-ranges"));
                let size = answer.bytes().map(|b| b.len()).unwrap_or(0);
                println!("{range}: HTTP {status} {headers} body {size}");
            }
            let head = client.head(&found.url).send().expect("relay");
            println!("HEAD: HTTP {} {:?}", head.status(), head.headers().get("content-length"));
        }
        Err(error) => println!("stream failed: {error:?}"),
    }
    match block_on(clip_for_song(song.clone(), "en".into())) {
        Ok(Some(video)) => match block_on(clip_stream(video.clone(), 720)) {
            Ok(clip) => {
                println!("clip: hls {}, fallback relay {}, {}x{}", clip.hls_url.is_some(), clip.url.is_some(), clip.width, clip.height);
                if let Some(hls) = &clip.hls_url { check_hls(hls, &clip.user_agent); }
                let fallback = clip.url.clone().or_else(|| clip_fallback(video.clone()).ok().flatten().and_then(|found| found.url));
                if let Some(url) = fallback {
                    let answer = reqwest::blocking::Client::new().get(&url).header("Range", "bytes=0-1023").send().expect("relay");
                    println!("clip fallback: relay HTTP {} {:?}", answer.status(), answer.headers().get("content-type"));
                    release_clip(url);
                }
            }
            Err(error) => println!("clip stream failed: {error:?}"),
        },
        Ok(None) => println!("clip: none for this song"),
        Err(error) => println!("clip lookup failed: {error:?}"),
    }
    // Lyrics, with word timing from the line lyrics or else Better Lyrics / Unison.
    let artist = song.artists.first().cloned().unwrap_or_default();
    let length = song.duration_seconds.unwrap_or(0) as f64;
    if let Ok(Some(found)) = block_on(lyrics(song.title.clone(), artist.clone(), length)) {
        let worded = found.lines.iter().filter(|line| !line.words.is_empty()).count();
        println!("lyrics: {} lines, {worded} with words", found.lines.len());
        if worded == 0 {
            match block_on(word_lyrics(song.title.clone(), artist, length, Some(song.id.clone()), found.plain.clone(), found.lines.clone())) {
                Ok(Some(lines)) => println!("word lyrics: {} lines, {} with words", lines.len(), lines.iter().filter(|line| !line.words.is_empty()).count()),
                Ok(None) => println!("word lyrics: none"),
                Err(error) => println!("word lyrics failed: {error:?}"),
            }
        }
    }
}

/// The HLS master playlist and its first video variant, fetched as AVPlayer would: once with the client's agent,
/// once with none (counts and statuses only).
fn check_hls(master: &str, agent: &str) {
    let client = reqwest::blocking::Client::new();
    for (label, ua) in [("agent", agent), ("no agent", "")] {
        let mut request = client.get(master);
        if !ua.is_empty() { request = request.header("User-Agent", ua); }
        let answer = request.send().expect("master");
        let status = answer.status();
        let text = answer.text().unwrap_or_default();
        let variants: Vec<&str> = text.lines().filter(|line| !line.starts_with('#') && !line.trim().is_empty()).collect();
        let streams: Vec<&str> = text.lines().filter(|line| line.starts_with("#EXT-X-STREAM-INF")).collect();
        println!("hls master ({label}): HTTP {status}, {} variants; first: {:?}", variants.len(), streams.first().map(|line| line.chars().take(160).collect::<String>()));
        if let Some(variant) = variants.first() {
            let mut request = client.get(*variant);
            if !ua.is_empty() { request = request.header("User-Agent", ua); }
            let answer = request.send().expect("variant");
            let status = answer.status();
            let text = answer.text().unwrap_or_default();
            let segments: Vec<&str> = text.lines().filter(|line| !line.starts_with('#') && !line.trim().is_empty()).collect();
            println!("hls variant ({label}): HTTP {status}, {} segments, map {}", segments.len(), text.contains("#EXT-X-MAP"));
            if let Some(segment) = segments.first() {
                let mut request = client.get(*segment).header("Range", "bytes=0-1023");
                if !ua.is_empty() { request = request.header("User-Agent", ua); }
                println!("hls segment ({label}): HTTP {}", request.send().map(|r| r.status().as_u16()).unwrap_or(0));
            }
        }
    }
}
