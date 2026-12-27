#include "painter.h"
#include <QByteArrayList>
#include <QCoreApplication>
#include <QDir>
#include <QFile>
#include <QFontDatabase>
#include <QGuiApplication>
#include <QJsonArray>
#include <QJsonDocument>
#include <QQmlComponent>
#include <QQmlEngine>
#include <QQuickRenderControl>
#include <QQuickRenderTarget>
#include <QQuickWindow>
#include <QRegularExpression>
#include <QSGTexture>
#include <algorithm>
#include <condition_variable>
#include <deque>
#include <mutex>
#include <rhi/qrhi.h>
#include <thread>
#ifdef Q_OS_WIN
#include <qt_windows.h>
#else
#include <cerrno>
#include <csignal>
#include <fcntl.h>
#include <spawn.h>
#include <sys/wait.h>
#include <unistd.h>
#include <vector>
extern char **environ;
#endif

/// A program whose output is read by hand: while nobody reads it waits, so a long film never fills the memory.
/// (QProcess would take everything it can get.) It ends by itself as soon as our end of the pipe is closed.
class Spout {
#ifdef Q_OS_WIN
  HANDLE from = nullptr, child = nullptr;
  static QString quoted(const QString &word) {
    if (!word.isEmpty() && !word.contains(QRegularExpression(QStringLiteral("[\\s\"]")))) return word;
    QString out = QStringLiteral("\"");
    int slashes = 0;
    for (const QChar c : word) {
      if (c == u'\\') { slashes++; continue; }
      out += QString(c == u'"' ? slashes * 2 + 1 : slashes, u'\\') + c;
      slashes = 0;
    }
    return out + QString(slashes * 2, u'\\') + u'"';
  }
public:
  Spout(const QString &tool, const QStringList &words) {
    SECURITY_ATTRIBUTES passed{sizeof(SECURITY_ATTRIBUTES), nullptr, TRUE};
    HANDLE to = nullptr;
    if (!CreatePipe(&from, &to, &passed, 1 << 20)) return;
    SetHandleInformation(from, HANDLE_FLAG_INHERIT, 0);
    const HANDLE none = CreateFileW(L"NUL", GENERIC_READ | GENERIC_WRITE, FILE_SHARE_READ | FILE_SHARE_WRITE, &passed, OPEN_EXISTING, 0, nullptr);
    // Only these two handles are passed on: another film started at the same moment must not hold our pipe open.
    SIZE_T need = 0;
    InitializeProcThreadAttributeList(nullptr, 1, 0, &need);
    QByteArray room(qsizetype(need), 0);
    STARTUPINFOEXW start{};
    start.StartupInfo.cb = sizeof(start);
    start.StartupInfo.dwFlags = STARTF_USESTDHANDLES;
    start.StartupInfo.hStdInput = none; start.StartupInfo.hStdOutput = to; start.StartupInfo.hStdError = none;
    start.lpAttributeList = reinterpret_cast<LPPROC_THREAD_ATTRIBUTE_LIST>(room.data());
    HANDLE both[2] = {none, to};
    InitializeProcThreadAttributeList(start.lpAttributeList, 1, 0, &need);
    UpdateProcThreadAttribute(start.lpAttributeList, 0, PROC_THREAD_ATTRIBUTE_HANDLE_LIST, both, sizeof(both), nullptr, nullptr);
    QString line = quoted(QDir::toNativeSeparators(tool));
    for (const QString &word : words) line += u' ' + quoted(word);
    std::wstring raw = line.toStdWString();
    PROCESS_INFORMATION made{};
    if (CreateProcessW(nullptr, raw.data(), nullptr, nullptr, TRUE, CREATE_NO_WINDOW | EXTENDED_STARTUPINFO_PRESENT, nullptr, nullptr, &start.StartupInfo, &made)) { child = made.hProcess; CloseHandle(made.hThread); }
    DeleteProcThreadAttributeList(start.lpAttributeList);
    CloseHandle(to);
    CloseHandle(none);
  }
  ~Spout() { if (from) CloseHandle(from); if (child) { if (WaitForSingleObject(child, 0) != WAIT_OBJECT_0) TerminateProcess(child, 0); CloseHandle(child); } }
  bool fill(char *to, qint64 size) {
    while (size > 0) { DWORD got = 0; if (!from || !ReadFile(from, to, DWORD(qMin<qint64>(size, 1 << 24)), &got, nullptr) || !got) return false; to += got; size -= got; }
    return true;
  }
#else
  int from = -1;
  pid_t child = 0;
public:
  Spout(const QString &tool, const QStringList &words) {
    int ends[2];
    if (pipe(ends)) return;
    fcntl(ends[0], F_SETFD, FD_CLOEXEC); fcntl(ends[1], F_SETFD, FD_CLOEXEC);
    QByteArrayList kept{QFile::encodeName(tool)};
    for (const QString &word : words) kept << word.toUtf8();
    std::vector<char *> argv;
    for (QByteArray &one : kept) argv.push_back(one.data());
    argv.push_back(nullptr);
    posix_spawn_file_actions_t acts;
    posix_spawn_file_actions_init(&acts);
    posix_spawn_file_actions_adddup2(&acts, ends[1], 1);
    posix_spawn_file_actions_addopen(&acts, 0, "/dev/null", O_RDONLY, 0);
    posix_spawn_file_actions_addopen(&acts, 2, "/dev/null", O_WRONLY, 0);
    if (posix_spawn(&child, argv[0], &acts, nullptr, argv.data(), environ)) child = 0;
    posix_spawn_file_actions_destroy(&acts);
    close(ends[1]);
    from = ends[0];
  }
  ~Spout() { if (from >= 0) close(from); if (child > 0) { kill(child, SIGTERM); waitpid(child, nullptr, 0); } }
  bool fill(char *to, qint64 size) {
    while (size > 0) { const ssize_t got = from < 0 ? 0 : read(from, to, size_t(size)); if (got < 0 && errno == EINTR) continue; if (got <= 0) return false; to += got; size -= got; }
    return true;
  }
#endif
  Spout(const Spout &) = delete;
};

