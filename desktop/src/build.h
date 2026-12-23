// Pages, panels and rows are built bit by bit between two pictures, so nothing on the window stops while the next thing is made.
// Qt itself gives this two thousandths of a second for a picture on a fast display: a page then takes ten or twenty of them.
#pragma once
#include <QBasicTimer>
#include <QObject>
#include <QQmlIncubationController>
#include <QTimerEvent>

class Builder : public QObject, public QQmlIncubationController {
  QBasicTimer timer;
  void incubatingObjectCountChanged(int count) override { if (count && !timer.isActive()) timer.start(0, this); }
  void timerEvent(QTimerEvent *) override {
    incubateFor(3);
    if (!incubatingObjectCount()) timer.stop();
  }
};
