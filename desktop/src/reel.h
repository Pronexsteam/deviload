// One song on its way from a file or the network to the ear: opened, decoded and kept a few seconds ahead in a thread of
// its own. The window never waits for that thread: a song that is not wanted any more is let go, and the thread ends by itself.
#pragma once
#include "dsp.h"
#include "ff.h"
#include <cstddef>
#include <QByteArray>
#include <atomic>
#include <chrono>
#include <condition_variable>
#include <cstring>
#include <deque>
#include <functional>
#include <memory>
#include <mutex>
#include <thread>

class Reel {
public:
  struct Piece { std::vector<dsp::Frame> sound; double at = 0; int rate = dsp::Rate; };
  using Held = std::shared_ptr<const Piece>;
  enum Said { Opened, Ended, Broken };

private:
  using Clock = std::chrono::steady_clock;
  std::mutex lock;
  std::condition_variable wake;
  std::deque<Held> pieces;
  size_t held = 0;                 // samples in them
  double target = -1;              // where to go on from, when asked
  bool ended = false;
  std::atomic<bool> gone{false}, turned{false};
  std::atomic<double> ahead{2};    // seconds that stand ready
  Clock::time_point since;         // when the reading began that is going on
  const QByteArray address;
  int rate;                        // 0 until it is known: as the song was recorded
  const bool far;                  // from the network
  std::function<void(Said)> say;
  static inline std::atomic<int> alive{0};

  // What FFmpeg holds for a song that is open.
  struct Works {
    FF &ff = FF::it();
    AVFormatContext *format = nullptr;
    AVCodecContext *codec = nullptr;
    AVPacket *packet = ff.av_packet_alloc();
    AVFrame *frame = ff.av_frame_alloc();
    SwrContext *swr = nullptr;
    AVChannelLayout from{};
    int index = -1, fromRate = 0, fromKind = -1;
    double start = 0, second = 0, end = 1e18;
    void close() { if (swr) ff.swr_free(&swr); if (codec) ff.avcodec_free_context(&codec); if (format) ff.avformat_close_input(&format); index = -1; }
    ~Works() { close(); ff.av_channel_layout_uninit(&from); ff.av_frame_free(&frame); ff.av_packet_free(&packet); }
  };

  /// FFmpeg asks this while it waits for the network.
  static int hurry(void *self) {
    auto *reel = static_cast<Reel *>(self);
    return reel->gone || (reel->turned && Clock::now() - reel->since > std::chrono::milliseconds(200));
  }