class Frames {
  std::mutex lock;
  std::condition_variable wake;
  std::deque<QImage> ready;
  int first = 0;                   // the number of the oldest one that is kept
  bool ended = false, gone = false;
  const QStringList words;
  const QSize size;
  std::thread work;
  const size_t Ahead = size_t(std::clamp<qint64>((qint64(96) << 20) / std::max<qint64>(1, qint64(size.width()) * size.height() * 4), 2, 6));      // several films of 4K at once are many

  void run() {
    Spout film(FilmReel::tool, words);
    const qint64 whole = qint64(size.width()) * size.height() * 4;
    for (;;) {
      QImage image(size, QImage::Format_RGBX8888);
      const bool full = film.fill(reinterpret_cast<char *>(image.bits()), whole);
      std::unique_lock guard(lock);
      if (!full || gone) { ended = true; wake.notify_all(); break; }
      ready.push_back(std::move(image));
      wake.notify_all();
      wake.wait(guard, [&] { return gone || ready.size() < Ahead; });
      if (gone) break;
    }
  }

public:
  Frames(const QStringList &args, QSize big) : words(args), size(big), work([this] { run(); }) {}
  ~Frames() { { std::lock_guard guard(lock); gone = true; } wake.notify_all(); work.join(); }
  /// The frame with this number, or the last one there is. They are asked for in order.
  QImage take(int number) {
    std::unique_lock guard(lock);
    for (;;) {
      while (first < number && ready.size() > 1) { ready.pop_front(); first++; wake.notify_all(); }
      if (!ready.empty() && (first >= number || ended)) return ready.front();
      if (ended) return {};
      // The one before the wanted one stays until the next has come: it may be the last.
      wake.wait(guard, [&] { return ended || ready.size() > (first < number ? 1u : 0u); });
    }
  }
};

