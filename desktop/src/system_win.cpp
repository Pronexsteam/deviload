#include <functional>
#include <windows.h>
#include <shobjidl.h>
#include <shlobj.h>
#include <dwmapi.h>
#include <systemmediatransportcontrolsinterop.h>
#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.Media.h>
#include <winrt/Windows.Storage.Streams.h>
#include "system.h"
#include "errand.h"
#include <array>
#include <QFileInfo>
#include <QAbstractNativeEventFilter>
#include <QCoreApplication>
#include <QFile>
#include <QPainter>
#include <QSet>
#include <QSvgRenderer>
#include <QDir>
#include <QNetworkInformation>
#include <QUrl>
#include <QProcess>
#include <QWindow>
#include <QSettings>
#include <QStandardPaths>
#include <QTimer>
#include <QUrl>
using namespace winrt::Windows::Media;

// The old way of drawing a frame leaves a white line at the edges of the window: the frame is left clear instead.
struct BareFrame : QAbstractNativeEventFilter {
  HWND window = nullptr;
  bool nativeEventFilter(const QByteArray &, void *message, qintptr *result) override {
    const auto *msg = static_cast<const MSG *>(message);
    if (msg->hwnd != window || !window) return false;
    if (msg->message == WM_NCACTIVATE) { *result = DefWindowProcW(window, WM_NCACTIVATE, msg->wParam, -1); clear(); return true; }
    if (msg->message == WM_NCPAINT) { clear(); *result = 0; return true; }
    if (msg->message == WM_SIZE || msg->message == WM_SHOWWINDOW) bare();
    if (msg->message == WM_NCHITTEST && ours(msg->lParam)) { *result = HTCLIENT; return true; }
    return false;
  }
  // Qt takes the top 32 pixels for a title and, asked what lies there, makes up a press and a release of its own.
  // Our buttons lose the click then, so we answer for the strip ourselves. The system's three buttons and the edges stay with Qt.
  bool ours(LPARAM where) {
    POINT at{static_cast<short>(LOWORD(where)), static_cast<short>(HIWORD(where))}; RECT inner;
    if (!ScreenToClient(window, &at) || !GetClientRect(window, &inner)) return false;
    const double scale = GetDpiForWindow(window) / 96.0; const int edge = IsZoomed(window) ? 0 : int(8 * scale);
    if (at.y >= 44 * scale) { buttons = false; return false; }
    if (!(GetWindowLongPtrW(window, GWL_STYLE) & WS_THICKFRAME)) return true;          // the whole screen: no keys, nothing to pull
    if (at.x >= inner.right - 142 * scale) { bare(); buttons = true; return false; }
    if (at.y < edge || at.x < edge) return false;
    // Once on the way out Qt is asked, so that it puts out the light of its button.
    if (buttons) { buttons = false; if (!(GetAsyncKeyState(VK_LBUTTON) & 0x8000) && !(GetAsyncKeyState(VK_RBUTTON) & 0x8000)) return false; }
    return true;
  }
  bool buttons = false;
  // Qt 6.10 paints the three keys in a window of its own over ours, and under the pointer they become a white square with no sign:
  // its half clear white is given to Windows as if it were already mixed. That window is put away, Corner.qml draws them.
  void bare() const {
    for (HWND child = GetWindow(window, GW_CHILD), after; child; child = after) {
      after = GetWindow(child, GW_HWNDNEXT);
      wchar_t name[128]{}; GetClassNameW(child, name, 127);
      if (wcsstr(name, L"_q_titlebar")) { ShowWindow(child, SW_HIDE); SetParent(child, HWND_MESSAGE); }
    }
  }
  void clear() const {
    RECT outer, inner; POINT at{0, 0};
    if (!GetWindowRect(window, &outer) || !GetClientRect(window, &inner) || !ClientToScreen(window, &at)) return;
    const HDC dc = GetWindowDC(window); if (!dc) return;
    const int x = at.x - outer.left, y = at.y - outer.top;
    ExcludeClipRect(dc, x, y, x + inner.right, y + inner.bottom);
    const RECT all{0, 0, outer.right - outer.left, outer.bottom - outer.top};
    FillRect(dc, &all, static_cast<HBRUSH>(GetStockObject(BLACK_BRUSH)));
    ReleaseDC(window, dc);
  }
};

