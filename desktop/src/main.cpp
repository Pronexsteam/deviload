// DevilMusic: the player's window. Qt draws and plays; music-core.exe finds the music.
#include "pace.h"
#include "build.h"
#include "beat.h"
#include "core.h"
#include "look.h"
#include "lyrics.h"
#include "painter.h"
#include "store.h"
#include "system.h"
#include "threads.h"
#include "tongue.h"
#include <QDir>
#include <QElapsedTimer>
#include <QFontDatabase>
#include <QGuiApplication>
#include <QIcon>
#include <QJsonDocument>
#include <QLocalServer>
#include <QLocalSocket>
#include <QNetworkAccessManager>
#include <QProcess>
#include <QNetworkDiskCache>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQmlNetworkAccessManagerFactory>
#include <QQuickWindow>
#include <QScreen>
#include <QStandardPaths>
#include <QStyleHints>
#include <atomic>
#include <cmath>

// Covers are kept on disk, so a page seen before opens with its pictures at once.
class Covers : public QQmlNetworkAccessManagerFactory {
  QString path;
public:
  explicit Covers(const QString &where) : path(where) {}
  QNetworkAccessManager *create(QObject *parent) override {
    auto *network = new QNetworkAccessManager(parent);
    auto *disk = new QNetworkDiskCache(network);
    disk->setCacheDirectory(path);
    disk->setMaximumCacheSize(160 * 1024 * 1024);
    network->setCache(disk);
    return network;
  }
};

/// Everything is made for a window of 1120 by 720. A screen that is smaller, or strongly enlarged by the system, gets the whole
/// picture a little smaller. Qt takes the size once, before the first window, so the last known one is used and, if the screen
/// has changed since, the program starts once more.
struct Size {
  QString file;
  double choice = 1, fits = 1, now = 1;
  bool ours = true;
  explicit Size(const QString &path) : file(path) {
    // A size given from outside is somebody's wish; one given by us to our own next start is not.
    if (qEnvironmentVariableIsSet("DEVILOAD_SIZED")) qunsetenv("QT_SCALE_FACTOR");
    ours = !qEnvironmentVariableIsSet("QT_SCALE_FACTOR");
    QFile kept(file);
    if (kept.open(QIODevice::ReadOnly)) { const auto all = kept.readAll().split(' '); choice = qBound(0.8, all.value(0).toDouble(), 1.5); fits = qBound(0.5, all.value(1, "1").toDouble(), 2.0); }
    now = qMin(choice, fits);
    if (ours && qAbs(now - 1) > 0.005) { qputenv("QT_SCALE_FACTOR", QByteArray::number(now, 'f', 2)); qputenv("DEVILOAD_SIZED", "1"); }
  }
  bool wrong() {
    const QScreen *screen = QGuiApplication::primaryScreen();
    if (!ours || !screen || qEnvironmentVariableIsSet("DEVILOAD_FITTED")) return false;
    const QSizeF room = QSizeF(screen->availableSize()) * now;
    const double fit = qBound(0.5, std::floor(qMin(room.width() / 1136, room.height() / 752) * 100) / 100, 2.0);
    if (qAbs(fit - fits) < 0.015) return false;
    QFile kept(file);
    if (kept.open(QIODevice::WriteOnly)) kept.write(QByteArray::number(choice, 'f', 2) + ' ' + QByteArray::number(fit, 'f', 2));
    if (qAbs(qMin(choice, fit) - now) < 0.015) return false;
    qputenv("DEVILOAD_FITTED", "1");
    return true;
  }
};

/// The window hides into the tray when it is closed. When the whole program is asked to end, by the menu of a Mac or because the
/// computer shuts down, the window is told first, so it does not refuse.
// Tells the window that somebody is here: the glass follows every frame then, and rests when nobody touches anything.
struct Hand : QObject {
  QObject *window;
  QElapsedTimer since;
  explicit Hand(QObject *one) : window(one) { since.start(); }
  bool eventFilter(QObject *, QEvent *event) override {
    switch (event->type()) {
      case QEvent::MouseMove: case QEvent::MouseButtonPress: case QEvent::MouseButtonRelease: case QEvent::Wheel: case QEvent::KeyPress: case QEvent::KeyRelease: case QEvent::TouchUpdate: case QEvent::DragMove:
      case QEvent::NativeGesture:
        if (since.elapsed() > 150) { since.restart(); QMetaObject::invokeMethod(window, "stir", Qt::QueuedConnection); }
        break;
      default: break;
    }
    return false;
  }
};
struct Ending : QObject {
  QObject *window;
  explicit Ending(QObject *one) : window(one) {}
  bool eventFilter(QObject *, QEvent *event) override {
    if (event->type() == QEvent::Quit) QMetaObject::invokeMethod(window, "ending");
    return false;
  }
};

