//! "What's playing?" for Android: a few seconds from the microphone become a fingerprint of spectral peaks here on the
//! phone, and only that fingerprint goes to the recognition service, never the sound. The iPhone app uses the system's
//! ShazamKit for this; the fingerprint and the request are the desktop's own (`src/music-recognize-signature.js`,
//! `src-tauri/src/music_recognize.rs`), written here again because that file also records and decodes on a computer.
use base64::Engine as _;
use rand::RngCore;
use serde_json::{json, Value};
use std::time::{Duration, SystemTime, UNIX_EPOCH};

pub(crate) const RATE: usize = 16_000;
const FAILED: &str = "Could not recognize the song. Try again closer to the music.";
const LIMITED: &str = "Song recognition is busy. Try again in a minute.";

/// The song that was heard.
#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct HeardSong { pub title: String, pub artist: String, pub album: String, pub artwork_url: String }

// ---------------------------------------------------------------------------------------------------------------
// The fingerprint

const FRAME: usize = 2048;
const HOP: usize = 128;
const BINS: usize = FRAME / 2 + 1;
const HISTORY: usize = 256;
const FLOOR: f64 = 1.0 / 64.0;
const BANDS: [(f64, f64); 4] = [(250.0, 520.0), (520.0, 1450.0), (1450.0, 3500.0), (3500.0, 5500.0)];
const NEIGHBORS: [isize; 8] = [-10, -7, -4, -3, 1, 2, 5, 8];
const EARLIER: [isize; 14] = [-53, -45, 165, 172, 179, 186, 193, 200, 214, 221, 228, 235, 242, 249];

struct Peak { pass: u32, magnitude: u32, bin: u32 }

/// The power of one windowed frame's frequencies: an iterative radix-2 transform.
struct Spectrum { window: Vec<f64>, cos: Vec<f64>, sin: Vec<f64>, reversed: Vec<usize>, re: Vec<f64>, im: Vec<f64> }

impl Spectrum {
    fn new() -> Self {
        use std::f64::consts::PI;
        let turn = |k: usize| 2.0 * PI * k as f64 / FRAME as f64;
        Self {
            window: (0..FRAME).map(|n| 0.5 - 0.5 * (2.0 * PI * (n + 1) as f64 / (FRAME + 1) as f64).cos()).collect(),
            cos: (0..FRAME / 2).map(|k| turn(k).cos()).collect(),
            sin: (0..FRAME / 2).map(|k| -turn(k).sin()).collect(),
            reversed: (0..FRAME).map(|i| i.reverse_bits() >> (usize::BITS - FRAME.trailing_zeros())).collect(),
            re: vec![0.0; FRAME], im: vec![0.0; FRAME],
        }
    }

    fn power(&mut self, sample: impl Fn(usize) -> f64, out: &mut [f64]) {
        self.im.fill(0.0);
        for i in 0..FRAME { self.re[self.reversed[i]] = self.window[i] * sample(i); }
        let mut size = 2;
        while size <= FRAME {
            let (half, step) = (size / 2, FRAME / size);
            for start in (0..FRAME).step_by(size) {
                for k in 0..half {
                    let (c, s, a, b) = (self.cos[k * step], self.sin[k * step], start + k, start + k + half);
                    let tr = self.re[b] * c - self.im[b] * s;
                    let ti = self.re[b] * s + self.im[b] * c;
                    self.re[b] = self.re[a] - tr; self.im[b] = self.im[a] - ti;
                    self.re[a] += tr; self.im[a] += ti;
                }
            }
            size *= 2;
        }
        for (k, value) in out.iter_mut().enumerate() { *value = ((self.re[k] * self.re[k] + self.im[k] * self.im[k]) / 131_072.0).max(1e-10); }
    }
}

fn at(position: usize, offset: isize) -> usize { (position as isize + offset).rem_euclid(HISTORY as isize) as usize }
fn level(value: f64) -> f64 { value.max(FLOOR).ln() * 1477.3 + 6144.0 }

