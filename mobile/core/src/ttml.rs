//! Word-timed lyrics from TTML (Better Lyrics and the Unison community lyrics, desktop `src-tauri/src/
//! music_word_lyrics.rs`), read as desktop `src/music-ttml.js` parseTtml reads them: the provider's own word
//! timestamps only, whitespace belongs to the word before it, background vocals stand in only for an empty line,
//! and a provider that gives every word of a line the same time is not word timing at all. `richer_fit` is the
//! desktop's richerLyricsFit: the words must be the song's own lyrics before they replace the line lyrics.
//!
//! TTML is data: a small parser for elements, attributes, text and the five XML entities; a document type or an
//! entity declaration rejects the whole document.
use std::collections::HashMap;

use crate::{LyricLine, LyricWord};

const LIMIT: usize = 500_000;

enum Node { Element(Element), Text(String) }
struct Element { name: String, attrs: HashMap<String, String>, children: Vec<Node> }

impl Element {
    fn local(&self) -> &str { self.name.rsplit(':').next().unwrap_or(&self.name) }
    fn attr(&self, name: &str) -> Option<&str> { self.attrs.get(name).map(String::as_str) }
    fn text(&self) -> String {
        self.children.iter().map(|child| match child { Node::Text(text) => text.clone(), Node::Element(element) => element.text() }).collect()
    }
    fn has_elements(&self) -> bool { self.children.iter().any(|child| matches!(child, Node::Element(_))) }
    fn all<'a>(&'a self, local: &str, out: &mut Vec<&'a Element>) {
        for child in &self.children {
            if let Node::Element(element) = child {
                if element.local() == local { out.push(element); }
                element.all(local, out);
            }
        }
    }
}

fn unescape(text: &str) -> Option<String> {
    let mut out = String::with_capacity(text.len());
    let mut rest = text;
    while let Some(at) = rest.find('&') {
        out.push_str(&rest[..at]);
        let end = rest[at..].find(';')? + at;
        let entity = &rest[at + 1..end];
        let value = match entity {
            "amp" => '&', "lt" => '<', "gt" => '>', "quot" => '"', "apos" => '\'',
            _ if entity.starts_with("#x") => char::from_u32(u32::from_str_radix(&entity[2..], 16).ok()?)?,
            _ if entity.starts_with('#') => char::from_u32(entity[1..].parse().ok()?)?,
            _ => return None,
        };
        out.push(value);
        rest = &rest[end + 1..];
    }
    out.push_str(rest);
    Some(out)
}

struct Parser<'a> { text: &'a str, at: usize }

impl<'a> Parser<'a> {
    fn rest(&self) -> &'a str { &self.text[self.at..] }

    /// Skips the declaration, comments and processing instructions before and between elements.
    fn skip_misc(&mut self) -> Option<()> {
        loop {
            let trimmed = self.rest().trim_start();
            self.at = self.text.len() - trimmed.len();
            if trimmed.starts_with("<?") { self.at += trimmed.find("?>")? + 2; } else if trimmed.starts_with("<!--") { self.at += trimmed.find("-->")? + 3; } else { return Some(()); }
        }
    }

    fn element(&mut self, depth: usize) -> Option<Element> {
        if depth > 64 || !self.rest().starts_with('<') { return None; }
        let close = self.rest().find('>')?;
        let tag = &self.rest()[1..close];
        let self_closing = tag.ends_with('/');
        let tag = tag.trim_end_matches('/');
        let name_end = tag.find(|c: char| c.is_whitespace()).unwrap_or(tag.len());
        let name = tag[..name_end].to_owned();
        if name.is_empty() || name.starts_with(['/', '!', '?']) { return None; }
        let mut attrs = HashMap::new();
        let mut list = tag[name_end..].trim();
        while !list.is_empty() {
            let equals = list.find('=')?;
            let key = list[..equals].trim().to_owned();
            let value_part = list[equals + 1..].trim_start();
            let quote = value_part.chars().next().filter(|c| *c == '"' || *c == '\'')?;
            let value_end = value_part[1..].find(quote)? + 1;
            attrs.insert(key, unescape(&value_part[1..value_end])?);
            list = value_part[value_end + 1..].trim_start();
        }
        self.at += close + 1;
        let mut element = Element { name, attrs, children: Vec::new() };
        if self_closing { return Some(element); }
        loop {
            let rest = self.rest();
            if rest.is_empty() { return None; }
            if let Some(after) = rest.strip_prefix("</") {
                let end = after.find('>')?;
                if after[..end].trim() != element.name { return None; }
                self.at += 2 + end + 1;
                return Some(element);
            }
            if rest.starts_with("<!--") { self.at += rest.find("-->")? + 3; continue; }
            if rest.starts_with("<![CDATA[") {
                let end = rest.find("]]>")?;
                element.children.push(Node::Text(rest[9..end].to_owned()));
                self.at += end + 3;
                continue;
            }
            if rest.starts_with('<') {
                let child = self.element(depth + 1)?;
                element.children.push(Node::Element(child));
                continue;
            }
            let end = rest.find('<').unwrap_or(rest.len());
            element.children.push(Node::Text(unescape(&rest[..end])?));
            self.at += end;
        }
    }
}

