//! Line-synced lyrics from an LRC text (`[mm:ss.xx] words`), as the desktop page reads them
//! (`src/music-lyrics-timing.js` parseLyrics): every line stamp makes a line, enhanced-LRC word tags
//! (`<mm:ss.xx>`) are removed from the text, and at most 3000 lines are read.

/// One timed line: when it starts, in seconds, and its words.
#[derive(Clone, Debug, PartialEq)]
pub(crate) struct Line { pub start: f64, pub text: String }

const MAX_LINES: usize = 3000;
const MAX_SECONDS: f64 = 86_400.0;

/// `mm:ss` or `mm:ss.xx` (also `m:ss.xxx`): digits, a colon, digits with an optional fraction.
fn stamp_seconds(stamp: &str) -> Option<f64> {
    let (minutes, seconds) = stamp.split_once(':')?;
    if minutes.is_empty() || !minutes.bytes().all(|b| b.is_ascii_digit()) { return None; }
    let (whole, fraction) = seconds.split_once('.').unwrap_or((seconds, ""));
    if whole.is_empty() || !whole.bytes().all(|b| b.is_ascii_digit()) || !fraction.bytes().all(|b| b.is_ascii_digit()) { return None; }
    if seconds.contains('.') && fraction.is_empty() { return None; }
    let value = minutes.parse::<f64>().ok()? * 60.0 + seconds.parse::<f64>().ok()?;
    (value.is_finite() && value <= MAX_SECONDS).then_some(value)
}

/// Removes every `open … close` group whose inside is a time stamp, returning the stamps found and the rest.
fn take_stamps(text: &str, open: char, close: char) -> (Vec<f64>, String) {
    let mut stamps = Vec::new();
    let mut rest = String::with_capacity(text.len());
    let mut remaining = text;
    while let Some(start) = remaining.find(open) {
        let after = &remaining[start + open.len_utf8()..];
        match after.find(close).and_then(|end| stamp_seconds(&after[..end]).map(|seconds| (end, seconds))) {
            Some((end, seconds)) => {
                rest.push_str(&remaining[..start]);
                stamps.push(seconds);
                remaining = &after[end + close.len_utf8()..];
            }
            None => {
                rest.push_str(&remaining[..start + open.len_utf8()]);
                remaining = after;
            }
        }
    }
    rest.push_str(remaining);
    (stamps, rest)
}

pub(crate) fn parse(raw: &str) -> Vec<Line> {
    let mut lines = Vec::new();
    let raw = match raw.char_indices().nth(250_000) { Some((cut, _)) => &raw[..cut], None => raw };
    for row in raw.split('\n') {
        let (stamps, content) = take_stamps(row, '[', ']');
        if stamps.is_empty() { continue; }
        let (_, text) = take_stamps(content.trim(), '<', '>');
        let text = text.trim().to_owned();
        for start in stamps {
            lines.push(Line { start, text: text.clone() });
            if lines.len() >= MAX_LINES { break; }
        }
        if lines.len() >= MAX_LINES { break; }
    }
    lines.sort_by(|a, b| a.start.total_cmp(&b.start));
    lines
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn stamps_become_sorted_lines() {
        let lines = parse("[ar: Someone]\n[00:12.50]Second\n[00:01.00][01:00]Chorus\r\n\nno stamp here\n[00:05.123] <00:05.123>Word <00:06.000>tags<00:07.000>");
        assert_eq!(lines, vec![
            Line { start: 1.0, text: "Chorus".into() },
            Line { start: 5.123, text: "Word tags".into() },
            Line { start: 12.5, text: "Second".into() },
            Line { start: 60.0, text: "Chorus".into() },
        ]);
    }

    #[test]
    fn malformed_stamps_are_not_lines() {
        assert!(parse("[ar:Artist]\n[1:]x\n[:10]y\n[aa:bb]z\n[00:10.]w").is_empty());
        // An instrumental gap is an empty line, kept so the view can show a pause.
        assert_eq!(parse("[00:03.00]"), vec![Line { start: 3.0, text: String::new() }]);
        assert!(parse("[9999:00]too late").is_empty());
    }

    #[test]
    fn at_most_three_thousand_lines_are_read() {
        let raw: String = (0..4000).map(|i| format!("[00:{:02}.00]line {i}\n", i % 60)).collect();
        assert_eq!(parse(&raw).len(), MAX_LINES);
    }
}
