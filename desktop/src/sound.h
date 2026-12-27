// Where the two decks of the player meet and go to the speakers together. The thread of the sound asks each deck's reel
// for what comes next, dsp.h mixes, and every moment that leaves is written down with the time at which it will be heard.
#pragma once
#include "dsp.h"
#include "direct.h"
#include "reel.h"
#include <QAudioBuffer>
#include <QAudioDevice>
#include <QAudioSink>
#include <QDateTime>
#include <QElapsedTimer>
#include <QIODevice>
#include <QMediaDevices>
#include <QThread>
#include <QTimer>
#include <QVariant>
#include <atomic>
#include <cstdio>
#include <cstring>
#include <mutex>

class Speaker : public QIODevice {
  Q_OBJECT
  std::unique_ptr<QAudioSink> sink;
  std::unique_ptr<QTimer> rest;
  std::unique_ptr<Direct> direct;
  int buffer = 0;                  // samples of the device that wait between us and the ear
  int deviceRate = dsp::Rate;
  // How much sound waits at the device, in milliseconds. A busy computer brings the next piece late, and then the music breaks:
  // after a few such pieces more is kept there.
  int room = 120, tardy = 0;
  qint64 before = 0;               // when the last piece was asked for, in nanoseconds
  QByteArray used;                 // the device that plays now
public:
  std::atomic<bool> straight{false};     // past the mixer of the system, where that can be done
  std::atomic<bool> passes{false};       // it is so just now
  std::atomic<bool> refused{false};      // it would not; asked again after a rest
  std::atomic<int> depth{0}, opened{0};
  QString refusal;                 // why it could not, for whoever asks. Under the lock
  QAudioDevice chosen;             // where to play; an empty one means the usual output of the system
  std::mutex lock;
  dsp::Chain chain;
  std::array<std::shared_ptr<Reel>, 2> reels;
  // What was sent last: the second of the song where it ends, and when that will be heard.
  struct Mark { double song = 0, speed = 1; qint64 when = 0; bool runs = false; };
  std::array<Mark, 2> marks;
  std::array<int, 2> turns{};      // a place or a song of a deck: what is said of an older one no longer counts
  std::function<void(int, const Reel::Held &)> listener;
  std::atomic<bool> awake{false};
  std::atomic<qint64> fed{0};
  std::atomic<int> idled{0};
  QElapsedTimer clock;
  // For checks: with DEVILMUSIC_TAPE all that goes to the speakers is written to that file instead (48000, two floats a sample),
  // and every time silence ends it is said in the log.
  std::FILE *tape = nullptr;
  qint64 taped = 0, still = 48000;
  void record(const dsp::Frame *from, int count) {
    std::fwrite(from, sizeof(dsp::Frame), size_t(count), tape);
    for (int n = 0; n < count; n++) if (std::abs(from[n].l) + std::abs(from[n].r) > 0.0004f) { if (still > 2400) qWarning("HEARD at %.4f after %.1f ms of silence, clock %lld", double(taped + n) / 48000, still / 48., QDateTime::currentMSecsSinceEpoch()); still = 0; } else still++;
    taped += count;
  }
  Speaker() { clock.start(); if (const QByteArray name = qgetenv("DEVILMUSIC_TAPE"); !name.isEmpty()) tape = std::fopen(name.constData(), "wb"); }
  ~Speaker() override { if (tape) std::fclose(tape); }
  bool isSequential() const override { return true; }
  qint64 bytesAvailable() const override { return 1 << 20; }
  qint64 writeData(const char *, qint64) override { return 0; }

