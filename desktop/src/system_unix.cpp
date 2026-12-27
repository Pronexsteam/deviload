// System on macOS and Linux: the desktop's card, opening the file manager, and renewing the program in its place.
#include "system.h"
#include "system_unix.h"
#include <QCoreApplication>
#include <QDesktopServices>
#include <QDir>
#include <QFileInfo>
#include <QNetworkInformation>
#include <QProcess>
#include <QStandardPaths>
#include <QUrl>
#include <QWindow>
#ifdef Q_OS_LINUX
#include <QDBusConnection>
#include <QDBusMessage>
#endif

struct System::Media { std::unique_ptr<DeskCard> card; };

System::System(QObject *parent) : QObject(parent), media(std::make_unique<Media>()) {
  if (QNetworkInformation::loadDefaultBackend()) connect(QNetworkInformation::instance(), &QNetworkInformation::reachabilityChanged, this, &System::onlineChanged);
}
System::~System() = default;
void System::attach(quintptr) { media->card = DeskCard::make([this](const char *what) { emit pressed(QString::fromLatin1(what)); }); }
int System::keys(const QStringList &, bool) { return 0; }
void System::progress(double part) const { if (media->card) media->card->progress(part); }
void System::show(const QString &title, const QString &artist, const QString &image, bool playing) { if (media->card) media->card->show(title, artist, image, playing); }
#ifdef Q_OS_MACOS
bool macCovered(quintptr view);
bool System::covered(QObject *object) const { auto *own = qobject_cast<QWindow *>(object); return own && own->handle() && macCovered(own->winId()); }
#else
// Neither X11 nor Wayland tells it for certain; Wayland itself stops asking a hidden window for pictures.
bool System::covered(QObject *) const { return false; }
#endif
void System::silent() { if (media->card) media->card->silent(); }

void System::reveal(const QString &file) const {
#ifdef Q_OS_MACOS
  QProcess::startDetached("/usr/bin/open", {"-R", file});
#else
  auto ask = QDBusMessage::createMethodCall("org.freedesktop.FileManager1", "/org/freedesktop/FileManager1", "org.freedesktop.FileManager1", "ShowItems");
  ask << QStringList{QUrl::fromLocalFile(file).toString(QUrl::FullyEncoded)} << QString();
  if (QDBusConnection::sessionBus().call(ask, QDBus::Block, 1500).type() == QDBusMessage::ErrorMessage) QDesktopServices::openUrl(QUrl::fromLocalFile(QFileInfo(file).absolutePath()));
#endif
}

// The whole program is one thing on both systems: Deviload.app, or the AppImage file.
static QString whole() {
#ifdef Q_OS_MACOS
  QDir dir(QCoreApplication::applicationDirPath());        // Deviload.app/Contents/MacOS
  return dir.cdUp() && dir.cdUp() && dir.dirName().endsWith(".app") ? dir.absolutePath() : QString();
#else
  return qEnvironmentVariable("APPIMAGE");
#endif
}
// A small file the desktop reads at the sign-in; the names are the ones the earlier Deviload used.
static QString starter(bool trial) {
  const QString name = trial ? "Deviload Trial" : "Deviload";
#ifdef Q_OS_MACOS
  return QDir::homePath() + "/Library/LaunchAgents/" + name + ".plist";
#else
  return QStandardPaths::writableLocation(QStandardPaths::ConfigLocation) + "/autostart/" + name + ".desktop";
#endif
}
bool System::pale() const { return false; }
bool System::early() const { return QFile::exists(starter(!base.isEmpty())); }
void System::setEarly(bool on) const {
  const QString path = starter(!base.isEmpty());
  if (!on) { QFile::remove(path); return; }
  QDir().mkpath(QFileInfo(path).absolutePath());
  QFile file(path);
  if (!file.open(QIODevice::WriteOnly)) return qWarning("Could not write %s", qPrintable(path));
#ifdef Q_OS_MACOS
  file.write(QString("<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" \"http://www.apple.com/DTDs/PropertyList-1.0.dtd\">\n"
    "<plist version=\"1.0\"><dict><key>Label</key><string>Deviload</string><key>ProgramArguments</key><array><string>%1</string><string>--minimized</string></array><key>RunAtLoad</key><true/></dict></plist>\n")
    .arg(QCoreApplication::applicationFilePath().toHtmlEscaped()).toUtf8());
#else
  const QString program = whole().isEmpty() ? QCoreApplication::applicationFilePath() : whole();
  file.write(QString("[Desktop Entry]\nType=Application\nName=Deviload\nExec=\"%1\" --minimized\nX-GNOME-Autostart-enabled=true\n").arg(program).toUtf8());
#endif
}
bool System::installed() const {
  const QFileInfo program(whole());
  return !program.filePath().isEmpty() && program.exists() && QFileInfo(program.absolutePath()).isWritable();
}
/// The new one is made ready beside the old one, takes its name, and only then the old one goes.
bool System::install(const QString &setup) const {
  if (!installed() || !QFile::exists(setup)) return false;
  const QString now = whole(), fresh = now + ".new", old = now + ".old";
  const auto clear = [](const QString &path) { QFileInfo(path).isDir() ? QDir(path).removeRecursively() : QFile::remove(path); };
  clear(fresh); clear(old);
#ifdef Q_OS_MACOS
  if (!setup.endsWith(".tar.gz")) return false;
  QDir().mkpath(fresh);
  if (QProcess::execute("/usr/bin/tar", {"-xzf", setup, "-C", fresh, "--strip-components", "1"}) != 0 || !QFileInfo::exists(fresh + "/Contents/MacOS")) { clear(fresh); return false; }
#else
  if (!setup.endsWith(".AppImage") || !QFile::copy(setup, fresh)) return false;
  QFile::setPermissions(fresh, QFile::permissions(now) | QFile::ExeOwner | QFile::ExeUser);
#endif
  if (!QFile::rename(now, old)) { clear(fresh); return false; }
  if (!QFile::rename(fresh, now)) { QFile::rename(old, now); return false; }
  clear(old);
  return true;
}

void chooseCard(const QString &) {}
