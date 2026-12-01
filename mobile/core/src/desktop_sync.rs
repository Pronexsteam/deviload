//! Syncing the library with desktop Devil Music over the home Wi-Fi (desktop `src-tauri/src/music_sync.rs`). The
//! desktop shows a QR code `devilmusic://sync?host=<LAN address:port>&token=<64 hex>`; the app then reads the
//! desktop's music profile, merges it into its own library, and sends its liked songs and playlists back as a
//! collection, which the desktop adds without replacing anything. Only addresses of the local network are
//! accepted, and the token goes in a header, never in an address.
use std::{net::Ipv4Addr, time::Duration};

use crate::library;

/// Where and how to reach the desktop, from the QR code.
#[derive(Debug, PartialEq)]
pub(crate) struct Link { pub host: String, pub token: String }

fn private(address: Ipv4Addr) -> bool { address.is_private() || address.is_link_local() }

pub(crate) fn parse(link: &str) -> Result<Link, String> {
    const INVALID: &str = "This is not a Devil Music sync code.";
    let url = url::Url::parse(link.trim()).map_err(|_| INVALID)?;
    if url.scheme() != "devilmusic" || url.host_str() != Some("sync") { return Err(INVALID.into()); }
    let mut host = None;
    let mut token = None;
    for (key, value) in url.query_pairs() {
        match key.as_ref() {
            "host" => host = Some(value.into_owned()),
            "token" => token = Some(value.into_owned()),
            _ => {}
        }
    }
    let (host, token) = (host.ok_or(INVALID)?, token.ok_or(INVALID)?);
    let (address, port) = host.rsplit_once(':').ok_or(INVALID)?;
    let address: Ipv4Addr = address.parse().map_err(|_| INVALID)?;
    let port: u16 = port.parse().map_err(|_| INVALID)?;
    if !private(address) || port == 0 { return Err("The sync code must point to a computer on your home network.".into()); }
    if token.len() != 64 || !token.bytes().all(|b| b.is_ascii_hexdigit()) { return Err(INVALID.into()); }
    Ok(Link { host: format!("{address}:{port}"), token })
}

/// What one sync moved.
#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct SyncSummary {
    /// From the computer: liked songs, playlists and saved albums in its profile.
    pub received_liked: u32,
    pub received_playlists: u32,
    pub received_collections: u32,
    pub snapshot: library::LibrarySnapshot,
}

fn failure(error: reqwest::Error) -> String {
    if error.is_timeout() || error.is_connect() { "The computer did not answer. Check that both are on the same Wi-Fi and the code is still shown.".into() }
    else { "The sync did not finish. Show a new code on the computer and try again.".into() }
}

fn status_failure(status: u16) -> String {
    match status {
        403 | 410 => "This code has expired. Show a new one on the computer.".into(),
        _ => "The sync did not finish. Show a new code on the computer and try again.".into(),
    }
}

/// The whole exchange; blocking (the caller runs it on its own thread).
pub(crate) fn run(link: &str) -> Result<SyncSummary, String> {
    let link = parse(link)?;
    let _ = rustls::crypto::ring::default_provider().install_default();
    let client = reqwest::blocking::Client::builder().no_proxy().connect_timeout(Duration::from_secs(6)).timeout(Duration::from_secs(30))
        .redirect(reqwest::redirect::Policy::none()).build().map_err(|_| "Could not start the sync")?;
    let base = format!("http://{}", link.host);
    let answer = client.get(format!("{base}/profile")).header("X-Sync-Token", &link.token).send().map_err(failure)?;
    if !answer.status().is_success() { return Err(status_failure(answer.status().as_u16())); }
    let profile = answer.text().map_err(failure)?;
    let summary = library::import(&profile, false)?;
    let collection = library::collection_document()?;
    let sent = client.post(format!("{base}/collection")).header("X-Sync-Token", &link.token).header("Content-Type", "application/json").body(collection).send().map_err(failure)?;
    if !sent.status().is_success() { return Err(status_failure(sent.status().as_u16())); }
    Ok(SyncSummary { received_liked: summary.liked, received_playlists: summary.playlists, received_collections: summary.collections, snapshot: summary.snapshot })
}