  /// A quarter of a second of a song stands ready beyond what is asked for now.
  void fill(int n, int count, int &turned) {
    auto &deck = chain.decks[n];
    const double want = chain.rate / 4 + count * deck.speed * chain.device;
    while (reels[n] && !deck.whole && deck.waiting() < want) {
      // A song of another rate comes in only when the device has been opened for it.
      if (const int tempo = reels[n]->tempo(); tempo && tempo != int(chain.rate)) { if (!deck.held) turned = tempo; break; }
      const Reel::Held piece = reels[n]->take();
      if (!piece) { deck.whole = reels[n]->finished(); break; }
      deck.push(piece->sound.data(), piece->sound.size(), piece->at);
      if (listener) listener(n, piece);
    }
  }
  void render(dsp::Frame *to, int count, qint64 heard) {
    std::lock_guard guard(lock);
    bool busy = false; int turned = 0;
    for (int n = 0; n < 2; n++) { if (!chain.decks[n].held || (chain.first >= 0 && chain.second == n)) fill(n, count, turned); if (!chain.decks[n].held) busy = true; }
    if (busy) { fed = clock.elapsed(); idled = 0; }
    // The device belongs to us alone: it is given back as soon as the last sound has faded.
    else if (direct && ++idled == 6) QMetaObject::invokeMethod(this, [this] { if (idled >= 6) doze(); });
    if (turned) QMetaObject::invokeMethod(this, [this, turned] { retune(turned); });
    chain.render(to, count);
    for (int n = 0; n < 2; n++) {
      const auto &deck = chain.decks[n];
      if (chain.over[n]) { chain.over[n] = false; emit ended(n, turns[n]); }
      // While it stands or has run dry the last moment that was sent stays written.
      if (deck.sounds() && !deck.held) marks[n] = {deck.place(), deck.speed, heard, true};
    }
    if (chain.passed >= 0) { emit passed(chain.passed, turns[chain.passed]); chain.passed = -1; }
    if (tape) { record(to, count); std::memset(to, 0, size_t(count) * sizeof(dsp::Frame)); }
  }
  qint64 readData(char *to, qint64 size) override {
    const int count = int(size / qint64(sizeof(dsp::Frame)));
    const qint64 asked = clock.nsecsElapsed(), gap = before ? (asked - before) / 1000000 : 0;
    before = asked;
    if (gap > 1000. * buffer / deviceRate * 0.85) {
      if (!idled && ++tardy >= 3 && room < 480) { tardy = 0; room *= 2; QMetaObject::invokeMethod(this, [this] { if (sink) doze(); }, Qt::QueuedConnection); }
    }
    render(reinterpret_cast<dsp::Frame *>(to), count, clock.nsecsElapsed() + qint64(1e9 * std::max(buffer, count) / deviceRate));
    return count * qint64(sizeof(dsp::Frame));
  }
  /// In the thread of the sound: a busy window must not break the music.
  void start() {
    if (!rest) {
      rest = std::make_unique<QTimer>();
      connect(rest.get(), &QTimer::timeout, this, [this] {
        if (clock.elapsed() - fed > 6000) doze();
        // Somebody else holds the device, or it has gone: asked again each second while a song waits.
        else if (sink && sink->error() != QAudio::NoError && sink->error() != QAudio::UnderrunError) again();
      });
      open(QIODevice::ReadOnly);
    }
    if (sink || direct) return;
    const QAudioDevice device = chosen.isNull() || !QMediaDevices::audioOutputs().contains(chosen) ? QMediaDevices::defaultAudioOutput() : chosen;
    if (device.isNull()) { awake = false; return; }
    if (straight && !refused && begin(device)) { rest->start(1000); return; }
    // For checks: DEVILMUSIC_REFUSE stands for a device that lets nobody in.
    const bool shut = qEnvironmentVariableIsSet("DEVILMUSIC_REFUSE");
    if (shut || !Direct::safe(QString::fromUtf8(device.id()).toStdWString())) {
      qWarning("The output refuses a stream");
      // Past the mixer it may still play; if not, it is asked again in a few seconds.
      if (!shut && !refused && begin(device)) { rest->start(1000); return; }
      awake = true; fed = clock.elapsed(); rest->start(1000);
      return;
    }
    { std::lock_guard guard(lock); if (int(chain.rate) != dsp::Rate) chain.tuneTo(dsp::Rate); }
    QAudioFormat format;
    format.setChannelCount(2);
    format.setSampleFormat(QAudioFormat::Float);
    format.setSampleRate(dsp::Rate);
    if (!device.isFormatSupported(format)) format.setSampleRate(device.preferredFormat().sampleRate());
    { std::lock_guard guard(lock); chain.device = double(dsp::Rate) / format.sampleRate(); }
    deviceRate = format.sampleRate();
    sink = std::make_unique<QAudioSink>(device, format);
    sink->setBufferSize(format.bytesForDuration(room * 1000));
    before = 0; used = device.id();
    buffer = format.framesForBytes(int(sink->bufferSize()));
    awake = true; fed = clock.elapsed();
    sink->start(this);
    buffer = format.framesForBytes(int(sink->bufferSize()));
    rest->start(1000);
  }
  /// Asked before a song is decoded for it.
  void ask() {
    const std::wstring name = chosen.isNull() ? std::wstring() : QString::fromUtf8(chosen.id()).toStdWString();
    unsigned all = 0;
    for (int n = 0; n < 6; n++) if (Direct::takes(name, Reel::Rates[n])) all |= 1u << n;
    Reel::takes = all;
  }
  /// Past the mixer. False when the device will not: then the ordinary way serves.
  bool begin(const QAudioDevice &device) {
    int tempo;
    {
      std::lock_guard guard(lock);
      for (int n = 0; n < 2; n++) if (!chain.decks[n].held && reels[n]) if (const int own = reels[n]->tempo(); own && own != int(chain.rate)) chain.tuneTo(own);
      chain.device = 1; tempo = int(chain.rate); deviceRate = tempo;
    }
    auto next = std::make_unique<Direct>(); std::string why;
    // The system's usual device may change; one that was chosen has a name.
    const std::wstring name = chosen.isNull() ? std::wstring() : QString::fromUtf8(device.id()).toStdWString();
    idled = 0; awake = true; fed = clock.elapsed();
    if (!passes && !qgetenv("DEVILMUSIC_TAPE").isEmpty()) qWarning("DIRECT asks for %d", tempo);
    const bool good = next->start(name, tempo, [this](dsp::Frame *to, int count, double late) {
      if (!to) { QMetaObject::invokeMethod(this, [this] { again(); }); return; }
      render(to, count, clock.nsecsElapsed() + qint64(late * 1e9));
    }, why);
    { std::lock_guard guard(lock); refusal = QString::fromStdString(why); }
    if (good) { depth = next->bits(); opened = tempo; direct = std::move(next); }
    else { awake = false; refused = true; }
    if (passes.exchange(good); true) emit rerouted();
    return good;
  }
  /// The song that begins has another rate than the device was opened with.
  void retune(int tempo) {
    { std::lock_guard guard(lock); if (int(chain.rate) == tempo) return; }
    if (!straight) return;
    direct.reset();
    { std::lock_guard guard(lock); chain.tuneTo(tempo); }
    start();
  }
  void stop() { awake = false; if (rest) rest->stop(); if (sink) { sink->stop(); sink.reset(); } direct.reset(); if (passes.exchange(false)) emit rerouted(); }
  bool busy() { std::lock_guard guard(lock); return !chain.decks[0].held || !chain.decks[1].held; }
  /// Nothing plays; but if something began at this very moment, it is not left in silence.
  void doze() { stop(); if (busy()) { awake = true; start(); } }
  /// Another device, or the old one came back.
  void again() { refused = false; if (straight) ask(); doze(); }
  /// Windows says that something about the devices has changed. Some drivers say it all the time; what plays well goes on.
  void look() {
    if (sink && !straight && (sink->error() == QAudio::NoError || sink->error() == QAudio::UnderrunError)) {
      const QAudioDevice device = chosen.isNull() || !QMediaDevices::audioOutputs().contains(chosen) ? QMediaDevices::defaultAudioOutput() : chosen;
      if (device.id() == used) return;
    }
    again();
  }
  void end() { stop(); rest.reset(); }
signals:
  void ended(int deck, int turn);
  void passed(int deck, int turn);
  void rerouted();
};