fn parse(raw: &str) -> Option<Element> {
    if raw.len() > LIMIT { return None; }
    let lower = raw.to_ascii_lowercase();
    if lower.contains("<!doctype") || lower.contains("<!entity") { return None; }
    let mut parser = Parser { text: raw, at: 0 };
    parser.skip_misc()?;
    let root = parser.element(0)?;
    (root.local() == "tt").then_some(root)
}

/// A TTML time: "12.5s", "1500ms", "12.5", "1:02.5" or "1:01:02.5", in seconds.
pub(crate) fn time(value: &str) -> Option<f64> {
    let value = value.trim();
    if value.is_empty() { return None; }
    let number = |text: &str| -> Option<f64> {
        let valid = !text.is_empty() && text.chars().all(|c| c.is_ascii_digit() || c == '.') && text.matches('.').count() <= 1 && !text.starts_with('.') && !text.ends_with('.');
        valid.then(|| text.parse().ok()).flatten()
    };
    if let Some(ms) = value.strip_suffix("ms") { return number(ms).map(|v| v / 1000.0); }
    if !value.contains(':') { return number(value.strip_suffix('s').unwrap_or(value)); }
    let parts: Vec<&str> = value.split(':').collect();
    if !(2..=3).contains(&parts.len()) { return None; }
    let (last, whole) = parts.split_last()?;
    if whole.iter().any(|part| part.is_empty() || !part.chars().all(|c| c.is_ascii_digit())) { return None; }
    let seconds_digits = last.split('.').next().unwrap_or("");
    if !(1..=2).contains(&seconds_digits.len()) { return None; }
    let tail = number(last)?;
    Some(whole.iter().try_fold(0.0, |sum, part| part.parse::<f64>().ok().map(|v| sum * 60.0 + v))? * 60.0 + tail)
}

fn timed(value: Option<&str>) -> Option<f64> { value.and_then(time).filter(|v| v.is_finite() && (0.0..=86_400.0).contains(v)) }

struct Vocals { text: String, words: Vec<LyricWord> }

/// The words of a line (or of its background part): each a timed span within the line, whitespace after it.
fn vocals(node: &Element, start: f64, end: f64) -> Vocals {
    let mut text = String::new();
    let mut words: Vec<LyricWord> = Vec::new();
    let mut valid = true;
    for child in &node.children {
        match child {
            Node::Text(space) => {
                if !space.trim().is_empty() { valid = false; }
                text.push_str(space);
                match words.last_mut() { Some(word) => word.text.push_str(space), None => if !space.is_empty() { valid = false; } }
            }
            Node::Element(element) if element.attr("ttm:role") != Some("x-bg") => {
                let value = element.text();
                text.push_str(&value);
                let (from, to) = (timed(element.attr("begin")), timed(element.attr("end")));
                match (from, to) {
                    (Some(from), Some(to)) if element.local() == "span" && !element.has_elements() && !value.is_empty() && to > from && from >= start && to <= end => {
                        words.push(LyricWord { start: from, end: Some(to), text: value });
                    }
                    _ => { valid = false; words.push(LyricWord { start: from.unwrap_or(start), end: to, text: value }); }
                }
            }
            Node::Element(_) => {}
        }
    }
    Vocals { text, words: if valid { words } else { Vec::new() } }
}