// Back, play or pause, and next under the picture that the taskbar shows of a window: of the large one and of the small one.
// Windows makes the button of a window anew each time the window comes back and tells it then; the keys are given to it again.
struct TaskKeys : QAbstractNativeEventFilter {
  enum { Back = 0x4d10, Toggle, Next };
  const UINT born = RegisterWindowMessageW(L"TaskbarButtonCreated");
  Errands *errands = nullptr;
  std::shared_ptr<winrt::com_ptr<ITaskbarList3>> bar = std::make_shared<winrt::com_ptr<ITaskbarList3>>();      // made and used only by the errands
  QSet<HWND> windows;
  std::function<void(const char *)> pressed;
  HICON back = nullptr, play = nullptr, pause = nullptr, next = nullptr;
  bool light = false, has = false, playing = false;
  QStringList names;               // back, play, pause, next

  bool nativeEventFilter(const QByteArray &kind, void *message, qintptr *result) override {
    if (kind != "windows_generic_MSG") return false;
    const auto *msg = static_cast<const MSG *>(message);
    if (msg->message == born) { give(msg->hwnd, true); return false; }
    if (msg->message == WM_DESTROY) windows.remove(msg->hwnd);
    if (msg->message != WM_COMMAND || HIWORD(msg->wParam) != THBN_CLICKED) return false;
    const int key = LOWORD(msg->wParam);
    if (key < Back || key > Next) return false;
    pressed(key == Back ? "back" : key == Next ? "next" : playing ? "pause" : "play");
    if (result) *result = 0;      // a message on its way from the queue has no place for an answer
    return true;
  }
  static HICON drawn(const char *name, bool ink) {
    QFile file(QString(":/qt/qml/DevilMusic/icons/%1.svg").arg(name));
    if (!file.open(QIODevice::ReadOnly)) return nullptr;
    QSvgRenderer sign(file.readAll().replace("currentColor", ink ? "#1b1b1b" : "#ffffff"));
    sign.setViewBox(QRectF(3, 3, 18, 18));
    const int side = GetSystemMetricsForDpi(SM_CXSMICON, GetDpiForSystem());
    QImage picture(side, side, QImage::Format_ARGB32_Premultiplied); picture.fill(Qt::transparent);
    QPainter to(&picture); sign.render(&to); to.end();
    return picture.toHICON();
  }
  void draw(bool ink) {
    if (back && ink == light) return;
    // The old ones stay: an errand on its way may still carry them, and the taskbar changes its colour seldom.
    light = ink; back = drawn("back", ink); play = drawn("play", ink); pause = drawn("pause", ink); next = drawn("next", ink);
  }
  void give(HWND window, bool first) {
    if (!errands) return;
    std::array<THUMBBUTTON, 3> keys{};
    const HICON signs[]{back, playing ? pause : play, next};
    const int words[]{0, playing ? 2 : 1, 3};
    for (int n = 0; n < 3; n++) {
      keys[n].dwMask = THUMBBUTTONMASK(THB_ICON | THB_TOOLTIP | THB_FLAGS); keys[n].iId = Back + n; keys[n].hIcon = signs[n];
      keys[n].dwFlags = has ? THBF_ENABLED : THBF_DISABLED;
      names.value(words[n]).left(259).toWCharArray(keys[n].szTip);
    }
    if (first) windows.insert(window);
    errands->ask(0, [bar = bar, window, keys, first]() mutable {
      if (!made(*bar)) return;
      if (first) (*bar)->ThumbBarAddButtons(window, 3, keys.data()); else (*bar)->ThumbBarUpdateButtons(window, 3, keys.data());
    });
  }
  static bool made(winrt::com_ptr<ITaskbarList3> &bar) {
    if (!bar && (FAILED(CoCreateInstance(CLSID_TaskbarList, nullptr, CLSCTX_INPROC_SERVER, IID_PPV_ARGS(bar.put()))) || FAILED(bar->HrInit()))) bar = nullptr;
    return bool(bar);
  }
  void tell(bool sounds) {
    if (sounds == playing) return;
    playing = sounds; for (HWND one : std::as_const(windows)) give(one, false);
  }
};

struct System::Media {
  BareFrame frame;
  TaskKeys keys;
  HWND window = nullptr;
  SystemMediaTransportControls controls{nullptr};
  winrt::event_token token{};
  Errands errands;                 // ends first
};

