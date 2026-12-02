// The app's embedded Python (BeeWare's Python.xcframework), as Swift calls it: started once, then one function of
// deviload_bridge.py at a time per calling thread. Swift sees only these C functions (the bridging header); the
// Python headers stay inside PythonBridge.c.
#ifndef DEVIL_MUSIC_PYTHON_BRIDGE_H
#define DEVIL_MUSIC_PYTHON_BRIDGE_H

/// Starts the interpreter with its standard library under `home` (the bundle's python folder), `app` on sys.path
/// and compiled modules cached under `cache`. NULL when it runs (also on later calls), else why it could not start
/// (free it). Safe to call from any thread.
char *dm_python_start(const char *home, const char *app, const char *cache);

/// Calls deviload_bridge.call(function, argument) under the GIL from any thread and returns its JSON answer (free
/// it). Never NULL: a failure inside Python is a JSON object with "ok": false.
char *dm_python_call(const char *function, const char *argument);

#endif
