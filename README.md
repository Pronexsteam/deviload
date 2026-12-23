<div align="center">

<img src="docs/icon.webp" alt="Deviload" width="112">

# Deviload

**Music, cinema, downloads and editing in one desktop app.**

DevilMusic · DevilCinema · Deviload · DevilFiles · DevilCut · DevilConvert
<br>
Built with Qt and Rust · Windows, macOS and Linux · English, Russian and Spanish

<p>
<a href="https://github.com/Pronexsteam/deviload/releases/download/v2.20.2/Deviload-2.20.2-setup.exe"><img src="docs/downloads/windows.svg" width="264" alt="Windows download"></a>
<a href="https://github.com/Pronexsteam/deviload/releases/download/v2.20.2/Deviload-2.20.2-macos.zip"><img src="docs/downloads/macos.svg" width="264" alt="macOS download"></a>
<a href="#install-on-linux"><img src="docs/downloads/linux.svg" width="264" alt="Linux download"></a>
<br>
<a href="https://github.com/Pronexsteam/deviload/releases/download/devil-music-ios-v1.0.0/Devil-Music-native-unsigned.ipa"><img src="docs/downloads/iphone.svg" width="264" alt="Devil Music for iPhone"></a>
<a href="https://github.com/Pronexsteam/DevilMusic/releases/download/v0.0.18/Devil-Music-0.0.18-android.apk"><img src="docs/downloads/android.svg" width="264" alt="Devil Music for Android"></a>
</p>

