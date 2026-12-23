// The sound by our own hands: speed with or without the pitch, six bands, a room, a walk around the head.
// Nothing of Qt here, so tests/dsp.cpp can check it by numbers.
#pragma once
#include <cstddef>
#include <algorithm>
#include <array>
#include <cmath>
#include <vector>

namespace dsp {
constexpr int Rate = 48000, Bands = 6;
constexpr double Tau = 6.283185307179586;
constexpr std::array<double, Bands> Places{60, 170, 350, 1000, 3500, 10000};
struct Frame { float l = 0, r = 0; };

struct Filter {
  float b0 = 1, b1 = 0, b2 = 0, a1 = 0, a2 = 0;
  Frame s1, s2;
  // RBJ's peaking filter, Q 0.7: the one browsers have.
  void set(double place, double db, double rate = Rate) {
    const double a = std::pow(10., db / 40), w = Tau * std::min(place, rate * 0.45) / rate, alpha = std::sin(w) / 1.4, c = std::cos(w), n = 1 + alpha / a;
    b0 = float((1 + alpha * a) / n); b1 = float(-2 * c / n); b2 = float((1 - alpha * a) / n); a1 = b1; a2 = float((1 - alpha / a) / n);
  }
  double at(double w) const {
    const double c = std::cos(w), s = std::sin(w), c2 = std::cos(2 * w), s2 = std::sin(2 * w);
    const auto power = [&](double x, double y, double z) { return std::pow(x + y * c + z * c2, 2) + std::pow(y * s + z * s2, 2); };
    return std::sqrt(power(b0, b1, b2) / power(1, a1, a2));
  }
  Frame run(Frame x) {
    const Frame y{b0 * x.l + s1.l, b0 * x.r + s1.r};
    s1 = {b1 * x.l - a1 * y.l + s2.l, b1 * x.r - a1 * y.r + s2.r};
    s2 = {b2 * x.l - a2 * y.l, b2 * x.r - a2 * y.r};
    return y;
  }
};

// A hall after Schroeder and Moorer: eight combs that grow darker, four all-pass steps.
struct Room {
  struct Line { std::vector<float> kept; size_t at = 0; float dark = 0; };
  std::array<std::array<Line, 8>, 2> combs;
  std::array<std::array<Line, 4>, 2> steps;
  Room() {
    const int comb[]{1215, 1293, 1390, 1476, 1548, 1623, 1695, 1760}, step[]{605, 480, 371, 245};
    for (int side = 0; side < 2; side++) {
      for (int n = 0; n < 8; n++) combs[side][n].kept.assign(comb[n] + side * 25, 0);
      for (int n = 0; n < 4; n++) steps[side][n].kept.assign(step[n] + side * 25, 0);
    }
  }
  float one(int side, float x) {
    float sum = 0;
    for (Line &line : combs[side]) {
      float &kept = line.kept[line.at];
      sum += kept;
      line.dark = kept * 0.72f + line.dark * 0.28f;
      kept = x + line.dark * 0.86f;
      if (++line.at == line.kept.size()) line.at = 0;
    }
    for (Line &line : steps[side]) {
      float &kept = line.kept[line.at];
      const float out = kept - sum;
      kept = sum + kept * 0.5f;
      sum = out;
      if (++line.at == line.kept.size()) line.at = 0;
    }
    return sum;
  }
  Frame run(Frame x) { const float in = (x.l + x.r) * 0.03f; return {one(0, in), one(1, in)}; }
};

// The decoded sound of one player, on its way to the ear.
class Deck {
  std::vector<Frame> kept;   // what has come and is not played
  double at = 0;             // the place in it
  std::vector<Frame> made;   // stretched sound, ready to go
  size_t given = 0;
  std::vector<Frame> tail;   // what naturally follows the last stretched piece
  Frame last, bump;
  bool running = false, jumped = false;
  double need = 2880;        // how much must wait before it starts: more, if it ran dry
  int since = 0;
  size_t extra = 0;          // samples at the end that belong to the next song
  int mode = 0;
  static constexpr int Hop = 960, Lap = 480, Look = 480;

