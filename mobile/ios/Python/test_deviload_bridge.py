"""Format choice of the iPhone link downloader, for the formats the big sites offer (no network, no yt-dlp).

Run: python3 -m unittest discover -s mobile/ios/Python
"""

import unittest

import deviload_bridge as bridge


def fmt(format_id, ext, vcodec, acodec, height=None, protocol="https", tbr=None, abr=None):
    return {"format_id": format_id, "ext": ext, "vcodec": vcodec, "acodec": acodec, "height": height,
            "protocol": protocol, "tbr": tbr, "abr": abr}


TIKTOK = [
    fmt("download", "mp4", "h264", "aac", 1024, tbr=800),
    fmt("h264_540p", "mp4", "h264", "aac", 1024, tbr=1200),
    fmt("bytevc1_720p", "mp4", "bytevc1", "aac", 1280, tbr=900),
]

INSTAGRAM = [
    fmt("8", "mp4", "avc1.4d401e", "mp4a.40.2", 640, tbr=900),
    fmt("dash-v720", "mp4", "avc1.64001f", "none", 1280, tbr=2500),
    fmt("dash-v1080", "mp4", "avc1.640028", "none", 1920, tbr=4000),
    fmt("dash-a", "m4a", "none", "mp4a.40.5", abr=96),
]

TWITTER = [
    fmt("hls-256", "mp4", "avc1.4D401E", "mp4a.40.2", 270, protocol="m3u8_native"),
    fmt("http-632", "mp4", None, None, 270, tbr=632),
    fmt("http-2176", "mp4", None, None, 720, tbr=2176),
    fmt("http-10368", "mp4", None, None, 1080, tbr=10368),
]

SOUNDCLOUD = [
    fmt("hls_opus_64", "opus", "none", "opus", protocol="m3u8_native", abr=64),
    fmt("hls_aac_160", "m4a", "none", "aac", protocol="m3u8_native", abr=160),
    fmt("http_mp3_128", "mp3", "none", "mp3", abr=128),
]

VK = [
    fmt("url240", "mp4", None, None, 240),
    fmt("url480", "mp4", None, None, 480),
    fmt("url720", "mp4", None, None, 720),
    fmt("hls-1080", "mp4", "avc1", "mp4a", 1080, protocol="m3u8_native"),
    fmt("dash_sep-1080", "mp4", "avc1.640028", "none", 1080, protocol="http_dash_segments"),
    fmt("dash_sep-audio", "m4a", "none", "mp4a.40.2", protocol="http_dash_segments", abr=128),
]


class VideoChoice(unittest.TestCase):
    def test_tiktok_takes_the_h264_file_with_sound(self):
        plan = bridge.choose(TIKTOK, "video")
        self.assertEqual(plan["kind"], "single")
        self.assertEqual(plan["format"], "h264_540p")
        self.assertTrue(plan["compatible"])

    def test_instagram_joins_the_sharpest_picture_with_the_aac_sound(self):
        plan = bridge.choose(INSTAGRAM, "video")
        self.assertEqual((plan["kind"], plan["video"], plan["audio"]), ("pair", "dash-v1080", "dash-a"))
        plan = bridge.choose(INSTAGRAM, "video", 1280)
        self.assertEqual(plan["video"], "dash-v720")
        # The progressive file serves when it fits the asked height and the pictures do not.
        plan = bridge.choose(INSTAGRAM, "video", 640)
        self.assertEqual((plan["kind"], plan["format"]), ("single", "8"))

    def test_twitter_prefers_direct_files_at_the_asked_height(self):
        self.assertEqual(bridge.choose(TWITTER, "video")["format"], "http-10368")
        self.assertEqual(bridge.choose(TWITTER, "video", 720)["format"], "http-2176")
        self.assertEqual(bridge.choose(TWITTER, "video", 480)["format"], "http-632")
        self.assertEqual(bridge.heights(TWITTER), [1080, 720, 270])

    def test_vk_joins_dash_picture_and_sound_for_1080(self):
        plan = bridge.choose(VK, "video", 1080)
        self.assertEqual((plan["kind"], plan["video"], plan["audio"]), ("pair", "dash_sep-1080", "dash_sep-audio"))
        self.assertEqual(bridge.choose(VK, "video", 720)["format"], "url720")

    def test_webm_only_sites_are_kept_as_they_are(self):
        plan = bridge.choose([fmt("vp9", "webm", "vp9", "opus", 720)], "video")
        self.assertEqual(plan["format"], "vp9")
        self.assertFalse(plan["compatible"])

    def test_no_formats_is_none(self):
        self.assertIsNone(bridge.choose([], "video"))
        self.assertIsNone(bridge.choose([fmt("rtmp", "flv", "h264", "aac", 720, protocol="rtmp")], "video"))