Desktop: **2.20.2** · iPhone: **1.0.0**, [how to install](#install-on-iphone) · Android: **0.0.18 preview**

<p>
<a href="https://github.com/Pronexsteam/deviload/releases/latest"><img src="https://img.shields.io/github/v/release/Pronexsteam/deviload?style=for-the-badge&amp;label=Release&amp;logo=github&amp;logoColor=white&amp;color=e8284c&amp;labelColor=161b22" height="48" alt="Latest release"></a>
<a href="https://github.com/Pronexsteam/deviload/releases"><img src="https://img.shields.io/github/downloads/Pronexsteam/deviload/total?style=for-the-badge&amp;label=Downloads&amp;logo=github&amp;logoColor=white&amp;color=e8284c&amp;labelColor=161b22" height="48" alt="Total release downloads"></a>
<a href="https://github.com/Pronexsteam/deviload"><img src="https://img.shields.io/github/stars/Pronexsteam/deviload?style=for-the-badge&amp;label=Stars&amp;logo=github&amp;logoColor=white&amp;color=e8284c&amp;labelColor=161b22" height="48" alt="GitHub stars"></a>
<br>
<a href="https://github.com/Pronexsteam/deviload/actions/workflows/ci.yml"><img src="https://img.shields.io/github/actions/workflow/status/Pronexsteam/deviload/ci.yml?style=for-the-badge&amp;label=Checks&amp;logo=githubactions&amp;logoColor=white&amp;labelColor=161b22" height="36" alt="CI checks"></a>
</p>

<p>
<a href="https://hub.xerj.org/contributors/Pronexsteam"><img src="docs/downloads/xerj.svg" width="300" alt="Deviload on the XERJ Corpus Hub"></a>
<a href="https://ko-fi.com/pronexsteam"><img src="docs/downloads/kofi.svg" width="300" alt="Support on Ko-fi"></a>
</p>

Deviload is free. If it saves you time, a coffee helps me keep building it.

**[What is inside](#what-is-inside)** · **[Install](#installation)** · **[iPhone](#install-on-iphone)** · **[Privacy](#data-and-privacy)** · **[Report an issue](https://github.com/Pronexsteam/deviload/issues/new)**

<a href="https://youtu.be/dOUfMsEdWIU"><img src="docs/screenshots/film.webp" width="800" alt="Watch the Deviload film on YouTube"></a>

</div>

![DevilMusic in motion: the Black hole theme, the menu of sections, the main page scrolling, then a theme of your own made from a video](docs/screenshots/music-2.20-motion.webp)

Deviload is a free, open-source app for listening to music, watching videos, saving them and making clips. Six sections live in one window and work with each other: a song you play can be saved, a film you watch can be downloaded, and a finished file opens in the editor or the converter in one click.

Version 2.20 is a new app. The window is drawn by [Qt](https://www.qt.io) and the work is done by a helper written in Rust. There is no browser inside.

## What is inside

### DevilMusic

Search and play the YouTube Music catalog without an account or a subscription.

- **Lyrics** word by word where the timing is known, with a translation, over the music video or floating on your desktop.
- **Songs that meet on the beat.** DJ mix brings the next song in at the same tempo. A voice DJ can say a line in between, in English or Russian.
- **Dive into a song:** full screen worlds that move with the sound.
- **Your music comes along:** playlists from Spotify and YouTube by link, or your likes and playlists after you sign in.
- **Name that song** from a file, and on Windows also from the microphone or from what the computer is playing.
- **More places to listen:** a mini player you can resize, a remote on your phone, casting to a TV or a speaker, and a room where friends hear the same second of the same song, slowed or sped up together if the host wants it.
- **Offline songs,** your own music folders, an equalizer, a sleep timer, Last.fm, ListenBrainz and Discord.
- **13 themes** drawn for this version, from a black hole to a snowy forest, and one more for your own photo or video.

![Six of the themes: Black hole, Glow, Rain, Depth, Vinyl and Noon](docs/screenshots/themes-2.20.webp)

### DevilCinema

YouTube without the noise. Continue watching, watch later, channels you follow, chapters, subtitles, speed and quality up to 4K. Sponsor segments are skipped, and the film can stay in a small window while you do something else. What you watch is remembered only on your computer.

The search suggests words while you type, and any video can be shared from the moment you are at. If YouTube wants a sign-in for a video, the button is right on the screen.

![DevilCinema: a film with its chapters and similar videos beside it](docs/screenshots/cinema-2.20.webp)

### Deviload

Paste a link from YouTube, TikTok, Instagram, VK or thousands of other sites that [yt-dlp](https://github.com/yt-dlp/yt-dlp) supports.

- Video up to the best quality there is, or only the sound as MP3, FLAC, WAV or Opus.
- Whole playlists or some of their videos, a piece of a video, chapters as separate files, subtitles, live streams.
- **Follow** a channel, a playlist or an artist, and new things download by themselves.
- **Sync a playlist:** it becomes a collection with its own link, and one press brings only what is missing.
- Pause, resume, a speed limit, and a start at the time you choose.
- A Sign in button on the task when a site asks for it.

![Deviload: a pasted link with its picture, the size of every quality and the finished downloads](docs/screenshots/downloads-2.20.webp)

### DevilFiles

Everything you saved in one place, with search, sorting, favorites, collections and tags. It finds duplicates, plays any file, and sends files to your phone and back with a QR code.

### DevilCut

Cut and join clips on a timeline, add text, music, transitions and looks. It can put the cuts on the beats of the song or cut the pauses out of speech. Save as MP4, WebM, GIF or sound, for YouTube, stories or a square post.

![DevilCut: two clips on the timeline, the preview and the sound settings](docs/screenshots/cut-2.20.webp)

### DevilConvert

Drop videos, music, photos or a whole folder. Choose what the file is for, or set the format, quality and size limit yourself. The picture before and after is shown side by side, with the size it will have. The originals never change.

![DevilConvert: the picture before and after, and the choices for the new file](docs/screenshots/convert-2.20.webp)

## Latest update

**2.20 is a complete rewrite.** Your likes, playlists, downloads and queue come over by themselves at the first start, and the installer replaces the old version. A few parts of the old app are not here yet. The [2.20.1 release notes](.github/release-notes/v2.20.1.md) list them. If you need one of them today, stay on [2.19.0](https://github.com/Pronexsteam/deviload/releases/tag/v2.19.0).

## Installation

| System | File | |
|---|---|---|
| Windows 10 and 11, x64 | `Deviload-<version>-setup.exe` or `Deviload-<version>-windows-x64-portable.zip` | [How to install](#install-on-windows) |
| macOS 13 or newer, Apple silicon and Intel | `Deviload-<version>-macos.zip` | [How to install](#install-on-macos) |
| Linux x86_64 | `Deviload-<version>-x86_64.AppImage` or `Deviload-<version>-amd64.deb` | [How to install](#install-on-linux) |
| iPhone, iOS 16 or newer | `.ipa` from the [iPhone release](https://github.com/Pronexsteam/deviload/releases/tag/devil-music-ios-v1.0.0) | [How to install](#install-on-iphone) |
| Android 8 or newer | `.apk` from [Devil Music](https://github.com/Pronexsteam/DevilMusic) | [About it](#devil-music-on-android) |

All desktop files are on the [latest release](https://github.com/Pronexsteam/deviload/releases/latest). They bring yt-dlp, FFmpeg and Deno along, so there is nothing else to install.

## Install on Windows

Run `Deviload-<version>-setup.exe`. It installs for the current user and needs no administrator rights. If you have an older Deviload, it is replaced and your library stays.

The build is not signed yet, so Windows may show a blue SmartScreen window. Press **More info**, then **Run anyway**.

The portable zip needs no installation. Unpack it and start `deviload.exe`. It tells you about new versions but does not update itself.

## Install on macOS

1. Download `Deviload-<version>-macos.zip`, open it and move `Deviload.app` to Applications.
2. The app is not signed with an Apple Developer ID. Before the first start run this in Terminal:

```sh
xattr -cr /Applications/Deviload.app
```

3. Open Deviload. Later versions install from inside the app.

## Install on Linux

The AppImage runs on most systems and updates itself from inside the app:

```sh
chmod +x Deviload-<version>-x86_64.AppImage
./Deviload-<version>-x86_64.AppImage
```

On Ubuntu 22.04, Debian 12 and newer you can install the package instead. To update it, install the new one the same way:

```sh
sudo apt install ./Deviload-<version>-amd64.deb
```

The sign-in windows need WebKitGTK. The package installs it by itself. For the AppImage install `libwebkit2gtk-4.1-0` if you want to sign in. Everything else works without it.

## Install on iPhone

Devil Music for iPhone plays music from YouTube Music and saves videos and sound by link. It is not in the App Store. You install it from a Windows PC or a Mac with [Sideloadly](https://sideloadly.io) and your own Apple ID. A free Apple ID is enough.

![Devil Music for iPhone: an artist, an album, the queue, a download by link and the listening stats](docs/screenshots/iphone-1.0.webp)

You need an iPhone with iOS 16 or newer, a cable and a computer.

1. Download the `.ipa` file from the [iPhone release](https://github.com/Pronexsteam/deviload/releases/tag/devil-music-ios-v1.0.0).
2. Install Sideloadly from [sideloadly.io](https://sideloadly.io). Only use this address. On Windows it also needs iTunes and iCloud from Apple's website, not from the Microsoft Store. The links are on the Sideloadly page.
3. Connect the iPhone with the cable, unlock it and tap Trust.
4. Drop the `.ipa` file into Sideloadly, enter your Apple ID and press Start. If you don't want to use your main Apple ID, use a second one.
5. On the iPhone open Settings, General, VPN & Device Management. Tap your Apple ID and trust it.
6. Open Settings, Privacy & Security, Developer Mode. Turn it on and restart the iPhone.
7. Open Devil Music.

### Good to know

- With a free Apple ID the app works for 7 days. Then install it again the same way, over the old one. Don't delete the app first, or its library and downloads go with it.
- Sideloadly can renew the app for you while the computer is on and sees the iPhone.
- A free Apple ID allows 3 apps installed this way on one iPhone.
- With a paid Apple Developer account the app works for up to a year.

### Bring your library from the computer

You need Deviload 2.20 or newer, and both devices on the same Wi-Fi.

1. On the computer open Library in DevilMusic and press Sync with iPhone.
2. On the iPhone open Settings in Devil Music, tap Sync with Computer and scan the code.

The code works once and for ten minutes.

## Devil Music on Android

A **native Android preview** brings the player to phones and tablets. Discover music, keep a queue, turn the picture disc and switch to lyrics in a layout that adapts to portrait and landscape.

[**Visit Devil Music →**](https://github.com/Pronexsteam/DevilMusic) · [**Download the Android APK →**](https://github.com/Pronexsteam/DevilMusic/releases/download/v0.0.18/Devil-Music-0.0.18-android.apk)

![Devil Music Android on a tablet with a real album cover](docs/screenshots/devil-music-android.png)

Android 8.0 or newer is required. This is a preview with its own app data and GPL-3.0-or-later license; desktop Deviload stays MIT-licensed. Library transfer uses an explicit file, not automatic account sync. Word-level lyrics depend on available timing data. The Android download is separate from Deviload's desktop updater. Version 0.0.18 and newer check GitHub for updates while the app is open; Android asks you to confirm installation. Install over your existing preview to keep its library and settings.

## Data and privacy

Deviload has no telemetry, no account of its own and no server of its own.

**Where your things are.** The library, the queue, sign-ins and settings are in the `DevilMusic` folder: `%LOCALAPPDATA%\DevilMusic` on Windows, `~/Library/Application Support/DevilMusic` on macOS and `~/.local/share/DevilMusic` on Linux. The folder of Deviload 2.19 and older is read once to bring your music over, and is not changed.

**What it talks to:**

- YouTube and YouTube Music for the catalog, music, videos and covers, and the sites whose links you paste.
- LRCLIB, Better Lyrics and Unison for lyrics. They get the title, the artist and the length of the song. MyMemory translates the lines when you ask for a translation.
- SponsorBlock for segments to skip.
- Apple Music, Spotify's picture servers and a community catalog for moving covers.
- Shazam's recognition service, only for Name that song and for timing lyrics to the recording. It gets a fingerprint of a few seconds of sound. The sound itself never leaves the computer.
- ListenBrainz, Last.fm and Discord, only if you turn them on.
- GitHub for new versions of Deviload and yt-dlp, and for a public list of AI artists if you ask to hide them.

**Signing in** opens the site's own page in a separate window. Deviload keeps only the session of that site on your computer and uses it to read your lists, to download, and to open a video or a song that YouTube does not give to guests. It never sees your password.

**The phone remote, file transfer and iPhone sync** work over your local network and only while they are open. **Listen together** sends the name of the song, the position and the sound mode through a temporary Cloudflare tunnel, not the music.

**A private session** in DevilMusic keeps songs out of the history, the counters and Discord. A proxy (HTTP, HTTPS, SOCKS4 or SOCKS5) can be set in Settings.

## Build from source

You need Rust, CMake, Ninja, Qt 6.9 or newer with Qt Multimedia and Qt Shader Tools, and a C++ compiler: Visual Studio Build Tools on Windows, Xcode Command Line Tools on macOS, GCC on Linux.

```sh
# the helper
cargo build --manifest-path src-tauri/Cargo.toml --locked --release --features music-core --example music-core
# the app
cmake -S desktop -B build -G Ninja -DCMAKE_BUILD_TYPE=Release
cmake --build build --parallel
```

`scripts/fetch-tools.ps1`, `scripts/fetch-tools-macos.sh` and `scripts/fetch-tools-linux.sh` bring yt-dlp, FFmpeg and Deno into `bin`. The scripts in `desktop/desk` put the finished packages together. The full recipe for each system, with the libraries Linux needs, is in [desktop.yml](.github/workflows/desktop.yml).

| Folder | What is in it |
|---|---|
| `desktop` | the app: QML, shaders, C++ and the installer |
| `src-tauri/src` | the helper in Rust: catalog, streams, downloads, editing, converting |
| `src` | the interface of Deviload 2.19 and older |

The iPhone app has its own line of work under the tag [`devil-music-ios-v1.0.0`](https://github.com/Pronexsteam/deviload/tree/devil-music-ios-v1.0.0/mobile), folder `mobile`.

### Tests

```sh
cargo test --manifest-path src-tauri/Cargo.toml --locked --features music-core --lib
npm ci && npm run check && npm test
```

Add `-- --include-ignored` to the first line to run the tests that use FFmpeg and the network too.

### Releases

A tag like `v2.20.1` starts [release.yml](.github/workflows/release.yml). It builds the three systems, starts each build, signs the updates with the updater key and publishes the release with its update feed. Installed copies check the signature before they install anything.

## Translations

The texts of the app are written in Russian in the QML files. English and Spanish are in `desktop/lang/en.json` and `desktop/lang/es.json`, keyed by the Russian text. A better wording or a new language is welcome as a pull request.

## Team

Deviload is maintained by Samvel Avetisyan ([Pronexsteam](https://github.com/Pronexsteam)). Outside contributions arrive as pull requests and are reviewed by the maintainer.

For the services Deviload contacts and the information each feature sends, see [Data and privacy](#data-and-privacy).

## Support

Deviload is free and stays free. If it saves you time, you can buy me a coffee on [Ko-fi](https://ko-fi.com/pronexsteam); it helps me keep working on it.

## Licence

Deviload is [MIT licensed](LICENSE). It uses Qt under the LGPL v3 and the FFmpeg libraries that come with Qt under the LGPL v2.1, both as separate libraries, and ships yt-dlp (Unlicense), FFmpeg (GPL v3 build) and Deno (MIT). See [bundled licences](LICENSES/README.txt) for the details.