namespace {
struct Provider : QSGTextureProvider {
  std::unique_ptr<QSGTexture> held;
  QSGTexture *texture() const override { return held.get(); }
};

/// The finished frames leave in a thread of their own, so drawing never waits for a pipe that is only a little slow.
class Mouth {
  std::mutex lock;
  std::condition_variable wake;
  std::deque<QByteArray> line;
  bool over = false, broken = false;
  std::thread work;
  static bool give(const char *data, qint64 size) {
#ifdef Q_OS_WIN
    const HANDLE out = GetStdHandle(STD_OUTPUT_HANDLE);
    while (size > 0) { DWORD done = 0; if (!WriteFile(out, data, DWORD(qMin<qint64>(size, 1 << 20)), &done, nullptr) || !done) return false; data += done; size -= done; }
#else
    while (size > 0) { const ssize_t done = ::write(1, data, size_t(size)); if (done <= 0) return false; data += done; size -= done; }
#endif
    return true;
  }
  void run() {
    for (;;) {
      std::unique_lock guard(lock);
      wake.wait(guard, [&] { return over || !line.empty(); });
      if (line.empty()) return;
      const QByteArray one = std::move(line.front());
      line.pop_front();
      wake.notify_all();
      guard.unlock();
      if (!give(one.constData(), one.size())) { std::lock_guard again(lock); broken = true; line.clear(); wake.notify_all(); return; }
    }
  }
public:
  Mouth() : work([this] { run(); }) {}
  ~Mouth() { { std::lock_guard guard(lock); over = true; } wake.notify_all(); work.join(); }
  bool say(QByteArray &&frame) {
    std::unique_lock guard(lock);
    wake.wait(guard, [&] { return broken || line.size() < 4; });
    if (broken) return false;
    line.push_back(std::move(frame));
    wake.notify_all();
    return true;
  }
  bool good() { std::lock_guard guard(lock); return !broken; }
};

int fail(const QString &why) { fprintf(stderr, "%s\n", qPrintable(why)); fflush(stderr); return 1; }
}

FilmReel::FilmReel(QQuickItem *parent) : QQuickItem(parent) { setFlag(ItemHasContents); all << this; }
FilmReel::~FilmReel() { all.removeOne(this); delete provider; }
void FilmReel::releaseResources() { delete provider; provider = nullptr; }
void FilmReel::setName(const QString &name) {
  if (name == title) return;
  title = name; at = -1; image = {}; frames.reset();
  const QJsonObject film = films[name].toObject();
  if (!film.isEmpty()) {
    QStringList args;
    for (const auto &one : film["args"].toArray()) args << one.toString();
    frames = std::make_unique<Frames>(args, QSize(film["width"].toInt(), film["height"].toInt()));
  }
  emit changed();
}
void FilmReel::setFrame(int frame) {
  if (frame == want) return;
  want = frame;
  emit changed();
}
bool FilmReel::settle() {
  if (want < 0 || want == at || !frames) return true;
  at = want;
  const QImage next = frames->take(at);
  if (next.isNull()) return false;
  if (next.cacheKey() != image.cacheKey()) { image = next; fresh = true; update(); }
  return true;
}
QSGTextureProvider *FilmReel::textureProvider() const {
  if (!provider) provider = new Provider;
  return provider;
}
QSGNode *FilmReel::updatePaintNode(QSGNode *old, UpdatePaintNodeData *) {
  delete old;
  if (fresh && window()) {
    auto *held = static_cast<Provider *>(textureProvider());
    held->held.reset(window()->createTextureFromImage(image, QQuickWindow::TextureIsOpaque));
    held->held->setFiltering(QSGTexture::Linear);
    held->held->setHorizontalWrapMode(QSGTexture::ClampToEdge);
    held->held->setVerticalWrapMode(QSGTexture::ClampToEdge);
    fresh = false;
    emit held->textureChanged();
  }
  return nullptr;
}

