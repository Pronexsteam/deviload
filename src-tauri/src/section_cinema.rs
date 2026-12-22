//! Cinema of the Qt player: YouTube's public search, channels, playlists and what is known about a video, asked
//! directly and without any account; and the streams of a film from the music engine. Watch history stays with the player.
use serde_json::{json, Value};
use std::{collections::HashSet, io::Read, sync::{Mutex, OnceLock}, time::Duration};

const ORIGIN: &str = "https://www.youtube.com";
const FAILED: &str = "YouTube did not answer. Check the connection and try again.";
const LIMIT: u64 = 12 * 1024 * 1024;
const VERSION: &str = "2.20261201.00.00";
type Reply = Result<Value, String>;

pub fn video_id(id: &str) -> bool { id.len() == 11 && plain(id) }
fn plain(id: &str) -> bool { !id.is_empty() && id.len() <= 160 && id.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'_' || b == b'-') }

fn client(proxy: &str) -> Result<reqwest::blocking::Client, String> {
    static KEPT: OnceLock<Mutex<Option<(String, reqwest::blocking::Client)>>> = OnceLock::new();
    let mut kept = KEPT.get_or_init(Mutex::default).lock().unwrap();
    if let Some((key, client)) = kept.as_ref() { if key == proxy { return Ok(client.clone()); } }
    let _ = rustls::crypto::ring::default_provider().install_default();
    let mut builder = reqwest::blocking::Client::builder().timeout(Duration::from_secs(20)).connect_timeout(Duration::from_secs(8)).redirect(reqwest::redirect::Policy::none())
        .user_agent("Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0.0.0 Safari/537.36");
    if !proxy.is_empty() { builder = builder.proxy(reqwest::Proxy::all(proxy).map_err(|_| FAILED)?); }
    let client = builder.build().map_err(|_| FAILED)?;
    *kept = Some((proxy.to_owned(), client.clone()));
    Ok(client)
}
fn read(response: reqwest::blocking::Response) -> Result<Vec<u8>, String> {
    // Too many questions: YouTube answers 429, 403 or sends one to its "sorry" page.
    if matches!(response.status().as_u16(), 302 | 303 | 403 | 429) { return Err("YouTube is temporarily limiting requests. Try again later.".into()); }
    let mut bytes = Vec::new();
    response.error_for_status().map_err(|_| FAILED)?.take(LIMIT + 1).read_to_end(&mut bytes).map_err(|_| FAILED)?;
    if bytes.len() as u64 > LIMIT { return Err(FAILED.into()); }
    Ok(bytes)
}
fn ask(endpoint: &str, mut body: Value, language: &str, proxy: &str) -> Reply {
    let language = if ["en", "ru", "es"].contains(&language) { language } else { "en" };
    body["context"] = json!({"client": {"clientName": "WEB", "clientVersion": VERSION, "hl": language, "gl": "US"}});
    let send = || client(proxy)?.post(format!("{ORIGIN}/youtubei/v1/{endpoint}?prettyPrint=false")).header("Origin", ORIGIN).json(&body).send().map_err(|_| FAILED.to_owned());
    // One lost connection is not a reason to show an error.
    let bytes = read(send().or_else(|_| send())?)?;
    let value: Value = serde_json::from_slice(&bytes).map_err(|_| FAILED)?;
    if value.get("error").is_some() { return Err(FAILED.into()); }
    Ok(value)
}

