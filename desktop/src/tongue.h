// The language of the player. The texts are written in Russian where they stand; the others are two dictionaries,
// lang/en.json and lang/es.json, looked up by the whole text wherever it is used.
#pragma once
#include <QFile>
#include <QHash>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLocale>
#include <QTranslator>

class Tongue : public QTranslator {
  QHash<QByteArray, QString> words;
public:
  QString name;
  /// `chosen` is the listener's choice, or empty: then the computer's own language decides.
  explicit Tongue(const QString &chosen, QObject *parent) : QTranslator(parent) {
    const QString system = QLocale::system().name().left(2);
    name = QStringList{"en", "ru", "es"}.contains(chosen) ? chosen : system == "ru" || system == "es" ? system : QString("en");
    QLocale::setDefault(QLocale(name == "ru" ? "ru_RU" : name == "es" ? "es_ES" : "en_US"));
    if (name == "ru") return;
    QFile file(":/lang/" + name + ".json");
    if (!file.open(QIODevice::ReadOnly)) return;
    const QJsonObject all = QJsonDocument::fromJson(file.readAll()).object();
    for (auto one = all.begin(); one != all.end(); ++one) words.insert(one.key().toUtf8(), one.value().toString(""));
  }
  bool isEmpty() const override { return words.isEmpty(); }
  QString translate(const char *, const char *text, const char *, int) const override { return words.value(QByteArray(text)); }
};
