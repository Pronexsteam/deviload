// cl /std:c++20 /O2 /EHsc tests\direct.cpp src\direct_win.cpp ole32.lib avrt.lib : which rates the usual device takes past the
// mixer, and half a second of silence through it. With "look" only asks. Does nothing while anything else can be heard.
#define NOMINMAX
#include "../src/direct.h"
#include <windows.h>
#include <mmdeviceapi.h>
#include <endpointvolume.h>
#include <wrl/client.h>
#include <atomic>
#include <chrono>
#include <cstdio>
#include <cstring>
using Microsoft::WRL::ComPtr;
int main(int count, char **words) {
  CoInitializeEx(nullptr, COINIT_MULTITHREADED);
  float loudest = 0;
  { ComPtr<IMMDeviceEnumerator> all; ComPtr<IMMDevice> device; ComPtr<IAudioMeterInformation> meter;
    CoCreateInstance(__uuidof(MMDeviceEnumerator), nullptr, CLSCTX_ALL, IID_PPV_ARGS(&all)); all->GetDefaultAudioEndpoint(eRender, eMultimedia, &device); device->Activate(__uuidof(IAudioMeterInformation), CLSCTX_ALL, nullptr, &meter);
    for (int n = 0; n < 60; n++) { float now = 0; meter->GetPeakValue(&now); loudest = std::max(loudest, now); Sleep(25); } }
  printf("heard on the device now: %.5f\n", loudest);
  for (int rate : {44100, 48000, 88200, 96000, 176400, 192000}) printf("%d %s\n", rate, Direct::takes({}, rate) ? "yes" : "no");
  if ((count > 1 && !strcmp(words[1], "look")) || loudest > 0) return 0;
  for (int rate : {44100, 48000, 96000}) {
    if (!Direct::takes({}, rate)) continue;
    Direct way; std::string why; std::atomic<int> sent{0}, asked{0}; std::atomic<double> least{9}, most{0};
    const auto at = std::chrono::steady_clock::now();
    const bool good = way.start({}, rate, [&](dsp::Frame *to, int n, double late) { if (!to) return; std::memset(to, 0, n * sizeof *to); sent += n; if (asked++ > 3) { least = std::min(double(least), late); most = std::max(double(most), late); } }, why);
    const double opened = std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - at).count();
    Sleep(500); printf("%d: %s %s, %d bits, open in %.0f ms, %d samples in %d blocks, heard %.1f to %.1f ms after\n", rate, good ? "opened" : "refused", why.c_str(), way.bits(), opened, int(sent), int(asked), least * 1000, most * 1000);
  }
}
