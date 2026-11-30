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
    println!("relay: HTTP {} {:?}, loudness {:?}", response.status(), response.headers().get("content-type"), found.loudness_db);
    assert!(response.status().is_success());

    let words = block_on(lyrics(song.title.clone(), song.artists.first().cloned().unwrap_or_default(), song.duration_seconds.unwrap_or(0) as f64)).expect("lyrics");
    println!("lyrics: {:?} lines, plain: {}", words.as_ref().map(|l| l.lines.len()), words.as_ref().is_some_and(|l| l.plain.is_some()));
}

fn tempfile_dir() -> String {
    let dir = std::env::temp_dir().join("devil-music-core-live");
    std::fs::create_dir_all(&dir).unwrap();
    dir.to_string_lossy().into_owned()
}
