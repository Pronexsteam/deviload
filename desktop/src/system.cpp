// System: what is the same on every computer. The windows, media keys and renewing are in system_win.cpp and system_unix.cpp.
#include "system.h"
#include <algorithm>
#include <optional>
#include <limits>
#include <QScreen>
#include <QCursor>
#include <QCoreApplication>
#include <QDir>
#include <QFileInfo>
#include <QClipboard>
#include <QGuiApplication>
#include <QImage>
#include <QKeyEvent>
#include <QKeySequence>
#include <QNetworkInformation>
#include <QNetworkProxy>
#include <QHostAddress>
#include <QElapsedTimer>
#include <QMouseEvent>
#include <QRegularExpression>
#include <QSaveFile>
#include <QStandardPaths>
#include <QUrl>
#include <QWindow>

QString System::keepPicture(const QVariant &image, const QString &name) const {
  const QDir dir(base.isEmpty() ? QStandardPaths::writableLocation(QStandardPaths::PicturesLocation) + "/DevilMusic" : base);
  dir.mkpath(".");
  QString clean = name;
  clean.replace(QRegularExpression(R"([<>:"/\\|?*\x00-\x1f]+)"), " ");
  clean = clean.simplified().left(90);
  while (clean.endsWith('.')) clean.chop(1);
  if (clean.isEmpty()) clean = "DevilMusic";
  QString path = dir.filePath(clean + ".png");
  for (int n = 2; QFile::exists(path); n++) path = dir.filePath(clean + " " + QString::number(n) + ".png");
  return image.value<QImage>().save(path) ? path : QString();
}
bool System::copyPicture(const QVariant &image) const {
  const QImage picture = image.value<QImage>();
  if (picture.isNull()) return false;
  QGuiApplication::clipboard()->setImage(picture);
  return true;
}
QString System::copied() const { return QGuiApplication::clipboard()->text(); }
bool System::copyText(const QString &text) const { if (!text.isEmpty()) QGuiApplication::clipboard()->setText(text); return !text.isEmpty(); }
// Qt's own door for test pointers: the event goes the whole way a real one goes, the real pointer stays where it is.
extern Q_GUI_EXPORT void qt_handleMouseEvent(QWindow *window, const QPointF &local, const QPointF &global, Qt::MouseButtons state, Qt::MouseButton button, QEvent::Type type, Qt::KeyboardModifiers mods, int timestamp);
static std::optional<QPointF> pretended;
QPointF System::cursor() const { return pretended ? *pretended : QPointF(QCursor::pos()); }
QRectF System::room(qreal x, qreal y) const {
  const QPoint at(qRound(x), qRound(y));
  QScreen *best = QGuiApplication::screenAt(at);
  // A place on no screen belongs to the nearest one.
  qint64 least = (std::numeric_limits<qint64>::max)();
  if (!best) for (QScreen *one : QGuiApplication::screens()) {
    const QRect r = one->geometry(); const qint64 dx = (std::max)({r.left() - at.x(), at.x() - r.right(), 0}), dy = (std::max)({r.top() - at.y(), at.y() - r.bottom(), 0});
    if (dx * dx + dy * dy < least) { least = dx * dx + dy * dy; best = one; }
  }
  return best ? QRectF(best->availableGeometry()) : QRectF(0, 0, 1280, 720);
}
void System::place(QObject *object, int x, int y, int width, int height) const {
  if (auto *window = qobject_cast<QWindow *>(object)) window->setGeometry(x, y, width, height);
}
void System::point(QObject *object, const QString &what, qreal x, qreal y) const {
  auto *window = qobject_cast<QWindow *>(object);
  if (!window) return;
  static bool held = false;
  const auto type = what == "down" ? QEvent::MouseButtonPress : what == "up" ? QEvent::MouseButtonRelease : QEvent::MouseMove;
  held = what == "down" || (held && what != "up");
  const QPointF at(x, y);
  pretended = QPointF(window->mapToGlobal(QPoint(0, 0))) + at;
  static QElapsedTimer since;
  if (!since.isValid()) since.start();
  qt_handleMouseEvent(window, at, window->mapToGlobal(at), held ? Qt::LeftButton : Qt::NoButton, type == QEvent::MouseMove ? Qt::NoButton : Qt::LeftButton, type, Qt::NoModifier, int(since.elapsed()) + 1);
}
// A key for checks, by the way Qt itself asks its shortcuts.
extern Q_GUI_EXPORT bool qt_sendShortcutOverrideEvent(QObject *o, ulong timestamp, int k, Qt::KeyboardModifiers mods, const QString &text = QString(), bool autorep = false, ushort count = 1);
void System::press(QObject *window, const QString &key) const {
  const QKeySequence keys(key);
  if (!window || !keys.count()) return;
  const auto mods = keys[0].keyboardModifiers();
  const QString text = key.size() == 1 ? key : QString();
  if (qt_sendShortcutOverrideEvent(window, 0, keys[0].key(), mods, key.right(1))) return;
  for (const auto type : {QEvent::KeyPress, QEvent::KeyRelease}) { QKeyEvent event(type, keys[0].key(), mods, text); QCoreApplication::sendEvent(window, &event); }
}
bool System::online() const {
  if (qEnvironmentVariableIsSet("DEVILMUSIC_OFFLINE")) return false;
  const auto *net = QNetworkInformation::instance();
  return !net || net->reachability() != QNetworkInformation::Reachability::Disconnected;
}
QString System::folder() const { if (!base.isEmpty()) return QDir::toNativeSeparators(base); return QDir::toNativeSeparators(QStandardPaths::writableLocation(QStandardPaths::MusicLocation) + "/DevilMusic"); }
QString System::address(const QString &file) const { return !file.isEmpty() && QFile::exists(file) ? QUrl::fromLocalFile(file).toString(QUrl::FullyEncoded) : QString(); }
QString System::path(const QString &address) const { const QUrl url(address); return url.isLocalFile() ? QDir::toNativeSeparators(url.toLocalFile()) : QFile::exists(address) ? address : QString(); }
bool System::isFolder(const QString &file) const { return QFileInfo(path(file)).isDir(); }
bool System::write(const QString &address, const QString &text) const {
  QSaveFile file(QUrl(address).toLocalFile());
  return file.open(QIODevice::WriteOnly) && file.write(text.toUtf8()) >= 0 && file.commit();
}
QString System::read(const QString &address) const {
  QFile file(QUrl(address).toLocalFile());
  return file.size() < 64 * 1024 * 1024 && file.open(QIODevice::ReadOnly) ? QString::fromUtf8(file.readAll()) : QString();
}
// "<choice> <what fits the screen>"
double System::size() const { QFile file(sizes); return file.open(QIODevice::ReadOnly) ? qBound(0.8, file.readAll().split(' ').value(0).toDouble(), 1.5) : 1; }
void System::setSize(double size) const {
  QFile file(sizes); QByteArray fits = "1";
  if (file.open(QIODevice::ReadOnly)) { fits = file.readAll().split(' ').value(1, "1"); file.close(); }
  if (file.open(QIODevice::WriteOnly)) file.write(QByteArray::number(size, 'f', 2) + ' ' + fits);
}
void System::restart() { again = true; QCoreApplication::quit(); }

namespace {
/// Everything goes by the proxy except this computer itself: the helper gives the music at 127.0.0.1.
class Way : public QNetworkProxyFactory {
  QNetworkProxy proxy;
public:
  explicit Way(const QNetworkProxy &one) : proxy(one) {}
  QList<QNetworkProxy> queryProxy(const QNetworkProxyQuery &query) override {
    const QString host = query.peerHostName();
    return {host == "localhost" || QHostAddress(host).isLoopback() ? QNetworkProxy(QNetworkProxy::NoProxy) : proxy};
  }
};
}
void System::way(const QString &proxy) {
  const QUrl url(proxy);
  if (proxy.isEmpty() || url.host().isEmpty()) return QNetworkProxyFactory::setApplicationProxyFactory(nullptr);
  const bool socks = url.scheme().startsWith("socks");
  QNetworkProxyFactory::setApplicationProxyFactory(new Way(QNetworkProxy(socks ? QNetworkProxy::Socks5Proxy : QNetworkProxy::HttpProxy, url.host(), quint16(url.port(socks ? 1080 : 8080)), url.userName(QUrl::FullyDecoded), url.password(QUrl::FullyDecoded))));
}
