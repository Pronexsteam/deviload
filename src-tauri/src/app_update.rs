//! New versions of the program, for the player that has no Tauri of its own: the same feed, the same key and the same
//! installer switches as Deviload's updater, so both kinds of copies follow one release.
use serde_json::{json, Value};
use std::io::{Read, Write};
use std::path::{Path, PathBuf};
use std::time::Duration;

const LARGEST: u64 = 900 * 1024 * 1024;
#[cfg(windows)]
const PLACE: &str = "windows-x86_64";
#[cfg(target_os = "macos")]
const PLACE: &str = if cfg!(target_arch = "aarch64") { "darwin-aarch64" } else { "darwin-x86_64" };
#[cfg(all(unix, not(target_os = "macos")))]
const PLACE: &str = "linux-x86_64";

fn settings() -> Result<Value, String> {
    let config: Value = serde_json::from_str(include_str!("../tauri.conf.json")).map_err(|_| "Invalid updater settings")?;
    Ok(config["plugins"]["updater"].clone())
}
fn numbers(version: &str) -> Option<[u64; 3]> {
    let mut parts = version.trim_start_matches('v').split(['-', '+']).next()?.split('.').map(|part| part.parse().ok());
    Some([parts.next()??, parts.next()??, parts.next()??])
}
/// The feed's version when it is newer than `own`.
fn offered(feed: &Value, own: &str, place: &str) -> Option<Value> {
    let version = feed["version"].as_str()?;
    if numbers(version)? <= numbers(own)? { return None; }
    let entry = &feed["platforms"][place];
    let (url, signature) = (entry["url"].as_str()?, entry["signature"].as_str()?);
    if !url.starts_with("https://github.com/Pronexsteam/deviload/releases/download/") { return None; }
    Some(json!({"version": version.trim_start_matches('v'), "notes": feed["notes"].as_str().filter(|notes| notes.starts_with("https://")).unwrap_or(""), "url": url, "signature": signature}))
}
fn client(proxy: &str, whole: Duration) -> Result<reqwest::blocking::Client, String> {
    const FAILED: &str = "Could not check for updates";
    let _ = rustls::crypto::ring::default_provider().install_default();
    let mut client = reqwest::blocking::Client::builder().user_agent(concat!("Deviload/", env!("CARGO_PKG_VERSION"))).timeout(whole).connect_timeout(Duration::from_secs(10));
    if !proxy.is_empty() { client = client.proxy(reqwest::Proxy::all(proxy).map_err(|_| FAILED)?); }
    client.build().map_err(|_| FAILED.into())
}
fn feed(proxy: &str) -> Result<Value, String> {
    let client = client(proxy, Duration::from_secs(20))?;
    for address in settings()?["endpoints"].as_array().into_iter().flatten().filter_map(Value::as_str) {
        if let Some(feed) = client.get(address).send().ok().and_then(|answer| answer.error_for_status().ok()).and_then(|answer| answer.json::<Value>().ok()) { return Ok(feed); }
    }
    Err("Could not check for updates".into())
}
fn genuine(bytes: &[u8], signature: &str, key: &str) -> Result<(), String> {
    use base64::Engine;
    const BAD: &str = "The update did not pass the signature check";
    let text = |value: &str| base64::engine::general_purpose::STANDARD.decode(value).ok().and_then(|bytes| String::from_utf8(bytes).ok()).ok_or(BAD);
    let key = minisign_verify::PublicKey::decode(&text(key)?).map_err(|_| BAD)?;
    let signature = minisign_verify::Signature::decode(&text(signature)?).map_err(|_| BAD)?;
    key.verify(bytes, &signature, true).map_err(|_| BAD.into())
}
/// Downloads the installer into a folder of its own and gives it back only when its signature is right.
fn fetch(own: &str, proxy: &str, told: &dyn Fn(f64)) -> Result<PathBuf, String> {
    const FAILED: &str = "Could not download the update";
    let found = offered(&feed(proxy)?, own, PLACE).ok_or("No new version")?;
    let url = found["url"].as_str().unwrap_or("");
    let mut answer = client(proxy, Duration::from_secs(3600))?.get(url).send().ok().and_then(|answer| answer.error_for_status().ok()).ok_or(FAILED)?;
    let whole = answer.content_length().unwrap_or(0);
    if whole > LARGEST { return Err(FAILED.into()); }
    let (mut bytes, mut piece, mut last) = (Vec::with_capacity(whole as usize), vec![0u8; 256 * 1024], 0.0);
    loop {
        let count = answer.read(&mut piece).map_err(|_| FAILED)?;
        if count == 0 { break; }
        bytes.extend_from_slice(&piece[..count]);
        if bytes.len() as u64 > LARGEST { return Err(FAILED.into()); }
        let part = if whole > 0 { bytes.len() as f64 / whole as f64 } else { 0.0 };
        if part - last > 0.005 { last = part; told(part); }
    }
    genuine(&bytes, found["signature"].as_str().unwrap_or(""), settings()?["pubkey"].as_str().ok_or("Missing updater key")?)?;
    // The name crate::leftovers sweeps after the update.
    let folder = tempfile::Builder::new().prefix(&format!("Deviload-{}-updater-", found["version"].as_str().unwrap_or("0"))).tempdir().map_err(|_| FAILED)?.keep();
    let name = Path::new(url.rsplit('/').next().unwrap_or("")).file_name().ok_or(FAILED)?;
    let file = folder.join(name);
    std::fs::File::create(&file).and_then(|mut out| out.write_all(&bytes).and_then(|()| out.sync_all())).map_err(|_| FAILED)?;
    Ok(file)
}
pub fn call(name: &str, args: &Value, proxy: &str, tell: fn(&str, Value)) -> Result<Value, String> {
    let own = args["own"].as_str().unwrap_or("");
    match name {
        "updateCheck" => Ok(offered(&feed(proxy)?, own, PLACE).map_or(Value::Null, |mut found| { if let Some(all) = found.as_object_mut() { all.remove("url"); all.remove("signature"); } found })),
        "updateFetch" => fetch(own, proxy, &|part| tell("update", json!(part))).map(|file| json!(file)),
        _ => Err("Unknown command".into()),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    fn sample(version: &str, url: &str) -> Value { json!({"version": version, "notes": "https://github.com/x", "platforms": {"windows-x86_64": {"url": url, "signature": "s"}}}) }
    const GOOD: &str = "https://github.com/Pronexsteam/deviload/releases/download/v2.20.0/Deviload-2.20.0-setup.exe";
    #[test]
    fn only_a_newer_version_from_our_own_releases() {
        let ask = |version: &str, own: &str, url: &str| offered(&sample(version, url), own, "windows-x86_64").is_some();
        assert!(ask("2.20.0", "2.19.0", GOOD) && ask("v2.20.10", "2.20.9", GOOD) && ask("3.0.0", "2.20.0", GOOD));
        assert!(!ask("2.20.0", "2.20.0", GOOD) && !ask("2.19.9", "2.20.0", GOOD) && !ask("soon", "2.20.0", GOOD));
        assert!(!ask("2.21.0", "2.20.0", "https://example.com/Deviload-setup.exe"));
        assert!(offered(&sample("2.21.0", GOOD), "2.20.0", "linux-x86_64").is_none());
    }
    #[test]
    fn an_unsigned_or_changed_file_is_refused() {
        // The public example of minisign itself, over the word "test".
        use base64::Engine;
        let code = |text: &str| base64::engine::general_purpose::STANDARD.encode(text);
        let key = code("untrusted comment: minisign public key\nRWQf6LRCGA9i53mlYecO4IzT51TGPpvWucNSCh1CBM0QTaLn73Y7GFO3");
        let signature = code("untrusted comment: signature from minisign secret key\nRWQf6LRCGA9i59SLOFxz6NxvASXDJeRtuZykwQepbDEGt87ig1BNpWaVWuNrm73YiIiJbq71Wi+dP9eKL8OC351vwIasSSbXxwA=\ntrusted comment: timestamp:1555779966\tfile:test\nQtKMXWyYcwdpZAlPF7tE2ENJkRd1ujvKjlj1m9RtHTBnZPa5WKU5uWRs5GoP5M/VqE81QFuMKI5k/SfNQUaOAA==");
        assert!(genuine(b"test", &signature, &key).is_ok());
        assert!(genuine(b"tesT", &signature, &key).is_err() && genuine(b"test", "", &key).is_err());
    }
}
