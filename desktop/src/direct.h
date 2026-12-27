// Straight to the device, past the mixer of Windows: the song's own rate, and at full volume its own bits.
// While it plays nobody else can use that device, so it is let go the moment nothing plays.
#pragma once
#include "dsp.h"
#include <functional>
#include <memory>
#include <string>

class Direct {
  struct Works;
  std::unique_ptr<Works> works;
public:
  /// Fills so many samples; `late`: in how many seconds the last of them will be heard.
  using Render = std::function<void(dsp::Frame *, int, double late)>;
  Direct();
  ~Direct();
  /// `device`: the system's name of it, empty for the usual one. Tells in `trouble` why not.
  bool start(const std::wstring &device, int rate, Render render, std::string &trouble);
  int bits() const;                  // how deep the device takes a sample
  static bool takes(const std::wstring &device, int rate);
  /// Whether the device lets a stream of the mixer be set up. Qt ends the whole program when it does not, so it is asked first.
  static bool safe(const std::wstring &device);
};
