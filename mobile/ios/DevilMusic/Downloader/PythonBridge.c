// The embedded interpreter for yt-dlp, set up as CPython's iOS guide describes (Doc/using/ios.rst and its testbed):
// an isolated configuration with PYTHONHOME in the app bundle, UTF-8 mode, unbuffered output. Bytecode is written
// to the Caches folder (the bundle is read-only and signed), and the app keeps its own signal handlers.
#include "PythonBridge.h"

#ifdef __APPLE__
#include <Python/Python.h>
#else  // Android includes this file from mobile/android/python/bridge.c
#include <Python.h>
#endif
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static pthread_mutex_t start_lock = PTHREAD_MUTEX_INITIALIZER;
static int running = 0;
static char *start_failure = NULL;

static char *copy_text(const char *text) { return strdup(text ? text : ""); }

/// The raised exception as "Type: message", clearing it.
static char *python_error(void) {
    PyObject *raised = PyErr_GetRaisedException();
    if (raised == NULL) return copy_text("Python error");
    char *result = NULL;
    PyObject *text = PyObject_Str(raised);
    const char *message = text ? PyUnicode_AsUTF8(text) : NULL;
    const char *name = Py_TYPE(raised)->tp_name;
    if (message == NULL) PyErr_Clear();
    size_t length = strlen(name ? name : "Error") + strlen(message ? message : "") + 3;
    result = malloc(length);
    if (result) snprintf(result, length, "%s: %s", name ? name : "Error", message ? message : "");
    Py_XDECREF(text);
    Py_DECREF(raised);
    return result ? result : copy_text("Python error");
}

static char *status_error(PyStatus status, const char *fallback) {
    return copy_text(status.err_msg ? status.err_msg : fallback);
}

static char *start_locked(const char *home, const char *app, const char *cache) {
    PyPreConfig preconfig;
    PyPreConfig_InitIsolatedConfig(&preconfig);
    preconfig.utf8_mode = 1;
    PyStatus status = Py_PreInitialize(&preconfig);
    if (PyStatus_Exception(status)) return status_error(status, "Python did not pre-initialize");

    PyConfig config;
    PyConfig_InitIsolatedConfig(&config);
    config.buffered_stdio = 0;
    config.write_bytecode = 1;
    config.install_signal_handlers = 0;
    status = PyConfig_SetBytesString(&config, &config.home, home);
    if (!PyStatus_Exception(status)) status = PyConfig_SetBytesString(&config, &config.pycache_prefix, cache);
    if (!PyStatus_Exception(status)) status = PyConfig_Read(&config);
    if (PyStatus_Exception(status)) {
        PyConfig_Clear(&config);
        return status_error(status, "Python could not be configured");
    }
    status = Py_InitializeFromConfig(&config);
    PyConfig_Clear(&config);
    if (PyStatus_Exception(status)) return status_error(status, "Python did not start");

    char *failure = NULL;
    PyObject *path = PySys_GetObject("path");
    PyObject *folder = PyUnicode_DecodeFSDefault(app);
    if (path == NULL || folder == NULL || PyList_Insert(path, 0, folder) != 0) failure = python_error();
    Py_XDECREF(folder);
    if (failure == NULL) {
        PyObject *module = PyImport_ImportModule("deviload_bridge");
        if (module == NULL) failure = python_error();
        Py_XDECREF(module);
    }
    // Other threads take the GIL with PyGILState_Ensure from here on.
    PyEval_SaveThread();
    return failure;
}

char *dm_python_start(const char *home, const char *app, const char *cache) {
    pthread_mutex_lock(&start_lock);
    char *answer = NULL;
    if (start_failure != NULL) {
        answer = copy_text(start_failure);
    } else if (!running) {
        char *failure = start_locked(home, app, cache);
        if (failure != NULL) {
            start_failure = copy_text(failure);
            answer = failure;
        } else {
            running = 1;
        }
    }
    pthread_mutex_unlock(&start_lock);
    return answer;
}

char *dm_python_call(const char *function, const char *argument) {
    pthread_mutex_lock(&start_lock);
    int ready = running;
    pthread_mutex_unlock(&start_lock);
    if (!ready) return copy_text("{\"ok\": false, \"error\": \"Python is not running\"}");

    PyGILState_STATE gil = PyGILState_Ensure();
    char *answer = NULL;
    PyObject *module = PyImport_ImportModule("deviload_bridge");
    if (module != NULL) {
        PyObject *result = PyObject_CallMethod(module, "call", "ss", function, argument);
        if (result != NULL) {
            const char *text = PyUnicode_AsUTF8(result);
            if (text != NULL) answer = copy_text(text);
            Py_DECREF(result);
        }
        Py_DECREF(module);
    }
    if (answer == NULL) {
        // deviload_bridge.call never raises; this is an interpreter fault. Its words are logged, not shown.
        char *error = python_error();
        fprintf(stderr, "deviload_bridge: %s\n", error);
        free(error);
        answer = copy_text("{\"ok\": false, \"error\": \"yt-dlp stopped unexpectedly\"}");
    }
    PyGILState_Release(gil);
    return answer;
}
