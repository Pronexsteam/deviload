// What the listener keeps: favourites, history, playlists, volume, the last queue. One JSON file, written whole
// and swapped in, so a crash never leaves half of it. An unreadable file is set aside, not overwritten.
#pragma once
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QUrl>
#include <QJSValue>
#include <QJsonDocument>
#include <QJsonObject>
#include <QObject>
#include <QSaveFile>
#include <QThreadPool>
#include <QTimer>

class Store : public QObject {
  Q_OBJECT
  QString path;
  QJsonObject all;
  QTimer soon;
  QThreadPool pen;      // one thread, so that an older state never lands on a newer one

  static void write(const QString &path, const QJsonObject &all) {
    QSaveFile file(path);
    if (!file.open(QIODevice::WriteOnly)) return qWarning("Could not save the library: %s", qPrintable(file.errorString()));
    file.write(QJsonDocument(all).toJson(QJsonDocument::Compact));
    if (!file.commit()) qWarning("Could not save the library: %s", qPrintable(file.errorString()));
  }
  // The disk may take its time, once two and a half seconds were seen, and the window does not wait for it.
  void later() {
    if (pen.activeThreadCount()) return soon.start();
    pen.start([path = path, all = all] { write(path, all); });
  }

public:
  Store(const QString &data, QObject *parent) : QObject(parent), path(data + "/library.json") {
    QFile file(path);
    if (file.open(QIODevice::ReadOnly)) {
      QJsonParseError error;
      const auto document = QJsonDocument::fromJson(file.readAll(), &error);
      file.close();
      if (document.isObject()) all = document.object();
      else QFile::copy(path, path + ".damaged");
    }
    soon.setSingleShot(true);
    soon.setInterval(600);
    connect(&soon, &QTimer::timeout, this, &Store::later);
    pen.setMaxThreadCount(1);
  }
  ~Store() override { pen.waitForDone(); if (soon.isActive()) write(path, all); }
  Q_INVOKABLE QJsonValue get(const QString &key) const { const auto value = all.value(key); return value.isUndefined() ? QJsonValue() : value; }
  Q_INVOKABLE void set(const QString &key, const QJSValue &value) {
    all[key] = QJsonValue::fromVariant(value.toVariant());
    soon.start();
  }
  /// The address of a file that lies beside the library.
  Q_INVOKABLE QUrl beside(const QString &name) const { return QUrl::fromLocalFile(QFileInfo(path).absolutePath() + "/" + name); }
  /// At once, and done when this returns.
  Q_INVOKABLE void save() {
    soon.stop();
    pen.waitForDone();
    write(path, all);
  }
};