  bool open(Works &w) {
    FF &ff = w.ff;
    w.close();
    since = Clock::now();
    w.format = ff.avformat_alloc_context();
    w.format->interrupt_callback = {&Reel::hurry, this};
    AVDictionary *options = nullptr;
    if (far) ff.av_dict_set(&options, "rw_timeout", "15000000", 0);
    const int opened = ff.avformat_open_input(&w.format, address.constData(), nullptr, &options);
    ff.av_dict_free(&options);
    if (opened < 0) { w.format = nullptr; return fail("open", opened); }
    // What the head of the file already says is not looked for again: that would read on for nothing.
    const auto known = [&] {
      for (unsigned n = 0; n < w.format->nb_streams; n++) if (const auto *one = w.format->streams[n]->codecpar; one->codec_type == AVMEDIA_TYPE_AUDIO)
        return one->codec_id != AV_CODEC_ID_NONE && one->sample_rate > 0 && one->ch_layout.nb_channels > 0 && w.format->duration > 0;
      return false;
    };
    if (!known()) if (const int found = ff.avformat_find_stream_info(w.format, nullptr); found < 0) return fail("look", found);
    const AVCodec *decoder = nullptr;
    w.index = ff.av_find_best_stream(w.format, AVMEDIA_TYPE_AUDIO, -1, -1, &decoder, 0);
    if (w.index < 0 || !decoder) return fail("no sound in it", w.index);
    for (unsigned n = 0; n < w.format->nb_streams; n++) if (int(n) != w.index) w.format->streams[n]->discard = AVDISCARD_ALL;
    const AVStream *stream = w.format->streams[w.index];
    w.codec = ff.avcodec_alloc_context3(decoder);
    if (const int set = ff.avcodec_parameters_to_context(w.codec, stream->codecpar); set < 0) return fail("codec", set);
    w.codec->pkt_timebase = stream->time_base;
    w.codec->thread_count = 1;
    if (const int begun = ff.avcodec_open2(w.codec, decoder, nullptr); begun < 0) return fail("codec", begun);
    w.second = av_q2d(stream->time_base);
    // An MP3 begins with samples that are no music, and its clock counts them.
    w.start = stream->start_time != AV_NOPTS_VALUE && stream->start_time > 0 ? stream->start_time * w.second : 0;
    // An AAC file knows its last true sample; what its last block holds beyond it is filling, not silence of the song.
    w.end = 1e18;
    if (strstr(w.format->iformat->name, "mp4") && stream->duration > 0) w.end = stream->duration * w.second;
    if (w.format->duration > 0) length = double(w.format->duration) / AV_TIME_BASE;
    else if (stream->duration > 0) length = stream->duration * w.second;
    // As it was recorded, unless no output takes that. Set once, before anybody is told that the song is open.
    if (!rate) rate = fit(w.codec->sample_rate);
    codec = decoder->name; sampleRate = w.codec->sample_rate; bits = stream->codecpar->bits_per_raw_sample;
    return true;
  }
  bool fail(const char *where, int code) { char text[96] = ""; FF::it().av_strerror(code, text, sizeof text); std::lock_guard guard(lock); why = QByteArray(where) + ": " + text; return false; }

  /// Puts what was decoded in line. False when it belongs to a place that is not wanted any more.
  void keep(std::vector<dsp::Frame> &&sound, double at) {
    if (sound.empty()) return;
    auto piece = std::make_shared<Piece>();
    piece->sound = std::move(sound); piece->at = at; piece->rate = rate;
    std::lock_guard guard(lock);
    if (turned) return;
    held += piece->sound.size();
    pieces.push_back(std::move(piece));
  }