// ---- Reading the answers
fn find<'a>(value: &'a Value, key: &str) -> Option<&'a Value> {
    match value {
        Value::Object(map) => map.get(key).or_else(|| map.values().find_map(|inner| find(inner, key))),
        Value::Array(list) => list.iter().find_map(|inner| find(inner, key)),
        _ => None,
    }
}
fn each<'a>(value: &'a Value, key: &str, out: &mut Vec<&'a Value>) {
    match value {
        Value::Object(map) => for (name, inner) in map { if name == key { out.push(inner) } else { each(inner, key, out) } },
        Value::Array(list) => for inner in list { each(inner, key, out) },
        _ => {}
    }
}
fn text(value: &Value) -> String {
    if let Some(plain) = value.as_str().or_else(|| value["simpleText"].as_str()).or_else(|| value["content"].as_str()) { return plain.trim().to_owned(); }
    value["runs"].as_array().into_iter().flatten().filter_map(|run| run["text"].as_str()).collect::<String>().trim().to_owned()
}
pub fn clock(value: &str) -> Option<u64> {
    let parts: Vec<u64> = value.trim().split(':').map(|part| part.trim().parse().ok()).collect::<Option<_>>()?;
    (2..=3).contains(&parts.len()).then(|| parts.iter().fold(0, |sum, part| sum * 60 + part))
}
// The largest picture of a list, always over https from YouTube's own picture hosts.
fn picture(value: &Value) -> String {
    let list = value["thumbnails"].as_array().or_else(|| value["sources"].as_array());
    let best = list.into_iter().flatten().max_by_key(|one| one["width"].as_u64().unwrap_or(0)).and_then(|one| one["url"].as_str()).unwrap_or("");
    let address = if best.starts_with("//") { format!("https:{best}") } else { best.to_owned() };
    let known = url::Url::parse(&address).ok().is_some_and(|url| url.scheme() == "https" && url.host_str().is_some_and(|host| ["ytimg.com", "ggpht.com", "googleusercontent.com"].iter().any(|own| host == *own || host.ends_with(&format!(".{own}")))));
    if known { address } else { String::new() }
}
fn poster(id: &str) -> String { format!("https://i.ytimg.com/vi/{id}/mqdefault.jpg") }
fn channel_of(value: &Value) -> String { find(value, "browseId").and_then(Value::as_str).filter(|id| id.starts_with("UC") && plain(id)).unwrap_or("").to_owned() }