fn peaks(samples: &[i16]) -> ([Vec<Peak>; 4], usize) {
    let mut found: [Vec<Peak>; 4] = Default::default();
    let mut spectrum = Spectrum::new();
    let mut recent = vec![0f64; FRAME];
    let mut spectra = vec![vec![0f64; BINS]; HISTORY];
    let mut spread = vec![vec![0f64; BINS]; HISTORY];
    let (mut sample_at, mut count) = (0usize, 0usize);
    let mut place = 0usize;
    for (pass, hop) in samples.chunks_exact(HOP).enumerate() {
        for (i, value) in hop.iter().enumerate() { recent[sample_at + i] = f64::from(*value); }
        sample_at = (sample_at + HOP) % FRAME;
        count += HOP;
        spectrum.power(|i| recent[(sample_at + i) % FRAME], &mut spectra[place]);

        // Each bin takes the loudest of itself and its two upper neighbours, and lends that to three earlier frames.
        let mut widened = spectra[place].clone();
        for bin in 0..BINS {
            if bin < BINS - 2 { widened[bin] = widened[bin].max(widened[bin + 1]).max(widened[bin + 2]); }
            let mut loudest = widened[bin];
            for back in [1, 3, 6] {
                let earlier = &mut spread[at(place, -back)][bin];
                loudest = earlier.max(loudest);
                *earlier = loudest;
            }
        }
        spread[place] = widened;
        place = (place + 1) % HISTORY;
        let passes = pass + 1;
        if passes < 46 { continue; }

        // A peak 46 frames back must stand above its widened neighbourhood, in its own frame and around it.
        let candidate = &spectra[at(place, -46)];
        let around = &spread[at(place, -49)];
        for bin in 10..1015 {
            let value = candidate[bin];
            if value < FLOOR || value < around[bin - 1] { continue; }
            let mut ceiling = NEIGHBORS.iter().fold(0f64, |most, n| most.max(around[(bin as isize + n) as usize]));
            if value <= ceiling { continue; }
            ceiling = EARLIER.iter().fold(ceiling, |most, e| most.max(spread[at(place, *e)][bin - 1]));
            if value <= ceiling { continue; }
            let (magnitude, before, after) = (level(value), level(candidate[bin - 1]), level(candidate[bin + 1]));
            let curvature = magnitude * 2.0 - before - after;
            if curvature.is_nan() || curvature <= 0.0 { continue; }
            let corrected = bin as f64 * 64.0 + ((after - before) * 32.0) / curvature;
            let hertz = corrected * RATE as f64 / 2.0 / 1024.0 / 64.0;
            let Some(band) = BANDS.iter().enumerate().position(|(index, (low, high))| hertz > *low && if index == 3 { hertz <= *high } else { hertz < *high }) else { continue };
            found[band].push(Peak { pass: (passes - 46) as u32, magnitude: magnitude as u32, bin: corrected as u32 });
        }
    }
    (found, count)
}

fn crc32(bytes: &[u8]) -> u32 {
    !bytes.iter().fold(!0u32, |mut c, byte| {
        c ^= u32::from(*byte);
        for _ in 0..8 { c = if c & 1 != 0 { 0xedb8_8320 ^ (c >> 1) } else { c >> 1 }; }
        c
    })
}

