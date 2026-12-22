// The playing song for the Linux desktop and its media keys: MPRIS over D-Bus.
#include "system_unix.h"
#include <QCoreApplication>
#include <QDBusAbstractAdaptor>
#include <QDBusConnection>
#include <QDBusError>
#include <QDBusMessage>
#include <QDBusObjectPath>
#include <QVariantMap>
#include <QWindow>
#include <QGuiApplication>

class MprisRoot : public QDBusAbstractAdaptor {
  Q_OBJECT
  Q_CLASSINFO("D-Bus Interface", "org.mpris.MediaPlayer2")
  Q_PROPERTY(bool CanQuit READ yes CONSTANT)
  Q_PROPERTY(bool CanRaise READ yes CONSTANT)
  Q_PROPERTY(bool HasTrackList READ no CONSTANT)
  Q_PROPERTY(QString Identity READ identity CONSTANT)
  Q_PROPERTY(QString DesktopEntry READ entry CONSTANT)
  Q_PROPERTY(QStringList SupportedUriSchemes READ none CONSTANT)
  Q_PROPERTY(QStringList SupportedMimeTypes READ none CONSTANT)
public:
  explicit MprisRoot(QObject *of) : QDBusAbstractAdaptor(of) {}
  bool yes() const { return true; }
  bool no() const { return false; }
  QString identity() const { return "Deviload"; }
  QString entry() const { return "Deviload"; }
  QStringList none() const { return {}; }
public slots:
  void Quit() { QCoreApplication::quit(); }
  void Raise() { for (auto *window : QGuiApplication::topLevelWindows()) if (window->isVisible()) { window->raise(); window->requestActivate(); break; } }
};

class MprisPlayer : public QDBusAbstractAdaptor {
  Q_OBJECT
  Q_CLASSINFO("D-Bus Interface", "org.mpris.MediaPlayer2.Player")
  Q_PROPERTY(QString PlaybackStatus READ status)
  Q_PROPERTY(QVariantMap Metadata READ song)
  Q_PROPERTY(double Rate READ one)
  Q_PROPERTY(double MinimumRate READ one)
  Q_PROPERTY(double MaximumRate READ one)
  Q_PROPERTY(double Volume READ one)
  Q_PROPERTY(qlonglong Position READ zero)
  Q_PROPERTY(bool CanGoNext READ able)
  Q_PROPERTY(bool CanGoPrevious READ able)
  Q_PROPERTY(bool CanPlay READ able)
  Q_PROPERTY(bool CanPause READ able)
  Q_PROPERTY(bool CanSeek READ no)
  Q_PROPERTY(bool CanControl READ able)
public:
  std::function<void(const char *)> pressed;
  QString state = "Stopped";
  QVariantMap about;
  explicit MprisPlayer(QObject *of) : QDBusAbstractAdaptor(of) {}
  QString status() const { return state; }
  QVariantMap song() const { return about; }
  double one() const { return 1; }
  qlonglong zero() const { return 0; }
  bool able() const { return true; }
  bool no() const { return false; }
  void tell() const {
    auto word = QDBusMessage::createSignal("/org/mpris/MediaPlayer2", "org.freedesktop.DBus.Properties", "PropertiesChanged");
    word << QString("org.mpris.MediaPlayer2.Player") << QVariantMap{{"PlaybackStatus", state}, {"Metadata", about}} << QStringList();
    QDBusConnection::sessionBus().send(word);
  }
public slots:
  void Next() { pressed("next"); }
  void Previous() { pressed("back"); }
  void Play() { pressed("play"); }
  void Pause() { pressed("pause"); }
  void Stop() { pressed("pause"); }
  void PlayPause() { pressed(state == "Playing" ? "pause" : "play"); }
  void Seek(qlonglong) {}
  void SetPosition(const QDBusObjectPath &, qlonglong) {}
  void OpenUri(const QString &) {}
};

struct LinuxCard : DeskCard {
  QObject seat;
  MprisPlayer *player = new MprisPlayer(&seat);
  explicit LinuxCard(std::function<void(const char *)> pressed) {
    new MprisRoot(&seat);
    player->pressed = std::move(pressed);
    auto bus = QDBusConnection::sessionBus();
    if (!bus.registerObject("/org/mpris/MediaPlayer2", &seat) || !bus.registerService("org.mpris.MediaPlayer2.deviload")) qWarning("No media keys: %s", qPrintable(bus.lastError().message()));
  }
  void show(const QString &title, const QString &artist, const QString &image, bool playing) override {
    player->about = {{"mpris:trackid", QVariant::fromValue(QDBusObjectPath("/com/deviload/song"))}, {"xesam:title", title}, {"xesam:artist", QStringList{artist}}};
    if (image.startsWith("https://")) player->about["mpris:artUrl"] = image;
    player->state = playing ? "Playing" : "Paused";
    player->tell();
  }
  void silent() override { player->about.clear(); player->state = "Stopped"; player->tell(); }
};
std::unique_ptr<DeskCard> DeskCard::make(std::function<void(const char *)> pressed) { return std::make_unique<LinuxCard>(std::move(pressed)); }
#include "system_linux.moc"