class AudioChoice(unittest.TestCase):
    def test_soundcloud_takes_the_mp3_file_before_hls(self):
        plan = bridge.choose(SOUNDCLOUD, "audio")
        self.assertEqual((plan["kind"], plan["format"], plan["ext"]), ("single", "http_mp3_128", "mp3"))

    def test_soundcloud_without_mp3_takes_hls_aac(self):
        plan = bridge.choose(SOUNDCLOUD[:2], "audio")
        self.assertEqual((plan["format"], plan["compatible"]), ("hls_aac_160", True))

    def test_aac_sound_comes_first(self):
        self.assertEqual(bridge.choose(INSTAGRAM, "audio")["format"], "dash-a")
        self.assertEqual(bridge.choose(VK, "audio")["format"], "dash_sep-audio")

    def test_a_video_with_sound_gives_its_sound(self):
        plan = bridge.choose(TIKTOK, "audio")
        self.assertEqual(plan["kind"], "extract")
        self.assertEqual(bridge.choose(TWITTER, "audio"), {"kind": "extract", "compatible": True, "height": 270, "format": "http-632"})

    def test_opus_only_is_kept_as_it_is(self):
        plan = bridge.choose([fmt("opus", "webm", "none", "opus", abr=160)], "audio")
        self.assertFalse(plan["compatible"])

    def test_a_plain_mp3_link_is_sound(self):
        plan = bridge.choose([fmt("mp3", "mp3", None, None)], "audio")
        self.assertEqual(plan["format"], "mp3")
        self.assertTrue(plan["compatible"])


class Streams(unittest.TestCase):
    """Android puts HLS streams into an MP4 itself."""
    ONLY = [fmt("hls-480", "mp4", "avc1", "mp4a.40.2", 480, "m3u8_native", 800), fmt("hls-1080", "mp4", "avc1", "mp4a.40.2", 1080, "m3u8_native", 6000)]

    def tearDown(self):
        bridge._state["streams"] = False

    def test_streams_count_only_where_the_app_can_join_them(self):
        self.assertEqual(bridge.heights(self.ONLY), [])
        self.assertIsNone(bridge.choose(self.ONLY, "audio"))
        bridge._state["streams"] = True
        self.assertEqual(bridge.heights(self.ONLY), [1080, 480])
        self.assertEqual(bridge.choose(self.ONLY, "video", 720)["format"], "hls-480")
        self.assertEqual(bridge.choose(self.ONLY, "audio")["format"], "hls-480")
        self.assertEqual(bridge.choose(self.ONLY, "audio")["kind"], "extract")

    def test_a_plain_file_goes_before_a_stream_of_its_height(self):
        bridge._state["streams"] = True
        both = self.ONLY + [fmt("http-1080", "mp4", "avc1", "mp4a.40.2", 1080, tbr=5000)]
        self.assertEqual(bridge.choose(both, "video")["format"], "http-1080")


class Entry(unittest.TestCase):
    def test_lists_give_their_first_video(self):
        entry, count = bridge._entry({"_type": "playlist", "playlist_count": 3, "entries": [{"id": "a"}, {"id": "b"}]})
        self.assertEqual((entry, count), ({"id": "a"}, 3))
        self.assertEqual(bridge._entry({"id": "x"}), ({"id": "x"}, 1))

    def test_only_the_chosen_format_is_downloaded(self):
        context = {"formats": TWITTER + [fmt("a+b/c[1]", "mp4", "avc1", "mp4a.40.2", 1080)]}
        self.assertEqual([f["format_id"] for f in bridge._only("hls-256")(context)], ["hls-256"])
        self.assertEqual([f["format_id"] for f in bridge._only("a+b/c[1]")(context)], ["a+b/c[1]"])

    def test_errors_lose_their_prefix_and_colours(self):
        self.assertEqual(bridge._clean("\x1b[0;31mERROR:\x1b[0m [TikTok] 1: Video unavailable"), "[TikTok] 1: Video unavailable")

    def test_call_never_raises(self):
        import json

        answer = json.loads(bridge.call("nope", "{}"))
        self.assertFalse(answer["ok"])


if __name__ == "__main__":
    unittest.main()