int paint(int argc, char **argv, const QString &file) {
  // One dot of the scene is one dot of the video, whatever the screen is.
  qunsetenv("QT_SCALE_FACTOR"); qunsetenv("DEVILOAD_SIZED"); qputenv("QT_ENABLE_HIGHDPI_SCALING", "0");
#ifndef Q_OS_WIN
  std::signal(SIGPIPE, SIG_IGN);
#endif
#ifdef Q_OS_MACOS
  qputenv("QT_MAC_DISABLE_FOREGROUND_APPLICATION_TRANSFORM", "1");      // no second icon in the Dock while a video is saved
#endif
  QGuiApplication app(argc, argv);
  for (const char *cut : {"Regular", "Medium", "SemiBold", "Bold"}) QFontDatabase::addApplicationFont(QStringLiteral(":/fonts/Onest-%1.ttf").arg(QLatin1String(cut)));
  { QFont face("Onest"); face.setPixelSize(14); face.setHintingPreference(QFont::PreferNoHinting); app.setFont(face); }
  QFile kept(file);
  // "-": the plan comes through our input, so no name of a folder can spoil it.
  if (!(file == QLatin1String("-") ? kept.open(stdin, QIODevice::ReadOnly) : kept.open(QIODevice::ReadOnly))) return fail("The plan of the video was not found");
  const QJsonObject plan = QJsonDocument::fromJson(kept.readAll()).object();
  const QSize size(plan["width"].toInt(), plan["height"].toInt());
  const int count = plan["frames"].toInt();
  const double pace = plan["fps"].toDouble(30);
  if (size.isEmpty() || count < 1) return fail("The plan of the video is empty");
  FilmReel::films = plan["films"].toObject();
  FilmReel::tool = plan["ffmpeg"].toString();

  QQmlEngine engine;
  QQuickRenderControl control;
  QQuickWindow window(&control);
  window.setGeometry(0, 0, size.width(), size.height());
  window.contentItem()->setSize(size);
  window.setColor(Qt::black);
  if (!control.initialize()) return fail("The graphics card did not answer");
  QRhi *rhi = control.rhi();
  std::unique_ptr<QRhiTexture> sheet(rhi->newTexture(QRhiTexture::RGBA8, size, 1, QRhiTexture::RenderTarget | QRhiTexture::UsedAsTransferSource));
  std::unique_ptr<QRhiRenderBuffer> depth(rhi->newRenderBuffer(QRhiRenderBuffer::DepthStencil, size));
  if (!sheet->create() || !depth->create()) return fail("The graphics card has no room for this size");
  QRhiTextureRenderTargetDescription wish{QRhiColorAttachment(sheet.get())};
  wish.setDepthStencilBuffer(depth.get());
  std::unique_ptr<QRhiTextureRenderTarget> target(rhi->newTextureRenderTarget(wish));
  std::unique_ptr<QRhiRenderPassDescriptor> pass(target->newCompatibleRenderPassDescriptor());
  target->setRenderPassDescriptor(pass.get());
  if (!target->create()) return fail("The graphics card has no room for this size");
  window.setRenderTarget(QQuickRenderTarget::fromRhiRenderTarget(target.get()));

  QQmlComponent part(&engine, "DevilMusic", "CutFilm");
  std::unique_ptr<QObject> made(part.createWithInitialProperties({{"plan", plan.toVariantMap()}, {"width", size.width()}, {"height", size.height()}}));
  auto *scene = qobject_cast<QQuickItem *>(made.get());
  if (!scene) return fail(part.errorString());
  scene->setParentItem(window.contentItem());

  const int only = plan["only"].toInt(-1);      // one frame alone, for the checks
  int code = 0;
  {
    Mouth mouth;
    const bool turned = rhi->isYUpInFramebuffer();
    for (int n = qMax(0, only); n < (only >= 0 ? only + 1 : count); n++) {
      scene->setProperty("time", n / pace);
      // Loaders and texts that appeared in this very frame are finished before it is drawn.
      QCoreApplication::sendPostedEvents(nullptr, 0);
      bool whole = true;
      for (FilmReel *reel : std::as_const(FilmReel::all)) whole &= reel->settle();
      if (!whole) { code = fail("One of the films could not be read"); break; }
      control.polishItems();
      control.beginFrame();
      control.sync();
      control.render();
      QRhiReadbackResult read;
      QRhiResourceUpdateBatch *batch = rhi->nextResourceUpdateBatch();
      batch->readBackTexture(QRhiReadbackDescription(sheet.get()), &read);
      control.commandBuffer()->resourceUpdate(batch);
      control.endFrame();
      if (read.data.isEmpty()) { code = fail("The graphics card stopped answering"); break; }
      if (turned) read.data = [&] { const QImage image(reinterpret_cast<const uchar *>(read.data.constData()), size.width(), size.height(), QImage::Format_RGBA8888); const QImage over = image.flipped(Qt::Vertical); return QByteArray(reinterpret_cast<const char *>(over.constBits()), over.sizeInBytes()); }();
      if (!mouth.say(std::move(read.data))) { code = 2; break; }
    }
  }
  made.reset();
  return code;
}