fn video(item: &Value) -> Option<Value> {
    let id = item["videoId"].as_str().filter(|id| video_id(id))?;
    let title = text(&item["title"]);
    if title.is_empty() || item["isPlayable"] == false || item["upcomingEventData"].is_object() { return None; }
    let badge = item["thumbnailOverlays"].as_array().into_iter().flatten().find_map(|one| one["thumbnailOverlayTimeStatusRenderer"]["style"].as_str()).unwrap_or("");
    if badge == "SHORTS" { return None; }
    let by = [&item["ownerText"], &item["longBylineText"], &item["shortBylineText"]].into_iter().find(|one| !text(one).is_empty());
    let live = badge == "LIVE" || item["badges"].as_array().into_iter().flatten().any(|one| one["metadataBadgeRenderer"]["style"] == "BADGE_STYLE_TYPE_LIVE_NOW");
    let views = [&item["shortViewCountText"], &item["viewCountText"]].into_iter().map(text).find(|one| !one.is_empty()).unwrap_or_default();
    Some(json!({"kind": "video", "id": id, "title": title, "channel": by.map(text).unwrap_or_default(), "channelId": by.map(channel_of).unwrap_or_default(),
        "face": find(&item["channelThumbnailSupportedRenderers"], "thumbnail").map(picture).unwrap_or_default(), "seconds": clock(&text(&item["lengthText"])), "live": live,
        "views": views, "when": text(&item["publishedTimeText"]), "image": poster(id)}))
}
// The shape YouTube moves everything to. What it is about is told by contentType.
fn lockup(item: &Value) -> Option<Value> {
    let id = item["contentId"].as_str().filter(|id| plain(id))?;
    let about = &item["metadata"]["lockupMetadataViewModel"];
    let title = text(&about["title"]);
    if title.is_empty() { return None; }
    let rows: Vec<Vec<&Value>> = about["metadata"]["contentMetadataViewModel"]["metadataRows"].as_array().into_iter().flatten().map(|row| row["metadataParts"].as_array().into_iter().flatten().collect()).collect();
    let mut badges = Vec::new();
    each(&item["contentImage"], "thumbnailBadgeViewModel", &mut badges);
    let marks: Vec<String> = badges.iter().map(|badge| text(&badge["text"])).collect();
    let live = badges.iter().any(|badge| badge["badgeStyle"].as_str().is_some_and(|style| style.contains("LIVE")));
    let word = |part: &&Value| text(&part["text"]);
    match item["contentType"].as_str().unwrap_or("") {
        "LOCKUP_CONTENT_TYPE_VIDEO" | "LOCKUP_CONTENT_TYPE_EPISODE" | "LOCKUP_CONTENT_TYPE_MOVIE" => {
            if !video_id(id) { return None; }
            // On a channel's own page the first row is already the numbers, elsewhere it is the channel.
            let named = rows.len() > 1 && rows[0].len() == 1;
            let numbers: Vec<String> = rows.get(usize::from(named)).into_iter().flatten().map(word).filter(|one| !one.is_empty()).collect();
            let by = named.then(|| rows[0][0]);
            Some(json!({"kind": "video", "id": id, "title": title, "channel": by.map(|part| text(&part["text"])).unwrap_or_default(),
                "channelId": Some(channel_of(&about["image"])).filter(|id| !id.is_empty()).or_else(|| by.map(channel_of)).unwrap_or_default(),
                "face": find(&about["image"], "image").map(picture).unwrap_or_default(), "seconds": marks.iter().find_map(|mark| clock(mark)), "live": live,
                "views": numbers.first().cloned().unwrap_or_default(), "when": if numbers.len() > 1 { numbers.last().cloned().unwrap_or_default() } else { String::new() }, "image": poster(id)}))
        }
        "LOCKUP_CONTENT_TYPE_PLAYLIST" | "LOCKUP_CONTENT_TYPE_PODCAST" => {
            // A mix goes on without an end and needs a session; it is no playlist to open here.
            if id.starts_with("RD") { return None; }
            let by = rows.first().and_then(|row| row.first());
            Some(json!({"kind": "list", "id": id, "title": title, "channel": by.map(word).unwrap_or_default(), "channelId": channel_of(about),
                "count": marks.iter().find(|mark| mark.chars().any(|c| c.is_ascii_digit())).cloned().unwrap_or_default(), "image": find(&item["contentImage"], "image").map(picture).unwrap_or_default()}))
        }
        _ => None,
    }
}
fn channel(item: &Value) -> Option<Value> {
    let id = item["channelId"].as_str().filter(|id| plain(id))?;
    // YouTube writes the followers into the "video count" and the @name into the "subscriber count".
    let (one, two) = (text(&item["videoCountText"]), text(&item["subscriberCountText"]));
    Some(json!({"kind": "channel", "id": id, "title": text(&item["title"]), "about": text(&item["descriptionSnippet"]), "followers": if two.starts_with('@') { one } else { two }, "image": picture(&item["thumbnail"])}))
}
fn items(value: &Value, out: &mut Vec<Value>) {
    match value {
        Value::Object(map) => for (name, inner) in map {
            match name.as_str() {
                "videoRenderer" | "compactVideoRenderer" | "gridVideoRenderer" | "playlistVideoRenderer" => out.extend(video(inner)),
                "lockupViewModel" => out.extend(lockup(inner)),
                "channelRenderer" => out.extend(channel(inner)),
                // Shorts and paid places are not for a cinema.
                "reelShelfRenderer" | "gridShelfViewModel" | "shortsLockupViewModel" | "adSlotRenderer" | "movieRenderer" => {}
                _ => items(inner, out),
            }
        },
        Value::Array(list) => for inner in list { items(inner, out) },
        _ => {}
    }
}
fn rows(value: &Value) -> Vec<Value> {
    let (mut found, mut seen) = (Vec::new(), HashSet::new());
    items(value, &mut found);
    found.retain(|item| seen.insert(format!("{}{}", item["kind"], item["id"])));
    found
}
fn next(value: &Value) -> String { tokens(value).pop().unwrap_or_default() }
// The tokens of the next pages, in the order in which their ends are reached.
fn tokens(value: &Value) -> Vec<String> {
    let (mut found, mut list) = (Vec::new(), Vec::new());
    each(value, "continuationItemRenderer", &mut found);
    each(value, "continuationItemViewModel", &mut list);
    found.extend(list);
    found.iter().filter_map(|one| find(one, "token")).filter_map(Value::as_str).map(str::to_owned).collect()
}
fn page(value: &Value) -> Value { json!({"items": rows(value), "more": next(value)}) }

