// What Windows is asked for from outside the window: other programs answer there, the taskbar and the media service, and one that
// does not answer must not stop the window. The errands are done one after another in a thread of their own.
#pragma once
#include <windows.h>
#include <dbghelp.h>
#include <tlhelp32.h>
#include <condition_variable>
#include <cstdio>
#include <deque>
#include <functional>
#include <memory>
#include <mutex>
#include <string>
#include <thread>
#include <vector>

class Errands {
  struct One { int kind; std::function<void()> work; };
  struct Line { std::mutex lock; std::condition_variable wake; std::deque<One> all; bool over = false, idle = true; };
  std::shared_ptr<Line> line = std::make_shared<Line>();
public:
  Errands() {
    std::thread([line = line] {
      const HRESULT got = CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);
      // For checks: with DEVILMUSIC_STUCK Windows never answers.
      if (GetEnvironmentVariableW(L"DEVILMUSIC_STUCK", nullptr, 0)) Sleep(INFINITE);
      for (;;) {
        One one;
        {
          std::unique_lock guard(line->lock);
          line->idle = line->all.empty(); line->wake.notify_all();
          line->wake.wait(guard, [&] { return line->over || !line->all.empty(); });
          if (line->all.empty()) break;
          line->idle = false; one = std::move(line->all.front()); line->all.pop_front();
        }
        try { one.work(); } catch (...) {}
      }
      if (SUCCEEDED(got)) CoUninitialize();
    }).detach();
  }
  /// Of errands of one kind only the last is worth doing; those of kind 0 are all done.
  void ask(int kind, std::function<void()> work) {
    { std::lock_guard guard(line->lock); if (kind) std::erase_if(line->all, [&](const One &one) { return one.kind == kind; }); line->all.push_back({kind, std::move(work)}); }
    line->wake.notify_all();
  }
  /// The end of the program waits for them a moment, not longer.
  ~Errands() {
    std::unique_lock guard(line->lock);
    line->over = true; line->wake.notify_all();
    line->wake.wait_for(guard, std::chrono::milliseconds(400), [&] { return line->idle && line->all.empty(); });
  }
};

/// When Windows calls the window frozen, where each thread stands is written to a file beside the library: names of functions only.
/// It stays on the computer. The window is not woken for this.
inline void watchFreeze(HWND window, std::wstring file) {
  std::thread([window, file = std::move(file)] {
    bool told = false;
    while (IsWindow(window)) {
      Sleep(2000);
      if (!IsHungAppWindow(window)) { told = false; continue; }
      if (told) continue;
      told = true;
      const HANDLE self = GetCurrentProcess(); const DWORD own = GetCurrentThreadId(), first = GetWindowThreadProcessId(window, nullptr);
      std::vector<DWORD> threads{first};
      if (const HANDLE list = CreateToolhelp32Snapshot(TH32CS_SNAPTHREAD, 0); list != INVALID_HANDLE_VALUE) {
        THREADENTRY32 one{sizeof one};
        for (BOOL more = Thread32First(list, &one); more; more = Thread32Next(list, &one)) if (one.th32OwnerProcessID == GetCurrentProcessId() && one.th32ThreadID != own && one.th32ThreadID != first) threads.push_back(one.th32ThreadID);
        CloseHandle(list);
      }
      SymSetOptions(SYMOPT_UNDNAME | SYMOPT_DEFERRED_LOADS | SYMOPT_FAIL_CRITICAL_ERRORS);
      SymInitializeW(self, nullptr, TRUE);
      std::string text;
      for (const DWORD id : threads) {
        const HANDLE thread = OpenThread(THREAD_SUSPEND_RESUME | THREAD_GET_CONTEXT | THREAD_QUERY_INFORMATION, FALSE, id);
        if (!thread) continue;
        // While a thread stands still nothing is allocated here: it may hold the lock of the heap.
        DWORD64 steps[48]; int many = 0;
        alignas(16) CONTEXT at{}; at.ContextFlags = CONTEXT_FULL;
        if (SuspendThread(thread) != DWORD(-1)) {
          if (GetThreadContext(thread, &at)) {
            while (many < 48 && at.Rip) {
              steps[many++] = at.Rip;
              DWORD64 base = 0; const auto entry = RtlLookupFunctionEntry(at.Rip, &base, nullptr);
              SIZE_T read = 0;
              if (!entry) { DWORD64 back = 0; if (!ReadProcessMemory(self, reinterpret_cast<void *>(at.Rsp), &back, 8, &read)) break; at.Rip = back; at.Rsp += 8; continue; }
              void *data = nullptr; DWORD64 frame = 0;
              RtlVirtualUnwind(UNW_FLAG_NHANDLER, base, at.Rip, entry, &at, &data, &frame, nullptr);
            }
          }
          ResumeThread(thread);
        }
        CloseHandle(thread);
        text += id == first ? "WINDOW\n" : "thread\n";
        for (int n = 0; n < many; n++) {
          HMODULE module = nullptr; char path[MAX_PATH] = "?"; char line[700];
          if (GetModuleHandleExA(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT, reinterpret_cast<LPCSTR>(steps[n]), &module)) GetModuleFileNameA(module, path, MAX_PATH);
          const char *name = strrchr(path, '\\'); name = name ? name + 1 : path;
          alignas(SYMBOL_INFO) char room[sizeof(SYMBOL_INFO) + 400]{}; auto *symbol = reinterpret_cast<SYMBOL_INFO *>(room);
          symbol->SizeOfStruct = sizeof(SYMBOL_INFO); symbol->MaxNameLen = 399; DWORD64 beyond = 0;
          const bool known = SymFromAddr(self, steps[n], &beyond, symbol);
          snprintf(line, sizeof line, "  %s+0x%llx %s\n", name, module ? steps[n] - reinterpret_cast<DWORD64>(module) : steps[n], known ? symbol->Name : "");
          text += line;
        }
      }
      SymCleanup(self);
      if (std::FILE *to = _wfopen(file.c_str(), L"wb")) { SYSTEMTIME now; GetLocalTime(&now); fprintf(to, "Deviload %s, %04d-%02d-%02d %02d:%02d\n", APP_VERSION, now.wYear, now.wMonth, now.wDay, now.wHour, now.wMinute); fwrite(text.data(), 1, text.size(), to); fclose(to); }
    }
  }).detach();
}
