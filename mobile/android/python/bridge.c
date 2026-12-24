// The door between Kotlin (data/PythonEngine.kt) and the embedded Python. The interpreter itself is set up and
// called by the same code as on the iPhone. Built by tools/python.sh into libdeviload_python.so.
#include <jni.h>

#include "../../ios/DevilMusic/Downloader/PythonBridge.c"

static jstring java_text(JNIEnv *env, char *text) {
    if (text == NULL) return NULL;
    // Every answer of deviload_bridge.py is plain ASCII. Words of the interpreter itself may not be, and
    // NewStringUTF refuses what is not its own kind of UTF-8.
    for (char *at = text; *at; at++) if ((unsigned char)*at > 0x7E) *at = '?';
    jstring result = (*env)->NewStringUTF(env, text);
    free(text);
    return result;
}

/// Starts the interpreter. The answer is null, or what went wrong.
JNIEXPORT jstring JNICALL Java_com_pronexsteam_devilmusic_data_PythonEngine_start(JNIEnv *env, jobject self, jstring home, jstring app, jstring cache) {
    (void)self;
    const char *h = (*env)->GetStringUTFChars(env, home, NULL);
    const char *a = (*env)->GetStringUTFChars(env, app, NULL);
    const char *c = (*env)->GetStringUTFChars(env, cache, NULL);
    char *failure = h && a && c ? dm_python_start(h, a, c) : copy_text("no memory");
    if (h) (*env)->ReleaseStringUTFChars(env, home, h);
    if (a) (*env)->ReleaseStringUTFChars(env, app, a);
    if (c) (*env)->ReleaseStringUTFChars(env, cache, c);
    return java_text(env, failure);
}

/// Runs deviload_bridge.call(name, argument). Both are ASCII (JSON with \u escapes), the answer is too.
JNIEXPORT jstring JNICALL Java_com_pronexsteam_devilmusic_data_PythonEngine_run(JNIEnv *env, jobject self, jstring name, jstring argument) {
    (void)self;
    const char *n = (*env)->GetStringUTFChars(env, name, NULL);
    const char *a = (*env)->GetStringUTFChars(env, argument, NULL);
    char *answer = n && a ? dm_python_call(n, a) : copy_text("{\"ok\": false, \"error\": \"no memory\"}");
    if (n) (*env)->ReleaseStringUTFChars(env, name, n);
    if (a) (*env)->ReleaseStringUTFChars(env, argument, a);
    return java_text(env, answer);
}
