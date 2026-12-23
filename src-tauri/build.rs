fn main() {
    // The Qt player's helper opens sign-in windows, which need the same Windows controls as the app itself.
    if std::env::var_os("CARGO_FEATURE_MUSIC_CORE").is_some() && std::env::var("CARGO_CFG_TARGET_ENV").as_deref() == Ok("msvc") {
        let manifest = std::path::Path::new(&std::env::var("CARGO_MANIFEST_DIR").unwrap()).join("signin.manifest");
        println!("cargo:rerun-if-changed=signin.manifest");
        println!("cargo:rustc-link-arg-examples=/MANIFEST:EMBED");
        println!("cargo:rustc-link-arg-examples=/MANIFESTINPUT:{}", manifest.display());
    }
    tauri_build::build()
}