  void run() {
    alive++;
    {
      Works w;
      FF &ff = w.ff;
      bool told = false, broken = true;    // nothing is open yet
      double skip = 0, place = 0, next = -1;    // no sound before "skip"; "place": where the next sample to come out belongs
      int tries = 0;
      std::vector<dsp::Frame> beyond;      // what came after the end that the file tells
      const auto resample = [&](const AVFrame *frame) {
        const uint8_t **in = frame ? const_cast<const uint8_t **>(frame->extended_data) : nullptr;
        const int much = frame ? frame->nb_samples : 0, room = ff.swr_get_out_samples(w.swr, much);
        if (room <= 0) return;
        std::vector<dsp::Frame> sound(static_cast<size_t>(room));
        uint8_t *out = reinterpret_cast<uint8_t *>(sound.data());
        const int got = ff.swr_convert(w.swr, &out, room, in, much);
        if (got <= 0) return;
        sound.resize(size_t(got));
        double at = place;
        place += double(got) / rate;
        if (place <= skip) return;
        if (at + double(sound.size()) / rate > w.end + 0.5 / rate) {
          // More than a block of it would mean that the file is wrong about its end.
          const size_t mine = at < w.end ? size_t(std::llround((w.end - at) * rate)) : 0;
          beyond.insert(beyond.end(), sound.begin() + std::ptrdiff_t(std::min(mine, sound.size())), sound.end());
          sound.resize(std::min(mine, sound.size()));
          if (beyond.size() > size_t(rate / 16)) { keep(std::move(sound), at); keep(std::move(beyond), w.end); beyond = {}; w.end = 1e18; return; }
        }
        if (at < skip) { const auto less = std::min(sound.size(), size_t(std::llround((skip - at) * rate))); sound.erase(sound.begin(), sound.begin() + std::ptrdiff_t(less)); at += double(less) / rate; }
        keep(std::move(sound), at);
      };
      const auto decoded = [&] {
        while (!turned && ff.avcodec_receive_frame(w.codec, w.frame) >= 0) {
          const AVFrame *f = w.frame;
          if (!w.swr || f->sample_rate != w.fromRate || f->format != w.fromKind || ff.av_channel_layout_compare(&f->ch_layout, &w.from)) {
            if (w.swr) resample(nullptr);
            AVChannelLayout both; ff.av_channel_layout_default(&both, 2);
            ff.av_channel_layout_copy(&w.from, &f->ch_layout);
            if (w.from.order == AV_CHANNEL_ORDER_UNSPEC) ff.av_channel_layout_default(&w.from, f->ch_layout.nb_channels);
            w.fromRate = f->sample_rate; w.fromKind = f->format;
            if (w.swr) ff.swr_free(&w.swr);
            if (ff.swr_alloc_set_opts2(&w.swr, &both, AV_SAMPLE_FMT_FLT, rate, &w.from, AVSampleFormat(f->format), f->sample_rate, 0, nullptr) < 0 || ff.swr_init(w.swr) < 0) { broken = true; ff.av_frame_unref(w.frame); return; }
            ff.av_channel_layout_copy(&w.from, &f->ch_layout);
          }
          const int64_t stamp = f->best_effort_timestamp != AV_NOPTS_VALUE ? f->best_effort_timestamp : f->pts;
          double at = stamp != AV_NOPTS_VALUE ? stamp * w.second - w.start : std::max(0., next);
          // Opus counts the samples a decoder warms up with and gives them no sound: the song begins where the first sound is.
          if (next < 0 && skip <= 0 && at > 0 && at < 0.1) { w.start += at; at = 0; }
          if (next < 0 || std::abs(at - next) > 0.08) place = at;
          next = at + double(f->nb_samples) / f->sample_rate;
          resample(f);
          ff.av_frame_unref(w.frame);
        }
      };
      const auto pause = [&](int ms) { std::unique_lock guard(lock); wake.wait_for(guard, std::chrono::milliseconds(ms), [&] { return gone || turned; }); };

      while (!gone) {
        {
          std::unique_lock guard(lock);
          wake.wait(guard, [&] { return gone || turned || broken || (!ended && double(held) < ahead * std::max(rate, 1)); });
          if (gone) break;
          if (turned) { turned = false; skip = std::max(0., target); target = -1; ended = false; next = -2; }
        }
        if (broken) {
          // While there is still something to play, the network is asked again and again.
          const double back = next == -2 ? skip : place;
          if (!open(w)) {
            if (gone) break;
            if (turned) continue;
            size_t left; { std::lock_guard guard(lock); left = held; }
            if (!far || (tries >= 2 && left < size_t(rate))) { say(Broken); break; }
            pause(std::min(2000, 250 << std::min(3, tries++)));
            continue;
          }
          broken = false; skip = back; next = -2;
          if (!told) { told = true; say(Opened); }
        }
        since = Clock::now();
        if (next == -2) {
          // A little earlier than asked: a decoder needs a moment to get in.
          next = -1; place = 0; beyond.clear();
          if (w.swr) ff.swr_free(&w.swr);
          if (skip > 0 || w.codec->frame_num > 0) {
            const int64_t to = int64_t((std::max(0., skip - 0.12) + w.start) / w.second);
            if (ff.avformat_seek_file(w.format, w.index, INT64_MIN, to, to, 0) < 0 && ff.avformat_seek_file(w.format, w.index, INT64_MIN, to, INT64_MAX, 0) < 0) { if (gone) break; if (!turned) { broken = true; if (tries++ > 4) { say(Broken); break; } next = -2; } continue; }
            ff.avcodec_flush_buffers(w.codec);
          }
        }
        const int got = ff.av_read_frame(w.format, w.packet);
        if (got >= 0) {
          if (w.packet->stream_index == w.index && ff.avcodec_send_packet(w.codec, w.packet) >= 0) { decoded(); tries = 0; }
          ff.av_packet_unref(w.packet);
          continue;
        }
        if (gone) break;
        if (turned) { if (got != AVERROR_EOF) { broken = true; } continue; }
        // A connection that was cut looks like the end: it is one only where the song ends.
        const bool early = far && length > 0 && place < length - 1.5;
        if ((got != AVERROR_EOF || early) && tries < 6) { broken = true; tries++; if (tries > 1) pause(200 * tries); continue; }
        ff.avcodec_send_packet(w.codec, nullptr); decoded();
        if (w.swr) resample(nullptr);
        ff.avcodec_flush_buffers(w.codec);
        { std::lock_guard guard(lock); if (turned) continue; ended = true; if (place > 0) length = std::min(place, w.end); }
        beyond.clear();
        say(Ended);
      }
    }
    alive--;
  }

public:
  // The rates that the device takes past the mixer, a bit for each.
  static constexpr int Rates[]{44100, 48000, 88200, 96000, 176400, 192000};
  static inline std::atomic<unsigned> takes{0b11};
  /// Its own rate, or the half or the quarter of it, which loses the least.
  static int fit(int own) {
    for (int one = own; one >= 44100; one /= 2) for (int n = 0; n < 6; n++) if (Rates[n] == one && (takes >> n & 1)) return one;
    return dsp::Rate;
  }
  std::atomic<double> length{0};
  QByteArray codec, why;
  int sampleRate = 0, bits = 0;