/// The lines of a TTML document for a song of `duration` seconds; empty when it is not usable word timing.
/// `verified` is the length the provider measured, for documents without a body duration.
pub(crate) fn parse_ttml(raw: &str, duration: f64, verified: Option<f64>) -> Vec<LyricLine> {
    let Some(root) = parse(raw) else { return Vec::new() };
    let mut bodies = Vec::new();
    root.all("body", &mut bodies);
    let declared = bodies.first().and_then(|body| body.attr("dur")).map_or(verified, |dur| time(dur));
    let Some(declared) = declared.filter(|d| d.is_finite()) else { return Vec::new() };
    if !duration.is_finite() || duration <= 0.0 || (declared - duration).abs() > 3.0 { return Vec::new(); }
    let mut paragraphs = Vec::new();
    root.all("p", &mut paragraphs);
    if paragraphs.len() > 3000 { return Vec::new(); }
    let mut lines = Vec::new();
    for p in paragraphs {
        let (Some(start), Some(end)) = (timed(p.attr("begin")), timed(p.attr("end"))) else { continue };
        if end <= start || end > duration + 1.0 { continue; }
        let lead = vocals(p, start, end);
        let backing: Vec<Vocals> = p.children.iter().filter_map(|child| match child {
            Node::Element(element) if element.attr("ttm:role") == Some("x-bg") => Some(vocals(element, start, end)),
            _ => None,
        }).collect();
        let main = if !lead.text.trim().is_empty() { lead } else {
            let background_text = backing.iter().map(|part| part.text.as_str()).collect::<Vec<_>>().join(" ").trim().to_owned();
            let words: Vec<LyricWord> = if backing.iter().all(|part| !part.words.is_empty()) { backing.into_iter().flat_map(|part| part.words).collect() } else { Vec::new() };
            let text = if words.is_empty() { background_text } else { words.iter().map(|word| word.text.as_str()).collect() };
            Vocals { text, words }
        };
        if main.text.len() > 8000 || main.text.trim().is_empty() { continue; }
        lines.push(LyricLine { start, end: Some(end), text: main.text, words: main.words });
    }
    let lines = checked(lines);
    // Word timing in name only: every word of every line at the same moment.
    let real = lines.iter().any(|line| line.words.len() > 1 && line.words.windows(2).any(|pair| pair[0].start != pair[1].start));
    if real { lines } else { Vec::new() }
}

/// Desktop `timedLyrics`: lines with valid times, sorted; words kept only when they are in order inside their line.
pub(crate) fn checked(lines: Vec<LyricLine>) -> Vec<LyricLine> {
    if lines.len() > 3000 { return Vec::new(); }
    let valid = |v: f64| v.is_finite() && (0.0..=86_400.0).contains(&v);
    let mut out: Vec<LyricLine> = lines.into_iter().filter(|line| valid(line.start) && line.end.is_none_or(|end| valid(end) && end >= line.start)).map(|mut line| {
        let ordered = line.words.len() <= 500 && line.words.iter().enumerate().all(|(i, word)| {
            valid(word.start) && word.start >= line.start && line.end.is_none_or(|end| word.start <= end) && (i == 0 || word.start >= line.words[i - 1].start)
        });
        if !ordered { line.words.clear(); }
        line
    }).collect();
    out.sort_by(|a, b| a.start.partial_cmp(&b.start).unwrap_or(std::cmp::Ordering::Equal));
    out
}

fn words_of(text: &str) -> Vec<String> {
    text.to_lowercase().split(|c: char| !c.is_alphanumeric()).filter(|word| !word.is_empty()).map(str::to_owned).collect()
}

/// Desktop richerLyricsFit: the word-timed lines hold at least four fifths of the song's own words (from its
/// plain lyrics, else its lines). Without known lyrics any word timing fits.
pub(crate) fn richer_fit(candidate: &[LyricLine], plain: Option<&str>, lines: &[LyricLine]) -> bool {
    if candidate.is_empty() { return false; }
    let original = plain.map(str::to_owned).unwrap_or_else(|| lines.iter().map(|line| line.text.as_str()).collect::<Vec<_>>().join(" "));
    let wanted = words_of(&original);
    if wanted.is_empty() { return true; }
    let available = words_of(&candidate.iter().map(|line| line.text.as_str()).collect::<Vec<_>>().join(" "));
    let mut counts: HashMap<&str, usize> = HashMap::new();
    for word in &available { *counts.entry(word.as_str()).or_default() += 1; }
    let mut shared = 0usize;
    for word in &wanted {
        if let Some(count) = counts.get_mut(word.as_str()).filter(|count| **count > 0) { shared += 1; *count -= 1; }
    }
    shared as f64 >= wanted.len() as f64 * 0.8 && available.len() as f64 >= wanted.len() as f64 * 0.8
}

