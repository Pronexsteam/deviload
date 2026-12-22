// System on macOS and Linux: the desktop's card, opening the file manager, and renewing the program in its place.
#include "system.h"
#include "system_unix.h"
#include <QCoreApplication>
#include <QDesktopServices>
#include <QDir>
#include <QFileInfo>
#include <QNetworkInformation>
#include <QProcess>
#include <QUrl>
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
void System::progress(double part) const { if (media->card) media->card->progress(part); }
void System::show(const QString &title, const QString &artist, const QString &image, bool playing) { if (media->card) media->card->show(title, artist, image, playing); }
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