/// The binary record: a 48-byte header, then each band's peaks as time steps, magnitudes and bins.
fn encoded(found: &[Vec<Peak>; 4], samples: usize) -> Vec<u8> {
    let mut parts = Vec::new();
    for (band, list) in found.iter().enumerate().filter(|(_, list)| !list.is_empty()) {
        let mut body = Vec::new();
        let mut pass = 0;
        for peak in list {
            if peak.pass - pass >= 255 { body.push(0xff); body.extend(peak.pass.to_le_bytes()); pass = peak.pass; }
            body.push((peak.pass - pass) as u8);
            body.extend((peak.magnitude as u16).to_le_bytes());
            body.extend((peak.bin as u16).to_le_bytes());
            pass = peak.pass;
        }
        parts.extend((0x6003_0040 + band as u32).to_le_bytes());
        parts.extend((body.len() as u32).to_le_bytes());
        body.resize(body.len().div_ceil(4) * 4, 0);
        parts.extend(body);
    }
    let size = parts.len() as u32 + 8;
    let words: [u32; 12] = [0xcafe_2580, 0, size, 0x9411_9c00, 0, 0, 0, 3 << 27, 0, 0, (samples as f64 + RATE as f64 * 0.24) as u32, (15 << 19) + 0x40000];
    let mut bytes: Vec<u8> = words.iter().flat_map(|word| word.to_le_bytes()).collect();
    bytes.extend(0x4000_0000u32.to_le_bytes());
    bytes.extend(size.to_le_bytes());
    bytes.extend(parts);
    let sum = crc32(&bytes[8..]);
    bytes[4..8].copy_from_slice(&sum.to_le_bytes());
    bytes
}

// ---------------------------------------------------------------------------------------------------------------
// The question

fn uuid() -> String {
    let mut b = [0u8; 16];
    rand::rng().fill_bytes(&mut b);
    b[6] = (b[6] & 0x0f) | 0x40;
    b[8] = (b[8] & 0x3f) | 0x80;
    let h: String = b.iter().map(|x| format!("{x:02X}")).collect();
    format!("{}-{}-{}-{}-{}", &h[0..8], &h[8..12], &h[12..16], &h[16..20], &h[20..32])
}

fn picture(value: &Value) -> Option<String> {
    let url = url::Url::parse(value.as_str()?).ok()?;
    (url.scheme() == "https" && url.host_str().is_some_and(|h| h.ends_with(".mzstatic.com") || h.ends_with(".shazam.com"))).then(|| url.to_string())
}

/// The song from the service's answer, or none when it heard nothing it knows.
fn song(answer: &Value) -> Option<HeardSong> {
    let track = &answer["track"];
    let clean = |v: &Value| v.as_str().unwrap_or("").chars().filter(|c| !c.is_control()).take(240).collect::<String>().trim().to_owned();
    let (title, artist) = (clean(&track["title"]), clean(&track["subtitle"]));
    if title.is_empty() || artist.is_empty() || answer["matches"].as_array().is_none_or(|m| m.is_empty()) { return None; }
    let album = track["sections"].as_array().into_iter().flatten().filter_map(|s| s["metadata"].as_array()).flatten()
        .find(|m| m["title"] == "Album").map(|m| clean(&m["text"])).unwrap_or_default();
    Some(HeardSong { title, artist, album, artwork_url: picture(&track["images"]["coverart"]).unwrap_or_default() })
}

