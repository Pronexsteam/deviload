// The bass of what is playing, for the corona. The player hands over the decoded sound a little before it is
// heard, so every value waits here for its own moment.
#pragma once
#include "player.h"
#include <QAudioBuffer>
#include <QAudioBufferOutput>
#include <QHash>
#include <QMediaPlayer>
#include <QMatrix4x4>
#include <QVector3D>
#include <QObject>
#include <array>
#include <complex>
#include <cmath>
#include <deque>

class Beat : public QObject {
  Q_OBJECT
  // 32 bands from the lowest to the highest, as two matrices: that is how a shader takes them.
  Q_PROPERTY(QMatrix4x4 low READ lowBands NOTIFY spreadOut)
  Q_PROPERTY(QMatrix4x4 high READ highBands NOTIFY spreadOut)
  Q_PROPERTY(bool wide MEMBER wide)
  // Nothing has been heard for most of a second, though the song goes on.
  Q_PROPERTY(bool hush READ isHush NOTIFY hushChanged)
  struct Moment { double at; float level; };
  static constexpr int Rate = 24000, Step = 240; // 10 ms
  std::deque<Moment> ahead;
  // Two players take turns; only the one being heard counts.
  QHash<QMediaPlayer *, QAudioBufferOutput *> taps;
  QObject *heard = nullptr;
  float low1 = 0, low2 = 0, usual = 0.02f, peak = 0.05f, before = 0;
  float now = 0;
  std::vector<float> mono;
  int silent = 0;
  bool hush = false;
  void quiet(bool value) { if (value != hush) { hush = value; emit hushChanged(); } }
  static constexpr int Size = 1024, Bands = 32;
  using Spread = std::array<float, Bands>;
  struct Wave { double at; Spread bands; };
  std::deque<Wave> waves;
  std::array<float, Size> last{};
  int filled = 0;
  bool wide = false;               // somebody looks at the bands; otherwise they are not counted
  float loudest = 0.02f;
  Spread shown{};

  void measure(double at) {
    std::array<std::complex<float>, Size> x;
    for (int n = 0; n < Size; n++) x[n] = last[n] * (0.5f - 0.5f * std::cos(2 * float(M_PI) * n / Size));
    for (int i = 1, j = 0; i < Size; i++) {
      int bit = Size >> 1;
      for (; j & bit; bit >>= 1) j ^= bit;
      j ^= bit;
      if (i < j) std::swap(x[i], x[j]);
    }
    for (int len = 2; len <= Size; len <<= 1) {
      const std::complex<float> turn = std::polar(1.f, -2 * float(M_PI) / len);
      for (int i = 0; i < Size; i += len) {
        std::complex<float> w = 1;
        for (int k = 0; k < len / 2; k++, w *= turn) { const auto a = x[i + k], b = x[i + k + len / 2] * w; x[i + k] = a + b; x[i + k + len / 2] = a - b; }
      }
    }
    Wave wave{at, {}};
    float most = 0;
    for (int n = 0; n < Bands; n++) {
      const auto edge = [](float part) { return 40 * std::pow(230.f, part) * Size / Rate; };
      const float from = edge(float(n) / Bands), to = std::max(from + 1, edge(float(n + 1) / Bands));
      float top = 0;
      for (int k = int(from); k < to && k < Size / 2; k++) top = std::max(top, std::abs(x[k]));
      // Music thins out upwards; the eye should not notice.
      wave.bands[n] = top / Size * (1 + n * 0.22f);
      most = std::max(most, wave.bands[n]);
    }
    loudest = std::max(most, loudest * 0.9975f);
    for (float &band : wave.bands) band = std::pow(std::clamp(band / std::max(0.004f, loudest), 0.f, 1.f), 0.62f);
    waves.push_back(wave);
    while (waves.size() > 600) waves.pop_front();
  }
  static QMatrix4x4 matrix(const float *from) { QMatrix4x4 m; std::copy(from, from + 16, m.data()); return m; }
  QMatrix4x4 lowBands() const { return matrix(shown.data()); }
  QMatrix4x4 highBands() const { return matrix(shown.data() + 16); }

