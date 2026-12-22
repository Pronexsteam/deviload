// The way of the sound when it is changed: Qt's own players keep time in silence, and what they decoded goes
// through dsp.h to a second output. Without a change nothing of this runs.
#pragma once
#include "dsp.h"
#include <QAudioBuffer>
#include <QAudioDevice>
#include <QAudioSink>
#include <QElapsedTimer>
#include <QIODevice>
#include <QMediaDevices>
#include <QMediaPlayer>
#include <QThread>
#include <QTimer>
#include <QVariant>
#include <atomic>
#include <mutex>

class Speaker : public QIODevice {
  Q_OBJECT
  std::unique_ptr<QAudioSink> sink;
  std::unique_ptr<QTimer> rest;
public:
  QAudioDevice chosen;             // where to play; an empty one means the usual output of Windows
  std::mutex lock;
  dsp::Chain chain;
  std::atomic<bool> wanted{false}, awake{false}, told{false};
  std::atomic<qint64> fed{0};
  QElapsedTimer clock;
  Speaker() { clock.start(); }
  bool isSequential() const override { return true; }
  qint64 bytesAvailable() const override { return 1 << 20; }
  qint64 writeData(const char *, qint64) override { return 0; }
  qint64 readData(char *to, qint64 size) override {
    const int count = int(size / qint64(sizeof(dsp::Frame)));
    std::lock_guard guard(lock);
    chain.render(reinterpret_cast<dsp::Frame *>(to), count);
    if (!told && wanted && (chain.decks[0].sounds() || chain.decks[1].sounds())) { told = true; emit began(); }
    return count * qint64(sizeof(dsp::Frame));
  }
  /// In the thread of the sound: a busy window must not break the music.
  void start() {
    if (!rest) {
      rest = std::make_unique<QTimer>();
      connect(rest.get(), &QTimer::timeout, this, [this] { if (!wanted || clock.elapsed() - fed > 6000) stop(); });
      open(QIODevice::ReadOnly);
    }
    if (sink) return;
    const QAudioDevice device = chosen.isNull() || !QMediaDevices::audioOutputs().contains(chosen) ? QMediaDevices::defaultAudioOutput() : chosen;
    if (device.isNull()) return;
    QAudioFormat format;
    format.setChannelCount(2);
    format.setSampleFormat(QAudioFormat::Float);
    format.setSampleRate(dsp::Rate);
    if (!device.isFormatSupported(format)) format.setSampleRate(device.preferredFormat().sampleRate());
    { std::lock_guard guard(lock); chain.device = double(dsp::Rate) / format.sampleRate(); }
    sink = std::make_unique<QAudioSink>(device, format);
    sink->setBufferSize(format.bytesForDuration(60000));
    sink->start(this);
    awake = true;
    rest->start(1000);
  }
  void stop() { awake = false; if (rest) rest->stop(); if (sink) { sink->stop(); sink.reset(); } }
  void again() { if (sink) { stop(); start(); } }
  void end() { stop(); rest.reset(); }
signals:
  void began();
};

