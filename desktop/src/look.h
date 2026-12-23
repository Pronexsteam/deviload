// Icons in the theme's colour, and the colours of a cover.
#pragma once
#include <QThreadPool>
#include <QSaveFile>
#include <QFile>
#include <QGuiApplication>
#include <QImageReader>
#include <QJSEngine>
#include <QJSValue>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QPainter>
#include <QQuickImageProvider>
#include <QSvgRenderer>
#include <QVideoFrame>
#include <QVideoSink>
#include <cmath>

/// image://icon/<name>/<rrggbb>: the drawing with "currentColor" replaced.
class Icons : public QQuickImageProvider {
public:
  Icons() : QQuickImageProvider(QQuickImageProvider::Image) {}
  QImage requestImage(const QString &id, QSize *size, const QSize &wanted) override {
    QFile file(":/qt/qml/DevilMusic/icons/" + id.section('/', 0, 0) + ".svg");
    if (!file.open(QIODevice::ReadOnly)) return {};
    QSvgRenderer drawing(file.readAll().replace("currentColor", '#' + id.section('/', 1).toLatin1()));
    if (!drawing.isValid()) return {};
    QImage image(!wanted.isEmpty() ? wanted : drawing.defaultSize() * 2, QImage::Format_ARGB32_Premultiplied);
    image.fill(Qt::transparent);
    QPainter painter(&image);
    drawing.render(&painter);
    if (size) *size = image.size();
    return image;
  }
};

class Tint : public QObject {
  Q_OBJECT
  QNetworkAccessManager *network;
  QJSEngine *engine;

  // The strongest colours that are far enough apart, brightest use first; the fourth is a grey: how light the lighter parts are.
  static QVariantList colours(QImage image) {
    image = image.scaled(48, 48, Qt::KeepAspectRatioByExpanding, Qt::SmoothTransformation).convertToFormat(QImage::Format_RGB32);
    struct Bin { double weight = 0, r = 0, g = 0, b = 0; };
    std::vector<Bin> bins(24 * 3);
    std::vector<int> greys;
    for (int y = 0; y < image.height(); y++)
      for (int x = 0; x < image.width(); x++) {
        const QColor c(image.pixel(x, y));
        greys.push_back(qGray(c.rgb()));
        const double s = c.hsvSaturationF(), v = c.valueF();
        Bin &bin = bins[int(std::max(0.f, c.hsvHueF()) * 23.99) * 3 + (v < 0.35 ? 0 : v < 0.7 ? 1 : 2)];
        const double weight = 0.02 + s * s * v;
        bin.weight += weight; bin.r += c.redF() * weight; bin.g += c.greenF() * weight; bin.b += c.blueF() * weight;
      }
    std::sort(bins.begin(), bins.end(), [](const Bin &a, const Bin &b) { return a.weight > b.weight; });
    QVariantList out;
    QList<QColor> taken;
    for (const Bin &bin : bins) {
      if (bin.weight <= 0 || taken.size() == 3) break;
      const QColor c = QColor::fromRgbF(bin.r / bin.weight, bin.g / bin.weight, bin.b / bin.weight);
      const bool close = std::any_of(taken.begin(), taken.end(), [&](const QColor &t) { return std::abs(t.redF() - c.redF()) + std::abs(t.greenF() - c.greenF()) + std::abs(t.blueF() - c.blueF()) < 0.32; });
      if (!close) taken << c;
    }
    while (taken.size() < 3) taken << (taken.isEmpty() ? QColor("#ff4262") : taken.first().darker(160));
    for (const QColor &c : taken) out << c;
    std::nth_element(greys.begin(), greys.begin() + greys.size() * 85 / 100, greys.end());
    const int light = greys[greys.size() * 85 / 100];
    out << QColor(light, light, light);
    return out;
  }

signals:
  void kept();

public:
  Tint(QNetworkAccessManager *net, QJSEngine *js, QObject *parent) : QObject(parent), network(net), engine(js) {}
  /// The colours of a small picture that was taken of a film; empty while there is no picture.
  Q_INVOKABLE QVariantList seen(const QVariant &picture) const {
    const QImage image = picture.value<QImage>();
    return image.isNull() ? QVariantList() : colours(image);
  }
  /// Lays what a film shows right now on the disk, to stand where the film itself is not played; "kept" says when it is there.
  /// To make a picture of a whole frame takes 20 ms and a graphics device of its own, so the window's thread has no part in it.
  Q_INVOKABLE void keep(QObject *output, const QUrl &place) {
    auto *sink = qobject_cast<QVideoSink *>(output);
    if (!sink || !sink->videoFrame().isValid()) return;
    QThreadPool::globalInstance()->start([this, frame = sink->videoFrame(), path = place.toLocalFile()] {
      const QImage image = frame.toImage();
      QSaveFile file(path);
      if (!image.isNull() && file.open(QIODevice::WriteOnly) && image.scaledToWidth(qMin(1280, image.width()), Qt::SmoothTransformation).save(&file, "JPG", 90) && file.commit())
        QMetaObject::invokeMethod(this, &Tint::kept);
    });
  }
  Q_INVOKABLE void of(const QUrl &url, const QJSValue &reply) {
    if (url.isLocalFile()) {
      // A photo from a camera is read small from the start.
      QImageReader reader(url.toLocalFile());
      if (reader.size().isValid()) reader.setScaledSize(reader.size().scaled(160, 160, Qt::KeepAspectRatio));
      const QImage image = reader.read();
      if (!image.isNull()) reply.call({engine->toScriptValue(colours(image))});
      return;
    }
    QNetworkReply *answer = network->get(QNetworkRequest(url));
    connect(answer, &QNetworkReply::finished, this, [this, answer, reply] {
      answer->deleteLater();
      const QImage image = QImage::fromData(answer->readAll());
      if (!image.isNull()) reply.call({engine->toScriptValue(colours(image))});
    });
  }
};
