// The music helper (music-core.exe, built from Deviload's own Rust): search, streams, lyrics and clips.
// One JSON object a line each way; an answer finds its question by number.
#pragma once
#include <QCoreApplication>
#include <QDir>
#include <QHash>
#include <QJSEngine>
#include <QJSValue>
#include <QJsonDocument>
#include <QJsonObject>
#include <QObject>
#include <QProcess>
#include <QTimer>
#ifdef Q_OS_WIN
#include <qt_windows.h>
#endif

/// Where the helper, the engines, the DJ's voice and the phone's page are: beside the program on Windows, in Resources of a
/// Mac app, in ../lib/deviload of a Linux package.
inline QString belongings() {
  const QDir here(QCoreApplication::applicationDirPath());
  for (const char *place : {".", "../Resources", "../lib/deviload"}) if (here.exists(QString(place) + "/core")) return QDir::cleanPath(here.absoluteFilePath(place));
  return here.absolutePath();
}

class Core : public QObject {
  Q_OBJECT
  QJSEngine *engine;
  QProcess process;
  QHash<int, QJSValue> waiting;
  QByteArray rest;
  int serial = 0, failures = 0;

#ifdef Q_OS_WIN
  static constexpr const char *Tool = "music-core.exe";
#else
  static constexpr const char *Tool = "music-core";
#endif
  void launch() { process.start(belongings() + "/core/" + qEnvironmentVariable("DEVILMUSIC_CORE", Tool), QStringList()); }
  void answer(int id, const QJsonValue &data, const QString &error) {
    const QJSValue reply = waiting.take(id);
    if (reply.isCallable()) {
      const QJSValue result = reply.call({error.isEmpty() ? engine->toScriptValue(data) : QJSValue(QJSValue::NullValue), QJSValue(error)});
      if (result.isError()) qWarning("%s:%d: %s", qPrintable(result.property("fileName").toString()), result.property("lineNumber").toInt(), qPrintable(result.toString()));
    }
  }
  void read() {
    rest += process.readAllStandardOutput();
    for (qsizetype end; (end = rest.indexOf('\n')) >= 0;) {
      const QJsonObject line = QJsonDocument::fromJson(rest.left(end)).object();
      rest.remove(0, end + 1);
      failures = 0;
      if (line.contains("id")) answer(line["id"].toInt(), line["data"], line["error"].toString());
      else if (line.contains("event")) emit event(line["event"].toString(), line["data"].toVariant());
    }
  }

public:
  Core(QJSEngine *js, const QString &data, QObject *parent) : QObject(parent), engine(js) {
    auto environment = QProcessEnvironment::systemEnvironment();
    environment.insert("DEVILMUSIC_CACHE", data + "/music");
    environment.insert("DEVILMUSIC_PHONE", belongings() + "/phone");
    environment.insert("DEVILMUSIC_PAINTER", QCoreApplication::applicationFilePath());      // it draws the videos of Devil Cut (painter.h)
    process.setProcessEnvironment(environment);
    process.setStandardErrorFile(data + "/core.log");
#ifdef Q_OS_WIN
    process.setCreateProcessArgumentsModifier([](QProcess::CreateProcessArguments *args) { args->flags |= CREATE_NO_WINDOW; });
#endif
    connect(&process, &QProcess::readyReadStandardOutput, this, &Core::read);
    connect(&process, &QProcess::stateChanged, this, [this](QProcess::ProcessState state) {
      if (state != QProcess::NotRunning || QCoreApplication::closingDown()) return;
      rest.clear();
      for (int id : waiting.keys()) answer(id, {}, "The music engine stopped");
      // A few quick failures in a row mean it cannot run here at all.
      if (++failures <= 3) QTimer::singleShot(500 * failures, this, [this] { launch(); });
    });
    launch();
  }
  ~Core() override {
    process.disconnect();
    process.closeWriteChannel();
    if (!process.waitForFinished(1500)) process.kill();
  }
  Q_INVOKABLE void call(const QString &command, const QJsonObject &args, const QJSValue &reply = {}) {
    const int id = ++serial;
#ifdef Q_OS_WIN
    // The sign-in window belongs to another process: the click that asked for it lets it come to the front.
    if (command == "accountOpen") AllowSetForegroundWindow(ASFW_ANY);
#endif
    waiting.insert(id, reply);
    if (process.state() == QProcess::NotRunning && failures > 3) return answer(id, {}, "The music engine is unavailable");
    process.write(QJsonDocument(QJsonObject{{"id", id}, {"command", command}, {"args", args}}).toJson(QJsonDocument::Compact) + '\n');
  }
signals:
  /// Said by the helper on its own: a button pressed on the phone.
  void event(const QString &name, const QVariant &data);
};
