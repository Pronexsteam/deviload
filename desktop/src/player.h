// One deck of the player, as QML sees it: a source, a place, play and pause. Behind it a Reel decodes and Sound plays.
// Its clock is the sound itself: what "now" answers is the second that is being heard at this very moment.
#pragma once
#include "sound.h"
#include <QAudioBuffer>
#include <QAudioBufferOutput>
#include <QAudioOutput>
#include <QMediaPlayer>
#include <QUrl>

class Player : public QObject {
  Q_OBJECT
  Q_PROPERTY(QUrl source READ source WRITE setSource NOTIFY sourceChanged)
  Q_PROPERTY(qint64 position READ position WRITE setPosition NOTIFY positionChanged)
  Q_PROPERTY(qint64 duration READ duration NOTIFY durationChanged)
  Q_PROPERTY(int playbackState READ playbackState NOTIFY playbackStateChanged)
  Q_PROPERTY(bool playing READ playing NOTIFY playbackStateChanged)
  Q_PROPERTY(int mediaStatus READ mediaStatus NOTIFY mediaStatusChanged)
  Q_PROPERTY(double playbackRate READ playbackRate WRITE setPlaybackRate NOTIFY playbackRateChanged)
  Q_PROPERTY(bool pitchCompensation READ pitchCompensation WRITE setPitchCompensation NOTIFY playbackRateChanged)
  Q_PROPERTY(double loud READ loud WRITE setLoud NOTIFY loudChanged)
  Q_PROPERTY(int seat READ seat CONSTANT)
  Q_PROPERTY(int tempo READ tempo NOTIFY durationChanged)
  Q_PROPERTY(QString about READ about NOTIFY durationChanged)
  struct Link { std::mutex lock; Player *to = nullptr; };
  std::shared_ptr<Link> link = std::make_shared<Link>();     // the reel's thread may outlive us
  Sound *sound = Sound::it;
  Speaker *speaker = sound->speaker;
  const int n = sound->seat();
  std::shared_ptr<Reel> reel;
  QUrl address;
  int song = 0;                    // counts the sources
  int asked = 0;                   // the rate that was asked of the reel
  bool flow = false;
  double still = 0;                // where it stands, and from where it went on, in seconds
  double length = 0, rate = 1, volume = 0;
  bool level = true;               // the pitch stays when the speed changes
  int state = QMediaPlayer::StoppedState, status = QMediaPlayer::NoMedia;
  QTimer tick;

  // Where FFmpeg cannot be opened Qt's own player decodes and keeps the time, in silence.
  std::unique_ptr<QMediaPlayer> old;
  std::unique_ptr<QAudioOutput> mute;
  std::unique_ptr<QAudioBufferOutput> tap;
  double due = -1;
  void borrow() {
    qWarning("The sound is decoded by Qt: %s", qPrintable(FF::it().ready ? QString("asked for") : FF::it().trouble));
    old = std::make_unique<QMediaPlayer>(); mute = std::make_unique<QAudioOutput>(); mute->setMuted(true); old->setAudioOutput(mute.get());
    QAudioFormat format; format.setSampleRate(dsp::Rate); format.setChannelCount(2); format.setSampleFormat(QAudioFormat::Float);
    tap = std::make_unique<QAudioBufferOutput>(format);
    connect(tap.get(), &QAudioBufferOutput::audioBufferReceived, this, [this](const QAudioBuffer &buffer) {
      if (!buffer.isValid()) return;
      auto piece = std::make_shared<Reel::Piece>();
      const auto *from = buffer.constData<dsp::Frame>(); piece->sound.assign(from, from + buffer.frameCount()); piece->at = buffer.startTime() / 1e6;
      std::lock_guard guard(speaker->lock);
      auto &deck = speaker->chain.decks[n];
      if (due < 0 || std::abs(piece->at - due) > 0.06) deck.cut();
      due = piece->at + double(piece->sound.size()) / dsp::Rate;
      deck.push(piece->sound.data(), piece->sound.size(), piece->at);
      if (speaker->listener) speaker->listener(n, piece);
    }, Qt::DirectConnection);
    old->setAudioBufferOutput(tap.get());
    connect(old.get(), &QMediaPlayer::durationChanged, this, [this](qint64 ms) { length = ms / 1000.; emit durationChanged(); });
    connect(old.get(), &QMediaPlayer::mediaStatusChanged, this, [this](QMediaPlayer::MediaStatus now) {
      if (now == QMediaPlayer::EndOfMedia) { std::lock_guard guard(speaker->lock); speaker->chain.decks[n].whole = true; }
      else if (now == QMediaPlayer::LoadedMedia || now == QMediaPlayer::BufferedMedia) become(state, flow ? QMediaPlayer::BufferedMedia : QMediaPlayer::LoadedMedia);
    });
    connect(old.get(), &QMediaPlayer::errorOccurred, this, [this](QMediaPlayer::Error, const QString &text) { broke(text); });
  }