#[cfg(test)]
mod tests {
    use super::*;

    const TOKEN: &str = "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef";

    #[test]
    fn only_home_network_codes_with_a_full_token_are_accepted() {
        assert_eq!(parse(&format!("devilmusic://sync?host=192.168.1.20:51234&token={TOKEN}")).unwrap(), Link { host: "192.168.1.20:51234".into(), token: TOKEN.into() });
        assert!(parse(&format!("devilmusic://sync?host=10.0.0.5:80&token={TOKEN}")).is_ok());
        assert!(parse(&format!("devilmusic://sync?host=8.8.8.8:80&token={TOKEN}")).is_err(), "not the home network");
        assert!(parse(&format!("devilmusic://sync?host=example.com:80&token={TOKEN}")).is_err());
        assert!(parse("devilmusic://sync?host=192.168.1.20:5000&token=short").is_err());
        assert!(parse(&format!("https://evil.test/?host=192.168.1.20:5000&token={TOKEN}")).is_err());
        assert!(parse(&format!("devilmusic://sync?host=192.168.1.20&token={TOKEN}")).is_err());
    }

    /// A stand-in for the desktop's sync server: serves a profile, then takes a collection.
    #[test]
    fn a_sync_merges_the_desktop_profile_and_sends_the_collection_back() {
        use std::{io::{BufRead, BufReader, Read, Write}, net::TcpListener, thread};
        let _serial = crate::library::tests_serial();
        let dir = tempfile::tempdir().unwrap();
        library::reset_for_tests(dir.path());
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        let port = listener.local_addr().unwrap().port();
        let server = thread::spawn(move || {
            let mut bodies = Vec::new();
            for _ in 0..2 {
                let (mut stream, _) = listener.accept().unwrap();
                let mut reader = BufReader::new(stream.try_clone().unwrap());
                let mut first = String::new();
                reader.read_line(&mut first).unwrap();
                let mut length = 0;
                let mut token = String::new();
                loop {
                    let mut line = String::new();
                    reader.read_line(&mut line).unwrap();
                    if line.trim().is_empty() { break; }
                    let lower = line.to_ascii_lowercase();
                    if let Some(value) = lower.strip_prefix("content-length:") { length = value.trim().parse().unwrap(); }
                    if let Some(value) = lower.strip_prefix("x-sync-token:") { token = value.trim().to_owned(); }
                }
                assert_eq!(token, TOKEN);
                let mut body = vec![0; length];
                reader.read_exact(&mut body).unwrap();
                bodies.push(String::from_utf8(body).unwrap());
                let reply = if first.starts_with("GET /profile") {
                    r#"{"format":"devil-music-profile","version":3,"saved":{"favorites":[{"id":"abcdefghijk","kind":"song","title":"From the computer"}],"playlists":[],"collections":[]},"taste":{"entries":{}}}"#
                } else { "{}" };
                write!(stream, "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{reply}", reply.len()).unwrap();
            }
            bodies
        });
        // The loopback stands in for the home network here (the parser itself refuses it).
        let link = Link { host: format!("127.0.0.1:{port}"), token: TOKEN.into() };
        let _ = rustls::crypto::ring::default_provider().install_default();
        let client = reqwest::blocking::Client::builder().no_proxy().build().unwrap();
        let profile = client.get(format!("http://{}/profile", link.host)).header("X-Sync-Token", &link.token).send().unwrap().text().unwrap();
        let summary = library::import(&profile, false).unwrap();
        assert_eq!(summary.snapshot.liked[0].title, "From the computer");
        let sent = client.post(format!("http://{}/collection", link.host)).header("X-Sync-Token", &link.token).header("Content-Type", "application/json").body(library::collection_document().unwrap()).send().unwrap();
        assert!(sent.status().is_success());
        let bodies = server.join().unwrap();
        assert!(bodies[1].contains("devil-music-collection") && bodies[1].contains("abcdefghijk"));
    }
}