System::System(QObject *parent) : QObject(parent), media(std::make_unique<Media>()) {
  if (QNetworkInformation::loadDefaultBackend()) connect(QNetworkInformation::instance(), &QNetworkInformation::reachabilityChanged, this, &System::onlineChanged);
}
System::~System() {
  if (!media->controls) return;
  media->errands.ask(1, [controls = media->controls, token = media->token] { controls.ButtonPressed(token); controls.IsEnabled(false); });
}

// Windows remembers a shortcut's picture by the file and the number in it, and after an update went on showing the old one.
// Asked for by the number of its resource, the picture is a new one to it. Another picture in the program needs another number.
static void freshIcons() {
  constexpr int number = 221;
  bool changed = false;
  const QString program = QDir::toNativeSeparators(QCoreApplication::applicationFilePath());
  // The desktop, the Start menu and what the person has pinned to the taskbar.
  for (const QString &folder : {QStandardPaths::writableLocation(QStandardPaths::DesktopLocation), QStandardPaths::writableLocation(QStandardPaths::ApplicationsLocation),
                                qEnvironmentVariable("APPDATA") + "/Microsoft/Internet Explorer/Quick Launch/User Pinned/TaskBar"}) {
    for (const QString &path : {folder + "/Deviload.lnk", folder + "/Pronexsteam/Deviload.lnk"}) {
      if (!QFile::exists(path)) continue;
      const std::wstring file = QDir::toNativeSeparators(path).toStdWString();
      winrt::com_ptr<IShellLinkW> link; wchar_t target[MAX_PATH]{}, icon[MAX_PATH]{}; int index = 0;
      if (FAILED(CoCreateInstance(CLSID_ShellLink, nullptr, CLSCTX_INPROC_SERVER, IID_PPV_ARGS(link.put())))) return;
      const auto stored = link.try_as<IPersistFile>();
      if (!stored || FAILED(stored->Load(file.c_str(), STGM_READWRITE))) continue;
      link->GetPath(target, MAX_PATH, nullptr, SLGP_RAWPATH); link->GetIconLocation(icon, MAX_PATH, &index);
      // Only a shortcut of this very program, and not one whose picture somebody chose.
      if (QString::fromWCharArray(target).compare(program, Qt::CaseInsensitive) || index == -number) continue;
      if (*icon && QString::fromWCharArray(icon).compare(program, Qt::CaseInsensitive)) continue;
      if (SUCCEEDED(link->SetIconLocation(program.toStdWString().c_str(), -number)) && SUCCEEDED(stored->Save(file.c_str(), TRUE))) { changed = true; SHChangeNotify(SHCNE_UPDATEITEM, SHCNF_PATHW | SHCNF_FLUSHNOWAIT, file.c_str(), nullptr); }
    }
  }
  // Once after an update: the taskbar and the desktop let go of the pictures they remember.
  if (changed) SHChangeNotify(SHCNE_ASSOCCHANGED, SHCNF_IDLIST | SHCNF_FLUSHNOWAIT, nullptr, nullptr);
}

