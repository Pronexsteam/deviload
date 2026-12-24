# Devil Music for Android

A native app: Kotlin and Jetpack Compose on the same Rust core as the iPhone app (`mobile/core`). Android 8 and newer, 64-bit ARM.

## Build

1. The core for Android: `cargo rustc --release --lib --crate-type cdylib --target aarch64-linux-android` in `mobile/core`, with the clang of NDK 28 or newer as the linker.
2. `bash tools/bindings.sh <cargo wrapper> <cargo target folder>` makes the Kotlin interface of the core and puts the stripped library into the app. Neither is kept in git.
3. `python tools/strings.py` collects the translations. The iPhone app's are shared, Android's own are in `tools/strings-android.json`.
4. `gradle :app:assembleTrial` builds an app that installs beside the released one.

`gradle :app:assembleRelease` signs with the key named by `ANDROID_KEYSTORE_FILE`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS` and `ANDROID_KEY_PASSWORD`.

## Layout

- `player/Playback.kt`: the queue and two players that take turns for crossfades and DJ mixes. `PlaybackService.kt` shows it in the shade and on headphones.
- `player/Clip.kt`: the music video and the Canvas loop, silent and led by the song's clock.
- `ui/`: `Root` (tabs, mini player, the rising full player, pages over everything), `Pages`, `Lists`, `Player`, `LyricsPage`, `LooksPage`, `WrappedPage`, `Sheets`.
- `data/LocalFiles.kt`: the listener's own files. `data/Looks.kt`: looks of the player, the same file as on the iPhone. `data/Ear.kt`: ten seconds of the microphone for recognition.
- `update/Updates.kt`: updates inside the app, from the releases of Pronexsteam/DevilMusic.
- `ui/Signs.kt` is made by `tools/signs.py` from the player's icons.

## Tests

`gradle :app:testDebugUnitTest`. With `CORE_FOLDER` (a folder with the core built for the computer) and `SHOTS` (a folder for pictures) `ScreensTest` also draws the real screens. `HomeTest` with `SOUND=1` asks for the home of somebody new and fails if a shelf follows a country. `ScreensTestEnglish` with `DEMO` takes the pictures of the README.
