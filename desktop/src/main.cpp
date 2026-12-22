// DevilMusic: the player's window. Qt draws and plays; music-core.exe finds the music.
#include "beat.h"
#include "core.h"
#include "look.h"
#include "lyrics.h"
#include "store.h"
#include "system.h"
#include "tongue.h"
#include <QDir>
#include <QElapsedTimer>
#include <QGuiApplication>
#include <QIcon>
#include <QLocalServer>
#include <QLocalSocket>
#include <QNetworkAccessManager>
#include <QProcess>
#include <QNetworkDiskCache>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQmlNetworkAccessManagerFactory>
#include <QQuickWindow>
#include <QStandardPaths>
#include <QStyleHints>
#include <atomic>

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

int main(int argc, char **argv) {
  QGuiApplication app(argc, argv);
  app.setApplicationName("DevilMusic");
  app.setApplicationVersion(APP_VERSION);
  app.styleHints()->setColorScheme(Qt::ColorScheme::Dark);
  const QStringList words = app.arguments();
  // "--data <folder>" is a separate library, for trying things out.
  const qsizetype own = words.indexOf("--data");
  const bool separate = own > 0 && own + 1 < words.size();
  const QString data = separate ? QDir(words[own + 1]).absolutePath() : QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + "/DevilMusic";
  QDir().mkpath(data);

  // Two players would write one library: a second start brings the first forward.
  const QString name = "DevilMusic-" + QString::number(qHash(data), 16);
  QLocalSocket first;
  first.connectToServer(name);
  if (first.waitForConnected(300)) return 0;
  QLocalServer door;
  QLocalServer::removeServer(name);
  door.listen(name);

  Covers covers(data + "/covers");
  QQmlApplicationEngine engine;
  engine.setNetworkAccessManagerFactory(&covers);
  // Before the engine in the order of ends: the page may still ask them something while it closes.
  auto *store = new Store(data, &app);
  auto *context = engine.rootContext();
  auto *tongue = new Tongue(store->get("language").toString(), &app);
  QCoreApplication::installTranslator(tongue);
  context->setContextProperty("uiLanguage", tongue->name);
  context->setContextProperty("Store", store);
  context->setContextProperty("Core", new Core(&engine, data, &engine));
  auto *sound = new Sound(&app);   // outlives the players
  context->setContextProperty("Sound", sound);
  context->setContextProperty("Beat", new Beat(sound, &engine));
  engine.addImageProvider("icon", new Icons);
  context->setContextProperty("Tint", new Tint(covers.create(&engine), &engine, &engine));
  context->setContextProperty("Words", new Lyrics(&engine));
  auto *system = new System(&engine);
  if (separate) system->base = data + "/saved";
  context->setContextProperty("System", system);
  context->setContextProperty("appDir", QUrl::fromLocalFile(belongings()).toString());
  context->setContextProperty("startArgs", words);
  engine.loadFromModule("DevilMusic", "Main");
  if (engine.rootObjects().isEmpty()) return 1;
  auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().first());
  system->attach(window->winId());
  QObject::connect(&door, &QLocalServer::newConnection, window, [&] {
    delete door.nextPendingConnection();
    if (window->windowStates() & Qt::WindowMinimized) window->showNormal();
    window->raise();
    window->requestActivate();
  });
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
    QProcess::startDetached(QCoreApplication::applicationFilePath(), words.mid(1));
  }
  return end;
}
