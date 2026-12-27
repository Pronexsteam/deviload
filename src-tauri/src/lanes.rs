//! A playlist downloads its songs side by side: every lane is a yt-dlp of its own that takes each n-th song.
//! The numbers in the names stay those of the playlist, because yt-dlp still knows it as a playlist.
use crate::model::Job;

/// The playlist's items that belong to one of `of` lanes, as yt-dlp's --playlist-items; None when none do.
/// An item goes by its own number, so ranges that overlap never give one song to two lanes.
pub fn items(spec: &str, lane: usize, of: usize) -> Option<String> {
    let spec = spec.trim();
    if spec.is_empty() { return Some(if of == 1 { "1:".into() } else { format!("{}::{of}", lane + 1) }); }
    let whole = if spec.bytes().all(|b| b.is_ascii_digit()) { format!("1-{spec}") } else { spec.into() };
    let parts: Vec<String> = whole.split(',').filter_map(|part| {
        let (from, to) = part.split_once('-').unwrap_or((part, part));
        let (from, to): (usize, usize) = (from.parse().ok()?, to.parse().ok()?);
        let first = from + (lane + of - (from - 1) % of) % of;
        (from > 0 && first <= to).then(|| if first == to { first.to_string() } else { format!("{first}:{to}:{of}") })
    }).collect();
    (!parts.is_empty()).then(|| parts.join(","))
}

/// The arguments of the whole playlist, narrowed to one lane.
pub fn narrowed(args: &[String], items: String) -> Vec<String> {
    let mut out = Vec::with_capacity(args.len() + 2);
    let end = args.len().saturating_sub(2);     // "--" and the link
    let mut skip = false;
    for arg in &args[..end] {
        if skip { skip = false; continue; }
        if arg == "--playlist-items" { skip = true; continue; }
        out.push(arg.clone());
    }
    out.extend(["--playlist-items".into(), items]);
    out.extend_from_slice(&args[end..]);
    out
}

/// How many lanes a playlist may use now: links beside it have their places first, playlists share the rest.
pub fn allowed(parallel: usize, singles: usize, lists: usize) -> usize { (parallel.saturating_sub(singles) / lists.max(1)).max(1) }

/// Where one lane is. Lines of several lanes come mixed, so what a line means is worked out in its own lane first.
#[derive(Default, Clone)]
pub struct Course { item: f64, of: f64, own: Job, key: Option<String>, running: bool }

impl Course {
    pub fn started(&mut self) { *self = Self { running: true, of: self.of, item: 0.0, ..Self::default() }; }
    pub fn ended(&mut self, well: bool) { self.running = false; if well { self.item = self.of + 1.0; } }
    fn done(&self) -> f64 { if self.of <= 0.0 { 0.0 } else { (self.item - 1.0).max(0.0).min(self.of) + if self.running && self.item > 0.0 { self.own.percent / 100.0 } else { 0.0 } } }
}

/// Hands a line to the task: the file and its key together, the progress as that of the whole playlist.
pub fn hear(job: &mut Job, courses: &mut [Course], lane: usize, line: &str) {
    let course = &mut courses[lane];
    if line.starts_with("DEVI_KEY:") { course.key = Some(line.into()); return; }
    if line.starts_with("DEVI_FILE:") { if let Some(key) = course.key.take() { job.consume(&key); } job.consume(line); return; }
    if line.starts_with("DEVI_PROGRESS:") { course.own.consume(line); return total(job, courses); }
    if let Some((item, of)) = line.strip_prefix("[download] Downloading item ").and_then(|rest| rest.split_once(" of ")) {
        if let (Ok(item), Ok(of)) = (item.trim().parse(), of.trim().parse()) {
            course.item = item; course.of = of; course.own.percent = 0.0;
            total(job, courses);
        }
    }
    job.consume(line);
}