  void trim() { if (at > 24000) { const size_t n = size_t(at) - 4; kept.erase(kept.begin(), kept.begin() + std::min(n, kept.size())); at -= double(n); } }
  // WSOLA: pieces of 20 ms, each started where it fits the one before best.
  bool stretch(double rate) {
    if (kept.size() < size_t(at) + Look + Hop + Lap + 1) {
      // The last crumbs of a song are too short to be fitted: they go as they are.
      const size_t end = kept.size() - std::min(extra, kept.size()), from = size_t(at);
      if (!whole || from >= end) return false;
      made.assign(kept.begin() + std::ptrdiff_t(from), kept.begin() + std::ptrdiff_t(end)); given = 0;
      for (size_t n = 0; n < made.size() && n < tail.size(); n++) { const float part = (n + 0.5f) / Lap; made[n] = {tail[n].l + (made[n].l - tail[n].l) * part, tail[n].r + (made[n].r - tail[n].r) * part}; }
      tail.clear(); at = double(end);
      return true;
    }
    const size_t from = size_t(at);
    size_t best = 0;
    if (!tail.empty()) {
      const auto fit = [&](size_t shift) {
        double same = 0, power = 1e-9;
        for (int n = 0; n < Lap; n += 4) { const float a = tail[n].l + tail[n].r, b = kept[from + shift + n].l + kept[from + shift + n].r; same += a * b; power += b * b; }
        return same / std::sqrt(power);
      };
      double most = -1e9;
      for (size_t n = 0; n < Look; n += 8) if (const double now = fit(n); now > most) { most = now; best = n; }
      const size_t low = best > 7 ? best - 7 : 0, high = std::min<size_t>(Look - 1, best + 7);
      for (size_t n = low; n <= high; n++) if (const double now = fit(n); now > most) { most = now; best = n; }
    }
    made.clear(); given = 0;
    const size_t start = from + best;
    for (int n = 0; n < Hop; n++) {
      Frame f = kept[start + n];
      if (n < Lap && !tail.empty()) { const float part = (n + 0.5f) / Lap; f = {tail[n].l + (f.l - tail[n].l) * part, tail[n].r + (f.r - tail[n].r) * part}; }
      made.push_back(f);
    }
    tail.assign(kept.begin() + start + Hop, kept.begin() + start + Hop + Lap);
    at += Hop * rate;
    return true;
  }
  bool next(Frame &out, double step, int how) {
    if (how == 2) {
      if (given >= made.size() && !stretch(step)) return false;
      out = made[given++];
      return true;
    }
    const size_t n = size_t(at);
    if (how == 0) { if (n >= kept.size()) return false; out = kept[n]; at += 1; return true; }
    if (n + 2 >= kept.size()) return false;
    const float t = float(at - double(n));
    const Frame a = n ? kept[n - 1] : kept[n], b = kept[n], c = kept[n + 1], d = kept[n + 2];
    const auto curve = [t](float a, float b, float c, float d) { return b + 0.5f * t * (c - a + t * (2 * a - 5 * b + 4 * c - d + t * (3 * (b - c) + d - a))); };
    out = {curve(a.l, b.l, c.l, d.l), curve(a.r, b.r, c.r, d.r)};
    at += step;
    return true;
  }

public:
  float gain = 0, aim = 0;
  double speed = 1;          // how fast the song goes
  bool bent = false;         // the pitch goes with it
  bool held = false;         // it waits: a pause, or a song that has not begun
  bool whole = false;        // its last sample is here already
  double tip = 0;            // the second of the song where what has come ends
  double rate = Rate;        // samples in a second of it
  int starved = 0;
  double waiting() const { return std::max(0., double(kept.size()) - at) + double(made.size() - given); }
  bool sounds() const { return running; }
  /// Where in the song the next sample to be played is, in seconds.
  double place() const { return tip - (std::max(0., double(kept.size() - extra) - at) + double(made.size() - given) * speed) / rate; }
  void push(const Frame *from, size_t count) { trim(); kept.insert(kept.end(), from, from + count); }
  void push(const Frame *from, size_t count, double second) { push(from, count); tip = second + double(count) / rate; }
  /// Said its last: nothing of it may ring on.
  void mute() { jumped = false; last = bump = {}; }
  /// The song jumped: what waited belongs to another moment.
  void cut() { kept.clear(); made.clear(); tail.clear(); at = 0; given = 0; extra = 0; running = whole = false; jumped = true; since = 0; }
  /// The first samples of the next song, only to round the last curve with.
  void peek(const Deck &after) { if (!extra && after.kept.size() > 3) { kept.insert(kept.end(), after.kept.begin(), after.kept.begin() + 3); extra = 3; } }
  double beyond() const { return std::max(0., at - double(kept.size() - extra)); }
  int way(double device) const { return speed != 1 && !bent ? 2 : speed * device != 1 ? 1 : 0; }
  /// Straight after another song, with no break in the wave and at full strength.
  void begin(double device, double from) { at = from; gain = aim; mode = way(device); last = bump = {}; since = 0; running = waiting() > 0; jumped = !running; }
  /// Silence, and before it the last of the wave: it fades in a few milliseconds.
  int rest(Frame *out, int count) {
    if (jumped) { bump = {last.l + bump.l, last.r + bump.r}; last = {}; jumped = false; }
    if (bump.l || bump.r) for (int n = 0; n < count; n++) { out[n].l += bump.l * gain; out[n].r += bump.r * gain; bump = {bump.l * 0.992f, bump.r * 0.992f}; }
    if (std::abs(bump.l) + std::abs(bump.r) < 1e-7f) bump = {};
    gain = aim;
    return count;
  }
  /// `device`: our second against the device's. Answers where the song ran out, when it is `whole`.
  int mix(Frame *out, int count, double device) {
    if (held && running) { running = false; jumped = true; }
    const double own = speed;
    const int how = way(device);
    if (held) return rest(out, count);
    if (whole && !running) { if (waiting() < 3) return 0; running = jumped = true; }
    if (how != mode) { if (mode == 2) { made.clear(); tail.clear(); given = 0; } mode = how; jumped = true; }
    if (!running) { if (waiting() < need * std::max(1., own) + (how == 2 ? Look + Hop + Lap : 0)) { if (jumped) { bump = {last.l + bump.l, last.r + bump.r}; last = {}; jumped = false; } } else running = jumped = true; }
    const double step = how == 2 ? own : own * device;
    if (running) { if (since > 0 && since < Rate / 3) need = std::min(9600., need + 960); since = 0; } else since += count;
    for (int n = 0; n < count; n++) {
      Frame f;
      const bool got = running && !(whole && how != 2 && at >= double(kept.size() - extra)) && next(f, step, how);
      if (whole && !got) return n;
      if (running && !got) { running = false; starved++; since = 1; jumped = true; f = {}; }
      // A break in the wave would click: the difference fades away in a few milliseconds.
      if (jumped) { bump = {last.l + bump.l - f.l, last.r + bump.r - f.r}; jumped = false; }
      last = f;
      gain += (aim - gain) * 0.0025f; if (std::abs(aim - gain) < 2e-5f) gain = aim;
      out[n].l += (f.l + bump.l) * gain; out[n].r += (f.r + bump.r) * gain;
      bump = {bump.l * 0.992f, bump.r * 0.992f};
    }
    return count;
  }
};

class Chain {
  std::array<Filter, Bands> filters;
  Room room;
  std::array<double, Bands> now{};
  double head = 1, headAim = 1, wet = 0, walk = 0, turn = 0, master = 0;
  std::array<Frame, 64> ears{};      // for the ear that is farther away
  int ear = 0;
  Frame far;
  bool fresh = true;

public:
  std::array<Deck, 2> decks;
  std::array<double, Bands> bands{};
  double reverb = 0, orbit = 0;      // the share of the room; seconds of one turn
  double device = 1;
  double rate = Rate;                // samples in a second of what is mixed here
  void tuneTo(double samples) { rate = samples; fresh = true; for (Deck &deck : decks) deck.rate = samples; }
  bool open = false;
  // Two songs without a gap: the second waits for the last sample of the first.
  int first = -1, second = -1, idle = 0;
  void join(int a, int b) { first = a; second = b; idle = 0; starts = -1; }
  // Or the second begins on a second of the first: a mix lies on the beat to the sample.
  double starts = -1;
  void meet(int a, int b, double when) { first = a; second = b; starts = when; decks[b].held = true; }
  void part() { first = second = -1; starts = -1; }
  std::array<bool, 2> over{};        // a song has played its last sample
  int passed = -1;                   // the deck that has just taken over from the other
  float top = 0;                     // the loudest since it was asked

