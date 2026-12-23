// What macOS and Linux share behind System: a card of the playing song and the media keys, each in its own way.
#pragma once
#include <QString>
#include <functional>
#include <memory>

struct DeskCard {
  virtual ~DeskCard() = default;
  virtual void show(const QString &title, const QString &artist, const QString &image, bool playing) = 0;
  virtual void silent() = 0;
  virtual void progress(double) {}
  /// `pressed` gets "play", "pause", "next" or "back" on the player's own thread.
  static std::unique_ptr<DeskCard> make(std::function<void(const char *)> pressed);
};
