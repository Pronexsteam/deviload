// The threads between the artists of the taste map: silk ribbons gathered into bundles, all of them one mesh of coloured
// triangles, so a hundred of them cost one draw and nothing at all while nobody moves.
#pragma once
#include <QColor>
#include <QPointF>
#include <QQuickItem>
#include <QQuickWindow>
#include <QSGGeometryNode>
#include <QSGVertexColorMaterial>
#include <QVariantAnimation>
#include <array>
#include <cmath>
#include <vector>

class Threads : public QQuickItem {
  Q_OBJECT
  Q_PROPERTY(QList<qreal> places MEMBER places NOTIFY changed)    // x, y of every artist
  Q_PROPERTY(QList<qreal> pairs MEMBER pairs NOTIFY changed)      // who, with whom, how strongly from 0 to 1
  Q_PROPERTY(QList<QColor> tints MEMBER tints NOTIFY changed)     // the colour of every artist
  Q_PROPERTY(QList<int> crews MEMBER crews NOTIFY changed)        // the neighbourhood of every artist
  Q_PROPERTY(QPointF middle MEMBER middle NOTIFY changed)
  Q_PROPERTY(QSizeF orbit MEMBER orbit NOTIFY changed)            // half the width and half the height of the line they sit on
  Q_PROPERTY(QColor line MEMBER line NOTIFY changed)
  Q_PROPERTY(qreal drawn MEMBER drawn NOTIFY changed)             // how much of every thread is spun, from its ends
  Q_PROPERTY(qreal strength MEMBER strength NOTIFY changed)       // how clearly the threads are seen at rest
  Q_PROPERTY(QSizeF hole MEMBER hole NOTIFY changed)              // half the size of the place in the middle where words may stand
  Q_PROPERTY(qreal hush MEMBER hush NOTIFY changed)               // how far the threads give way there, 0 to 1
  Q_PROPERTY(int chosen READ who WRITE choose NOTIFY chosenChanged)
  using Corner = QSGGeometry::ColoredPoint2D;
  static constexpr int Steps = 30, Round = 200;
  QList<qreal> places, pairs;
  QList<QColor> tints;
  QList<int> crews;
  QPointF middle;
  QSizeF orbit, hole;
  QColor line;
  qreal drawn = 1, strength = 1, hush = 0;
  int one = -1;
  std::vector<float> glow, from;      // 0 stepped back, 0.5 at rest, 1 lit
  float run = 2;                      // where on a lit thread the light is that runs to the other end
  QVariantAnimation turn, spark;