  /// Boosts overlap; the loudest place of the whole curve must still fit.
  static double headroom(const std::array<double, Bands> &bands) {
    std::array<Filter, Bands> all;
    for (int n = 0; n < Bands; n++) all[n].set(Places[n], bands[n]);
    double peak = 1;
    for (int n = 0; n <= 512; n++) { double w = Tau / 2 * std::pow(n / 512., 3), much = 1; for (auto &one : all) much *= one.at(w); peak = std::max(peak, much); }
    return peak > 1.00001 ? 1 / (peak * std::pow(10., 0.5 / 20)) : 1;
  }
  void tune() { headAim = headroom(bands); }
  bool plain() const {
    if (reverb || wet || orbit > 0 || walk > 0 || std::abs(head - 1) > 1e-6 || headAim != 1) return false;
    for (int n = 0; n < Bands; n++) if (bands[n] || std::abs(now[n]) > 1e-3) return false;
    return true;
  }
  void render(Frame *out, int count) {
    std::fill(out, out + count, Frame{});
    const auto alone = [&](int n, int from) {
      const int end = from + decks[n].mix(out + from, count - from, device);
      if (end < count) { decks[n].cut(); decks[n].held = over[n] = true; decks[n].mix(out + end, count - end, device); }
    };
    if (first >= 0 && starts < 0) {
      Deck &a = decks[first], &b = decks[second];
      if (a.whole) a.peek(b);
      const int end = a.mix(out, count, device);
      idle = a.sounds() || a.held ? 0 : idle + count;
      if (end < count || idle > Rate / 2) { b.held = false; b.begin(device, a.beyond()); a.cut(); a.mute(); a.held = true; b.mix(out + end % count, count - end % count, device); passed = second; part(); }
    } else if (first >= 0) {
      const Deck &a = decks[first];
      const double left = a.held || !a.sounds() ? 1e9 : (starts - a.place()) * a.rate / (a.speed * device);
      const int b = second, from = left < count ? std::max(0, int(left)) : -1;
      alone(first, 0);
      if (from >= 0) { decks[b].held = false; alone(b, from); passed = b; part(); }
    } else { alone(0, 0); alone(1, 0); }
    if (plain()) {
      // As it was recorded: only as loud as asked.
      if (fresh || now != bands) { now = bands; for (Filter &one : filters) one = {}; for (int n = 0; n < Bands; n++) filters[n].set(Places[n], 0); }
      fresh = false; head = 1;
      for (int n = 0; n < count; n++) {
        if (master != (open ? 1 : 0)) { master += ((open ? 1 : 0) - master) * 0.004; if (std::abs(master - (open ? 1 : 0)) < 1e-5) master = open ? 1 : 0; out[n] = {out[n].l * float(master), out[n].r * float(master)}; }
        top = std::max({top, std::abs(out[n].l), std::abs(out[n].r)});
      }
      return;
    }
    for (int from = 0; from < count; from += 32) {
      const int end = std::min(count, from + 32);
      for (int n = 0; n < Bands; n++) if (fresh || std::abs(bands[n] - now[n]) > 0.001) { now[n] += (bands[n] - now[n]) * (fresh ? 1 : 0.06); filters[n].set(Places[n], now[n], rate); }
      fresh = false;
      head += (headAim - head) * 0.05; wet += (reverb - wet) * 0.02; walk += ((orbit > 0 ? 1 : 0) - walk) * 0.01;
      if (wet < 0.0005 && !reverb) wet = 0;
      if (walk < 0.0005 && orbit <= 0) walk = 0;
      if (orbit > 0) turn = std::fmod(turn + Tau * (end - from) / rate / device / orbit, Tau);
      const float side = float(std::sin(turn) * 0.86), back = float(std::max(0., -std::cos(turn))), share = float(walk);
      const float lg = 1 + share * (float(std::cos((side + 1) * Tau / 8)) * 1.35f - 1), rg = 1 + share * (float(std::sin((side + 1) * Tau / 8)) * 1.35f - 1);
      const float ld = share * std::max(0.f, side) * 26, rd = share * std::max(0.f, -side) * 26;
      for (int n = from; n < end; n++) {
        Frame f = out[n];
        for (Filter &one : filters) f = one.run(f);
        f = {f.l * float(head), f.r * float(head)};
        if (walk > 0) {
          const float mid = (f.l + f.r) * 0.5f, wide = (f.l - f.r) * 0.5f * (1 - 0.6f * share);
          f = {mid + wide, mid - wide};
          far.l += (f.l - far.l) * 0.3f; far.r += (f.r - far.r) * 0.3f;
          const float dull = share * back * 0.55f;
          ears[ear] = {f.l + (far.l - f.l) * dull, f.r + (far.r - f.r) * dull};
          const auto late = [&](float by, bool left) { const int whole = int(by); const float part = by - whole; const Frame a = ears[(ear - whole + 64) % 64], b = ears[(ear - whole + 63) % 64]; return left ? a.l + (b.l - a.l) * part : a.r + (b.r - a.r) * part; };
          f = {late(ld, true) * lg, late(rd, false) * rg};
          ear = (ear + 1) % 64;
        }
        if (wet > 0) { const Frame echo = room.run(f); const float dry = float(1 - wet * 0.35), much = float(wet) * 1.1f; f = {f.l * dry + echo.l * much, f.r * dry + echo.r * much}; }
        master += ((open ? 1 : 0) - master) * 0.004;
        const auto soft = [](float x) { const float a = std::abs(x); return a < 0.9f ? x : std::copysign(0.9f + 0.1f * std::tanh((a - 0.9f) / 0.1f), x); };
        out[n] = {soft(f.l * float(master)), soft(f.r * float(master))};
        top = std::max({top, std::abs(out[n].l), std::abs(out[n].r)});
      }
    }
  }
};
}