  std::shared_ptr<Reel> wind(double from) {
    const QByteArray way = address.isLocalFile() ? "file:" + address.toLocalFile().toUtf8() : address.toEncoded();
    asked = sound->tempo();
    return Reel::begin(way, asked, from, [link = link, mine = song](Reel::Said what) {
      std::lock_guard guard(link->lock);
      if (Player *to = link->to) QMetaObject::invokeMethod(to, [to, mine, what] { if (mine == to->song) to->said(what); }, Qt::QueuedConnection);
    });
  }
  /// The output has changed its way: the song is decoded anew for it, from where it is.
  void refit() {
    if (!reel || asked == sound->tempo()) return;
    const double at = now();
    song++;
    std::shared_ptr<Reel> before = std::move(reel);
    reel = wind(at); reel->reach(flow ? 10 : 2);
    { std::lock_guard guard(speaker->lock); turn(at); speaker->reels[n] = reel; }
    before->drop();
    still = at;
  }
  void become(int nextState, int nextStatus) {
    const bool a = state != nextState, b = status != nextStatus;
    state = nextState; status = nextStatus;
    if (state == QMediaPlayer::PlayingState) tick.start(); else tick.stop();
    if (a) emit playbackStateChanged();
    if (b) emit mediaStatusChanged();
  }
  void broke(const QString &text) {
    { std::lock_guard guard(speaker->lock); speaker->chain.decks[n].held = true; }
    still = now(); flow = false;
    become(QMediaPlayer::StoppedState, QMediaPlayer::InvalidMedia);
    emit errorOccurred(QMediaPlayer::ResourceError, text);
  }
  void said(Reel::Said what) {
    if (what == Reel::Broken) return broke(QString::fromUtf8(reel->why));
    if (std::abs(length - reel->length) > 0.0005) { length = reel->length; emit durationChanged(); }
    if (what == Reel::Opened) become(state, flow ? QMediaPlayer::BufferedMedia : QMediaPlayer::LoadedMedia);
  }
  /// The deck forgets what it holds, and what is still said of that no longer counts. Under the speaker's lock.
  void turn(double to) {
    auto &chain = speaker->chain;
    chain.decks[n].cut(); chain.decks[n].tip = to; chain.over[n] = false;
    if (chain.first == n || chain.second == n) chain.part();
    speaker->marks[n] = {}; speaker->turns[n]++;
    due = -1;
  }

public:
  explicit Player(QObject *parent = nullptr) : QObject(parent) {
    link->to = this;
    tick.setInterval(50);
    connect(&tick, &QTimer::timeout, this, &Player::positionChanged);
    connect(speaker, &Speaker::ended, this, [this](int deck, int at) {
      { std::lock_guard guard(speaker->lock); if (deck != n || at != speaker->turns[n]) return; }
      flow = false; still = length > 0 ? length : now();
      emit positionChanged();
      become(QMediaPlayer::StoppedState, QMediaPlayer::EndOfMedia);
    });
    connect(sound, &Sound::rerouted, this, &Player::refit);
    if (!FF::it().ready || qgetenv("DEVILMUSIC_SOUND") == "qt") borrow();
  }
  ~Player() override { { std::lock_guard guard(link->lock); link->to = nullptr; } if (reel) reel->drop(); }

  QUrl source() const { return address; }
  void setSource(const QUrl &url) {
    if (url == address) return;
    address = url; song++;
    std::shared_ptr<Reel> before = std::move(reel);
    reel.reset();
    if (!old && !url.isEmpty()) {
      reel = wind(0);
    }
    { std::lock_guard guard(speaker->lock); turn(0); speaker->chain.decks[n].held = true; speaker->reels[n] = reel; }
    if (before) before->drop();
    if (old) old->setSource(url);
    flow = false; still = 0;
    const bool lasted = length > 0; length = 0;
    emit sourceChanged();
    if (lasted) emit durationChanged();
    emit positionChanged();
    become(QMediaPlayer::StoppedState, url.isEmpty() ? QMediaPlayer::NoMedia : QMediaPlayer::LoadingMedia);
  }

