// Hide the console window in Windows release builds (only the desktop host build has one).
#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

fn main() {
    devil_music_lib::run()
}
