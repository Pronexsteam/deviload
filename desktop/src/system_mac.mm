// The playing song for macOS: the card in Control Center and the media keys.
#include "system_unix.h"
#include <QCoreApplication>
#include <QMetaObject>
#import <AppKit/AppKit.h>
#import <MediaPlayer/MediaPlayer.h>

bool macCovered(quintptr view) { NSWindow *window = ((__bridge NSView *)reinterpret_cast<void *>(view)).window; return window && !(window.occlusionState & NSWindowOcclusionStateVisible); }

struct MacCard : DeskCard {
  std::function<void(const char *)> pressed;
  QString cover;
  MPMediaItemArtwork *art = nil;
  NSMutableArray *kept = [NSMutableArray array];

  void listen(MPRemoteCommand *command, const char *what) {
    command.enabled = YES;
    id target = [command addTargetWithHandler:^MPRemoteCommandHandlerStatus(MPRemoteCommandEvent *) {
      say(what);
      return MPRemoteCommandHandlerStatusSuccess;
    }];
    [kept addObject:@[command, target]];
  }
  void say(const char *what) { auto then = pressed; QMetaObject::invokeMethod(qApp, [then, what] { then(what); }, Qt::QueuedConnection); }
  explicit MacCard(std::function<void(const char *)> to) : pressed(std::move(to)) {
    MPRemoteCommandCenter *center = MPRemoteCommandCenter.sharedCommandCenter;
    listen(center.playCommand, "play"); listen(center.pauseCommand, "pause");
    listen(center.nextTrackCommand, "next"); listen(center.previousTrackCommand, "back");
    center.togglePlayPauseCommand.enabled = YES;
    id toggle = [center.togglePlayPauseCommand addTargetWithHandler:^MPRemoteCommandHandlerStatus(MPRemoteCommandEvent *) {
      say(MPNowPlayingInfoCenter.defaultCenter.playbackState == MPNowPlayingPlaybackStatePlaying ? "pause" : "play");
      return MPRemoteCommandHandlerStatusSuccess;
    }];
    [kept addObject:@[center.togglePlayPauseCommand, toggle]];
  }
  ~MacCard() override { for (NSArray *pair in kept) [(MPRemoteCommand *)pair[0] removeTarget:pair[1]]; silent(); }
  void show(const QString &title, const QString &artist, const QString &image, bool playing) override {
    MPNowPlayingInfoCenter *center = MPNowPlayingInfoCenter.defaultCenter;
    if (image != cover) { cover = image; art = nil; fetch(image); }
    NSMutableDictionary *card = [@{MPMediaItemPropertyTitle: title.toNSString(), MPMediaItemPropertyArtist: artist.toNSString(), MPNowPlayingInfoPropertyPlaybackRate: @(playing ? 1.0 : 0.0)} mutableCopy];
    if (art) card[MPMediaItemPropertyArtwork] = art;
    center.nowPlayingInfo = card;
    center.playbackState = playing ? MPNowPlayingPlaybackStatePlaying : MPNowPlayingPlaybackStatePaused;
  }
  void silent() override {
    MPNowPlayingInfoCenter.defaultCenter.nowPlayingInfo = nil;
    MPNowPlayingInfoCenter.defaultCenter.playbackState = MPNowPlayingPlaybackStateStopped;
  }
  // The picture comes from the network, then joins the card if the song is still the same.
  std::shared_ptr<bool> alive = std::make_shared<bool>(true);
  void fetch(const QString image) {
    if (!image.startsWith("https://")) return;
    std::weak_ptr<bool> here = alive;
    [[NSURLSession.sharedSession dataTaskWithURL:[NSURL URLWithString:image.toNSString()] completionHandler:^(NSData *data, NSURLResponse *, NSError *) {
      NSImage *picture = data ? [[NSImage alloc] initWithData:data] : nil;
      if (!picture) return;
      dispatch_async(dispatch_get_main_queue(), ^{
        if (here.expired() || image != cover) return;
        art = [[MPMediaItemArtwork alloc] initWithBoundsSize:picture.size requestHandler:^NSImage *(CGSize) { return picture; }];
        NSMutableDictionary *card = [MPNowPlayingInfoCenter.defaultCenter.nowPlayingInfo mutableCopy];
        if (card) { card[MPMediaItemPropertyArtwork] = art; MPNowPlayingInfoCenter.defaultCenter.nowPlayingInfo = card; }
      });
    }] resume];
  }
};
std::unique_ptr<DeskCard> DeskCard::make(std::function<void(const char *)> pressed) { return std::make_unique<MacCard>(std::move(pressed)); }
