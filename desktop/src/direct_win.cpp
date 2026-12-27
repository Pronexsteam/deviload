#include "direct.h"
#define NOMINMAX
#include <windows.h>
#include <mmdeviceapi.h>
#include <audioclient.h>
#include <avrt.h>
#include <ksmedia.h>
#include <wrl/client.h>
#include <atomic>
#include <cmath>
#include <future>
#include <thread>
#include <vector>
using Microsoft::WRL::ComPtr;

namespace {
struct Kind { int bits, room; };                     // true bits in a room of so many
constexpr Kind Kinds[]{{32, 32}, {24, 32}, {24, 24}, {16, 16}};
WAVEFORMATEXTENSIBLE shape(int rate, Kind kind) {
  WAVEFORMATEXTENSIBLE f{};
  f.Format = {WAVE_FORMAT_EXTENSIBLE, 2, DWORD(rate), DWORD(rate * 2 * kind.room / 8), WORD(2 * kind.room / 8), WORD(kind.room), sizeof f - sizeof(WAVEFORMATEX)};
  f.Samples.wValidBitsPerSample = WORD(kind.bits);
  f.dwChannelMask = SPEAKER_FRONT_LEFT | SPEAKER_FRONT_RIGHT;
  f.SubFormat = KSDATAFORMAT_SUBTYPE_PCM;
  return f;
}
ComPtr<IMMDevice> find(const std::wstring &name) {
  ComPtr<IMMDeviceEnumerator> all; ComPtr<IMMDevice> device;
  if (FAILED(CoCreateInstance(__uuidof(MMDeviceEnumerator), nullptr, CLSCTX_ALL, IID_PPV_ARGS(&all)))) return {};
  if (name.empty() || FAILED(all->GetDevice(name.c_str(), &device))) all->GetDefaultAudioEndpoint(eRender, eMultimedia, &device);
  return device;
}
bool choose(IAudioClient *client, int rate, Kind &kind) {
  for (const Kind one : Kinds) { const auto f = shape(rate, one); if (client->IsFormatSupported(AUDCLNT_SHAREMODE_EXCLUSIVE, &f.Format, nullptr) == S_OK) { kind = one; return true; } }
  return false;
}
struct Com { const HRESULT got = CoInitializeEx(nullptr, COINIT_MULTITHREADED); ~Com() { if (SUCCEEDED(got)) CoUninitialize(); } };
std::string said(const char *what, HRESULT code) { char text[80]; snprintf(text, sizeof text, "%s: 0x%08lx", what, static_cast<unsigned long>(code)); return text; }
}

struct Direct::Works {
  ComPtr<IAudioClient> client;
  ComPtr<IAudioRenderClient> way;
  ComPtr<IAudioClock> clock;
  HANDLE more = CreateEventW(nullptr, FALSE, FALSE, nullptr);
  std::atomic<bool> over{false};
  std::thread thread;
  Kind kind{};
  int rate = 0;
  UINT32 size = 0;
  Render render;
  std::vector<dsp::Frame> sound;

