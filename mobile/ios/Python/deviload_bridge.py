"""Deviload's link downloader inside Devil Music for iPhone: yt-dlp, run in the app's own Python.

The Swift side (DevilMusic/Downloader/PythonEngine.swift) starts one interpreter and calls `call(name, json)` from
background threads; every answer is a JSON object with "ok". A download writes its progress as JSON lines to a file
the app reads, and stops when the app creates the job's cancel file (the `.part` files stay, so the next attempt
continues them).

iOS has no ffmpeg, so formats are chosen that an iPhone can keep without converting: an MP4 with picture and sound,
or an H.264/HEVC MP4 picture and an AAC sound downloaded apart (the app joins them with AVFoundation), and for sound
an M4A, else an MP3, else whatever the site offers, saved as it is.
"""

import copy
import json
import os
import platform
import re
import sys
import threading
import time
import zipfile

# streams: the app can put an HLS stream into an MP4 itself (Android), so those formats count like plain files.
_state = {"path": None, "cache": None, "updated": None, "bundled": None, "streams": False}
_previews = {}
_previews_lock = threading.Lock()
PREVIEW_LIFETIME = 20 * 60

VIDEO_EXTS = {"mp4", "m4v", "mov"}
AAC_EXTS = {"m4a", "mp4", "aac"}
AUDIO_ONLY_EXTS = {"m4a", "aac", "mp3", "opus", "ogg", "oga", "wav", "flac", "weba", "webm"}
DIRECT = ("https", "http", "http_dash_segments", "http_dash_segments_generator")
HLS = ("m3u8_native", "m3u8")


class Cancelled(Exception):
    pass


# ---------------------------------------------------------------------------------------------------------------
# Format choice (pure functions, tested by test_deviload_bridge.py)

def _codec(value):
    return (value or "").lower()


def _height(fmt):
    return fmt.get("height") or 0


def _protocol(fmt):
    return (fmt.get("protocol") or "https").split("+")[0]


def is_direct(fmt):
    return _protocol(fmt) in DIRECT


def is_hls(fmt):
    return _protocol(fmt) in HLS


def is_usable(fmt):
    """What the app can keep, join or take the sound out of."""
    return is_direct(fmt) or (_state["streams"] and is_hls(fmt))


def is_audio_only(fmt):
    vcodec, acodec = _codec(fmt.get("vcodec")), _codec(fmt.get("acodec"))
    if vcodec == "none":
        return acodec != "none"
    # Unknown codecs: the extension tells (a plain .mp3 link from the generic extractor).
    return not vcodec and not acodec and (fmt.get("ext") or "") in AUDIO_ONLY_EXTS - {"webm"} and not _height(fmt)


def is_video_only(fmt):
    return _codec(fmt.get("vcodec")) != "none" and _codec(fmt.get("acodec")) == "none"


def has_both(fmt):
    return not is_audio_only(fmt) and _codec(fmt.get("vcodec")) != "none" and _codec(fmt.get("acodec")) != "none"


def video_rank(fmt):
    """0 for H.264 (and an unknown codec in MP4, nearly always H.264), 1 for HEVC, None for what an iPhone does
    not play in MP4."""
    vcodec = _codec(fmt.get("vcodec"))
    if vcodec.startswith(("avc1", "avc3", "h264")) or not vcodec:
        return 0
    if vcodec.startswith(("hvc1", "hev1", "h265", "hevc", "bytevc1")):
        return 1
    return None


def audio_rank(fmt):
    """0 for AAC, 1 for MP3, 2 for an unknown codec, None for Opus, Vorbis and the rest."""
    acodec = _codec(fmt.get("acodec"))
    if acodec.startswith(("mp4a", "aac")):
        return 0
    if acodec.startswith("mp3") or (not acodec and fmt.get("ext") == "mp3"):
        return 1
    if not acodec:
        return 2
    return None


def _apple_video(fmt):
    return (fmt.get("ext") or "") in VIDEO_EXTS and video_rank(fmt) is not None


def _apple_sound(fmt):
    # The sound of a joined video: AAC in an M4A/MP4 file.
    return (fmt.get("ext") or "") in AAC_EXTS and audio_rank(fmt) in (0, 2)


def _fit(fmt, height, rank):
    """Sort key: what fits the asked height first and the tallest of those, else the smallest; then the better
    codec, then the higher bitrate."""
    h = _height(fmt)
    fits = not height or not h or h <= height
    return (fits, h if fits else -h, -(rank if rank is not None else 9), is_direct(fmt), fmt.get("tbr") or fmt.get("vbr") or 0)


def _best(formats, key):
    return max(formats, key=key) if formats else None