int main(int argc, char **argv) {
  QStringList early; for (int n = 1; n < argc; n++) early << QString::fromLocal8Bit(argv[n]);
  // The program once more, without a window: it draws a video of Devil Cut and ends.
  qmlRegisterType<Threads>("DevilMusic.Drawn", 1, 0, "Threads");
  qmlRegisterType<Player>("DevilMusic.Drawn", 1, 0, "Player");
  qmlRegisterType<FilmReel>("DevilMusic.Drawn", 1, 0, "FilmReel");
  if (early.size() == 2 && early[0] == "--draw") return paint(argc, argv, early[1]);
  const qsizetype place = early.indexOf("--data");
  const QString root = place >= 0 && place + 1 < early.size() ? QDir(early[place + 1]).absolutePath() : QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + "/DevilMusic";
  Size size(root + "/size");
  chooseCard(root + "/drawing.txt");
  QGuiApplication app(argc, argv);
  app.setApplicationName("DevilMusic");
  // Nothing here means something else when it is held. Without this a press that lasts 0.8 s is lost, and a slow window makes any press long.
  app.styleHints()->setMousePressAndHoldInterval(3600000);
  app.setDesktopFileName("deviload");
  app.setApplicationVersion(APP_VERSION);
  // One typeface on Windows, Mac and Linux: made with Cyrillic in mind, and its numbers can keep one width.
  for (const char *cut : {"Regular", "Medium", "SemiBold", "Bold"}) QFontDatabase::addApplicationFont(QStringLiteral(":/fonts/Onest-%1.ttf").arg(QLatin1String(cut)));
  { QFont face("Onest"); face.setPixelSize(14); face.setHintingPreference(QFont::PreferNoHinting); app.setFont(face); }
  app.styleHints()->setColorScheme(Qt::ColorScheme::Dark);
  const QStringList words = app.arguments();
  // "--data <folder>" is a separate library, for trying things out.
  const qsizetype own = words.indexOf("--data");
  const bool separate = own > 0 && own + 1 < words.size();
  const QString data = separate ? QDir(words[own + 1]).absolutePath() : QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + "/DevilMusic";
  QDir().mkpath(data);
  // The window may close into the tray, so the program ends only when it is told to.
  app.setQuitOnLastWindowClosed(false);
  if (size.wrong()) { QProcess::startDetached(QCoreApplication::applicationFilePath(), words.mid(1)); return 0; }
  qunsetenv("DEVILOAD_FITTED");

  // Two players would write one library: a second start brings the first forward.
  const QString name = "DevilMusic-" + QString::number(qHash(data), 16);
  QLocalSocket first;
  first.connectToServer(name);
  if (first.waitForConnected(300)) return 0;
  QLocalServer door;
  QLocalServer::removeServer(name);
  door.listen(name);

  // The proxy lives with the downloads, where the helper keeps it.
  QFile network(data + "/downloads/library.json");
  if (network.open(QIODevice::ReadOnly)) System::way(QJsonDocument::fromJson(network.readAll())["network"]["proxy"].toString());
  Covers covers(data + "/covers");
  QQmlApplicationEngine engine;
  Builder builder;
  engine.setIncubationController(&builder);
  engine.setNetworkAccessManagerFactory(&covers);
  // Before the engine in the order of ends: the page may still ask them something while it closes.
  auto *store = new Store(data, &app);
  auto *context = engine.rootContext();
  auto *tongue = new Tongue(store->get("language").toString(), &app);
  QCoreApplication::installTranslator(tongue);
  context->setContextProperty("uiLanguage", tongue->name);
  context->setContextProperty("Store", store);
  auto *pace = new Pace(root + "/drawing.txt", store->get("ease").toInt(), &app);
  context->setContextProperty("Pace", pace);
  context->setContextProperty("Core", new Core(&engine, data, &engine));
  auto *sound = new Sound(&app);   // outlives the players
  context->setContextProperty("Sound", sound);
  context->setContextProperty("Beat", new Beat(sound, &engine));
  engine.addImageProvider("icon", new Icons);
  context->setContextProperty("Tint", new Tint(covers.create(&engine), &engine, &engine));
  context->setContextProperty("Words", new Lyrics(&engine));
  auto *system = new System(&engine);
  if (separate) system->base = data + "/saved";
  system->sizes = root + "/size";
  context->setContextProperty("System", system);
  context->setContextProperty("appDir", QUrl::fromLocalFile(belongings()).toString());
  context->setContextProperty("startArgs", words);
  engine.loadFromModule("DevilMusic", "Main");
  if (engine.rootObjects().isEmpty()) return 1;
  auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().first());
  pace->attach(window);
  system->attach(window->winId());
  QObject::connect(&door, &QLocalServer::newConnection, window, [&] {
    delete door.nextPendingConnection();
    QMetaObject::invokeMethod(window, "appear");
  });
  Ending ending(window);
  app.installEventFilter(&ending);
  Hand hand(window);
  app.installEventFilter(&hand);
  QObject::connect(&app, &QCoreApplication::aboutToQuit, store, &Store::save);

  // Frames really shown, in the title for the measurements.
  std::atomic<int> frames{0};
  QTimer count;
  if (words.contains("--fps")) {
    QObject::connect(window, &QQuickWindow::frameSwapped, window, [&] { ++frames; }, Qt::DirectConnection);
    QObject::connect(&count, &QTimer::timeout, window, [&] { window->setTitle("DevilMusic fps " + QString::number(frames.exchange(0) / 2)); });
    count.start(2000);
  }
  const int end = app.exec();
  if (system->again) {
    // A new start with the same words, after this one has let go of the name.
    door.close();
    QStringList next = words.mid(1);
    next.removeAll("--minimized");
    QProcess::startDetached(QCoreApplication::applicationFilePath(), next);
  }
  return end;
}
