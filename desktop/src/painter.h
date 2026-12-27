// Saving a video of Devil Cut: the same picture that the editor shows, drawn off the screen frame after frame.
// The program is started once more for this ("--draw <plan>"), so the window stays quick: FFmpeg gives the frames of every
// film through a pipe, Qt draws the scene (CutFilm.qml), and the finished frames go to our output, where FFmpeg packs them.
#pragma once
#include <QImage>
#include <QJsonObject>
#include <QQuickItem>
#include <QSGTextureProvider>
#include <memory>

/// One film, frame by frame: decoded a little ahead in a thread of its own.
class Frames;

/// The film in the scene: a texture for a shader. Asking for a frame waits until it is there.
class FilmReel : public QQuickItem {
  Q_OBJECT
  Q_PROPERTY(QString name READ name WRITE setName NOTIFY changed)
  Q_PROPERTY(int frame READ frame WRITE setFrame NOTIFY changed)
public:
  explicit FilmReel(QQuickItem *parent = nullptr);
  ~FilmReel() override;
  QString name() const { return title; }
  void setName(const QString &name);
  int frame() const { return want; }
  void setFrame(int frame);
  /// Takes the frame that was asked for; called when everything in the scene knows the new moment.
  bool settle();
  static inline QList<FilmReel *> all;
  bool isTextureProvider() const override { return true; }
  QSGTextureProvider *textureProvider() const override;
  void releaseResources() override;
  /// What the plan says about every film, and the program that reads them.
  static inline QJsonObject films;
  static inline QString tool;
signals:
  void changed();
protected:
  QSGNode *updatePaintNode(QSGNode *, UpdatePaintNodeData *) override;
private:
  QString title;
  int at = -1, want = -1;
  QImage image;
  bool fresh = false;
  std::unique_ptr<Frames> frames;
  mutable QSGTextureProvider *provider = nullptr;
};

/// Draws the whole plan. The answer is the exit code: 0 when every frame has been given away.
int paint(int argc, char **argv, const QString &plan);