def choose(formats, mode, height=None):
    """The plan for one download.

    mode "video": {"kind": "single", "format": id} for one file with picture and sound, or {"kind": "pair",
    "video": id, "audio": id} for picture and sound to join. mode "audio": {"kind": "single"} for a sound file, or
    {"kind": "extract", "format": id} for an MP4 whose sound the app takes out. "compatible" is False when the site
    offers nothing an iPhone can play or join (the file is then kept as it is). None when there is no format.
    """
    formats = [f for f in formats or [] if f.get("format_id") and (is_direct(f) or is_hls(f))]
    if not formats:
        return None
    direct = [f for f in formats if is_usable(f)]

    def plan(kind, compatible=True, **ids):
        chosen = [f for f in formats if f["format_id"] in ids.values()]
        picture = next((f for f in chosen if not is_audio_only(f)), None)
        result = {"kind": kind, "compatible": compatible, "height": _height(picture) if picture else 0}
        result.update(ids)
        if kind == "single":
            result["ext"] = chosen[0].get("ext") or ""
        return result

    if mode == "audio":
        aac = [f for f in direct if is_audio_only(f) and _apple_sound(f) and audio_rank(f) == 0]
        if aac:
            return plan("single", format=_best(aac, lambda f: (is_direct(f), f.get("abr") or f.get("tbr") or 0))["format_id"])
        mp3 = [f for f in direct if is_audio_only(f) and audio_rank(f) == 1]
        if mp3:
            return plan("single", format=_best(mp3, lambda f: (is_direct(f), f.get("abr") or f.get("tbr") or 0))["format_id"])
        unknown = [f for f in direct if is_audio_only(f) and _apple_sound(f)]
        if unknown:
            return plan("single", format=_best(unknown, lambda f: (is_direct(f), f.get("abr") or f.get("tbr") or 0))["format_id"])
        # AAC over HLS in MP4 pieces (SoundCloud): yt-dlp joins the pieces into a plain .m4a.
        hls_aac = [f for f in formats if is_hls(f) and is_audio_only(f) and f.get("ext") == "m4a" and audio_rank(f) == 0]
        if hls_aac:
            return plan("single", format=_best(hls_aac, lambda f: (f.get("abr") or f.get("tbr") or 0))["format_id"])
        # An MP4 with sound: the app keeps only its sound (the smallest picture is enough).
        muxed = [f for f in direct if has_both(f) and _apple_video(f) and audio_rank(f) in (0, 2)]
        if muxed:
            return plan("extract", format=min(muxed, key=lambda f: (not is_direct(f), _height(f) or 1 << 20, f.get("tbr") or 0))["format_id"])
        others = [f for f in formats if is_audio_only(f)]
        if others:
            pick = _best(others, lambda f: (is_direct(f), f.get("abr") or f.get("tbr") or 0))
            return plan("single", compatible=False, format=pick["format_id"])
        return None

    muxed = [f for f in direct if has_both(f) and _apple_video(f) and audio_rank(f) in (0, 1, 2)]
    pictures = [f for f in direct if is_video_only(f) and _apple_video(f)]
    # HEVC only when there is no H.264 at all: every iPhone plays H.264, and some HEVC files (hev1) it will not.
    if any(video_rank(f) == 0 for f in muxed + pictures):
        muxed = [f for f in muxed if video_rank(f) == 0]
        pictures = [f for f in pictures if video_rank(f) == 0]
    sounds = [f for f in direct if is_audio_only(f) and _apple_sound(f)]
    single = _best(muxed, lambda f: _fit(f, height, video_rank(f)))
    picture = _best(pictures, lambda f: _fit(f, height, video_rank(f)))
    sound = _best(sounds, lambda f: (-(audio_rank(f) or 0), f.get("abr") or f.get("tbr") or 0))
    if picture and sound and (single is None or _fit(picture, height, video_rank(picture)) > _fit(single, height, video_rank(single))):
        return plan("pair", video=picture["format_id"], audio=sound["format_id"])
    if single:
        return plan("single", format=single["format_id"])
    # Nothing an iPhone can play or join: the best file with picture and sound as it is (an HLS stream, a WebM).
    anything = [f for f in formats if has_both(f)] or [f for f in formats if not is_audio_only(f)]
    if anything:
        pick = _best(anything, lambda f: (is_direct(f),) + _fit(f, height, video_rank(f)))
        return plan("single", compatible=False, format=pick["format_id"])
    return None


def heights(formats):
    """The picture heights an iPhone can save, tallest first."""
    found = set()
    for f in formats or []:
        if is_usable(f) and _apple_video(f) and not is_audio_only(f) and _height(f):
            found.add(_height(f))
    return sorted(found, reverse=True)


# ---------------------------------------------------------------------------------------------------------------
# yt-dlp

class _Logger:
    def __init__(self):
        self.lines = []

    def debug(self, message):
        pass

    def info(self, message):
        pass

    def warning(self, message):
        self.lines.append(_clean(message))
        del self.lines[:-5]

    def error(self, message):
        self.lines.append(_clean(message))
        del self.lines[:-5]


