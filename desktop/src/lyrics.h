// Timed lyrics as the services send them (LRC with or without word stamps, TTML) turned into lines and words.
// The rules are those of Deviload's music-lyrics-timing.js and music-ttml.js: a stamp is never made up.
#pragma once
#include <QHash>
#include <QObject>
#include <QRegularExpression>
#include <QVariant>
#include <QXmlStreamReader>
#include <algorithm>
#include <cmath>

class Lyrics : public QObject {
  Q_OBJECT
  static QVariantMap word(const QString &text, double at, double end) { return {{"text", text}, {"at", at}, {"end", end}}; }
  static double time(const QString &raw) {
    const QString text = raw.trimmed();
    if (text.isEmpty()) return NAN;
    bool ok = false;
    if (text.endsWith("ms")) { const double v = text.chopped(2).toDouble(&ok); return ok ? v / 1000 : NAN; }
    double sum = 0;
    for (const QString &part : QString(text).remove(QRegularExpression("s$")).split(':')) {
      const double v = part.toDouble(&ok);
      if (!ok || v < 0) return NAN;
      sum = sum * 60 + v;
    }
    return sum;
  }
  static QVariantList sorted(QVariantList lines) {
    std::stable_sort(lines.begin(), lines.end(), [](const QVariant &a, const QVariant &b) { return a.toMap()["at"].toDouble() < b.toMap()["at"].toDouble(); });
    // A line without its own end lasts until the next one; a word until the next word.
    for (qsizetype n = 0; n < lines.size(); n++) {
      QVariantMap line = lines[n].toMap();
      const double next = n + 1 < lines.size() ? lines[n + 1].toMap()["at"].toDouble() : line["at"].toDouble() + 8;
      if (!line.contains("end") || line["end"].toDouble() < line["at"].toDouble()) line["end"] = std::max(next, line["at"].toDouble() + 0.1);
      QVariantList words = line["words"].toList();
      for (qsizetype i = 0; i < words.size(); i++) {
        QVariantMap one = words[i].toMap();
        if (!(one["end"].toDouble() > one["at"].toDouble())) one["end"] = i + 1 < words.size() ? words[i + 1].toMap()["at"] : line["end"];
        words[i] = one;
      }
      line["words"] = words;
      lines[n] = line;
    }
    return lines;
  }

public:
  using QObject::QObject;
  Q_INVOKABLE QVariantList lrc(const QString &raw) const {
    static const QRegularExpression stamp("\\[(\\d+):(\\d+(?:\\.\\d+)?)\\]"), tag("<(\\d+):(\\d+(?:\\.\\d+)?)>");
    const auto seconds = [](const QRegularExpressionMatch &m) { return m.captured(1).toDouble() * 60 + m.captured(2).toDouble(); };
    QVariantList lines;
    for (const QString &row : raw.left(250000).split('\n')) {
      QList<double> at;
      for (auto i = stamp.globalMatch(row); i.hasNext();) at << seconds(i.next());
      if (at.isEmpty() || lines.size() >= 3000) continue;
      const QString content = QString(row).remove(stamp).trimmed();
      QList<QRegularExpressionMatch> tags;
      for (auto i = tag.globalMatch(content); i.hasNext();) tags << i.next();
      QVariantList words;
      if (at.size() == 1 && !tags.isEmpty() && tags[0].capturedStart() == 0)
        for (qsizetype n = 0; n < tags.size(); n++) {
          const qsizetype from = tags[n].capturedEnd(), to = n + 1 < tags.size() ? tags[n + 1].capturedStart() : content.size();
          if (to > from) words << word(content.mid(from, to - from), seconds(tags[n]), n + 1 < tags.size() ? seconds(tags[n + 1]) : 0);
        }
      for (double when : at) if (when <= 86400) lines << QVariantMap{{"text", QString(content).remove(tag).trimmed()}, {"at", when}, {"words", words}};
    }
    return sorted(lines);
  }
  /// Lines that already came as data (LRCLIB's own word file).
  Q_INVOKABLE QVariantList ready(const QVariantList &lines) const { return sorted(lines); }
  Q_INVOKABLE QVariantList ttml(const QString &raw, double duration, double verified = 0) const {
    if (raw.size() > 500000 || raw.contains("<!DOCTYPE", Qt::CaseInsensitive) || raw.contains("<!ENTITY", Qt::CaseInsensitive)) return {};
    QXmlStreamReader xml(raw);
    QVariantList lines;
    double declared = verified > 0 ? verified : NAN;
    while (!xml.atEnd()) {
      if (xml.readNext() != QXmlStreamReader::StartElement) continue;
      if (xml.name() == u"body" && xml.attributes().hasAttribute("dur")) declared = time(xml.attributes().value("dur").toString());
      if (xml.name() != u"p") continue;
      const double at = time(xml.attributes().value("begin").toString()), end = time(xml.attributes().value("end").toString());
      QString text;
      QVariantList words;
      bool timed = true;
      int behind = 0; // inside a backing vocal, which has its own words
      for (int depth = 1; depth > 0 && !xml.atEnd();) {
        const auto token = xml.readNext();
        if (token == QXmlStreamReader::EndElement) { depth--; if (behind > depth) behind = 0; }
        else if (token == QXmlStreamReader::StartElement) {
          depth++;
          bool backing = false;
          for (const auto &a : xml.attributes()) backing |= a.name() == u"role" && a.value() == u"x-bg";
          if (backing && !behind) behind = depth;
          if (behind || !xml.attributes().hasAttribute("begin")) { if (!behind) timed = false; continue; }
          const double from = time(xml.attributes().value("begin").toString()), to = time(xml.attributes().value("end").toString());
          const QString part = xml.readElementText(QXmlStreamReader::IncludeChildElements);
          depth--;
          if (part.isEmpty() || !(to > from) || from < at || to > end) timed = false;
          text += part;
          words << word(part, from, to);
        } else if (token == QXmlStreamReader::Characters && !behind) {
          text += xml.text();
          if (!words.isEmpty()) { auto last = words.last().toMap(); last["text"] = last["text"].toString() + xml.text(); words.last() = last; }
          else if (!xml.text().trimmed().isEmpty()) timed = false;
        }
      }
      if (std::isfinite(at) && std::isfinite(end) && end > at && end <= duration + 1 && !text.trimmed().isEmpty() && lines.size() < 3000)
        lines << QVariantMap{{"text", text.simplified()}, {"at", at}, {"end", end}, {"words", timed ? words : QVariantList()}};
    }
    if (xml.hasError() || !std::isfinite(declared) || std::abs(declared - duration) > 3) return {};
    // A service that gives every word of a line the same moment has no word timing.
    const bool real = std::any_of(lines.begin(), lines.end(), [](const QVariant &line) {
      const auto words = line.toMap()["words"].toList();
      return words.size() > 1 && words.first().toMap()["at"] != words.last().toMap()["at"];
    });
    return real ? sorted(lines) : QVariantList();
  }
  /// Whether richer lyrics are the same words as the plain ones, and not another song's.
  Q_INVOKABLE bool fits(const QVariantList &lines, const QString &plain) const {
    static const QRegularExpression letters("[\\p{L}\\p{N}]+", QRegularExpression::UseUnicodePropertiesOption);
    const auto split = [](const QString &text) { QStringList out; for (auto i = letters.globalMatch(text.toLower()); i.hasNext();) out << i.next().captured(); return out; };
    if (lines.isEmpty()) return false;
    const QStringList wanted = split(plain);
    if (wanted.isEmpty()) return true;
    QString all;
    for (const auto &line : lines) all += line.toMap()["text"].toString() + ' ';
    const QStringList have = split(all);
    QHash<QString, int> count;
    for (const auto &one : have) count[one]++;
    int shared = 0;
    for (const auto &one : wanted) if (count[one]-- > 0) shared++;
    return shared >= wanted.size() * 0.8 && have.size() >= wanted.size() * 0.8;
  }
};