// Only the body of a search answer, without the filters and the shelf beside it.
fn searched(value: &Value) -> Value {
    let body = find(value, "primaryContents").or_else(|| find(value, "onResponseReceivedCommands")).unwrap_or(value);
    page(body)
}
// The next page of a list comes beside an empty copy of the page itself.
fn body(value: &Value) -> &Value {
    let whole = find(value, "twoColumnBrowseResultsRenderer").filter(|one| !rows(one).is_empty());
    whole.or_else(|| value.get("onResponseReceivedActions")).unwrap_or(value)
}
fn listed(value: &Value) -> Value {
    let body = body(value);
    let mut data = page(body);
    // The videos go on by the first token; the one after them belongs to the page around the list.
    data["more"] = json!(tokens(body).into_iter().next().unwrap_or_default());
    if let Some(head) = find(value, "pageHeaderViewModel") {
        let mut parts = Vec::new();
        each(&head["metadata"], "metadataParts", &mut parts);
        let words: Vec<String> = parts.iter().filter_map(|row| row.as_array()).flatten().map(|part| text(&part["text"])).filter(|one| !one.is_empty()).collect();
        data["title"] = json!(find(value, "playlistMetadataRenderer").map(|one| text(&one["title"])).filter(|one| !one.is_empty()).or_else(|| find(&head["title"], "text").map(text)).unwrap_or_default());
        data["channel"] = json!(find(&head["metadata"], "avatarStackViewModel").map(|one| text(&one["text"])).unwrap_or_default());
        data["channelId"] = json!(channel_of(&head["metadata"]));
        data["count"] = json!(words.iter().find(|word| word.chars().any(|c| c.is_ascii_digit())).cloned().unwrap_or_default());
    }
    data
}
fn station(value: &Value) -> Value {
    let body = body(value);
    let mut data = page(body);
    if let Some(about) = find(value, "channelMetadataRenderer") {
        let name = text(&about["title"]);
        let face = picture(&about["avatar"]);
        let id = about["externalId"].as_str().unwrap_or("").to_owned();
        let mut parts = Vec::new();
        if let Some(head) = find(value, "pageHeaderViewModel") { each(&head["metadata"], "metadataParts", &mut parts); }
        let words: Vec<String> = parts.iter().filter_map(|row| row.as_array()).flatten().map(|part| text(&part["text"])).filter(|one| !one.is_empty() && !one.starts_with('@')).collect();
        if let Some(list) = data["items"].as_array_mut() {
            for item in list { if item["kind"] == "list" || item["kind"] == "video" && item["channel"].as_str() == Some("") { item["channel"] = json!(name); } if item["kind"] == "video" && item["channelId"].as_str() == Some("") { item["channelId"] = json!(id); item["face"] = json!(face); } }
        }
        data["banner"] = json!(find(value, "imageBannerViewModel").and_then(|one| find(one, "image")).map(picture).unwrap_or_default());
        for (key, one) in [("id", id), ("title", name), ("about", text(&about["description"])), ("face", face), ("followers", words.first().cloned().unwrap_or_default())] { data[key] = json!(one); }
    }
    data
}
fn described(id: &str, value: &Value) -> Value {
    let first = find(value, "videoPrimaryInfoRenderer").unwrap_or(&Value::Null);
    let second = find(value, "videoSecondaryInfoRenderer").unwrap_or(&Value::Null);
    let owner = find(second, "videoOwnerRenderer").unwrap_or(&Value::Null);
    let mut marks = Vec::new();
    each(value, "macroMarkersListItemRenderer", &mut marks);
    let mut seen = HashSet::new();
    let mut chapters: Vec<(u64, Value)> = marks.iter().filter_map(|mark| {
        let at = clock(&text(&mark["timeDescription"]))?;
        let name = text(&mark["title"]);
        (!name.is_empty() && seen.insert(at)).then(|| (at, json!({"at": at, "title": name, "image": picture(&mark["thumbnail"])})))
    }).collect();
    chapters.sort_by_key(|one| one.0);
    let mut lists = Vec::new();
    each(value, "macroMarkersListEntity", &mut lists);
    let heat: Vec<f64> = lists.iter().find(|one| one["markersList"]["markerType"] == "MARKER_TYPE_HEATMAP").and_then(|one| one["markersList"]["markers"].as_array()).into_iter().flatten().take(200)
        .map(|mark| mark["intensityScoreNormalized"].as_f64().unwrap_or(0.0).clamp(0.0, 1.0)).collect();
    let beside = find(value, "secondaryResults").unwrap_or(&Value::Null);
    let related: Vec<Value> = rows(beside).into_iter().filter(|item| item["id"] != id).collect();
    json!({"id": id, "title": text(&first["title"]), "views": find(first, "shortViewCount").or_else(|| find(first, "viewCount")).map(text).unwrap_or_default(), "when": text(&first["relativeDateText"]), "date": text(&first["dateText"]),
        "channel": text(&owner["title"]), "channelId": channel_of(&owner["navigationEndpoint"]), "face": picture(&owner["thumbnail"]), "followers": text(&owner["subscriberCountText"]),
        "about": text(&second["attributedDescription"]).chars().take(6000).collect::<String>(), "chapters": chapters.into_iter().map(|one| one.1).collect::<Vec<_>>(), "heat": heat, "related": related, "more": next(beside)})
}