class Sound : public QObject {
  Q_OBJECT
  Q_PROPERTY(bool on READ isOn WRITE turn NOTIFY changed)
  // Heard already: only now the ordinary output may fall silent.
  Q_PROPERTY(bool ready READ isReady NOTIFY changed)
  QThread thread;
  Speaker *speaker = new Speaker;
  QMediaDevices devices;
  std::array<QObject *, 2> players{};
  std::array<double, 2> due{-1, -1};
  double last = 0;                 // where the song that ends has its last sample, in seconds
  bool ready = false;
  int place(QObject *player) { for (int n = 0; n < 2; n++) if (players[n] == player) return n; for (int n = 0; n < 2; n++) if (!players[n]) { players[n] = player; return n; } return -1; }

public:
  explicit Sound(QObject *parent) : QObject(parent) {
    speaker->moveToThread(&thread);
    thread.start(QThread::TimeCriticalPriority);
    connect(&devices, &QMediaDevices::audioOutputsChanged, this, [this] { QMetaObject::invokeMethod(speaker, [this] { speaker->again(); }); });
    connect(speaker, &Speaker::began, this, [this] { if (speaker->wanted && !ready) { ready = true; emit changed(); } });
  }
  ~Sound() override {
    speaker->wanted = false;
    QMetaObject::invokeMethod(speaker, [this] { speaker->end(); }, Qt::BlockingQueuedConnection);
    thread.quit(); thread.wait();
    delete speaker;
  }
  bool isOn() const { return speaker->wanted; }
  bool isReady() const { return ready; }
  void turn(bool value) {
    if (value == speaker->wanted) return;
    speaker->wanted = value; speaker->told = false; ready = false;
    { std::lock_guard guard(speaker->lock); speaker->chain.open = value; if (value) for (auto &deck : speaker->chain.decks) deck.cut(); }
    due = {-1, -1};
    if (value) { speaker->fed = speaker->clock.elapsed(); QMetaObject::invokeMethod(speaker, [this] { speaker->start(); }); }
    emit changed();
  }
  /// From the players' own thread, a little before it would be heard.
  void feed(QObject *player, const QAudioBuffer &buffer) {
    if (!speaker->wanted || !buffer.isValid()) return;
    std::lock_guard guard(speaker->lock);
    const int n = place(player);
    if (n < 0) return;
    const double at = buffer.startTime() / 1e6, length = buffer.duration() / 1e6;
    if (due[n] < 0 || std::abs(at - due[n]) > 0.06) speaker->chain.decks[n].cut();
    due[n] = at + length;
    if (speaker->chain.first == n && due[n] >= last - 0.03) speaker->chain.whole = true;
    speaker->chain.decks[n].push(buffer.constData<dsp::Frame>(), size_t(buffer.frameCount()));
    speaker->fed = speaker->clock.elapsed();
    if (!speaker->awake.exchange(true)) QMetaObject::invokeMethod(speaker, [this] { speaker->start(); });
  }
  Q_INVOKABLE void output(const QAudioDevice &device) { QMetaObject::invokeMethod(speaker, [this, device] { if (speaker->chosen == device) return; speaker->chosen = device; speaker->again(); }); }
  Q_INVOKABLE void loud(QObject *player, double value) { std::lock_guard guard(speaker->lock); if (const int n = place(player); n >= 0) speaker->chain.decks[n].aim = float(value); }
  Q_INVOKABLE void shape(const QVariantList &bands, double reverb, double orbit) {
    std::lock_guard guard(speaker->lock);
    for (int n = 0; n < dsp::Bands; n++) speaker->chain.bands[n] = std::clamp(n < bands.size() ? bands[n].toDouble() : 0., -12., 12.);
    speaker->chain.reverb = reverb; speaker->chain.orbit = orbit; speaker->chain.tune();
  }
  Q_INVOKABLE void pace(QObject *player, double speed, bool bent) { std::lock_guard guard(speaker->lock); if (const int n = place(player); n >= 0) { speaker->chain.decks[n].speed = speed; speaker->chain.decks[n].bent = bent; } }
  /// The second song is held until the first has given its last sample.
  Q_INVOKABLE bool join(QObject *from, QObject *to, double duration) {
    std::lock_guard guard(speaker->lock);
    const int a = place(from), b = place(to);
    if (!speaker->wanted || !ready || a < 0 || b < 0 || a == b || !speaker->chain.decks[a].sounds()) return false;
    last = duration; speaker->chain.join(a, b); speaker->chain.decks[b].cut(); due[b] = -1;
    if (due[a] >= last - 0.03) speaker->chain.whole = true;
    return true;
  }
  Q_INVOKABLE void over() { std::lock_guard guard(speaker->lock); if (speaker->chain.first >= 0) speaker->chain.whole = true; }
  Q_INVOKABLE void part() { std::lock_guard guard(speaker->lock); speaker->chain.part(); }
  /// For checks: what waits in milliseconds, how often it ran dry, how loud it was.
  Q_INVOKABLE QVariantMap report() {
    std::lock_guard guard(speaker->lock);
    auto &chain = speaker->chain; const float top = chain.top; chain.top = 0;
    return {{"on", bool(speaker->wanted)}, {"ready", ready}, {"awake", bool(speaker->awake)}, {"waits", QVariantList{chain.decks[0].waiting() / 48, chain.decks[1].waiting() / 48}}, {"dry", QVariantList{chain.decks[0].starved, chain.decks[1].starved}}, {"top", top}};
  }
signals:
  void changed();
};