void System::attach(quintptr window) {
  media->window = reinterpret_cast<HWND>(window);
  media->frame.window = media->window;
  media->keys.errands = &media->errands;
  watchFreeze(media->window, QDir::toNativeSeparators(QFileInfo(sizes).absolutePath() + "/frozen.txt").toStdWString());
  qApp->installNativeEventFilter(&media->frame);
  // For checks: DEVILMUSIC_FREEZE stops the window for that many milliseconds.
  if (const int stop = qEnvironmentVariableIntValue("DEVILMUSIC_FREEZE")) QTimer::singleShot(8000, this, [stop] { Sleep(DWORD(stop)); });
  media->keys.pressed = [this](const char *what) { QMetaObject::invokeMethod(this, [this, what] { emit pressed(QString::fromLatin1(what)); }, Qt::QueuedConnection); };
  media->keys.draw(pale());
  qApp->installNativeEventFilter(&media->keys);
  media->keys.give(media->window, true);           // its button may be there already
  // Only a window that has a title is folded, opened and snapped smoothly by Windows. Qt is not told: it would draw one over ours.
  SetWindowLongPtrW(media->window, GWL_STYLE, GetWindowLongPtrW(media->window, GWL_STYLE) | WS_CAPTION);
  SetWindowPos(media->window, nullptr, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE | SWP_FRAMECHANGED);
  // The installer makes the shortcuts a moment before or after the first start.
  if (installed()) QTimer::singleShot(6000, this, [] { freshIcons(); });
  media->frame.clear(); media->frame.bare();
  // Windows draws a thin frame of its own around the window, white where its theme is light: ours has none.
  const COLORREF none = 0xFFFFFFFE; const BOOL dark = TRUE;
  DwmSetWindowAttribute(media->window, 20 /* dark frame */, &dark, sizeof dark);
  DwmSetWindowAttribute(media->window, 34 /* colour of the border */, &none, sizeof none);
  try {
    const auto interop = winrt::get_activation_factory<SystemMediaTransportControls, ISystemMediaTransportControlsInterop>();
    winrt::check_hresult(interop->GetForWindow(reinterpret_cast<HWND>(window), winrt::guid_of<SystemMediaTransportControls>(), winrt::put_abi(media->controls)));
    auto &controls = media->controls;
    controls.IsPlayEnabled(true); controls.IsPauseEnabled(true); controls.IsNextEnabled(true); controls.IsPreviousEnabled(true);
    controls.IsEnabled(false);
    // Windows calls from a thread of its own.
    media->token = controls.ButtonPressed([this](auto &&, const SystemMediaTransportControlsButtonPressedEventArgs &event) {
      const auto button = event.Button();
      const char *what = button == SystemMediaTransportControlsButton::Play ? "play" : button == SystemMediaTransportControlsButton::Pause ? "pause"
        : button == SystemMediaTransportControlsButton::Next ? "next" : button == SystemMediaTransportControlsButton::Previous ? "back" : "";
      QMetaObject::invokeMethod(this, [this, what] { emit pressed(QString::fromLatin1(what)); }, Qt::QueuedConnection);
    });
  } catch (const winrt::hresult_error &error) {
    media->controls = nullptr;
    qWarning("No media keys: %s", winrt::to_string(error.message()).c_str());
  }
}

// Only a solid window hides: one that is clear, layered or lets the pointer through may show what is under it.
bool System::covered(QObject *object) const {
  auto *own = qobject_cast<QWindow *>(object); if (!own || !own->handle()) return false;
  const HWND window = reinterpret_cast<HWND>(own->winId());
  const auto cloaked = [](HWND one) { DWORD how = 0; return SUCCEEDED(DwmGetWindowAttribute(one, DWMWA_CLOAKED, &how, sizeof how)) && how; };
  if (cloaked(window)) return true;
  POINT at{0, 0}; RECT inner;
  if (!GetClientRect(window, &inner) || !ClientToScreen(window, &at)) return false;
  const HRGN left = CreateRectRgn(at.x, at.y, at.x + inner.right, at.y + inner.bottom); bool hidden = false;
  for (HWND one = GetWindow(window, GW_HWNDPREV); one && !hidden; one = GetWindow(one, GW_HWNDPREV)) {
    RECT r;
    if (!IsWindowVisible(one) || IsIconic(one) || GetWindowLongPtrW(one, GWL_EXSTYLE) & (WS_EX_LAYERED | WS_EX_TRANSPARENT | WS_EX_NOREDIRECTIONBITMAP) || cloaked(one)) continue;
    if (FAILED(DwmGetWindowAttribute(one, DWMWA_EXTENDED_FRAME_BOUNDS, &r, sizeof r))) continue;
    // The corners of a window are round: a line of eight points is left for them.
    const HRGN over = IsZoomed(one) ? CreateRectRgnIndirect(&r) : CreateRoundRectRgn(r.left, r.top, r.right + 1, r.bottom + 1, 16, 16);
    hidden = CombineRgn(left, left, over, RGN_DIFF) == NULLREGION; DeleteObject(over);
  }
  DeleteObject(left); return hidden;
}
void System::progress(double part) const {
  if (!media->window) return;
  media->errands.ask(2, [bar = media->keys.bar, window = media->window, part] {
    if (!TaskKeys::made(*bar)) return;
    (*bar)->SetProgressState(window, part < 0 ? TBPF_NOPROGRESS : TBPF_NORMAL);
    if (part >= 0) (*bar)->SetProgressValue(window, ULONGLONG(part * 1000), 1000);
  });
}
int System::keys(const QStringList &names, bool song) {
  media->keys.names = names; media->keys.has = song; media->keys.draw(pale());
  for (HWND one : std::as_const(media->keys.windows)) media->keys.give(one, false);
  return int(media->keys.windows.size());
}
void System::show(const QString &title, const QString &artist, const QString &image, bool playing) {
  media->keys.tell(playing);
  if (!media->controls) return;
  media->errands.ask(1, [controls = media->controls, title, artist, image, playing] {
    try {
      controls.IsEnabled(true);
      const auto card = controls.DisplayUpdater();
      card.Type(MediaPlaybackType::Music);
      card.MusicProperties().Title(winrt::hstring(title.toStdWString()));
      card.MusicProperties().Artist(winrt::hstring(artist.toStdWString()));
      if (image.startsWith("https://")) card.Thumbnail(winrt::Windows::Storage::Streams::RandomAccessStreamReference::CreateFromUri(winrt::Windows::Foundation::Uri(winrt::hstring(image.toStdWString()))));
      card.Update();
      controls.PlaybackStatus(playing ? MediaPlaybackStatus::Playing : MediaPlaybackStatus::Paused);
    } catch (const winrt::hresult_error &error) { qWarning("Media card: %s", winrt::to_string(error.message()).c_str()); }
  });
}
void System::silent() { media->keys.tell(false); if (media->controls) media->errands.ask(1, [controls = media->controls] { controls.IsEnabled(false); }); }
static QSettings starts() { return QSettings("HKEY_CURRENT_USER\\Software\\Microsoft\\Windows\\CurrentVersion\\Run", QSettings::NativeFormat); }
bool System::early() const { return starts().contains(base.isEmpty() ? "Deviload" : "Deviload Trial"); }
void System::setEarly(bool on) const {
  auto all = starts(); const QString name = base.isEmpty() ? "Deviload" : "Deviload Trial";
  if (on) all.setValue(name, "\"" + QDir::toNativeSeparators(QCoreApplication::applicationFilePath()) + "\" --minimized"); else all.remove(name);
}
bool System::pale() const { return QSettings("HKEY_CURRENT_USER\\Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize", QSettings::NativeFormat).value("SystemUsesLightTheme", 0).toInt() == 1; }
bool System::installed() const { return QFile::exists(QCoreApplication::applicationDirPath() + "/uninstall.exe"); }
/// The switches of Deviload's own updater: only a bar of progress, and the program starts again after it.
bool System::install(const QString &setup) const {
  return installed() && setup.endsWith(".exe", Qt::CaseInsensitive) && QFile::exists(setup) && QProcess::startDetached(setup, {"/P", "/R", "/UPDATE"});
}
void System::reveal(const QString &file) const {
  QProcess process;
  process.setProgram("explorer.exe");
  process.setNativeArguments("/select,\"" + QDir::toNativeSeparators(file) + "\"");
  process.startDetached();
}