// Lines of subtitles. Made ones repeat the line before in a second row; only new words count.
fn cues(value: &Value) -> Vec<Value> {
    let mut out: Vec<(f64, f64, String)> = Vec::new();
    for event in value["events"].as_array().into_iter().flatten() {
        let words: String = event["segs"].as_array().into_iter().flatten().filter_map(|part| part["utf8"].as_str()).collect();
        let words = words.replace(['\u{200b}', '\u{200e}'], "").trim().to_owned();
        if words.is_empty() || event["aAppend"] == 1 { continue; }
        let from = event["tStartMs"].as_f64().unwrap_or(0.0) / 1000.0;
        let to = from + event["dDurationMs"].as_f64().unwrap_or(3000.0) / 1000.0;
        if let Some(last) = out.last_mut() { if last.2 == words && from <= last.1 + 0.05 { last.1 = to.max(last.1); continue; } if last.1 > from { last.1 = from; } }
        out.push((from, to, words));
    }
    out.into_iter().filter(|one| one.1 > one.0).take(20_000).map(|(from, to, words)| json!([from, to, words])).collect()
}
fn words(id: &str, code: &str, made: bool, to: &str, proxy: &str) -> Reply {
    let known = |code: &str| !code.is_empty() && code.len() <= 20 && code.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'-');
    if !video_id(id) || !known(code) || !(to.is_empty() || known(to)) { return Err("Invalid request".into()); }
    let place = crate::music_engine::film(json!({"action": "film_words", "id": id, "code": code, "made": made}))?;
    let mut address = url::Url::parse(place["url"].as_str().ok_or("These subtitles are not available.")?).map_err(|_| FAILED)?;
    if address.scheme() != "https" || address.host_str() != Some("www.youtube.com") || address.path() != "/api/timedtext" { return Err(FAILED.into()); }
    address.query_pairs_mut().append_pair("fmt", "json3");
    if !to.is_empty() { address.query_pairs_mut().append_pair("tlang", to); }
    let value: Value = serde_json::from_slice(&read(client(proxy)?.get(address).send().map_err(|_| FAILED)?)?).map_err(|_| "These subtitles are not available.")?;
    Ok(json!(cues(&value)))
}

