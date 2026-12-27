// What the player asks of Windows: the media keys and the card beside the volume, and the Music folder.
#pragma once
#include <QObject>
#include <QPointF>
#include <QRectF>
#include <QVariant>
#include <memory>

class System : public QObject {
  Q_OBJECT
  /// False only when Windows is sure there is no network at all.
  Q_PROPERTY(bool online READ online NOTIFY onlineChanged)
  /// Put here by the installer, so the installer can also renew it.
  Q_PROPERTY(bool installed READ installed CONSTANT)
  struct Media;
  std::unique_ptr<Media> media;
public:
  explicit System(QObject *parent);
  ~System() override;
  bool online() const;
  bool installed() const;
  /// Closes the player and starts it anew.
  Q_INVOKABLE void restart();
  bool again = false;
  /// Starting with the computer, quietly, under the name Deviload has always had there.
  Q_INVOKABLE bool early() const;
  Q_INVOKABLE void setEarly(bool on) const;
  /// Whether the bar with the clock is a light one: the sign beside it is then drawn in ink.
  Q_INVOKABLE bool pale() const;
  /// How large everything is drawn: the listener's choice, 1 for usual. It is read before the window exists.
  Q_INVOKABLE double size() const;
  Q_INVOKABLE void setSize(double size) const;
  /// The road of the pictures: the same proxy the music and the downloads take, empty for none.
  Q_INVOKABLE static void way(const QString &proxy);
  QString sizes;                   // the file it is kept in
  Q_INVOKABLE bool install(const QString &setup) const;
  void attach(quintptr window);
  Q_INVOKABLE void show(const QString &title, const QString &artist, const QString &image, bool playing);
  /// For checks: a pointer of our own (move, down, up) that never touches the real one.
  Q_INVOKABLE void point(QObject *window, const QString &what, qreal x, qreal y) const;
  /// Where the pointer is on the screens (in checks, that pointer of our own), and the free part of the screen under a place.
  Q_INVOKABLE QPointF cursor() const;
  Q_INVOKABLE QRectF room(qreal x, qreal y) const;
  /// Moves and sizes a window in one step, so nothing trembles between the two.
  Q_INVOKABLE void place(QObject *window, int x, int y, int width, int height) const;
  Q_INVOKABLE void press(QObject *window, const QString &key) const;
  Q_INVOKABLE void silent();
  /// The words of the keys under the picture in the taskbar: back, play, pause, next.
  Q_INVOKABLE int keys(const QStringList &names, bool song);      // how many windows have them
  /// How many pictures a second the display of this window shows.
  Q_INVOKABLE qreal hertz(QObject *window) const;
  /// Whether other windows lie over every bit of this one, or it is on another desktop: nobody sees what moves in it.
  Q_INVOKABLE bool covered(QObject *window) const;
  /// A layer asks for one picture more after every change of what lies in it. When it is drawn straight on the window that
  /// picture is the same as the last one: the window would show twice as many as move. Here the asking is taken from it.
  Q_INVOKABLE void calm(QObject *layer) const;
  Q_INVOKABLE QString census() const;   // how many objects live in the windows, and of which kinds, for the checks
  /// The taskbar button fills up: 0..1, or -1 for nothing.
  Q_INVOKABLE void progress(double part) const;
  QString base;                    // another place for saved songs, while trying things out
  Q_INVOKABLE QString folder() const;
  /// Files and their addresses; "" for one that is not there.
  Q_INVOKABLE QString address(const QString &file) const;
  Q_INVOKABLE QString path(const QString &address) const;
  Q_INVOKABLE bool isFolder(const QString &file) const;
  Q_INVOKABLE bool write(const QString &address, const QString &text) const;
  Q_INVOKABLE QString read(const QString &address) const;
  Q_INVOKABLE void reveal(const QString &file) const;
  /// Into the bin of the system, from where it can be taken back.
  Q_INVOKABLE bool trash(const QString &file) const;
  /// Keeps a drawn picture in the Pictures folder and says where.
  Q_INVOKABLE QString keepPicture(const QVariant &image, const QString &name) const;
  Q_INVOKABLE bool copyPicture(const QVariant &image) const;
  Q_INVOKABLE QString copied() const;
  Q_INVOKABLE bool copyText(const QString &text) const;
signals:
  void pressed(const QString &what);
  void onlineChanged();
};
