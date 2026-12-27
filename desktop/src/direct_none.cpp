// Only Windows has a mixer that is worth going around.
#include "direct.h"
struct Direct::Works {};
Direct::Direct() = default;
Direct::~Direct() = default;
int Direct::bits() const { return 0; }
bool Direct::start(const std::wstring &, int, Render, std::string &trouble) { trouble = "only on Windows"; return false; }
bool Direct::takes(const std::wstring &, int) { return false; }
bool Direct::safe(const std::wstring &) { return true; }