pub fn call(name: &str, args: &Value, proxy: &str) -> Reply {
    let word = |key: &str| args[key].as_str().unwrap_or("").trim().to_owned();
    let language = word("language");
    let more = word("more");
    if more.len() > 20_000 || more.chars().any(char::is_control) { return Err("Invalid request".into()); }
    match name {
        "cinemaSearch" => {
            if !more.is_empty() { return Ok(searched(&ask("search", json!({"continuation": more}), &language, proxy)?)); }
            let query = word("query");
            if query.is_empty() || query.chars().count() > 200 { return Err("Enter a query of 1 to 200 characters".into()); }
            // YouTube's own filters: what is looked for, and how long it is.
            let filter = match word("kind").as_str() { "list" => "EgIQAw==", "channel" => "EgIQAg==", "live" => "EgJAAQ==", "long" => "EgQQARgC", "new" => "EgQIAxAB", "best" => "CAMSAhAB", "4k" => "EgJwAQ==", _ => "" };
            Ok(searched(&ask("search", json!({"query": query, "params": filter}), &language, proxy)?))
        }
        "cinemaList" => {
            if !more.is_empty() { return Ok(listed(&ask("browse", json!({"continuation": more}), &language, proxy)?)); }
            let id = word("id");
            if !plain(&id) || id.starts_with("RD") { return Err("This playlist cannot be opened.".into()); }
            let data = listed(&ask("browse", json!({"browseId": format!("VL{}", id.trim_start_matches("VL"))}), &language, proxy)?);
            if data["items"].as_array().is_none_or(Vec::is_empty) { return Err("This playlist is private or empty.".into()); }
            Ok(data)
        }
        "cinemaChannel" => {
            if !more.is_empty() { return Ok(station(&ask("browse", json!({"continuation": more}), &language, proxy)?)); }
            let mut id = word("id");
            // A handle or a named address leads to the channel's own id.
            if !id.starts_with("UC") {
                let address = url::Url::parse(&if id.starts_with('@') { format!("{ORIGIN}/{id}") } else { id.clone() }).map_err(|_| "This channel was not found.")?;
                if address.scheme() != "https" || !matches!(address.host_str(), Some("www.youtube.com" | "youtube.com" | "m.youtube.com")) { return Err("This channel was not found.".into()); }
                let found = ask("navigation/resolve_url", json!({"url": format!("{ORIGIN}{}", address.path())}), &language, proxy).map_err(|_| "This channel was not found.")?;
                id = channel_of(&found);
            }
            if !plain(&id) { return Err("This channel was not found.".into()); }
            let tab = match word("tab").as_str() { "lists" => "EglwbGF5bGlzdHPyBgQKAkIA", "live" => "EgdzdHJlYW1z8gYECgJ6AA==", _ => "EgZ2aWRlb3PyBgQKAjoA" };
            Ok(station(&ask("browse", json!({"browseId": id, "params": tab}), &language, proxy)?))
        }
        "cinemaAbout" => {
            let id = word("id");
            if !more.is_empty() { let value = ask("next", json!({"continuation": more}), &language, proxy)?; return Ok(json!({"related": rows(&value), "more": next(&value)})); }
            if !video_id(&id) { return Err("Invalid request".into()); }
            Ok(described(&id, &ask("next", json!({"videoId": id}), &language, proxy)?))
        }
        "cinemaFilm" => {
            let id = word("id");
            if !id.is_empty() && !video_id(&id) { return Err("Invalid request".into()); }
            crate::music_engine::film(json!({"action": "film", "id": id, "height": args["height"].as_u64().unwrap_or(1080).clamp(144, 4320), "at": args["at"].as_f64().unwrap_or(0.0).clamp(0.0, 360_000.0),
                "slot": word("slot"), "what": word("what"), "voice": word("voice"), "even": args["even"] == true}))
        }
        "cinemaState" => crate::music_engine::film(json!({"action": "film_state", "slot": word("slot"), "sound": word("sound")})),
        "cinemaWords" => words(&word("id"), &word("code"), args["made"] == true, &word("to"), proxy),
        _ => Err("Unknown command".into()),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test] fn times_and_words_are_read_in_every_shape() {
        assert_eq!(clock("7:45"), Some(465)); assert_eq!(clock("1:02:03"), Some(3723)); assert_eq!(clock("LIVE"), None); assert_eq!(clock("12"), None);
        assert_eq!(text(&json!({"runs": [{"text": "A "}, {"text": "b"}]})), "A b"); assert_eq!(text(&json!({"content": " c "})), "c");
        assert_eq!(picture(&json!({"thumbnails": [{"url": "//yt3.ggpht.com/a", "width": 9}, {"url": "https://yt3.ggpht.com/b", "width": 4}]})), "https://yt3.ggpht.com/a");
        assert_eq!(picture(&json!({"sources": [{"url": "https://ytimg.com.evil/a"}]})), "");
    }
    #[test] fn search_keeps_videos_playlists_and_channels_without_shorts_and_twins() {
        let video = |id: &str, style: &str| json!({"videoRenderer": {"videoId": id, "title": {"runs": [{"text": "T"}]}, "lengthText": {"simpleText": "1:00"}, "ownerText": {"runs": [{"text": "C", "navigationEndpoint": {"browseEndpoint": {"browseId": "UCabc"}}}]}, "thumbnailOverlays": [{"thumbnailOverlayTimeStatusRenderer": {"style": style}}]}});
        let list = json!({"lockupViewModel": {"contentId": "PLabc", "contentType": "LOCKUP_CONTENT_TYPE_PLAYLIST", "contentImage": {"x": {"thumbnailBadgeViewModel": {"text": "17 videos"}}}, "metadata": {"lockupMetadataViewModel": {"title": {"content": "L"}, "metadata": {"contentMetadataViewModel": {"metadataRows": [{"metadataParts": [{"text": {"content": "Owner"}}]}]}}}}}});
        let answer = json!({"contents": {"primaryContents": [video("abcdefghijk", "DEFAULT"), video("abcdefghijk", "DEFAULT"), video("bbbbbbbbbbb", "SHORTS"), video("ccccccccccc", "LIVE"), list, {"channelRenderer": {"channelId": "UCabc", "title": {"simpleText": "N"}, "videoCountText": {"simpleText": "5 fans"}, "subscriberCountText": {"simpleText": "@n"}}}, {"continuationItemRenderer": {"continuationEndpoint": {"continuationCommand": {"token": "go"}}}}], "secondaryContents": [video("ddddddddddd", "DEFAULT")]}});
        let data = searched(&answer); let rows = data["items"].as_array().unwrap();
        assert_eq!(rows.iter().map(|row| row["id"].as_str().unwrap()).collect::<Vec<_>>(), ["abcdefghijk", "ccccccccccc", "PLabc", "UCabc"]);
        assert_eq!((rows[0]["seconds"].as_u64(), rows[0]["channelId"].as_str(), rows[1]["live"].as_bool()), (Some(60), Some("UCabc"), Some(true)));
        assert_eq!((rows[2]["count"].as_str(), rows[2]["channel"].as_str(), rows[3]["followers"].as_str(), data["more"].as_str()), (Some("17 videos"), Some("Owner"), Some("5 fans"), Some("go")));
    }
    #[test] fn a_video_tells_its_chapters_once_and_in_order() {
        let mark = |at: &str| json!({"macroMarkersListItemRenderer": {"title": {"simpleText": "Part"}, "timeDescription": {"simpleText": at}}});
        let data = described("abcdefghijk", &json!({"a": [mark("1:00"), mark("0:00"), mark("1:00")], "macroMarkersListEntity": {"markersList": {"markerType": "MARKER_TYPE_HEATMAP", "markers": [{"intensityScoreNormalized": 2.0}, {"intensityScoreNormalized": 0.5}]}}}));
        assert_eq!(data["chapters"].as_array().unwrap().iter().map(|one| one["at"].as_u64().unwrap()).collect::<Vec<_>>(), [0, 60]); assert_eq!(data["heat"], json!([1.0, 0.5]));
    }
    #[test] fn made_subtitles_do_not_repeat_or_overlap() {
        let said = cues(&json!({"events": [{"tStartMs": 0, "dDurationMs": 5000, "segs": [{"utf8": "one"}, {"utf8": " two"}]}, {"tStartMs": 2000, "aAppend": 1, "segs": [{"utf8": "\n"}]}, {"tStartMs": 3000, "dDurationMs": 2000, "segs": [{"utf8": "three"}]}, {"tStartMs": 5000, "dDurationMs": 1000, "segs": [{"utf8": "three"}]}]}));
        assert_eq!(said, [json!([0.0, 3.0, "one two"]), json!([3.0, 6.0, "three"])]);
    }
    #[test] fn wrong_requests_never_leave_the_computer() {
        for (name, args) in [("cinemaSearch", json!({"query": " "})), ("cinemaList", json!({"id": "../x"})), ("cinemaList", json!({"id": "RDabc"})), ("cinemaChannel", json!({"id": "https://evil.example/@a"})), ("cinemaFilm", json!({"id": "short"})), ("cinemaWords", json!({"id": "abcdefghijk", "code": "ru&x=1"})), ("cinemaOther", json!({}))] { assert!(call(name, &args, "http://127.0.0.1:9").is_err(), "{name}"); }
    }
    // Asks YouTube itself: run by hand.
    #[test] #[ignore] fn cinema_live() {
        let ask = |name: &str, args: Value| { let began = std::time::Instant::now(); let data = call(name, &args, "").unwrap_or_else(|error| panic!("{name}: {error}")); println!("{name} {args} {}ms rows={} more={}", began.elapsed().as_millis(), data["items"].as_array().or(data["related"].as_array()).map_or(0, Vec::len), data["more"].as_str().unwrap_or("").len()); data };
        let show = |data: &Value| for item in data["items"].as_array().or(data["related"].as_array()).unwrap().iter().take(2) { println!("   {item}") };
        for kind in ["", "list", "channel", "live", "long", "new", "best", "4k"] { let data = ask("cinemaSearch", json!({"query": "nature", "kind": kind, "language": "ru"})); show(&data); assert!(data["items"].as_array().unwrap().len() > 4, "{kind}"); if kind.is_empty() || kind == "list" { let more = ask("cinemaSearch", json!({"more": data["more"], "language": "ru"})); assert!(more["items"].as_array().unwrap().len() > 4); } }
        let data = ask("cinemaChannel", json!({"id": "@BlenderOfficial", "language": "ru"})); show(&data); println!("   {} | {} | {} | {}", data["title"], data["followers"], data["face"], data["banner"]); assert!(ask("cinemaChannel", json!({"more": data["more"], "language": "ru"}))["items"].as_array().unwrap().len() > 9);
        for tab in ["lists", "live"] { show(&ask("cinemaChannel", json!({"id": data["id"], "tab": tab, "language": "ru"}))); }
        let data = ask("cinemaList", json!({"id": "PLav47HAVZMjnA3P7yQvneyQPiVxZ6erFS", "language": "ru"})); show(&data); println!("   {} | {} | {}", data["title"], data["channel"], data["count"]);
        let lists = ask("cinemaSearch", json!({"query": "nature documentary full episodes", "kind": "list", "language": "en"}));
        let size = |item: &Value| item["count"].as_str().unwrap_or("").chars().filter(char::is_ascii_digit).collect::<String>().parse::<u32>().unwrap_or(0);
        let many = lists["items"].as_array().unwrap().iter().max_by_key(|item| size(item)).unwrap(); println!("   {} {}", many["id"], many["count"]);
        let long = ask("cinemaList", json!({"id": many["id"], "language": "ru"})); if size(many) > 110 { assert!(ask("cinemaList", json!({"more": long["more"]}))["items"].as_array().unwrap().len() > 3); }
        let data = ask("cinemaAbout", json!({"id": "eRsGyueVLvQ", "language": "ru"})); show(&data); println!("   {} | {} | {} | {} | chapters {} heat {}", data["title"], data["channel"], data["views"], data["when"], data["chapters"], data["heat"].as_array().unwrap().len()); assert!(ask("cinemaAbout", json!({"more": data["more"]}))["related"].as_array().unwrap().len() > 4);
    }
}