  float goal(int n) const { return one < 0 ? 0.5f : int(pairs[n * 3]) == one || int(pairs[n * 3 + 1]) == one ? 1.f : 0.f; }
  static void put(Corner *&to, QPointF p, const QColor &c, float alpha) {
    alpha = std::clamp(alpha, 0.f, 1.f);
    (to++)->set(float(p.x()), float(p.y()), uchar(c.red() * alpha), uchar(c.green() * alpha), uchar(c.blue() * alpha), uchar(255 * alpha));
  }
  /// One ribbon: four corners across, the outer two clear, which is its smooth edge.
  template <class Shape> static void ribbon(Corner *&to, quint32 *&index, quint32 &first, int steps, float edge, Shape shape) {
    QPointF before = shape(-0.01f).at, here = shape(0).at;
    for (int k = 0; k <= steps; k++) {
      const auto now = shape(float(k) / steps);
      const QPointF next = shape(float(k + 1) / steps).at, way = next - before;
      const double length = std::max(0.001, std::hypot(way.x(), way.y()));
      const QPointF side(-way.y() / length, way.x() / length);
      const float half = std::max(0.f, now.wide / 2 - edge / 2);
      put(to, now.at - side * (half + edge), now.tint, 0); put(to, now.at - side * half, now.tint, now.alpha);
      put(to, now.at + side * half, now.tint, now.alpha); put(to, now.at + side * (half + edge), now.tint, 0);
      if (k < steps) for (quint32 j = 0; j < 3; j++) {
        const quint32 a = first + j, b = a + 4;
        for (quint32 v : {a, a + 1, b, a + 1, b + 1, b}) *index++ = v;
      }
      first += 4; before = here; here = next;
    }
  }
  struct Bead { QPointF at; QColor tint; float wide, alpha; };

protected:
  QSGNode *updatePaintNode(QSGNode *old, UpdatePaintNodeData *) override {
    const int count = int(pairs.size() / 3), many = int(places.size() / 2);
    if (!many || tints.size() < many || crews.size() < many || !window()) { delete old; return nullptr; }
    auto *node = static_cast<QSGGeometryNode *>(old);
    if (!node) {
      node = new QSGGeometryNode;
      auto *geometry = new QSGGeometry(QSGGeometry::defaultAttributes_ColoredPoint2D(), 0, 0, QSGGeometry::UnsignedIntType);
      geometry->setDrawingMode(QSGGeometry::DrawTriangles);
      geometry->setVertexDataPattern(QSGGeometry::DynamicPattern);
      node->setGeometry(geometry);
      node->setMaterial(new QSGVertexColorMaterial);
      node->setFlags(QSGNode::OwnsGeometry | QSGNode::OwnsMaterial);
    }
    const int corners = count * (Steps + 1) * 4 + (Round + 1) * 4, sides = (count * Steps + Round) * 18;
    auto *geometry = node->geometry();
    if (geometry->vertexCount() != corners || geometry->indexCount() != sides) geometry->allocate(corners, sides);
    auto *to = geometry->vertexDataAsColoredPoint2D();
    auto *index = geometry->indexDataAsUInt();
    quint32 first = 0;
    const float edge = float(1 / window()->effectiveDevicePixelRatio());
    const auto place = [&](int n) { return QPointF(places[n * 2], places[n * 2 + 1]); };

    ribbon(to, index, first, Round, edge, [&](float t) {
      const double a = t * 2 * M_PI;
      return Bead{middle + QPointF(std::cos(a) * orbit.width(), std::sin(a) * orbit.height()), line, 1.2f, float(line.alphaF() * std::min(1.0, drawn * 1.4))};
    });
    // The knot of a neighbourhood lies on the way from its people to the middle; all its threads to others go through it.
    std::vector<QPointF> knots(many); std::vector<int> size(many);
    for (int n = 0; n < many; n++) { const int crew = std::clamp(crews[n], 0, many - 1); knots[crew] += place(n) - middle; size[crew]++; }
    for (int n = 0; n < many; n++) if (size[n]) knots[n] = middle + knots[n] / size[n] * 0.50;
    for (int n = 0; n < count; n++) {
      const int a = std::clamp(int(pairs[n * 3]), 0, many - 1), b = std::clamp(int(pairs[n * 3 + 1]), 0, many - 1);
      const float weight = float(pairs[n * 3 + 2]), light = n < int(glow.size()) ? glow[n] : 0.5f;
      const QPointF p = place(a), q = place(b);
      const bool akin = crews[a] == crews[b];
      // Those of one neighbourhood are joined by an arc: the farther apart they sit, the deeper it hangs toward the middle.
      const QPointF half = (p + q) / 2, sag = half + (middle - half) * std::min(0.8, 0.30 + 0.5 * std::hypot(p.x() - q.x(), p.y() - q.y()) / std::max(1.0, orbit.width()));
      std::array<QPointF, 5> way = akin ? std::array<QPointF, 5>{p, p + (sag - p) * 0.6, sag, q + (sag - q) * 0.6, q}
                                        : std::array<QPointF, 5>{p, knots[crews[a]], middle + (knots[crews[a]] + knots[crews[b]] - middle * 2) * 0.16, knots[crews[b]], q};
      // A little of the straight way in every one: the threads of a bundle lie beside each other and not in one line.
      if (!akin) for (int k = 1; k < 4; k++) way[k] = way[k] * 0.86 + (p + (q - p) * (k / 4.0)) * 0.14;
      const QColor from_ = tints[a], to_ = tints[b];
      const float base = (0.26f + 0.44f * weight) * float(strength), seen = light < 0.5f ? base * (0.16f + 1.68f * light) : base + (0.92f - base) * (light - 0.5f) * 2;
      const float wide = (0.9f + 1.7f * weight) * (light > 0.5f ? 1 + (light - 0.5f) * 1.1f : 1);
      const bool forward = a == one;
      ribbon(to, index, first, Steps, edge, [&](float t) {
        // Bezier of the fourth degree: calm at both ends and drawn to its knots between them.
        const double u = 1 - t, w[5] = {u * u * u * u, 4 * u * u * u * t, 6 * u * u * t * t, 4 * u * t * t * t, double(t) * t * t * t};
        QPointF at; for (int k = 0; k < 5; k++) at += way[k] * w[k];
        const float s = std::clamp(t, 0.f, 1.f), end = std::min(s, 1 - s) * 2, along = forward ? s : 1 - s;
        const float spun = std::clamp((float(drawn) * 1.15f - end) / 0.15f, 0.f, 1.f), spot = light > 0.5f ? std::exp(-std::pow((along - run) / 0.09f, 2.f)) * (light - 0.5f) * 2 : 0;
        QColor tint = QColor::fromRgbF(from_.redF() * (1 - s) + to_.redF() * s, from_.greenF() * (1 - s) + to_.greenF() * s, from_.blueF() * (1 - s) + to_.blueF() * s);
        if (spot > 0.01f) tint = QColor::fromRgbF(tint.redF() + (1 - tint.redF()) * spot * 0.8f, tint.greenF() + (1 - tint.greenF()) * spot * 0.8f, tint.blueF() + (1 - tint.blueF()) * spot * 0.8f);
        float clear = 1;
        if (hush > 0 && hole.width() > 0 && hole.height() > 0) {
          const float away = float(std::hypot((at.x() - middle.x()) / hole.width(), (at.y() - middle.y()) / hole.height())), v = std::clamp((away - 0.72f) / 0.42f, 0.f, 1.f);
          clear = 1 - float(hush) * (1 - v * v * (3 - 2 * v));
        }
        return Bead{at, tint, wide * (0.62f + 0.38f * std::pow(1 - end, 1.6f)) + spot * 1.6f, seen * spun * clear};
      });
    }
    node->markDirty(QSGNode::DirtyGeometry);
    return node;
  }

public:
  Threads(QQuickItem *parent = nullptr) : QQuickItem(parent) {
    setFlag(ItemHasContents);
    connect(this, &Threads::changed, this, [this] { const int count = int(pairs.size() / 3); if (int(glow.size()) != count) { glow.assign(count, 0.5f); from = glow; } update(); });
    turn.setStartValue(0.0); turn.setEndValue(1.0); turn.setDuration(190); turn.setEasingCurve(QEasingCurve::OutCubic);
    connect(&turn, &QVariantAnimation::valueChanged, this, [this](const QVariant &value) { const float v = value.toFloat(); for (int n = 0; n < int(glow.size()); n++) glow[n] = from[n] + (goal(n) - from[n]) * v; update(); });
    spark.setStartValue(-0.2); spark.setEndValue(1.25); spark.setDuration(900); spark.setEasingCurve(QEasingCurve::InOutSine);
    connect(&spark, &QVariantAnimation::valueChanged, this, [this](const QVariant &value) { run = value.toFloat(); update(); });
  }
  int who() const { return one; }
  void choose(int n) {
    if (n == one) return;
    one = n; from = glow; turn.stop(); spark.stop(); run = 2;
    turn.start(); if (n >= 0) spark.start();
    emit chosenChanged();
  }

signals:
  void changed();
  void chosenChanged();
};
