//! Devil Music for iPhone. The catalog, lyrics, discovery, backups and scrobbling are the desktop app's own
//! modules, compiled unchanged from `src-tauri/src`; `shims` and `music_engine` give them the few crate items
//! they expect. Playback is new (`playback`): iOS cannot run yt-dlp or the Deno worker, so the song's audio is
//! found through YouTube's VISIONOS client and served by the desktop's local range relay (`music_audio`).
use std::path::PathBuf;
use tauri::Manager;

// Desktop modules, unchanged. Each also holds code the phone does not register (yt-dlp streams, file dialogs).
#[path = "../../../src-tauri/src/cookies.rs"]
#[allow(dead_code)]
mod cookies;
#[path = "../../../src-tauri/src/music.rs"]
#[allow(dead_code)]
mod music;
#[path = "../../../src-tauri/src/music_ai_artists.rs"]
mod music_ai_artists;
#[path = "../../../src-tauri/src/music_audio.rs"]
#[allow(dead_code)]
mod music_audio;
#[path = "../../../src-tauri/src/music_backup.rs"]
mod music_backup;
#[path = "../../../src-tauri/src/music_discovery.rs"]
mod music_discovery;
#[path = "../../../src-tauri/src/music_lyrics.rs"]
mod music_lyrics;
#[path = "../../../src-tauri/src/music_pinyin.rs"]
mod music_pinyin;
#[path = "../../../src-tauri/src/music_scrobble.rs"]
mod music_scrobble;
#[path = "../../../src-tauri/src/music_segments.rs"]
mod music_segments;
#[path = "../../../src-tauri/src/music_translate.rs"]
mod music_translate;
#[path = "../../../src-tauri/src/music_word_lyrics.rs"]
mod music_word_lyrics;

// Mobile code.
mod accounts;
mod music_engine;
mod offline;
mod playback;
mod shims;
mod spotify_library;
mod youtube_library;

pub(crate) use shims::{binary, cinema, engine_update, music_profile, open_in_browser, stored_proxy, ytdlp_command_with, YOUTUBE_SIGNED_IN};

/// What the desktop modules read from the app state: only the app's own data folder.
#[derive(Clone)]
pub(crate) struct Engine {
    pub(crate) dir: PathBuf,
}

/// Where a failure at start is written down. On iOS a panic at start ends the app before anything shows and its
/// message goes to the system log, which needs a Mac to read; the app's Documents folder is visible in the Files
/// app (Info.plist turns on file sharing), so the reason can be read on the phone itself.
fn failure_note() -> Option<PathBuf> {
    let home = std::env::var_os("HOME")?;
    let folder = PathBuf::from(home).join("Documents");
    std::fs::create_dir_all(&folder).ok()?;
    Some(folder.join("devil-music-error.txt"))
}

fn note_failure(text: &str) {
    if let Some(path) = failure_note() {
        let stamp = std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map(|d| d.as_secs()).unwrap_or(0);
        let _ = std::fs::write(path, format!("Devil Music {} stopped at start (unix time {stamp}):\n{text}\n", env!("CARGO_PKG_VERSION")));
    }
}

#[cfg_attr(mobile, tauri::mobile_entry_point)]
pub fn run() {
    std::panic::set_hook(Box::new(|info| note_failure(&info.to_string())));
    let result = tauri::Builder::default()
        .plugin(tauri_plugin_opener::init())
        // Covers of songs saved offline (offline.rs), at the addresses the shared artwork code loads from the device.
        .register_uri_scheme_protocol("music-art", |context, request| offline::artwork(context.app_handle(), request))
        .setup(|app| {
            let dir = app.path().app_data_dir()?;
            std::fs::create_dir_all(&dir)?;
            // The saved YouTube sign-in, for the listener's own home feed and mixes (music.rs account mode).
            music::set_account_session(accounts::youtube_session_file(&dir));
            app.manage(Engine { dir });
            shims::set_app(app.handle().clone());
            Ok(())
        })
        .invoke_handler(tauri::generate_handler![
            // Catalog (desktop). music_catalog goes through playback so recovery searches use the phone's selection.
            playback::mobile_music_catalog,
            music::music_home_feed,
            music::music_suggestions,
            music_discovery::music_discovery,
            music_lyrics::music_lyrics,
            music_word_lyrics::music_word_lyrics,
            music_translate::music_translate_lyrics,
            music_pinyin::music_pinyin,
            music_segments::music_skip_segments,
            music_ai_artists::music_ai_artists,
            music_backup::music_backup_save,
            music_backup::music_backup_list,
            music_backup::music_backup_read,
            music_scrobble::scrobble_status,
            music_scrobble::scrobble_connect_listenbrainz,
            music_scrobble::scrobble_lastfm_begin,
            music_scrobble::scrobble_lastfm_finish,
            music_scrobble::scrobble_disconnect,
            music_scrobble::scrobble_open_help,
            music_scrobble::scrobble_now_playing,
            music_scrobble::scrobble_listen,
            // Playback (mobile).
            playback::mobile_music_stream,
            playback::mobile_music_prepare,
            playback::mobile_music_cancel_stream,
            playback::mobile_music_recovery_allowed,
            playback::music_loudness,
            playback::music_cache,
            playback::music_diagnostics,
            // Offline music (mobile): songs saved on the phone, listed and played under the desktop command names.
            offline::mobile_offline_save,
            offline::mobile_offline_remove,
            offline::mobile_offline_list,
            offline::mobile_offline_status,
            offline::music_downloaded,
            offline::music_offline_source,
            // Accounts (mobile): YouTube and Spotify sign-in windows and the library reads they allow.
            accounts::open_youtube,
            accounts::youtube_login_status,
            accounts::youtube_sign_out,
            accounts::spotify_account_status,
            accounts::spotify_sign_in,
            accounts::spotify_sign_out,
            youtube_library::music_import_youtube_account,
            youtube_library::music_youtube_liked,
            spotify_library::music_import_spotify_account,
            spotify_library::music_import_spotify_playlist,
        ])
        .run(tauri::generate_context!());
    if let Err(error) = result {
        note_failure(&format!("error while running Devil Music: {error}"));
        panic!("error while running Devil Music: {error}");
    }
}
