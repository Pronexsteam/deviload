// How long this computer really needs for one picture of the window, and what follows from it. The window waits for the graphics card
// whenever it asks for a new picture before the last one is shown, and while it waits it hears no press. So nothing asks before that,
// and a card that cannot keep up is given less: ease 0 everything, 1 fewer pictures, 2 a scene that stands still.
#pragma once
#include <QElapsedTimer>
#include <QFile>
#include <QQuickWindow>
#include <QScreen>
#include <QThread>
#include <QTimer>
#include <algorithm>
#include <atomic>
#include <mutex>
#include <vector>
#include <rhi/qrhi.h>

class Pace : public QObject {
  Q_OBJECT
  Q_PROPERTY(int ease READ ease NOTIFY easeChanged)
  QQuickWindow *window = nullptr;
  QElapsedTimer clock;
  QTimer look;
  std::mutex lock;
  std::vector<int> took;                    // of the pictures since the last look, in milliseconds
  std::vector<int> late;                    // how late the window's own clock came
  QString card, file;
  std::atomic<qint64> begun{0}, shown{0};
  std::atomic<bool> waits{false};
  std::atomic<bool> draws{false}, owing{false};     // the card is at work; somebody asked for a picture meanwhile
  std::atomic<int> all{0};
  std::atomic<int> usual{0};                // what one picture takes now
  int level = 0, slow = 0, stands = 0, worst = 0;
  qint64 beat = 0, quick = 0, trust = 20000;
  const int heavy = qEnvironmentVariableIntValue("DEVILMUSIC_HEAVY");      // for checks: a card that needs so many milliseconds
  const bool blind = qEnvironmentVariableIsSet("DEVILMUSIC_BLIND");        // for checks: as it was without all this
  static int middle(std::vector<int> all) { if (all.empty()) return 0; std::nth_element(all.begin(), all.begin() + all.size() / 2, all.end()); return all[all.size() / 2]; }
  void go(int to) {
    if (to == level) return;
    level = to; slow = 0; quick = 0; stands = 0;
    if (level == 2) remember();
    emit easeChanged();
  }
  /// The card was too slow: the next start may try the other one, if the computer has two.
  void remember() {
    QString name; { std::lock_guard guard(lock); name = card; }
    if (name.isEmpty() || file.isEmpty() || usual < 30) return;
    QFile kept(file); QStringList lines;
    if (kept.open(QIODevice::ReadOnly)) { lines = QString::fromUtf8(kept.readAll()).split('\n', Qt::SkipEmptyParts); kept.close(); }
    if (lines.value(0) != APP_VERSION) lines = {APP_VERSION};
    lines.removeIf([&](const QString &one) { return one.endsWith('\t' + name); });
    lines << QString::number(usual) + '\t' + name;
    if (kept.open(QIODevice::WriteOnly)) kept.write(lines.join('\n').toUtf8());
  }
  void judge() {
    const qint64 now = clock.elapsed();
    if (owing && now - begun > 2000) again();
    late.push_back(int(std::max<qint64>(0, now - beat - look.interval()))); beat = now; worst = std::max(worst, late.back());
    if (blind) { late.clear(); return; }
    if (!window || !window->isExposed() || now < 5000) { late.clear(); std::lock_guard guard(lock); took.clear(); return; }
    std::vector<int> some;
    { std::lock_guard guard(lock); if (took.size() < 5 && ++stands < 6) return; some.swap(took); }
    stands = 0;
    const int one = middle(some), behind = middle(late); late.clear();
    if (some.size() >= 3) usual = one;
    const qreal rate = window->screen() ? window->screen()->refreshRate() : 60;
    const int fair = std::max(30, int(2200 / std::max<qreal>(20, rate)));
    if (some.size() >= 3 && one > fair * (level ? 1.6 : 1) || behind > 120) { quick = 0; if (++slow >= 3 && level < 2) go(level + 1); return; }
    slow = 0;
    if (!level) return;
    // It may have been a game or an update of Windows: after a while more is tried again, each time after a longer while.
    if (one > fair * 0.6) { quick = 0; return; }
    if (!quick) quick = now;
    else if (now - quick > trust) { trust = std::min<qint64>(trust * 3, 1800000); go(level - 1); }
  }
protected:
  /// Hovers, springs and lists ask for pictures too. On a slow card each of them would stop the window until the last picture is
  /// done, so they are put off until then: the presses go first.
  bool eventFilter(QObject *who, QEvent *what) override {
    if (who != window || what->type() != QEvent::UpdateRequest || !level || blind) return false;
    owing = true;
    const qint64 past = clock.elapsed() - begun;
    const bool just = waits && !draws && past < 20;        // the card is about to begin, or there was nothing to draw
    if ((draws && past < 2000) || just) { if (just) QTimer::singleShot(25, this, [this] { again(); }); return true; }
    owing = false;
    return false;
  }
private:
  void again() { if (owing.exchange(false) && window) window->requestUpdate(); }
public:
  explicit Pace(const QString &kept, int from, QObject *parent) : QObject(parent), file(kept), level(std::clamp(from, 0, 2)) { clock.start(); if (blind) level = 0; }
  int ease() const { return level; }
  void attach(QQuickWindow *to) {
    window = to; to->installEventFilter(this);
    connect(to, &QQuickWindow::beforeSynchronizing, this, [this] { begun = clock.elapsed(); waits = true; }, Qt::DirectConnection);
    connect(to, &QQuickWindow::beforeRendering, this, [this] {
      draws = true;
      if (heavy) QThread::msleep(heavy);
      if (std::lock_guard guard(lock); card.isEmpty() && window->rhi()) card = QString::fromUtf8(window->rhi()->driverInfo().deviceName);
    }, Qt::DirectConnection);
    connect(to, &QQuickWindow::frameSwapped, this, [this] {
      const qint64 now = clock.elapsed(); shown = now; waits = draws = false; all++;
      if (owing) QMetaObject::invokeMethod(this, [this] { again(); }, Qt::QueuedConnection);
      std::lock_guard guard(lock); if (took.size() < 400) took.push_back(int(now - begun));
    }, Qt::DirectConnection);
    connect(&look, &QTimer::timeout, this, [this] { judge(); });
    look.start(250);
  }
  /// Whether a new picture may be asked for: the last one is shown, and the window has had time of its own since.
  Q_INVOKABLE bool ready() {
    if (blind) return true;
    const qint64 now = clock.elapsed();
    // Whatever else keeps the card busy, the scene gets its turn.
    const bool yes = free(now) || now - given > std::max(500, usual * 3);
    if (yes) given = now;
    return yes;
  }
private:
  qint64 given = 0;
  bool free(qint64 now) const {
    // A card that keeps up is still showing the last picture while the next is asked for: that is how it should be.
    if (waits) return usual < 30 && now - begun < 30 || now - begun > 1000;      // one that was never shown must not stop everything
    return usual < 30 || now - shown >= std::min(400, usual.load());
  }
public:
  /// For checks.
  Q_INVOKABLE QString told() { return QString("ease %1, a picture %2 ms, %3 pictures, the clock late by %4 ms").arg(level).arg(usual.load()).arg(all.exchange(0)).arg(std::exchange(worst, 0)); }
signals:
  void easeChanged();
};

/// Before the first window: when the usual card was too slow last time and there is another one, that one is taken.
void chooseCard(const QString &file);