  bool open(const std::wstring &name, std::string &trouble) {
    const auto device = find(name);
    if (!device) { trouble = "no device"; return false; }
    HRESULT got = device->Activate(__uuidof(IAudioClient), CLSCTX_ALL, nullptr, &client);
    if (FAILED(got)) { trouble = said("device", got); return false; }
    if (!choose(client.Get(), rate, kind)) { trouble = "the device does not take this rate"; return false; }
    const auto f = shape(rate, kind);
    REFERENCE_TIME usual = 0, least = 0;
    client->GetDevicePeriod(&usual, &least);
    REFERENCE_TIME period = std::max<REFERENCE_TIME>(usual, 100000);
    got = client->Initialize(AUDCLNT_SHAREMODE_EXCLUSIVE, AUDCLNT_STREAMFLAGS_EVENTCALLBACK, period, period, &f.Format, nullptr);
    if (got == AUDCLNT_E_BUFFER_SIZE_NOT_ALIGNED && SUCCEEDED(client->GetBufferSize(&size))) {
      // The device tells the length that suits it; it must be opened anew with that.
      period = REFERENCE_TIME(10000. * 1000 / rate * size + 0.5);
      client.Reset();
      if (SUCCEEDED(got = device->Activate(__uuidof(IAudioClient), CLSCTX_ALL, nullptr, &client))) got = client->Initialize(AUDCLNT_SHAREMODE_EXCLUSIVE, AUDCLNT_STREAMFLAGS_EVENTCALLBACK, period, period, &f.Format, nullptr);
    }
    if (FAILED(got)) { trouble = said("open", got); return false; }
    if (FAILED(got = client->GetBufferSize(&size)) || FAILED(got = client->SetEventHandle(more)) || FAILED(got = client->GetService(IID_PPV_ARGS(&way))) || FAILED(got = client->GetService(IID_PPV_ARGS(&clock)))) { trouble = said("service", got); return false; }
    sound.resize(size);
    return true;
  }
  unsigned dice = 2463534242u;
  float roll() { dice ^= dice << 13; dice ^= dice >> 17; dice ^= dice << 5; return float(dice >> 8) / 16777216.f; }
  void put(BYTE *to) {
    // Sixteen bits are few for a sound that was made quieter: its rounding is hidden in the faintest noise. A sound that fits
    // as it is stays as it is.
    if (kind.bits == 16) {
      bool exact = true;
      for (UINT32 n = 0; n < size && exact; n++) { const float l = sound[n].l * 32768.f, r = sound[n].r * 32768.f; exact = l == std::rint(l) && r == std::rint(r); }
      if (!exact) for (dsp::Frame &f : sound) f = {f.l + (roll() - roll()) / 32768.f, f.r + (roll() - roll()) / 32768.f};
    }
    const auto deep = [this](float x) { return std::llrint(std::clamp(double(x), -1., 1.) * std::ldexp(1., kind.bits - 1)); };
    const long long top = (1LL << (kind.bits - 1)) - 1;
    const float *from = &sound.front().l;
    for (UINT32 n = 0; n < size * 2; n++) {
      const long long v = std::min(top, deep(from[n]));
      if (kind.room == 16) { const auto s = int16_t(v); memcpy(to + n * 2, &s, 2); }
      else if (kind.room == 24) { const auto s = int32_t(v); memcpy(to + n * 3, &s, 3); }
      else { const auto s = int32_t(uint32_t(v) << (32 - kind.bits)); memcpy(to + n * 4, &s, 4); }
    }
  }
  bool once(UINT64 written) {
    UINT64 place = 0, tempo = 1;
    double waits = double(size) / rate;
    if (written && SUCCEEDED(clock->GetFrequency(&tempo)) && SUCCEEDED(clock->GetPosition(&place, nullptr))) waits = std::clamp(double(written) / rate - double(place) / double(tempo), 0., 0.5);
    render(sound.data(), int(size), waits + double(size) / rate);
    BYTE *to = nullptr;
    if (FAILED(way->GetBuffer(size, &to))) return false;
    put(to);
    return SUCCEEDED(way->ReleaseBuffer(size, 0));
  }
  void run() {
    DWORD task = 0;
    const HANDLE first = AvSetMmThreadCharacteristicsW(L"Pro Audio", &task);
    UINT64 written = 0;
    bool good = once(0);
    written += size;
    if (good) good = SUCCEEDED(client->Start());
    while (good && !over) { if (WaitForSingleObject(more, 1000) != WAIT_OBJECT_0) continue; if (over) break; good = once(written); written += size; }
    client->Stop();
    // The device went away: the owner hears it by a block of no length.
    if (!over) render(nullptr, 0, 0);
    if (first) AvRevertMmThreadCharacteristics(first);
  }
  void close() { clock.Reset(); way.Reset(); client.Reset(); }
  ~Works() { over = true; SetEvent(more); if (thread.joinable()) thread.join(); CloseHandle(more); }
};

Direct::Direct() = default;
Direct::~Direct() = default;
int Direct::bits() const { return works ? works->kind.bits : 0; }
bool Direct::start(const std::wstring &device, int rate, Render render, std::string &trouble) {
  works = std::make_unique<Works>();
  works->rate = rate; works->render = std::move(render);
  // Opened, played and closed in one thread: what COM gave there must not outlive it.
  std::promise<bool> opened;
  works->thread = std::thread([&, w = works.get()] { Com com; const bool good = w->open(device, trouble); opened.set_value(good); if (good) w->run(); w->close(); });
  if (opened.get_future().get()) return true;
  works.reset();
  return false;
}
bool Direct::takes(const std::wstring &device, int rate) {
  bool good = false;
  std::thread([&] { Com com; const auto one = find(device); ComPtr<IAudioClient> client; Kind kind; good = one && SUCCEEDED(one->Activate(__uuidof(IAudioClient), CLSCTX_ALL, nullptr, &client)) && choose(client.Get(), rate, kind); }).join();
  return good;
}

bool Direct::safe(const std::wstring &name) {
  bool good = false;
  try {
    std::thread([&] {
      Com com;
      const auto device = find(name);
      ComPtr<IAudioClient2> client;
      AudioClientProperties wish{}; wish.cbSize = sizeof wish; wish.eCategory = AudioCategory_Media;
      good = device && SUCCEEDED(device->Activate(__uuidof(IAudioClient2), CLSCTX_ALL, nullptr, &client)) && SUCCEEDED(client->SetClientProperties(&wish));
    }).join();
  } catch (...) {}
  return good;
}
