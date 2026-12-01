//! The real length of a saved song, read from its own MP4 boxes. YouTube's audio is a fragmented MP4 (DASH, itag
//! 140) whose segment index (`sidx`) holds the exact length; AVPlayer reads another field and shows about twice the
//! length, so the app takes it from here. Falls back to the fragment length (`mvex/mehd`) and the movie header
//! (`mvhd`). Only the first part of the file is read.
use std::{fs::File, io::Read, path::Path};

const HEAD: u64 = 512 * 1024;

fn be_u32(bytes: &[u8], at: usize) -> Option<u64> { bytes.get(at..at + 4).map(|b| u32::from_be_bytes([b[0], b[1], b[2], b[3]]) as u64) }
fn be_u64(bytes: &[u8], at: usize) -> Option<u64> {
    bytes.get(at..at + 8).map(|b| u64::from_be_bytes([b[0], b[1], b[2], b[3], b[4], b[5], b[6], b[7]]))
}

/// The boxes in `bytes`: (type, body).
fn boxes(bytes: &[u8]) -> Vec<([u8; 4], &[u8])> {
    let mut found = Vec::new();
    let mut at = 0usize;
    while at + 8 <= bytes.len() && found.len() < 64 {
        let Some(size) = be_u32(bytes, at) else { break };
        let kind = [bytes[at + 4], bytes[at + 5], bytes[at + 6], bytes[at + 7]];
        let (header, size) = match size {
            0 => (8, (bytes.len() - at) as u64),
            1 => match be_u64(bytes, at + 8) { Some(large) => (16, large), None => break },
            size => (8, size),
        };
        if size < header as u64 { break; }
        let end = at.saturating_add(size as usize).min(bytes.len());
        found.push((kind, &bytes[(at + header).min(end)..end]));
        if size as usize > bytes.len() - at { break; }
        at = end;
    }
    found
}

/// The segment index's length in milliseconds: the sum of its subsegment durations over its timescale.
fn sidx_ms(body: &[u8]) -> Option<u64> {
    let version = *body.first()?;
    let timescale = be_u32(body, 8)?;
    let mut at = if version == 0 { 20 } else { 28 };
    let count = body.get(at + 2..at + 4).map(|b| u16::from_be_bytes([b[0], b[1]]) as usize)?;
    at += 4;
    let mut total = 0u64;
    for _ in 0..count {
        total = total.checked_add(be_u32(body, at + 4)?)?;
        at += 12;
    }
    (timescale > 0 && total > 0).then(|| total * 1000 / timescale)
}

fn full_box_duration(body: &[u8], timescale: u64) -> Option<u64> {
    let duration = if body.first() == Some(&1) { be_u64(body, 4)? } else { be_u32(body, 4)? };
    (timescale > 0 && duration > 0).then(|| duration * 1000 / timescale)
}

fn moov_ms(body: &[u8]) -> Option<u64> {
    let children = boxes(body);
    let mvhd = children.iter().find(|(kind, _)| kind == b"mvhd")?.1;
    let version = *mvhd.first()?;
    let (timescale, duration) = if version == 1 { (be_u32(mvhd, 20)?, be_u64(mvhd, 24)?) } else { (be_u32(mvhd, 12)?, be_u32(mvhd, 16)?) };
    let fragments = children.iter().find(|(kind, _)| kind == b"mvex")
        .and_then(|(_, mvex)| boxes(mvex).into_iter().find(|(kind, _)| kind == b"mehd"))
        .and_then(|(_, mehd)| full_box_duration(mehd, timescale));
    fragments.or_else(|| (timescale > 0 && duration > 0).then(|| duration * 1000 / timescale))
}

pub(crate) fn duration_ms_of(bytes: &[u8]) -> Option<u64> {
    let top = boxes(bytes);
    top.iter().find(|(kind, _)| kind == b"sidx").and_then(|(_, body)| sidx_ms(body))
        .or_else(|| top.iter().find(|(kind, _)| kind == b"moov").and_then(|(_, body)| moov_ms(body)))
        .filter(|ms| *ms > 0 && *ms < 86_400_000)
}

/// The length of the MP4 file at `path`, in milliseconds.
pub(crate) fn file_duration_ms(path: &Path) -> Option<u64> {
    let mut head = Vec::new();
    File::open(path).ok()?.take(HEAD).read_to_end(&mut head).ok()?;
    duration_ms_of(&head)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn boxed(kind: &[u8; 4], body: &[u8]) -> Vec<u8> {
        let mut out = ((body.len() + 8) as u32).to_be_bytes().to_vec();
        out.extend_from_slice(kind);
        out.extend_from_slice(body);
        out
    }

    fn sidx(timescale: u32, durations: &[u32]) -> Vec<u8> {
        let mut body = vec![0, 0, 0, 0];
        body.extend_from_slice(&1u32.to_be_bytes());
        body.extend_from_slice(&timescale.to_be_bytes());
        body.extend_from_slice(&0u32.to_be_bytes());
        body.extend_from_slice(&0u32.to_be_bytes());
        body.extend_from_slice(&0u16.to_be_bytes());
        body.extend_from_slice(&(durations.len() as u16).to_be_bytes());
        for duration in durations {
            body.extend_from_slice(&1000u32.to_be_bytes());
            body.extend_from_slice(&duration.to_be_bytes());
            body.extend_from_slice(&0x9000_0000u32.to_be_bytes());
        }
        boxed(b"sidx", &body)
    }

    fn mvhd(timescale: u32, duration: u32) -> Vec<u8> {
        let mut body = vec![0u8; 4];
        body.extend_from_slice(&0u32.to_be_bytes());
        body.extend_from_slice(&0u32.to_be_bytes());
        body.extend_from_slice(&timescale.to_be_bytes());
        body.extend_from_slice(&duration.to_be_bytes());
        body.extend_from_slice(&[0u8; 80]);
        boxed(b"mvhd", &body)
    }

    #[test]
    fn the_segment_index_gives_the_length() {
        // 123.4 s at 44.1 kHz in three segments, behind a movie header that claims twice as much.
        let mut file = boxed(b"ftyp", b"dash\0\0\0\0iso6mp41");
        file.extend(boxed(b"moov", &mvhd(44_100, 44_100 * 247)));
        file.extend(sidx(44_100, &[44_100 * 60, 44_100 * 60, 17_640]));
        file.extend(boxed(b"moof", &[0; 16]));
        assert_eq!(duration_ms_of(&file), Some(120_400));
    }

    #[test]
    fn without_an_index_the_headers_are_used() {
        let mut moov = mvhd(1000, 0);
        let mut mehd = vec![0u8; 4];
        mehd.extend_from_slice(&203_500u32.to_be_bytes());
        moov.extend(boxed(b"mvex", &boxed(b"mehd", &mehd)));
        let file = [boxed(b"ftyp", b"isom"), boxed(b"moov", &moov)].concat();
        assert_eq!(duration_ms_of(&file), Some(203_500));
        let plain = [boxed(b"ftyp", b"isom"), boxed(b"moov", &mvhd(600, 600 * 90))].concat();
        assert_eq!(duration_ms_of(&plain), Some(90_000));
    }

    #[test]
    fn damaged_or_foreign_data_has_no_length() {
        assert_eq!(duration_ms_of(b""), None);
        assert_eq!(duration_ms_of(b"not an mp4 file at all"), None);
        assert_eq!(duration_ms_of(&[0, 0, 0, 1, b'm', b'o', b'o', b'v']), None);
        let truncated = sidx(44_100, &[44_100; 4]);
        assert_eq!(duration_ms_of(&truncated[..30]), None);
    }
}