class Sound : public QObject {
  Q_OBJECT
  // Past the mixer of the system: the song's own rate, and nobody else's sounds in it.
  Q_PROPERTY(bool straight READ isStraight WRITE goStraight NOTIFY rerouted)
  Q_PROPERTY(bool blends READ isBlending WRITE blend NOTIFY rerouted)
  Q_PROPERTY(bool passes READ isPassing NOTIFY rerouted)
  Q_PROPERTY(QString refusal READ why NOTIFY rerouted)
  Q_PROPERTY(int depth READ deep NOTIFY rerouted)
  Q_PROPERTY(int rate READ samples NOTIFY rerouted)
  QThread thread;
  QMediaDevices devices;
  int decks = 0;

public:
  Speaker *speaker = new Speaker;
  static inline Sound *it = nullptr;
  explicit Sound(QObject *parent) : QObject(parent) {
    it = this;
    speaker->chain.open = true;
    for (auto &deck : speaker->chain.decks) deck.held = true;
    speaker->moveToThread(&thread);
    thread.start(QThread::TimeCriticalPriority);
    connect(&devices, &QMediaDevices::audioOutputsChanged, this, [this] { QMetaObject::invokeMethod(speaker, [this] { speaker->look(); }); });
    connect(speaker, &Speaker::passed, this, [this](int deck, int turn) { { std::lock_guard guard(speaker->lock); if (speaker->turns[deck] != turn) return; } emit passed(deck); });
    connect(speaker, &Speaker::rerouted, this, &Sound::rerouted);
  }
  ~Sound() override {
    it = nullptr;
    QMetaObject::invokeMethod(speaker, [this] { speaker->end(); }, Qt::BlockingQueuedConnection);
    thread.quit(); thread.wait();
    for (auto &reel : speaker->reels) if (reel) reel->drop();
    delete speaker;
    Reel::farewell();
  }
  bool isStraight() const { return speaker->straight; }
  bool isPassing() const { return speaker->passes; }
  /// How a song is to be decoded: 0 is as it was recorded. Songs that flow into one another need one rate for both.
  int tempo() const { return speaker->straight && !speaker->refused && !blends ? 0 : dsp::Rate; }
  bool blends = false;
  bool isBlending() const { return blends; }
  void blend(bool value) { if (value != blends) { blends = value; emit rerouted(); } }
  int samples() const { return speaker->opened; }
  int deep() const { return speaker->depth; }
  QString why() { std::lock_guard guard(speaker->lock); return speaker->refusal; }
  void goStraight(bool value) {
    if (speaker->straight == value) return;
    QMetaObject::invokeMethod(speaker, [this, value] {
      if (speaker->straight == value) return;
      { std::lock_guard guard(speaker->lock); speaker->refusal.clear(); }
      speaker->straight = value; speaker->again();
      emit speaker->rerouted();
    });
  }
  int seat() { return decks < 2 ? decks++ : -1; }
  void wake() { speaker->fed = speaker->clock.elapsed(); if (!speaker->awake.exchange(true)) QMetaObject::invokeMethod(speaker, [this] { speaker->start(); }); }
  Q_INVOKABLE void output(const QAudioDevice &device) { QMetaObject::invokeMethod(speaker, [this, device] { if (speaker->chosen == device) return; speaker->chosen = device; speaker->again(); }); }
  Q_INVOKABLE void shape(const QVariantList &bands, double reverb, double orbit) {
    std::lock_guard guard(speaker->lock);
    for (int n = 0; n < dsp::Bands; n++) speaker->chain.bands[n] = std::clamp(n < bands.size() ? bands[n].toDouble() : 0., -12., 12.);
    speaker->chain.reverb = reverb; speaker->chain.orbit = orbit; speaker->chain.tune();
  }
  /// The second song begins with the last sample of the first, whatever the window does meanwhile; `passed` says when.
  Q_INVOKABLE void join(int from, int to) { std::lock_guard guard(speaker->lock); if (from != to && !(speaker->chain.first == from && speaker->chain.starts < 0)) speaker->chain.join(from, to); }
  /// The second song begins when the first is at this second.
  Q_INVOKABLE void meet(int from, int to, double when) { std::lock_guard guard(speaker->lock); if (from != to) speaker->chain.meet(from, to, when); }
  Q_INVOKABLE void part() { std::lock_guard guard(speaker->lock); speaker->chain.part(); }
  /// For checks: what waits in milliseconds, how often it ran dry, how loud it was.
  Q_INVOKABLE QVariantMap report() {
    std::lock_guard guard(speaker->lock);
    auto &chain = speaker->chain; const float top = chain.top; chain.top = 0;
    QVariantList ahead; for (const auto &reel : speaker->reels) ahead << (reel ? reel->waits() : 0.);
    return {{"straight", bool(speaker->passes)}, {"rate", chain.rate}, {"depth", int(speaker->depth)}, {"refusal", speaker->refusal}, {"own", FF::it().ready}, {"taped", double(speaker->taped) / dsp::Rate}, {"awake", bool(speaker->awake)}, {"plain", chain.plain()}, {"ahead", ahead}, {"waits", QVariantList{chain.decks[0].waiting() / 48, chain.decks[1].waiting() / 48}}, {"dry", QVariantList{chain.decks[0].starved, chain.decks[1].starved}}, {"top", top}};
  }
signals:
  void passed(int deck);
  void rerouted();
};
