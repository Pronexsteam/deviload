#include <windows.h>
#include <shobjidl.h>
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
    return false;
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

void System::attach(quintptr window) {
  media->window = reinterpret_cast<HWND>(window);
  media->frame.window = media->window;
  qApp->installNativeEventFilter(&media->frame);
  // Only a window that has a title is folded, opened and snapped smoothly by Windows. Qt is not told: it would draw one over ours.
  SetWindowLongPtrW(media->window, GWL_STYLE, GetWindowLongPtrW(media->window, GWL_STYLE) | WS_CAPTION);
  SetWindowPos(media->window, nullptr, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE | SWP_FRAMECHANGED);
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
