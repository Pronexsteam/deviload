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
    post(endpoint, &body, None, proxy)
}
fn post(endpoint: &str, body: &Value, agent: Option<&str>, proxy: &str) -> Reply {
    let send = || {
        let mut request = client(proxy)?.post(format!("{ORIGIN}/youtubei/v1/{endpoint}?prettyPrint=false")).header("Origin", ORIGIN).json(body);
        if let Some(agent) = agent { request = request.header("User-Agent", agent); }
        request.send().map_err(|_| FAILED.to_owned())
    };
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
// The search inside a channel still tells its playlists in the old shape.
fn playlist(item: &Value) -> Option<Value> {
    let id = item["playlistId"].as_str().filter(|id| plain(id) && !id.starts_with("RD"))?;
    let title = text(&item["title"]);
    if title.is_empty() { return None; }
    let by = &item["longBylineText"];
    let count = Some(text(&item["videoCountText"])).filter(|count| !count.is_empty()).or_else(|| item["videoCount"].as_str().map(str::to_owned)).unwrap_or_default();
    Some(json!({"kind": "list", "id": id, "title": title, "channel": text(by), "channelId": channel_of(by), "count": count, "image": picture(item["thumbnails"].get(0).unwrap_or(&item["thumbnail"]))}))
}
fn items(value: &Value, out: &mut Vec<Value>) {
    match value {
        Value::Object(map) => for (name, inner) in map {
            match name.as_str() {
                "videoRenderer" | "compactVideoRenderer" | "gridVideoRenderer" | "playlistVideoRenderer" => out.extend(video(inner)),
                "lockupViewModel" => out.extend(lockup(inner)),
                "channelRenderer" => out.extend(channel(inner)),
                "playlistRenderer" => out.extend(playlist(inner)),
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
/// The orders a channel offers for its videos (new, popular, old), named in YouTube's own words; each opens by its token.
fn orders(body: &Value) -> Vec<Value> {
    let mut chips = Vec::new();
    each(body, "chipViewModel", &mut chips);
    chips.iter().filter_map(|chip| Some(json!({"name": Some(text(&chip["text"])).filter(|name| !name.is_empty())?, "more": find(&chip["tapCommand"], "token")?.as_str()?}))).take(4).collect()
}
fn station(value: &Value) -> Value {
    let body = body(value);
    let mut data = page(body);
    data["orders"] = json!(orders(body));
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
    let place = match crate::film_account::words(id, code, made) { Some(url) => json!({"url": url}), None => crate::music_engine::film(json!({"action": "film_words", "id": id, "code": code, "made": made}))? };
    let mut address = url::Url::parse(place["url"].as_str().ok_or("These subtitles are not available.")?).map_err(|_| FAILED)?;
    if address.scheme() != "https" || address.host_str() != Some("www.youtube.com") || address.path() != "/api/timedtext" { return Err(FAILED.into()); }
    address.query_pairs_mut().append_pair("fmt", "json3");
    if !to.is_empty() { address.query_pairs_mut().append_pair("tlang", to); }
    let value: Value = serde_json::from_slice(&read(client(proxy)?.get(address).send().map_err(|_| FAILED)?)?).map_err(|_| "These subtitles are not available.")?;
    Ok(json!(cues(&value)))
}

// ---- What people look for, while a word is being typed
fn suggested(value: &str, language: &str, proxy: &str) -> Reply {
    if !(2..=100).contains(&value.chars().count()) || value.chars().any(char::is_control) { return Ok(json!([])); }
    let language = if ["en", "ru", "es"].contains(&language) { language } else { "en" };
    let address = url::Url::parse_with_params("https://suggestqueries.google.com/complete/search", [("client", "firefox"), ("ds", "yt"), ("ie", "utf-8"), ("oe", "utf-8"), ("hl", language), ("q", value)]).map_err(|_| FAILED)?;
    let answer: Value = serde_json::from_slice(&read(client(proxy)?.get(address).timeout(Duration::from_secs(5)).send().map_err(|_| FAILED)?)?).map_err(|_| FAILED)?;
    Ok(json!(texts(&answer)))
}
fn texts(answer: &Value) -> Vec<&str> { answer[1].as_array().into_iter().flatten().filter_map(Value::as_str).filter(|text| !text.is_empty() && text.chars().count() <= 120).take(8).collect() }

// ---- What a link leads to, for the downloads
#[derive(Debug, PartialEq)]
enum Place { Film(String), List(String), Channel(String) }
/// Where a link of YouTube leads. None for what only yt-dlp can open: one's own lists and the inner pages of a channel.
fn place(address: &str) -> Option<Place> {
    let url = url::Url::parse(address).ok()?;
    let host = url.host_str()?.to_ascii_lowercase();
    let parts: Vec<&str> = url.path_segments()?.filter(|part| !part.is_empty()).collect();
    let asked = |name: &str| url.query_pairs().find(|(key, _)| key == name).map(|(_, value)| value.into_owned()).unwrap_or_default();
    let short = host == "youtu.be";
    if !short && !["youtube.com", "www.youtube.com", "m.youtube.com", "music.youtube.com"].contains(&host.as_str()) { return None; }
    let list = asked("list");
    if ["PL", "OLAK5uy_", "UU"].iter().any(|kind| list.starts_with(kind)) && plain(&list) { return Some(Place::List(list)); }
    let film = match parts.as_slice() {
        [id] if short => (*id).to_owned(),
        ["watch"] => asked("v"),
        ["shorts" | "live" | "embed", id, ..] => (*id).to_owned(),
        _ => String::new(),
    };
    // A mix has no end and is made for one viewer: its link means the video it was taken from.
    if video_id(&film) { return (list.is_empty() || list.starts_with("RD")).then_some(Place::Film(film)); }
    match parts.as_slice() {
        [name] if name.starts_with('@') => Some(Place::Channel((*name).to_owned())),
        ["channel", id] if id.starts_with("UC") && plain(id) => Some(Place::Channel((*id).to_owned())),
        ["c" | "user", _] => Some(Place::Channel(format!("{ORIGIN}{}", url.path()))),
        _ => None,
    }
}
/// The files of a film in yt-dlp's words, so that one reader serves both.
fn files(stream: &Value) -> Vec<Value> {
    let mut seen = HashSet::new();
    ["formats", "adaptiveFormats"].iter().filter_map(|name| stream[*name].as_array()).flatten().filter_map(|one| {
        if one["isDrc"] == true { return None; }
        let (mime, codecs) = one["mimeType"].as_str()?.split_once(';')?;
        let (kind, form) = mime.split_once('/')?;
        let codecs: Vec<&str> = codecs.split('"').nth(1)?.split(',').map(str::trim).collect();
        let film = kind == "video";
        let (picture, sound) = match codecs.as_slice() { [picture, sound, ..] => (*picture, *sound), [one] if film => (*one, "none"), [one] => ("none", *one), [] => return None };
        let number = |name: &str| one[name].as_u64().or_else(|| one[name].as_str()?.parse().ok());
        let (itag, voice) = (number("itag")?, one["audioTrack"]["id"].as_str().unwrap_or(""));
        // Every dub has the same number: the first is the film's own.
        let id = (0..100).map(|n| if n == 0 { itag.to_string() } else { format!("{itag}-{n}") }).find(|id| seen.insert(id.clone()))?;
        let mut file = json!({"format_id": id, "ext": if !film && form == "mp4" { "m4a" } else { form }, "vcodec": picture, "acodec": sound, "width": number("width"), "height": number("height"), "fps": number("fps"),
            "filesize": number("contentLength"), "language": voice.split('.').next(), "format_note": one["audioTrack"]["displayName"]});
        if !film { file["abr"] = json!(number("averageBitrate").or_else(|| number("bitrate")).map(|n| n as f64 / 1000.0)); }
        Some(file)
    }).collect()
}
fn film(id: &str, player: &Value) -> Option<Value> {
    let about = &player["videoDetails"];
    let title = about["title"].as_str().filter(|title| !title.is_empty())?;
    let files = files(&player["streamingData"]);
    let live = about["isLive"] == true;
    if player["playabilityStatus"]["status"] != "OK" || about["videoId"] != id || files.is_empty() && !live { return None; }
    let (mut own, mut made) = (json!({}), json!({}));
    for line in player["captions"]["playerCaptionsTracklistRenderer"]["captionTracks"].as_array().into_iter().flatten() {
        if let Some(code) = line["languageCode"].as_str() { (if line["kind"] == "asr" { &mut made } else { &mut own })[code] = json!([{}]); }
    }
    Some(json!({"id": id, "title": title, "channel": about["author"], "duration": about["lengthSeconds"].as_str().and_then(|n| n.parse::<f64>().ok()).filter(|n| *n > 0.0), "is_live": live,
        "formats": files, "subtitles": own, "automatic_captions": made}))
}
fn many(data: &Value) -> Option<Value> {
    let items = data["items"].as_array().filter(|items| !items.is_empty())?;
    let count: String = data["count"].as_str().unwrap_or("").chars().filter(char::is_ascii_digit).collect();
    Some(json!({"_type": "playlist", "title": data["title"].as_str().filter(|title| !title.is_empty())?, "channel": data["channel"].as_str().map(|by| by.strip_prefix("by ").unwrap_or(by)), "playlist_count": count.parse::<u64>().ok(),
        "thumbnail": data["face"].as_str().filter(|face| !face.is_empty()).or_else(|| items[0]["image"].as_str())}))
}
/// What stands behind a link of YouTube, asked directly, in yt-dlp's words: it answers before yt-dlp has even started.
/// None when YouTube wants a sign-in, does not answer soon or the link is another one: then yt-dlp looks, and says why.
pub fn look(address: &str, proxy: &str) -> Option<Reply> {
    let place = place(address)?;
    let (tell, told) = std::sync::mpsc::channel();
    let proxy = proxy.to_owned();
    std::thread::spawn(move || {
        let _ = tell.send(match place {
            Place::Film(id) => {
                let body = json!({"videoId": id, "contentCheckOk": true, "racyCheckOk": true, "context": {"client": {"clientName": "IOS", "clientVersion": "21.02.3", "deviceMake": "Apple", "deviceModel": "iPhone16,2",
                    "osName": "iPhone", "osVersion": "18.3.2.22D82", "hl": "en", "gl": "US"}}});
                post("player", &body, Some("com.google.ios.youtube/21.02.3 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X)"), &proxy).ok()
                    .and_then(|player| if player["playabilityStatus"]["status"] == "ERROR" { Some(Err("Video unavailable".into())) } else { film(&id, &player).map(Ok) })
            }
            Place::List(id) => call("cinemaList", &json!({"id": id}), &proxy).ok().and_then(|data| many(&data)).map(Ok),
            Place::Channel(id) => call("cinemaChannel", &json!({"id": id}), &proxy).ok().and_then(|data| many(&data)).map(Ok),
        });
    });
    told.recv_timeout(Duration::from_secs(6)).ok().flatten()
}
/// How many chapters a film has. YouTube takes twice as long to say it as everything else, so the card does not wait for it.
pub fn chapters(address: &str, proxy: &str) -> Reply {
    let Some(Place::Film(id)) = place(address) else { return Ok(json!(0)) };
    Ok(json!(described(&id, &ask("next", json!({"videoId": id}), "en", proxy)?)["chapters"].as_array().map_or(0, Vec::len)))
}
/// The name and the face of a link while yt-dlp is still at work, from the sites that give them to everybody.
pub fn glance(address: &str, proxy: &str) -> Reply {
    let url = url::Url::parse(address).map_err(|_| "Invalid request")?;
    let host = url.host_str().unwrap_or("").to_ascii_lowercase();
    let from = |own: &str| host == own || host.ends_with(&format!(".{own}"));
    let asked = if from("tiktok.com") { "https://www.tiktok.com/oembed" } else if from("vimeo.com") { "https://vimeo.com/api/oembed.json" } else if from("soundcloud.com") { "https://soundcloud.com/oembed?format=json" } else { return Ok(Value::Null) };
    let mut asked = url::Url::parse(asked).map_err(|_| FAILED)?;
    asked.query_pairs_mut().append_pair("url", address);
    let answer: Value = serde_json::from_slice(&read(client(proxy)?.get(asked).timeout(Duration::from_secs(6)).send().map_err(|_| FAILED)?)?).map_err(|_| FAILED)?;
    let short = |name: &str| answer[name].as_str().unwrap_or("").chars().take(300).collect::<String>();
    let (by, face) = (short("author_name"), answer["thumbnail_url"].as_str().filter(|url| url.starts_with("https://") && url.len() < 2000).unwrap_or(""));
    let title = short("title");
    if title.is_empty() && face.is_empty() { return Ok(Value::Null); }
    Ok(json!({"title": title.strip_suffix(&format!(" by {by}")).unwrap_or(&title), "channel": by, "thumbnail": face}))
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
            // Another order of the same page: its token is known from the page, or the page is read for it first.
            let order = args["order"].as_u64().unwrap_or(0) as usize;
            let chip = word("chip");
            if chip.len() > 20_000 || chip.chars().any(char::is_control) { return Err("Invalid request".into()); }
            if order > 0 && !chip.is_empty() {
                let data = ask("browse", json!({"continuation": chip}), &language, proxy).map(|answer| station(&answer));
                if let Ok(data) = data { if data["items"].as_array().is_some_and(|items| !items.is_empty()) { return Ok(data); } }
            }
            let wanted = word("find");
            if wanted.chars().count() > 200 { return Err("Enter a query of 1 to 200 characters".into()); }
            if !wanted.is_empty() { return Ok(station(&ask("browse", json!({"browseId": id, "params": "EgZzZWFyY2jyBgQKAloA", "query": wanted}), &language, proxy)?)); }
            let tab = match word("tab").as_str() { "lists" => "EglwbGF5bGlzdHPyBgQKAkIA", "live" => "EgdzdHJlYW1z8gYECgJ6AA==", _ => "EgZ2aWRlb3PyBgQKAjoA" };
            let mut data = station(&ask("browse", json!({"browseId": id, "params": tab}), &language, proxy)?);
            if let Some(token) = data["orders"][order]["more"].as_str().filter(|_| order > 0) {
                let other = station(&ask("browse", json!({"continuation": token}), &language, proxy)?);
                for key in ["items", "more"] { data[key] = other[key].clone(); }
            }
            Ok(data)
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
            let (slot, what) = (word("slot"), word("what"));
            let guest = |id: &str| crate::music_engine::film(json!({"action": "film", "id": id, "height": args["height"].as_u64().unwrap_or(1080).clamp(144, 4320), "at": args["at"].as_f64().unwrap_or(0.0).clamp(0.0, 360_000.0),
                "slot": slot, "what": what, "voice": word("voice"), "even": args["even"] == true}));
            use crate::film_account as account;
            if args["fresh"] == true { account::forget(&id); }
            // What is only looked at in passing, or got ready for later, is never asked for with the listener's sign-in.
            let session = if id.is_empty() || slot == "next" { None } else { crate::music::account_session() };
            // A film the sign-in has opened stays with it: its other levels and voices come the same way.
            if let Some(session) = session.as_ref().filter(|_| account::is_known(&id)) { let _ = guest(""); return account::open(args, session, proxy); }
            let answer = guest(&id);
            let refused = match &answer { Ok(answer) => account::helps(answer), Err(reason) => { let reason = reason.to_ascii_lowercase(); ["403", "429", "limit", "sign in", "login"].iter().any(|word| reason.contains(word)) } };
            if let Some(session) = session.filter(|_| refused) { return account::open(args, &session, proxy); }
            account::close(&slot, &what);
            answer
        }
        "cinemaSuggest" => suggested(&word("value"), &language, proxy),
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
    #[test] fn advice_is_a_short_list_of_words() {
        assert_eq!(texts(&json!(["cat", ["cats", "", {"x": 1}, "cat videos"], [], {}])), ["cats", "cat videos"]);
        assert_eq!(texts(&json!(["a", (0..30).map(|n| n.to_string()).collect::<Vec<_>>()])).len(), 8); assert!(texts(&json!({})).is_empty());
    }
    #[test] fn a_link_is_known_by_its_address_alone() {
        let film = |id: &str| Some(Place::Film(id.into()));
        for address in ["https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=5", "https://youtu.be/dQw4w9WgXcQ?si=x", "https://m.youtube.com/shorts/dQw4w9WgXcQ", "https://music.youtube.com/watch?v=dQw4w9WgXcQ&list=RDAMVMx"] { assert_eq!(place(address), film("dQw4w9WgXcQ"), "{address}"); }
        assert_eq!(place("https://www.youtube.com/watch?v=dQw4w9WgXcQ&list=PLabc"), Some(Place::List("PLabc".into())));
        assert_eq!(place("https://www.youtube.com/@some"), Some(Place::Channel("@some".into())));
        for address in ["https://www.youtube.com/@some/streams", "https://www.youtube.com/playlist?list=LL", "https://www.youtube.com/watch?v=dQw4w9WgXcQ&list=WL", "https://youtube.com.evil/watch?v=dQw4w9WgXcQ", "https://vimeo.com/1"] { assert_eq!(place(address), None, "{address}"); }
    }
    #[test] fn a_film_is_told_in_the_words_of_yt_dlp_or_not_at_all() {
        let mut player = json!({"playabilityStatus": {"status": "OK"}, "videoDetails": {"videoId": "dQw4w9WgXcQ", "title": "T", "author": "C", "lengthSeconds": "213"}, "streamingData": {"adaptiveFormats": [
            {"itag": 137, "mimeType": "video/mp4; codecs=\"avc1.640028\"", "width": 1920, "height": 1080, "fps": 25, "contentLength": "1000"},
            {"itag": 140, "mimeType": "audio/mp4; codecs=\"mp4a.40.2\"", "averageBitrate": 129000, "contentLength": "200", "audioTrack": {"id": "en.4", "displayName": "English original"}},
            {"itag": 140, "mimeType": "audio/mp4; codecs=\"mp4a.40.2\"", "contentLength": "210", "audioTrack": {"id": "de.3"}}, {"itag": 140, "isDrc": true, "mimeType": "audio/mp4; codecs=\"mp4a.40.2\""}]},
            "captions": {"playerCaptionsTracklistRenderer": {"captionTracks": [{"languageCode": "en", "kind": "asr"}, {"languageCode": "de"}]}}});
        let info = film("dQw4w9WgXcQ", &player).unwrap();
        let files = crate::download_details::formats(&info);
        assert_eq!(files.iter().map(|one| one.id.as_str()).collect::<HashSet<_>>(), HashSet::from(["137", "140", "140-1"]));
        assert_eq!((files[0].height, files[0].bytes, files[0].has_audio, info["duration"].as_f64()), (Some(1080), Some(1000), false, Some(213.0)));
        assert_eq!(crate::download_details::subtitles(&info).len(), 2);
        player["playabilityStatus"]["status"] = json!("LOGIN_REQUIRED");
        assert!(film("dQw4w9WgXcQ", &player).is_none());
        assert_eq!(many(&json!({"title": "L", "count": "1,234 videos", "items": [{"image": "https://i.ytimg.com/a"}]})).unwrap()["playlist_count"], 1234);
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
    #[test] fn a_channel_offers_its_orders_and_its_search_keeps_playlists() {
        let chip = |name: &str, token: &str| json!({"chipViewModel": {"text": name, "tapCommand": {"innertubeCommand": {"continuationCommand": {"token": token}}}}});
        let list = json!({"playlistRenderer": {"playlistId": "PLabc", "title": {"simpleText": "L"}, "videoCount": "12", "longBylineText": {"runs": [{"text": "C", "navigationEndpoint": {"browseEndpoint": {"browseId": "UCabc"}}}]}, "thumbnails": [{"thumbnails": [{"url": "https://i.ytimg.com/vi/a/1.jpg", "width": 100}]}]}});
        let data = station(&json!({"contents": {"twoColumnBrowseResultsRenderer": {"tabs": [{"header": [chip("Latest", "a"), chip("Popular", "b"), json!({"chipViewModel": {"text": "Broken"}})], "contents": [list]}]}}}));
        assert_eq!(data["orders"], json!([{"name": "Latest", "more": "a"}, {"name": "Popular", "more": "b"}]));
        assert_eq!((data["items"][0]["kind"].as_str(), data["items"][0]["count"].as_str(), data["items"][0]["image"].as_str(), data["items"][0]["channelId"].as_str()), (Some("list"), Some("12"), Some("https://i.ytimg.com/vi/a/1.jpg"), Some("UCabc")));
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
        for (name, args) in [("cinemaSearch", json!({"query": " "})), ("cinemaList", json!({"id": "../x"})), ("cinemaList", json!({"id": "RDabc"})), ("cinemaChannel", json!({"id": "https://evil.example/@a"})), ("cinemaChannel", json!({"id": "UCabc", "find": "x".repeat(201)})), ("cinemaChannel", json!({"id": "UCabc", "order": 1, "chip": "a\u{7}b"})), ("cinemaFilm", json!({"id": "short"})), ("cinemaWords", json!({"id": "abcdefghijk", "code": "ru&x=1"})), ("cinemaOther", json!({}))] { assert!(call(name, &args, "http://127.0.0.1:9").is_err(), "{name}"); }
    }
    // Asks YouTube itself, six questions: run by hand.
    #[test] #[ignore] fn channel_live() {
        let ask = |args: Value| { let began = std::time::Instant::now(); let data = call("cinemaChannel", &args, "").unwrap_or_else(|error| panic!("{args}: {error}")); println!("{}ms rows={} more={} orders={:?}", began.elapsed().as_millis(), data["items"].as_array().map_or(0, Vec::len), data["more"].as_str().unwrap_or("").len(), data["orders"].as_array().map(|all| all.iter().map(|one| one["name"].as_str().unwrap_or("").to_owned()).collect::<Vec<_>>())); for item in data["items"].as_array().unwrap().iter().take(3) { println!("   {} | {} | {} | {}", item["kind"], item["title"], item["views"], item["when"]); } data };
        let first = ask(json!({"id": "@NASA", "language": "ru"}));
        let best = ask(json!({"id": first["id"], "language": "ru", "order": 1, "chip": first["orders"][1]["more"]}));
        assert!(best["items"].as_array().unwrap().len() > 9 && best["items"][0]["id"] != first["items"][0]["id"]);
        assert!(ask(json!({"more": best["more"], "language": "ru"}))["items"].as_array().unwrap().len() > 9);
        // Without its token, or with one that no longer opens, the page is read first.
        assert!(!ask(json!({"id": first["id"], "language": "en", "order": 2, "chip": "old"}))["items"].as_array().unwrap().is_empty());
        let found = ask(json!({"id": first["id"], "language": "ru", "find": "moon landing"}));
        assert!(found["items"].as_array().unwrap().len() > 9 && !ask(json!({"more": found["more"], "language": "ru"}))["items"].as_array().unwrap().is_empty());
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