def _clean(message):
    text = re.sub(r"\x1b\[[0-9;]*m", "", str(message or "")).strip()
    for prefix in ("ERROR: ", "WARNING: "):
        if text.startswith(prefix):
            text = text[len(prefix):]
    return text


def _options(**extra):
    options = {
        "quiet": True,
        "no_warnings": True,
        "noprogress": True,
        "noplaylist": True,
        "playlist_items": "1",
        "logger": _Logger(),
        "socket_timeout": 20,
        "retries": 3,
        "fragment_retries": 3,
        "extractor_retries": 1,
        "check_formats": False,
        "cachedir": _state["cache"] or False,
        "color": {"stdout": "no_color", "stderr": "no_color"},
        # Picture and sound apart are joined by the app, so no format asks for ffmpeg.
        "format": "best/bestvideo/bestaudio",
    }
    options.update(extra)
    return options


def _only(format_id):
    """A yt-dlp format selector that takes exactly this format (an id may hold characters its format language uses)."""
    return lambda context: (f for f in context["formats"] if f["format_id"] == format_id)


def _entry(info):
    """The video of an answer; for a list (a post with several videos), its first one."""
    count = 1
    while info and info.get("_type") in ("playlist", "multi_video"):
        entries = [e for e in (info.get("entries") or []) if e]
        count = max(count, info.get("playlist_count") or len(entries))
        if not entries:
            return None, count
        info = entries[0]
    return info, count


def _extract(ydl, url):
    info = ydl.extract_info(url, download=False)
    entry, count = _entry(info)
    if not entry:
        raise RuntimeError("Nothing to download on this page.")
    return entry, count


def configure(argument):
    """Puts the newest yt-dlp on the path: the one "Update yt-dlp" installed, else the one in the app."""
    preferred = None
    for candidate in (argument.get("updated"), argument.get("bundled")):
        if candidate and os.path.isfile(os.path.join(candidate, "yt_dlp", "__init__.py")):
            preferred = candidate
            break
    if preferred is None:
        raise RuntimeError("yt-dlp is missing from the app.")
    if _state["path"] != preferred:
        if _state["path"] in sys.path:
            sys.path.remove(_state["path"])
        sys.path.insert(0, preferred)
        for name in [name for name in sys.modules if name == "yt_dlp" or name.startswith("yt_dlp.")]:
            del sys.modules[name]
        _state["path"] = preferred
        with _previews_lock:
            _previews.clear()
    _state["cache"] = argument.get("cache")
    _state["streams"] = bool(argument.get("streams"))
    try:
        import certifi

        os.environ["SSL_CERT_FILE"] = certifi.where()
    except ImportError:
        pass
    from yt_dlp.version import __version__

    return {"version": __version__, "python": platform.python_version(), "updated": preferred == argument.get("updated")}


def _summary(entry, count):
    formats = entry.get("formats") or [entry]
    video = choose(formats, "video")
    audio = choose(formats, "audio")
    return {
        "title": entry.get("title") or entry.get("fulltitle") or "",
        "uploader": entry.get("uploader") or entry.get("channel") or entry.get("creator") or entry.get("uploader_id") or "",
        "site": entry.get("extractor_key") or entry.get("ie_key") or "",
        "duration": entry.get("duration"),
        "thumbnail": entry.get("thumbnail") or "",
        "heights": heights(formats),
        "video": video,
        "audio": audio,
        "count": count,
        "webpage": entry.get("webpage_url") or "",
    }


def probe(argument):
    """What the link holds, for the card shown before downloading."""
    url = argument["url"]
    with _previews_lock:
        kept = _previews.get(url)
        if kept and time.time() - kept[0] < PREVIEW_LIFETIME:
            return kept[1]
    from yt_dlp import YoutubeDL

    logger = _Logger()
    with YoutubeDL(_options(logger=logger)) as ydl:
        try:
            entry, count = _extract(ydl, url)
        except Exception as error:
            raise RuntimeError(_message(error, logger)) from None
    summary = _summary(entry, count)
    with _previews_lock:
        _previews[url] = (time.time(), summary)
    return summary


def _message(error, logger):
    text = _clean(error)
    if not text and logger.lines:
        text = logger.lines[-1]
    return text or "yt-dlp could not read this link."