/// Names the song in 16 kHz mono sound (signed 16-bit, little-endian). None: silence, or nothing the service knows.
pub(crate) fn recognize(sound: &[u8]) -> Result<Option<HeardSong>, String> {
    let samples: Vec<i16> = sound.chunks_exact(2).take(RATE * 15).map(|b| i16::from_le_bytes([b[0], b[1]])).collect();
    if samples.len() < RATE * 3 { return Err(FAILED.into()); }
    // A silent microphone is not worth a request.
    if samples.iter().map(|s| s.unsigned_abs()).max().unwrap_or(0) < 200 { return Ok(None); }
    let (found, count) = peaks(&samples);
    if found.iter().all(Vec::is_empty) { return Ok(None); }
    let samplems = count * 1000 / RATE;
    let uri = format!("data:audio/vnd.shazam.sig;base64,{}", base64::engine::general_purpose::STANDARD.encode(encoded(&found, count)));
    let client = reqwest::blocking::Client::builder().connect_timeout(Duration::from_secs(8)).timeout(Duration::from_secs(20))
        .redirect(reqwest::redirect::Policy::none()).build().map_err(|_| FAILED)?;
    let now = SystemTime::now().duration_since(UNIX_EPOCH).map(|d| d.as_millis() as u64).unwrap_or(0);
    // Fixed, generic values where the service expects a phone's location and time zone.
    let body = json!({"geolocation": {"altitude": 300, "latitude": 45, "longitude": 2}, "signature": {"samplems": samplems, "timestamp": now, "uri": uri}, "timestamp": now, "timezone": "Europe/Paris"});
    let url = format!("https://amp.shazam.com/discovery/v5/en/US/android/-/tag/{}/{}?sync=true&webv3=true&sampling=true&connected=&shazamapiversion=v3&sharehub=true&video=v3", uuid(), uuid());
    let response = client.post(url).header("User-Agent", "Dalvik/2.1.0 (Linux; U; Android 12; Pixel 6 Build/SD1A.210817.023)").header("Content-Language", "en_US").json(&body).send().map_err(|_| FAILED)?;
    if response.status().as_u16() == 429 { return Err(LIMITED.into()); }
    if !response.status().is_success() { return Err(FAILED.into()); }
    Ok(song(&response.json::<Value>().map_err(|_| FAILED)?))
}

#[cfg(test)]
mod tests {
    use super::*;
    use sha2::{Digest, Sha256};

    /// Whole numbers only, so that the desktop's JavaScript makes the very same sound.
    fn made_up_sound() -> Vec<i16> {
        let mut noise = 1u32;
        (0..RATE as u32 * 5).map(|n| {
            noise = noise.wrapping_mul(1_103_515_245).wrapping_add(12_345) & 0x7fff_ffff;
            let tone = |period: u32, loud: i32| if (n / period) % 2 == 0 { loud } else { -loud };
            let step = n / 4000;
            (tone(9 + step % 7, 5000) + tone(3 + step % 3, 2500) + tone(23 - step % 5, 4000) + (noise >> 20) as i32 - 1024) as i16
        }).collect()
    }

    #[test]
    fn the_fingerprint_is_the_desktops() {
        let (found, count) = peaks(&made_up_sound());
        let bytes = encoded(&found, count);
        println!("{} peaks, {} bytes", found.iter().map(Vec::len).sum::<usize>(), bytes.len());
        assert_eq!(format!("{:x}", Sha256::digest(&bytes)), include_str!("ear.sha256").trim());
    }

    #[test]
    fn silence_asks_nothing() {
        assert_eq!(recognize(&vec![0u8; RATE * 2 * 5]), Ok(None));
        assert!(recognize(&[0u8; 100]).is_err());
    }

    #[test]
    fn the_answer_becomes_a_song_or_nothing() {
        let answer = json!({"matches": [{"id": "1"}], "track": {"title": "A", "subtitle": "B", "images": {"coverart": "https://is1-ssl.mzstatic.com/image/cover.jpg"},
            "sections": [{"metadata": [{"title": "Album", "text": "C"}]}]}});
        assert_eq!(song(&answer), Some(HeardSong { title: "A".into(), artist: "B".into(), album: "C".into(), artwork_url: "https://is1-ssl.mzstatic.com/image/cover.jpg".into() }));
        let foreign = json!({"matches": [{"id": "1"}], "track": {"title": "A", "subtitle": "B", "images": {"coverart": "http://evil.example/a.jpg"}}});
        assert_eq!(song(&foreign).unwrap().artwork_url, "");
        assert_eq!(song(&json!({"matches": [], "track": {"title": "A", "subtitle": "B"}})), None);
    }

    /// `EAR=<raw 16 kHz mono s16le file> cargo test --release heard -- --ignored --nocapture`: asks the real service.
    #[test]
    #[ignore]
    fn heard() {
        let _ = rustls::crypto::ring::default_provider().install_default();
        let sound = std::fs::read(std::env::var("EAR").unwrap()).unwrap();
        println!("{:?}", recognize(&sound));
    }
}