#[cfg(test)]
mod tests {
    use super::*;

    const DOC: &str = r#"<?xml version="1.0" encoding="utf-8"?>
<tt xmlns="http://www.w3.org/ns/ttml" xmlns:ttm="http://www.w3.org/ns/ttml#metadata"><body dur="200.5"><div>
<p begin="10.0" end="12.5" ttm:agent="v1"><span begin="10.0" end="10.6">Hello</span> <span begin="10.7" end="12.4">world</span></p>
<p begin="00:13.000" end="00:15.000"><span begin="13.0" end="14.0">Rock &amp;</span> <span begin="14.0" end="15.0">roll</span><span ttm:role="x-bg"><span begin="14.2" end="14.8">(yeah)</span></span></p>
<p begin="16" end="18"><span ttm:role="x-bg"><span begin="16.0" end="17.0">Ooh</span> <span begin="17.0" end="18.0">ah</span></span></p>
<p begin="19" end="20">plain text line</p>
</div></body></tt>"#;

    #[test]
    fn words_keep_the_providers_timing_and_trailing_spaces() {
        let lines = parse_ttml(DOC, 200.0, None);
        assert_eq!(lines.len(), 4);
        assert_eq!(lines[0].text, "Hello world");
        assert_eq!(lines[0].words.iter().map(|w| w.text.as_str()).collect::<Vec<_>>(), ["Hello ", "world"]);
        assert_eq!(lines[0].words[1].start, 10.7);
        assert_eq!(lines[1].text, "Rock & roll");
        assert_eq!(lines[1].words.len(), 2, "background vocals are not lead words");
        assert_eq!(lines[2].text, "Ooh ah", "background vocals stand in for an empty line");
        assert_eq!(lines[2].words.len(), 2);
        assert!(lines[3].words.is_empty(), "text without spans has line timing only");
    }

    #[test]
    fn wrong_length_documents_and_fake_word_timing_are_refused() {
        assert!(parse_ttml(DOC, 230.0, None).is_empty());
        let without_duration = DOC.replace(r#" dur="200.5""#, "");
        assert!(parse_ttml(&without_duration, 200.0, None).is_empty());
        assert_eq!(parse_ttml(&without_duration, 200.0, Some(199.0)).len(), 4);
        let same = r#"<tt><body dur="100"><p begin="1" end="3"><span begin="1" end="2">a</span> <span begin="1" end="2">b</span></p></body></tt>"#;
        assert!(parse_ttml(same, 100.0, None).is_empty());
        assert!(parse_ttml(r#"<!DOCTYPE x [<!ENTITY a "b">]><tt/>"#, 100.0, None).is_empty());
        assert!(parse_ttml("<html><body/></html>", 100.0, None).is_empty());
        assert!(parse_ttml("<tt><body dur=\"100\"><p begin=\"1\" end=\"2\">unclosed</body></tt>", 100.0, None).is_empty());
    }

    #[test]
    fn times_follow_the_desktop_reader() {
        assert_eq!(time("1500ms"), Some(1.5));
        assert_eq!(time("12.5s"), Some(12.5));
        assert_eq!(time("12.5"), Some(12.5));
        assert_eq!(time("1:02.5"), Some(62.5));
        assert_eq!(time("1:01:02"), Some(3662.0));
        assert_eq!(time("1:2:3:4"), None);
        assert_eq!(time("abc"), None);
        assert_eq!(time(""), None);
    }

    #[test]
    fn richer_lyrics_must_be_the_songs_own_words() {
        let line = |text: &str| LyricLine { start: 0.0, end: None, text: text.into(), words: vec![] };
        let candidate = vec![line("Hello world"), line("Rock and roll")];
        assert!(richer_fit(&candidate, Some("Hello world\nrock and roll"), &[]));
        assert!(!richer_fit(&candidate, Some("Something else entirely here now"), &[]));
        assert!(richer_fit(&candidate, None, &[]));
        assert!(!richer_fit(&[], None, &[]));
    }
}
