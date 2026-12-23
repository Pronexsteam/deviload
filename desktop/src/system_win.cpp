#include <windows.h>
#include <shobjidl.h>
#include <shlobj.h>
#include <dwmapi.h>
#include <systemmediatransportcontrolsinterop.h>
#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.Media.h>
#include <winrt/Windows.Storage.Streams.h>
#include "system.h"
#include <QAbstractNativeEventFilter>
#include <QCoreApplication>
#include <QDir>
#include <QNetworkInformation>
#include <QUrl>
#include <QProcess>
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
    if (at.x >= inner.right - 142 * scale) { buttons = true; return false; }
    if (at.y < edge || at.x < edge) return false;
    // Once on the way out Qt is asked, so that it puts out the light of its button.
    if (buttons) { buttons = false; if (!(GetAsyncKeyState(VK_LBUTTON) & 0x8000) && !(GetAsyncKeyState(VK_RBUTTON) & 0x8000)) return false; }
    return true;
  }
  bool buttons = false;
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

struct System::Media {
  BareFrame frame;
  HWND window = nullptr;
  winrt::com_ptr<ITaskbarList3> bar;
  SystemMediaTransportControls controls{nullptr};
  winrt::event_token token{};
};

System::System(QObject *parent) : QObject(parent), media(std::make_unique<Media>()) {
  if (QNetworkInformation::loadDefaultBackend()) connect(QNetworkInformation::instance(), &QNetworkInformation::reachabilityChanged, this, &System::onlineChanged);
}
System::~System() {
  if (!media->controls) return;
  try { media->controls.ButtonPressed(media->token); media->controls.IsEnabled(false); } catch (...) {}
}

// Windows remembers a shortcut's picture by the file and the number in it, and after an update went on showing the old one.
// Asked for by the number of its resource, the picture is a new one to it. Another picture in the program needs another number.
static void freshIcons() {
  constexpr int number = 220;
  const QString program = QDir::toNativeSeparators(QCoreApplication::applicationFilePath());
  for (const auto place : {QStandardPaths::DesktopLocation, QStandardPaths::ApplicationsLocation}) {
    const QString folder = QStandardPaths::writableLocation(place);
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
      if (SUCCEEDED(link->SetIconLocation(program.toStdWString().c_str(), -number)) && SUCCEEDED(stored->Save(file.c_str(), TRUE))) SHChangeNotify(SHCNE_UPDATEITEM, SHCNF_PATHW | SHCNF_FLUSHNOWAIT, file.c_str(), nullptr);
    }
  }
}

void System::attach(quintptr window) {
  media->window = reinterpret_cast<HWND>(window);
  media->frame.window = media->window;
  qApp->installNativeEventFilter(&media->frame);
  // Only a window that has a title is folded, opened and snapped smoothly by Windows. Qt is not told: it would draw one over ours.
  SetWindowLongPtrW(media->window, GWL_STYLE, GetWindowLongPtrW(media->window, GWL_STYLE) | WS_CAPTION);
  SetWindowPos(media->window, nullptr, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE | SWP_FRAMECHANGED);
  // The installer makes the shortcuts a moment before or after the first start.
  if (installed()) QTimer::singleShot(6000, this, [] { freshIcons(); });
  media->frame.clear();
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

void System::progress(double part) const {
  if (!media->window || (!media->bar && FAILED(CoCreateInstance(CLSID_TaskbarList, nullptr, CLSCTX_INPROC_SERVER, IID_PPV_ARGS(media->bar.put()))))) return;
  media->bar->SetProgressState(media->window, part < 0 ? TBPF_NOPROGRESS : TBPF_NORMAL);
  if (part >= 0) media->bar->SetProgressValue(media->window, ULONGLONG(part * 1000), 1000);
}
void System::show(const QString &title, const QString &artist, const QString &image, bool playing) {
  if (!media->controls) return;
  try {
    auto &controls = media->controls;
    controls.IsEnabled(true);
    const auto card = controls.DisplayUpdater();
    card.Type(MediaPlaybackType::Music);
    card.MusicProperties().Title(winrt::hstring(title.toStdWString()));
    card.MusicProperties().Artist(winrt::hstring(artist.toStdWString()));
    if (image.startsWith("https://")) card.Thumbnail(winrt::Windows::Storage::Streams::RandomAccessStreamReference::CreateFromUri(winrt::Windows::Foundation::Uri(winrt::hstring(image.toStdWString()))));
    card.Update();
    controls.PlaybackStatus(playing ? MediaPlaybackStatus::Playing : MediaPlaybackStatus::Paused);
  } catch (const winrt::hresult_error &error) { qWarning("Media card: %s", winrt::to_string(error.message()).c_str()); }
}
void System::silent() { if (media->controls) try { media->controls.IsEnabled(false); } catch (...) {} }
static QSettings starts() { return QSettings("HKEY_CURRENT_USER\\Software\\Microsoft\\Windows\\CurrentVersion\\Run", QSettings::NativeFormat); }
bool System::early() const { return starts().contains(base.isEmpty() ? "Deviload" : "Deviload Trial"); }
void System::setEarly(bool on) const {
  auto all = starts(); const QString name = base.isEmpty() ? "Deviload" : "Deviload Trial";
  if (on) all.setValue(name, "\"" + QDir::toNativeSeparators(QCoreApplication::applicationFilePath()) + "\" --minimized"); else all.remove(name);
}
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