fn total(job: &mut Job, courses: &[Course]) {
    let all: f64 = courses.iter().map(|one| one.of).sum();
    // 100 means "the last file is being made"; a list gets there only at its end.
    if all > 0.0 { job.percent = (100.0 * courses.iter().map(Course::done).sum::<f64>() / all).clamp(0.0, 99.0); }
    let running = || courses.iter().filter(|one| one.running);
    let speed: f64 = running().filter_map(|one| one.own.speed.parse::<f64>().ok()).sum();
    job.speed = if speed > 0.0 { format!("{speed:.1}") } else { String::new() };
    // What is left of one song says nothing about a list.
    job.eta = 0;
    job.stage = "downloading".into();
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::collections::BTreeMap;

    /// What yt-dlp would take, by its rules for START:STOP:STEP.
    fn taken(spec: &str, count: usize) -> Vec<usize> {
        spec.split(',').flat_map(|part| {
            let bits: Vec<&str> = part.split(':').collect();
            let number = |n: usize| bits.get(n).and_then(|bit| bit.parse::<usize>().ok());
            let from = number(0).unwrap_or(1);
            let to = if bits.len() == 1 { from } else { number(1).unwrap_or(count) };
            (from..=to.min(count)).step_by(number(2).unwrap_or(1)).collect::<Vec<_>>()
        }).collect()
    }

    #[test]
    fn every_song_goes_to_exactly_one_lane() {
        for (spec, wanted) in [("", (1..=11).collect::<Vec<_>>()), ("5", (1..=5).collect()), ("1-10,11", (1..=11).collect()), ("3", (1..=3).collect()), ("2-4,3-7", (2..=7).collect()), ("4-4", vec![4]), ("8,2", vec![2, 8])] {
            for of in 1..=8 {
                let mut seen: BTreeMap<usize, std::collections::HashSet<usize>> = BTreeMap::new();
                for lane in 0..of { for item in items(spec, lane, of).map(|one| taken(&one, 11)).unwrap_or_default() { seen.entry(item).or_default().insert(lane); } }
                assert_eq!(seen.keys().copied().collect::<Vec<_>>(), wanted, "{spec} in {of}");
                assert!(seen.values().all(|lanes| lanes.len() == 1), "{spec} in {of}");
            }
        }
        assert_eq!(items("2", 3, 4), None);
        assert_eq!(items("", 1, 4).as_deref(), Some("2::4"));
    }

    #[test]
    fn a_lane_keeps_every_other_choice() {
        let args: Vec<String> = ["-x", "--playlist-items", "1-10", "-o", "name", "--", "link"].map(String::from).to_vec();
        assert_eq!(narrowed(&args, "1:10:2".into()), ["-x", "-o", "name", "--playlist-items", "1:10:2", "--", "link"].map(String::from));
    }

    #[test]
    fn links_come_before_the_lanes_of_a_list() {
        assert_eq!([allowed(4, 0, 1), allowed(4, 1, 1), allowed(4, 0, 2), allowed(4, 6, 1), allowed(1, 0, 1)], [4, 3, 2, 1, 1]);
    }

    #[test]
    fn mixed_lines_keep_files_with_their_keys_and_count_the_whole_list() {
        let (mut job, mut courses) = (Job::default(), vec![Course::default(); 2]);
        for course in &mut courses { course.started(); }
        for (lane, line) in [(0, "[download] Downloading item 1 of 2"), (1, "[download] Downloading item 1 of 2"), (0, "DEVI_KEY:Youtube a"), (1, "DEVI_KEY:Youtube b"), (1, "DEVI_FILE:\"/b.mp3\""), (0, "DEVI_FILE:\"/a.mp3\""),
            (0, "[download] Downloading item 2 of 2"), (0, "DEVI_PROGRESS:{\"status\":\"downloading\",\"downloaded_bytes\":50,\"total_bytes\":100,\"speed\":1048576}"), (1, "DEVI_PROGRESS:{\"status\":\"downloading\",\"downloaded_bytes\":50,\"total_bytes\":100,\"speed\":2097152}")] {
            hear(&mut job, &mut courses, lane, line);
        }
        assert_eq!(job.downloads, [["youtube b".to_string(), "/b.mp3".into()], ["youtube a".to_string(), "/a.mp3".into()]]);
        assert_eq!((job.percent, job.speed.as_str()), (50.0, "3.0"));
        courses[0].ended(true); courses[1].ended(true);
        total(&mut job, &courses);
        assert_eq!(job.percent, 99.0);
    }
}