def download(argument):
    """Downloads one link into argument["dir"] as <job>.<n>.<ext>, writing progress lines to argument["progress"]."""
    from yt_dlp import YoutubeDL
    from yt_dlp.utils import DownloadCancelled

    job, url, folder = argument["job"], argument["url"], argument["dir"]
    progress_path, cancel_path = argument["progress"], argument["cancel"]
    mode, height = argument.get("mode", "video"), argument.get("height") or None
    os.makedirs(folder, exist_ok=True)
    state = {"index": 0, "count": 1, "last": 0.0, "files": {}}

    def write(line):
        try:
            with open(progress_path, "a", encoding="utf-8") as out:
                out.write(json.dumps(line) + "\n")
        except OSError:
            pass

    def hook(status):
        if os.path.exists(cancel_path):
            raise DownloadCancelled("Cancelled")
        kind = status.get("status")
        if kind == "downloading":
            now = time.monotonic()
            if now - state["last"] < 0.4:
                return
            state["last"] = now
            write({
                "status": "downloading", "part": state["index"], "parts": state["count"],
                "downloaded": status.get("downloaded_bytes") or 0,
                "total": status.get("total_bytes") or status.get("total_bytes_estimate") or 0,
                "speed": status.get("speed") or 0, "eta": status.get("eta"),
            })
        elif kind == "finished":
            state["files"][state["index"]] = status.get("filename")
            write({"status": "finished", "part": state["index"], "parts": state["count"]})

    logger = _Logger()
    options = _options(logger=logger, progress_hooks=[hook], continuedl=True, overwrites=False,
                       paths={"home": folder, "temp": folder})
    try:
        with YoutubeDL(options) as ydl:
            # A fresh answer in the instance that downloads: links and cookies the site set stay valid.
            entry, _ = _extract(ydl, url)
            chosen = choose(entry.get("formats") or [entry], mode, height)
            if not chosen:
                raise RuntimeError("This site offers nothing to download here.")
            ids = [chosen["video"], chosen["audio"]] if chosen["kind"] == "pair" else [chosen["format"]]
            state["count"] = len(ids)
            files = []
            for index, format_id in enumerate(ids):
                if os.path.exists(cancel_path):
                    raise DownloadCancelled("Cancelled")
                state["index"] = index
                # The selector is made once, when YoutubeDL starts: params["format"] set now would change nothing.
                ydl.format_selector = _only(format_id)
                ydl.params["outtmpl"] = {"default": os.path.join(folder, "%s.%d.%%(ext)s" % (job, index))}
                result = ydl.process_ie_result(ydl.sanitize_info(copy.deepcopy(entry), True), download=True)
                path = None
                for item in (result or {}).get("requested_downloads") or []:
                    path = item.get("filepath") or item.get("filename") or path
                path = path or state["files"].get(index)
                if not path or not os.path.exists(path):
                    raise RuntimeError(_message(None, logger) if logger.lines else "The download did not finish.")
                files.append(path)
    except DownloadCancelled:
        raise Cancelled()
    except Cancelled:
        raise
    except Exception as error:
        if os.path.exists(cancel_path):
            raise Cancelled()
        raise RuntimeError(_message(error, logger)) from None
    summary = _summary(entry, 1)
    summary.update({"files": files, "plan": chosen})
    return summary


def install_update(argument):
    """Unpacks a verified yt-dlp release (its zipapp) into argument["target"]; the app then calls configure."""
    archive, target = argument["zip"], argument["target"]
    temporary = target + ".new"
    if os.path.isdir(temporary):
        _remove(temporary)
    with zipfile.ZipFile(archive) as bundle:
        names = [name for name in bundle.namelist() if name.startswith("yt_dlp/")]
        if "yt_dlp/__init__.py" not in names:
            raise RuntimeError("The downloaded file is not yt-dlp.")
        for name in names:
            # Only plain relative paths inside yt_dlp/.
            if name.startswith("/") or ".." in name.split("/"):
                raise RuntimeError("The downloaded file is not yt-dlp.")
        bundle.extractall(temporary, members=names)
    version = {}
    with open(os.path.join(temporary, "yt_dlp", "version.py"), encoding="utf-8") as source:
        exec(compile(source.read(), "version.py", "exec"), version)
    if os.path.isdir(target):
        _remove(target)
    os.rename(temporary, target)
    return {"version": version.get("__version__", "")}


def _remove(path):
    for root, folders, files in os.walk(path, topdown=False):
        for name in files:
            os.remove(os.path.join(root, name))
        for name in folders:
            os.rmdir(os.path.join(root, name))
    os.rmdir(path)


_HANDLERS = {"configure": configure, "probe": probe, "download": download, "install_update": install_update}


def call(name, argument):
    """The entry point for Swift: always a JSON object, never an exception."""
    try:
        result = _HANDLERS[name](json.loads(argument) if argument else {})
        answer = {"ok": True}
        answer.update(result or {})
        return json.dumps(answer)
    except Cancelled:
        return json.dumps({"ok": False, "cancelled": True, "error": "Cancelled"})
    except BaseException as error:  # noqa: BLE001 - everything must reach the app as words
        return json.dumps({"ok": False, "error": _clean(error) or error.__class__.__name__})
