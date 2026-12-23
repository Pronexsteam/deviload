// FFmpeg as it comes with Qt: the same libraries that are already beside the program, so nothing is added to it.
// They are opened while the program runs. A computer where they are missing or of another age keeps Qt's own player.
#pragma once
extern "C" {
#include "libavcodec/avcodec.h"
#include "libavformat/avformat.h"
#include "libavutil/opt.h"
#include "libswresample/swresample.h"
}
#include <QCoreApplication>
#include <QDir>
#include <QFileInfo>
#include <QLibrary>
#include <QLibraryInfo>

struct FF {
#define FF_ALL(one) \
  one(format, avformat_version) one(format, avformat_alloc_context) one(format, avformat_open_input) one(format, avformat_close_input) \
  one(format, avformat_find_stream_info) one(format, av_find_best_stream) one(format, av_read_frame) one(format, avformat_seek_file) \
  one(codec, avcodec_version) one(codec, avcodec_find_decoder) one(codec, avcodec_alloc_context3) one(codec, avcodec_free_context) \
  one(codec, avcodec_parameters_to_context) one(codec, avcodec_open2) one(codec, avcodec_send_packet) one(codec, avcodec_receive_frame) \
  one(codec, avcodec_flush_buffers) one(codec, av_packet_alloc) one(codec, av_packet_free) one(codec, av_packet_unref) \
  one(util, avutil_version) one(util, av_frame_alloc) one(util, av_frame_free) one(util, av_frame_unref) one(util, av_dict_set) one(util, av_dict_free) \
  one(util, av_strerror) one(util, av_log_set_level) one(util, av_channel_layout_default) one(util, av_channel_layout_uninit) one(util, av_channel_layout_compare) \
  one(util, av_channel_layout_copy) one(util, av_get_bytes_per_sample) \
  one(swr, swresample_version) one(swr, swr_alloc_set_opts2) one(swr, swr_init) one(swr, swr_free) one(swr, swr_convert) one(swr, swr_get_out_samples)
#define FF_ONE(where, name) decltype(&::name) name = nullptr;
  FF_ALL(FF_ONE)
#undef FF_ONE
  bool ready = false;
  QString trouble;

  static FF &it() { static FF one; return one; }

private:
  /// Beside the program, where Qt keeps its own, and wherever the system looks.
  static bool open(QLibrary &into, const QString &name, int age) {
    const QString here = QCoreApplication::applicationDirPath();
    for (const QString &folder : {here, here + "/../Frameworks", here + "/../lib", here + "/lib", QLibraryInfo::path(QLibraryInfo::LibrariesPath), QLibraryInfo::path(QLibraryInfo::BinariesPath), QString()}) {
#ifdef Q_OS_WIN
      const QString file = QString("%1-%2").arg(name).arg(age);
      const QString path = folder.isEmpty() ? file : folder + "/" + file + ".dll";
#elif defined(Q_OS_MACOS)
      const QString file = QString("lib%1.%2.dylib").arg(name).arg(age);
      const QString path = folder.isEmpty() ? file : folder + "/" + file;
#else
      const QString file = QString("lib%1.so.%2").arg(name).arg(age);
      const QString path = folder.isEmpty() ? file : folder + "/" + file;
#endif
      if (!folder.isEmpty() && !QFileInfo::exists(path)) continue;
      into.setFileName(path);
      into.setLoadHints(QLibrary::PreventUnloadHint);
      if (into.load()) return true;
    }
    return false;
  }
  FF() {
    // In the order of who needs whom.
    static QLibrary util, swr, codec, format;
    if (!open(util, "avutil", LIBAVUTIL_VERSION_MAJOR)) { trouble = "avutil: " + util.errorString(); return; }
    if (!open(swr, "swresample", LIBSWRESAMPLE_VERSION_MAJOR)) { trouble = "swresample: " + swr.errorString(); return; }
    if (!open(codec, "avcodec", LIBAVCODEC_VERSION_MAJOR)) { trouble = "avcodec: " + codec.errorString(); return; }
    if (!open(format, "avformat", LIBAVFORMAT_VERSION_MAJOR)) { trouble = "avformat: " + format.errorString(); return; }
#define FF_ONE(where, name) name = reinterpret_cast<decltype(&::name)>(where.resolve(#name)); if (!name) { trouble = QString("no ") + #name; return; }
    FF_ALL(FF_ONE)
#undef FF_ONE
    // The shape of its data belongs to one major version.
    if (AV_VERSION_MAJOR(avformat_version()) != LIBAVFORMAT_VERSION_MAJOR || AV_VERSION_MAJOR(avcodec_version()) != LIBAVCODEC_VERSION_MAJOR
        || AV_VERSION_MAJOR(avutil_version()) != LIBAVUTIL_VERSION_MAJOR || AV_VERSION_MAJOR(swresample_version()) != LIBSWRESAMPLE_VERSION_MAJOR) { trouble = "another version"; return; }
    ready = true;
  }
};