#include <dxgi.h>
#include <wrl/client.h>
// When the usual card was too slow last time and there is another one, that one is taken: see pace.h.
void chooseCard(const QString &file) {
  // Windows slows down a program whose window is small or covered; music needs its clock there too.
  PROCESS_POWER_THROTTLING_STATE power{PROCESS_POWER_THROTTLING_CURRENT_VERSION, PROCESS_POWER_THROTTLING_EXECUTION_SPEED | PROCESS_POWER_THROTTLING_IGNORE_TIMER_RESOLUTION, 0};
  SetProcessInformation(GetCurrentProcess(), ProcessPowerThrottling, &power, sizeof power);
  if (qEnvironmentVariableIsSet("QT_D3D_ADAPTER_INDEX")) return;
  QFile kept(file);
  if (!kept.open(QIODevice::ReadOnly)) return;
  const QStringList lines = QString::fromUtf8(kept.readAll()).split('\n', Qt::SkipEmptyParts);
  if (lines.size() < 2 || lines[0] != APP_VERSION) return;
  Microsoft::WRL::ComPtr<IDXGIFactory1> all;
  if (FAILED(CreateDXGIFactory1(IID_PPV_ARGS(&all)))) return;
  int best = -1, least = 0; Microsoft::WRL::ComPtr<IDXGIAdapter1> one;
  for (UINT n = 0; all->EnumAdapters1(n, one.ReleaseAndGetAddressOf()) == S_OK; n++) {
    DXGI_ADAPTER_DESC1 about; if (FAILED(one->GetDesc1(&about)) || about.Flags & DXGI_ADAPTER_FLAG_SOFTWARE) continue;
    int cost = 0;                            // one that was never tried deserves it
    for (const QString &line : lines) if (line.endsWith('\t' + QString::fromWCharArray(about.Description))) cost = line.section('\t', 0, 0).toInt();
    if (best < 0 || cost < least) { best = int(n); least = cost; }
  }
  if (best > 0) qputenv("QT_D3D_ADAPTER_INDEX", QByteArray::number(best));
}