  void hear(const float *both, int frames, double at) {
    // Half the rate and one channel are enough for the eye.
    const int count = frames / 2;
    mono.resize(count);
    for (int n = 0; n < count; n++) mono[n] = (both[n * 4] + both[n * 4 + 1] + both[n * 4 + 2] + both[n * 4 + 3]) * 0.25f;
    const float *sound = mono.data();
    const float soften = 1 - std::exp(-2 * float(M_PI) * 120 / Rate);
    // A jump back in the song: what waited belongs to another moment.
    if (!ahead.empty() && at < ahead.back().at - 0.05) { ahead.clear(); waves.clear(); }
    if (wide)
      for (int n = 0; n < count; n++) {
        last[Size / 2 + filled++] = sound[n];
        if (filled < Size / 2) continue;
        measure(at + double(n) / Rate);
        std::copy(last.begin() + Size / 2, last.end(), last.begin());
        filled = 0;
      }
    for (int from = 0; from < count; from += Step) {
      const int end = std::min(count, from + Step);
      float sum = 0, all = 0;
      for (int n = from; n < end; n++) {
        all += sound[n] * sound[n];
        low1 += (sound[n] - low1) * soften;
        low2 += (low1 - low2) * soften;
        sum += low2 * low2;
      }
      silent = all < 0.0015f * 0.0015f * (end - from) ? silent + 1 : 0;
      const float loud = std::sqrt(sum / std::max(1, end - from));
      usual += (loud - usual) * 0.012f;
      peak = std::max(loud, peak * 0.9992f);
      // A kick rises above the usual bass; a held note alone only glows.
      const float rise = std::max(0.f, loud - before);
      before = loud;
      const float level = std::clamp((loud - usual * 0.85f) / std::max(0.015f, peak - usual * 0.85f), 0.f, 1.f);
      ahead.push_back({at, std::min(1.f, level * level * 0.75f + rise / std::max(0.015f, peak) * 1.4f)});
      at += double(end - from) / Rate;
    }
    while (ahead.size() > 2000) ahead.pop_front();
    quiet(silent > 80);
  }

public:
  Beat(Sound *way, QObject *parent) : QObject(parent) {
    std::lock_guard guard(way->speaker->lock);
    way->speaker->listener = [this](int seat, const Reel::Held &piece) {
      QMetaObject::invokeMethod(this, [this, seat, piece] { if (auto *player = qobject_cast<Player *>(heard); player && player->seat() == seat) hear(&piece->sound.front().l, int(piece->sound.size()), piece->at); }, Qt::QueuedConnection);
    };
  }
  ~Beat() override { if (Sound::it) { std::lock_guard guard(Sound::it->speaker->lock); Sound::it->speaker->listener = {}; } }
  bool isHush() const { return hush; }
  /// A deck of ours, or a guest: Qt's player with its own way to the speakers.
  Q_INVOKABLE void listen(QObject *object) {
    if (qobject_cast<Player *>(object)) { if (heard != object) forget(); heard = object; return; }
    auto *player = qobject_cast<QMediaPlayer *>(object);
    if (!player) return;
    if (heard != player) forget();
    heard = player;
    if (taps.contains(player)) return;
    QAudioFormat format;
    format.setSampleRate(Rate * 2);
    format.setChannelCount(2);
    format.setSampleFormat(QAudioFormat::Float);
    auto *tap = taps[player] = new QAudioBufferOutput(format, this);
    connect(tap, &QAudioBufferOutput::audioBufferReceived, this, [this, player](const QAudioBuffer &buffer) { if (player == heard) hear(buffer.constData<float>(), int(buffer.frameCount()), buffer.startTime() / 1e6); });
    connect(player, &QObject::destroyed, this, [this, player] { if (auto *gone = taps.take(player)) gone->deleteLater(); if (heard == player) { heard = nullptr; forget(); } });
    player->setAudioBufferOutput(tap);
  }
  /// The bass at this second of the song, 0 to 1: the loudest since the last question.
  Q_INVOKABLE float level(double clock) {
    now = 0;
    while (!ahead.empty() && ahead.front().at <= clock) {
      if (ahead.front().at > clock - 0.25) now = std::max(now, ahead.front().level);
      ahead.pop_front();
    }
    return now;
  }
  /// Moves the shown bands to this second: up at once, down slowly.
  Q_INVOKABLE void spread(double clock, double dt) {
    Spread aim{};
    while (!waves.empty() && waves.front().at <= clock) {
      if (waves.front().at > clock - 0.2) for (int n = 0; n < Bands; n++) aim[n] = std::max(aim[n], waves.front().bands[n]);
      waves.pop_front();
    }
    const float rise = 1 - std::exp(-float(dt) * 45), fall = std::exp(-float(dt) * 4.2f);
    for (int n = 0; n < Bands; n++) shown[n] = aim[n] > shown[n] ? shown[n] + (aim[n] - shown[n]) * std::max(rise, 0.5f) : shown[n] * fall;
    emit spreadOut();
  }
  /// What is low, what is a voice and what is above it, each 0 to 1.
  Q_INVOKABLE QVector3D three() const {
    auto part = [this](int from, int to) { float all = 0; for (int n = from; n < to; n++) all += shown[n]; return std::min(1.f, all / (to - from) * 1.25f); };
    return {part(0, 7), part(9, 20), part(22, Bands)};
  }
  Q_INVOKABLE double sum() const { double all = 0; for (float one : shown) all += one; return all / Bands; }
  Q_INVOKABLE void forget() { ahead.clear(); waves.clear(); silent = 0; quiet(false); }
  Q_INVOKABLE int waiting() const { return int(ahead.size()); }
signals:
  void spreadOut();
  void hushChanged();
};
