// cl /std:c++20 /O2 /EHsc tests\dsp.cpp : the sound checked by numbers.
#include "../src/dsp.h"
#include <chrono>
#include <cstdio>
#include <random>
using namespace dsp;
int bad = 0;
void check(const char *what, bool good, double value) { printf("%s %s (%.4f)\n", good ? "ok  " : "BAD ", what, value); bad += !good; }
std::vector<Frame> sine(double hz, double seconds, double a = 0.3) { std::vector<Frame> v(size_t(seconds * Rate)); for (size_t n = 0; n < v.size(); n++) v[n].l = v[n].r = float(a * std::sin(Tau * hz * n / Rate)); return v; }
std::vector<Frame> play(Chain &c, const std::vector<Frame> &in, double seconds, int block = 480) {
  std::vector<Frame> out(size_t(seconds * Rate)); size_t fed = 0; c.open = true; c.decks[0].aim = 1;
  for (size_t n = 0; n + block <= out.size(); n += block) { while (c.decks[0].waiting() < 14000 && fed + 1024 <= in.size()) { c.decks[0].push(&in[fed], 1024); fed += 1024; } c.render(&out[n], block); }
  return out;
}
double rms(const std::vector<Frame> &v, double from, double to) { double s = 0; size_t a = size_t(from * Rate), b = size_t(to * Rate); for (size_t n = a; n < b; n++) s += v[n].l * v[n].l; return std::sqrt(s / (b - a)); }
double pitch(const std::vector<Frame> &v, double from, double to) { int c = 0; for (size_t n = size_t(from * Rate); n < size_t(to * Rate); n++) c += v[n].l <= 0 && v[n + 1].l > 0; return c / (to - from); }
double jump(const std::vector<Frame> &v, double from, double to) { double m = 0; for (size_t n = size_t(from * Rate); n < size_t(to * Rate); n++) m = std::max(m, double(std::abs(v[n + 1].l - v[n].l))); return m; }
int main() {
  const double base = 0.3 / std::sqrt(2.);
  { Chain c; auto o = play(c, sine(1000, 3), 2); check("flat keeps loudness", std::abs(rms(o, 1, 2) / base - 1) < 0.01, rms(o, 1, 2) / base); check("never dry", c.decks[0].starved == 0, c.decks[0].starved); }
  { Chain c; c.bands = {0, 0, 0, 12, 0, 0}; c.tune(); auto o = play(c, sine(1000, 3), 2), p = play(*new Chain(c), sine(60, 3), 2); check("boost of 1 kHz fits under the ceiling", rms(o, 1, 2) / base < 1.0 && rms(o, 1, 2) / base > 0.88, rms(o, 1, 2) / base); }
  { Chain c, d; c.bands = d.bands = {12, 0, 0, 0, 0, 0}; c.tune(); d.tune(); auto low = play(c, sine(60, 3), 2), high = play(d, sine(5000, 3), 2); const double db = 20 * std::log10(rms(low, 1, 2) / rms(high, 1, 2)); check("bass over treble, dB", std::abs(db - 12) < 0.6, db); }
  for (double r : {0.75, 1.25, 1.5}) {
    { Chain c; c.decks[0].speed = r; auto o = play(c, sine(440, 6), 3); check("speed keeps the pitch", std::abs(pitch(o, 1, 2) - 440) < 6, pitch(o, 1, 2)); check("  and has no clicks", jump(o, 1, 2) < 0.3 * Tau * 440 / Rate * 1.4, jump(o, 1, 2)); }
    { Chain c; c.decks[0].speed = r; c.decks[0].bent = true; auto o = play(c, sine(440, 6), 3); check("speed bends the pitch", std::abs(pitch(o, 1, 2) - 440 * r) < 4, pitch(o, 1, 2)); }
  }
  { Chain c; c.device = 48000. / 44100; auto o = play(c, sine(441, 6), 3); check("another device rate", std::abs(pitch(o, 1, 2) * 44100 / 48000 - 441) < 2, pitch(o, 1, 2) * 44100 / 48000); }
  { Chain c; auto in = sine(200, 1); auto o = play(c, in, 3); check("the end does not click", jump(o, 0.9, 2) < 0.02, jump(o, 0.9, 2)); check("silence after it", rms(o, 1.6, 2) < 1e-5, rms(o, 1.6, 2)); }
  { std::mt19937 g(1); std::uniform_real_distribution<float> u(-0.3f, 0.3f); std::vector<Frame> noise(Rate * 6); for (auto &f : noise) f = {u(g), u(g)}; Chain c, d; d.reverb = 0.5; auto a = play(c, noise, 5), b = play(d, noise, 5); check("a room is about as loud", rms(b, 2, 5) / rms(a, 2, 5) > 0.7 && rms(b, 2, 5) / rms(a, 2, 5) < 1.25, rms(b, 2, 5) / rms(a, 2, 5));
    noise.resize(Rate); Chain e; e.reverb = 0.5; auto t = play(e, noise, 5); check("a tail is heard", rms(t, 1.2, 1.6) > 0.002, rms(t, 1.2, 1.6)); check("and ends", rms(t, 4.4, 4.9) < 0.0006, rms(t, 4.4, 4.9));
    }
  { Chain c; c.orbit = 8; auto o = play(c, sine(300, 9), 9); double l = 0, r = 0; for (size_t n = size_t(1.9 * Rate); n < size_t(2.1 * Rate); n++) { l += o[n].l * o[n].l; r += o[n].r * o[n].r; } check("a walk around the head", r / l > 8, r / l); check("  without clicks", jump(o, 1, 8) < 0.03, jump(o, 1, 8)); }
  { Chain c; c.bands = {12, 12, 12, 12, 12, 12}; auto o = play(c, sine(300, 3, 0.9), 2); double m = 0; for (auto &f : o) m = std::max(m, double(std::abs(f.l))); check("never over the top", m <= 1, m); }
  { Chain c; c.bands = {3, 3, 3, 3, 3, 3}; c.reverb = 0.5; c.orbit = 8; c.decks[0].speed = 1.25; auto in = sine(300, 30); auto t = std::chrono::steady_clock::now(); play(c, in, 20); const double s = std::chrono::duration<double>(std::chrono::steady_clock::now() - t).count(); check("percent of one core", s / 20 * 100 < 2, s / 20 * 100); }
  // Two halves of one tone, joined: the wave must go on as if it had never been cut.
  for (double rate : {48000., 44100.}) for (int early : {0, 1200, 9000}) {
    Chain c; c.device = 48000 / rate; c.open = true; c.decks[0].aim = c.decks[1].aim = 1;
    const auto in = sine(441, 4); const size_t half = 2 * Rate; size_t a = 0, b = 0; bool met = false; std::vector<Frame> out(size_t(3.5 * Rate));
    for (size_t n = 0; n + 480 <= out.size(); n += 480) {
      while (c.decks[0].waiting() < 4000 && a < half) { const size_t k = std::min<size_t>(1024, half - a); c.decks[0].push(&in[a], k); a += k; }
      if (!met && a >= half && c.decks[0].waiting() < 4000) { met = true; c.join(0, 1); c.decks[0].whole = true; const size_t k = 1200 + early; c.decks[1].push(&in[half], k); b = k; }
      while (met && b && b + 480 <= half && c.decks[1].waiting() < 1200 + early) { c.decks[1].push(&in[half + b], 480); b += 480; }
      c.render(&out[n], 480);
    }
    double most = 0, step = 0; for (size_t n = Rate; n < out.size() - 960; n++) { step = std::max(step, double(std::abs(out[n].l - out[n - 1].l))); double p = 0; for (int k = 0; k < 240; k++) p = std::max(p, double(std::abs(out[n + k].l))); most = std::max(most, std::abs(p - 0.3)); }
    check("joined without a click", step < 0.3 * Tau * 441 / rate * 1.06, step); check("and without a gap", most < 0.01, most); check("the seam is let go", c.first < 0, c.first);
  }
  { Chain c; c.open = true; c.decks[0].aim = c.decks[1].aim = 1; auto in = sine(300, 1); c.decks[0].push(in.data(), 9600); c.join(0, 1); c.decks[1].push(in.data(), in.size()); std::vector<Frame> o(Rate * 2); for (size_t n = 0; n < o.size(); n += 480) c.render(&o[n], 480); check("a stuck song does not hold the next", rms(o, 1, 1.4) > 0.1, rms(o, 1, 1.4)); }
  // A mix: the second song begins on a second of the first, to the sample, at any speed and device.
  for (double rate : {48000., 44100.}) for (double speed : {1., 1.06}) {
    Chain c; c.device = 48000 / rate; c.open = true; c.decks[0].aim = 0; c.decks[1].aim = 1; c.decks[0].speed = speed; c.decks[0].bent = true;
    const auto in = sine(300, 4); c.decks[0].push(in.data(), in.size(), 10.); c.decks[1].push(in.data(), in.size(), 5.); c.meet(0, 1, 11.2345);
    std::vector<Frame> o(size_t(rate * 2)); size_t begun = 0; for (size_t n = 0; n + 480 <= o.size(); n += 480) c.render(&o[n], 480);
    while (begun < o.size() && std::abs(o[begun].l) < 1e-4f) begun++;
    const double off = begun / rate - 1.2345 / speed; check("a mix begins on its second", std::abs(off) < 0.0002, off * 1000); check("  and says so", c.passed == 1 && c.first < 0, c.passed);
  }
  // A pause and going on: no click, and not a sample lost.
  { Chain c; c.open = true; c.decks[0].aim = 1; const auto in = sine(300, 4); c.decks[0].push(in.data(), in.size(), 0.); std::vector<Frame> o(Rate * 3); double stood = 0, went = 0;
    for (size_t n = 0; n + 480 <= o.size(); n += 480) { if (n == 48000) c.decks[0].held = true; if (n == 52800) stood = c.decks[0].place(); if (n == 96000) { went = c.decks[0].place(); c.decks[0].held = false; } c.render(&o[n], 480); }
    check("a pause does not click", jump(o, 0.5, 2.9) < 0.02, jump(o, 0.5, 2.9)); check("silence in it", rms(o, 1.2, 1.9) < 1e-6, rms(o, 1.2, 1.9)); check("the place stays", stood == went && std::abs(stood - 1) < 1e-9, stood); check("and goes on", std::abs(c.decks[0].place() - 2) < 1e-9, c.decks[0].place()); }
  // Nothing changed: what goes out is what came in, bit for bit, however loud.
  { Chain c; c.open = true; std::mt19937 g(2); std::uniform_real_distribution<float> u(-1.f, 1.f); std::vector<Frame> in(Rate * 2); for (auto &f : in) f = {u(g), u(g)}; c.decks[0].aim = 1; c.decks[0].push(in.data(), in.size(), 0.); std::vector<Frame> o(in.size()); for (size_t n = 0; n + 480 <= o.size(); n += 480) c.render(&o[n], 480);
    size_t other = 0; for (size_t n = Rate; n < o.size(); n++) other += o[n].l != in[n].l || o[n].r != in[n].r; check("an untouched song is untouched", other == 0, double(other)); }
  // The end of a song that nothing follows.
  { Chain c; c.open = true; c.decks[0].aim = 1; const auto in = sine(300, 1); c.decks[0].push(in.data(), in.size(), 0.); c.decks[0].whole = true; std::vector<Frame> o(Rate * 2); for (size_t n = 0; n < o.size(); n += 480) c.render(&o[n], 480); check("the end is said", c.over[0] && c.decks[0].held, c.over[0]); check("  after the last sample", rms(o, 0.95, 1.) > 0.15 && rms(o, 1.05, 2) < 1e-6, rms(o, 0.95, 1.)); }
  { Chain c; c.open = true; c.decks[0].aim = 1; c.decks[0].speed = 1.25; const auto in = sine(300, 2.5); c.decks[0].push(in.data(), in.size(), 0.); c.decks[0].whole = true; std::vector<Frame> o(Rate * 3); for (size_t n = 0; n < o.size(); n += 480) c.render(&o[n], 480); check("a faster song is played to its end", rms(o, 1.95, 1.98) > 0.15 && rms(o, 2.1, 3) < 1e-6, rms(o, 1.95, 1.98)); }
  return bad;
}