  /// The second of the song that is heard at this moment.
  Q_INVOKABLE double now() const {
    if (!flow) return still;
    std::lock_guard guard(speaker->lock);
    const Speaker::Mark &mark = speaker->marks[n];
    if (!mark.runs) return still;
    return std::clamp(mark.song - double(mark.when - speaker->clock.nsecsElapsed()) / 1e9 * mark.speed, still, std::max(still, mark.song));
  }
  qint64 position() const { return qint64(now() * 1000); }
  void setPosition(qint64 ms) {
    if (address.isEmpty()) return;
    double to = std::max(0., ms / 1000.);
    if (length > 0) to = std::min(to, length);
    { std::lock_guard guard(speaker->lock); turn(to); if (reel) reel->seek(to); }
    if (old) old->setPosition(ms);
    still = to;
    if (status == QMediaPlayer::EndOfMedia) become(state, QMediaPlayer::LoadedMedia);
    emit positionChanged();
  }
  qint64 duration() const { return qint64(std::llround(length * 1000)); }
  int playbackState() const { return state; }
  bool playing() const { return state == QMediaPlayer::PlayingState; }
  int mediaStatus() const { return status; }

  Q_INVOKABLE void play() {
    if (address.isEmpty() || flow) return;
    if (status == QMediaPlayer::EndOfMedia) setPosition(0);
    {
      std::lock_guard guard(speaker->lock);
      auto &chain = speaker->chain;
      // A song that has already taken over goes on by itself; one that waits for its moment in a mix is let in there.
      if (chain.decks[n].held) speaker->marks[n].runs = false;
      if (!(chain.second == n && chain.first >= 0)) chain.decks[n].held = false;
    }
    if (reel) reel->reach(10);
    if (old) old->play();
    flow = true;
    sound->wake();
    become(QMediaPlayer::PlayingState, status == QMediaPlayer::LoadedMedia ? QMediaPlayer::BufferedMedia : status);
  }
  Q_INVOKABLE void pause() {
    if (address.isEmpty()) return;
    if (flow) { std::lock_guard guard(speaker->lock); auto &deck = speaker->chain.decks[n]; if (speaker->marks[n].runs) still = std::max(still, deck.place()); deck.held = true; }
    if (old) old->pause();
    flow = false;
    become(QMediaPlayer::PausedState, status);
    emit positionChanged();
  }
  Q_INVOKABLE void stop() {
    if (address.isEmpty() || state == QMediaPlayer::StoppedState) return;
    { std::lock_guard guard(speaker->lock); turn(0); speaker->chain.decks[n].held = true; if (reel) reel->seek(0); }
    if (old) old->stop();
    flow = false; still = 0;
    emit positionChanged();
    become(QMediaPlayer::StoppedState, status);
  }
  double playbackRate() const { return rate; }
  void pace() { { std::lock_guard guard(speaker->lock); auto &deck = speaker->chain.decks[n]; deck.speed = rate; deck.bent = !level; } if (old) old->setPlaybackRate(rate); emit playbackRateChanged(); }
  void setPlaybackRate(double value) { value = std::clamp(value, 0.25, 4.); if (value != rate) { rate = value; pace(); } }
  bool pitchCompensation() const { return level; }
  void setPitchCompensation(bool value) { if (value != level) { level = value; pace(); } }
  double loud() const { return volume; }
  void setLoud(double value) { if (value == volume) return; volume = value; { std::lock_guard guard(speaker->lock); speaker->chain.decks[n].aim = float(value); } emit loudChanged(); }
  int seat() const { return n; }
  int tempo() const { return reel ? reel->tempo() : dsp::Rate; }
  /// What is being played, for whoever wants to know: "FLAC 44.1 kHz 16 bit".
  QString about() const { return reel ? QString::fromUtf8(reel->codec) + " " + QString::number(reel->sampleRate / 1000.) + " kHz" + (reel->bits > 0 ? " " + QString::number(reel->bits) + " bit" : QString()) : QString(); }
signals:
  void sourceChanged();
  void positionChanged();
  void durationChanged();
  void playbackStateChanged();
  void mediaStatusChanged();
  void playbackRateChanged();
  void loudChanged();
  void errorOccurred(int error, const QString &errorString);
};