  Reel(const QByteArray &address, int rate, double from, std::function<void(Said)> say) : address(address), rate(rate), far(address.startsWith("http")), say(std::move(say)) { if (from > 0) { target = from; turned = true; } }
  static std::shared_ptr<Reel> begin(const QByteArray &address, int rate, double from, std::function<void(Said)> say) {
    auto reel = std::make_shared<Reel>(address, rate, from, std::move(say));
    // Out of memory or threads: the song is broken, not the program.
    try { std::thread([reel] { try { reel->run(); } catch (...) { alive--; reel->say(Broken); } }).detach(); } catch (...) { reel->say(Broken); }
    return reel;
  }
  /// Not wanted any more. Nothing waits for it.
  void drop() { { std::lock_guard guard(lock); gone = true; pieces.clear(); held = 0; } wake.notify_all(); }
  /// The end of the program waits a moment for those that are still on their way out.
  static void farewell() { for (int n = 0; n < 60 && alive > 0; n++) std::this_thread::sleep_for(std::chrono::milliseconds(5)); }
  void reach(double seconds) { ahead = seconds; wake.notify_all(); }
  int tempo() const { return rate; }
  /// Goes on from another place. What is already decoded there is used at once.
  void seek(double to) {
    {
      std::lock_guard guard(lock);
      if (!turned && !pieces.empty() && to >= pieces.front()->at && to < pieces.back()->at) {
        while (pieces.size() > 1 && pieces[1]->at <= to) { held -= pieces.front()->sound.size(); pieces.pop_front(); }
        const Held first = pieces.front();
        if (const auto less = size_t(std::max(0., (to - first->at) * rate)); less > 0 && less < first->sound.size()) {
          auto rest = std::make_shared<Piece>(); rest->sound.assign(first->sound.begin() + std::ptrdiff_t(less), first->sound.end()); rest->at = first->at + double(less) / rate; rest->rate = rate;
          held -= less; pieces.front() = std::move(rest);
        }
      } else { pieces.clear(); held = 0; ended = false; target = to; turned = true; }
    }
    wake.notify_all();
  }
  Held take() {
    Held piece;
    { std::lock_guard guard(lock); if (pieces.empty()) return {}; piece = std::move(pieces.front()); pieces.pop_front(); held -= piece->sound.size(); if (ended || double(held) > ahead * rate * 0.75) return piece; }
    wake.notify_one();
    return piece;
  }
  bool finished() { std::lock_guard guard(lock); return ended && !turned && pieces.empty(); }
  double waits() { std::lock_guard guard(lock); return rate ? double(held) / rate : 0; }
};
