//! UniFFI's bindings generator (Kotlin for the Android app), built only with `--features bindgen` on the build machine.
fn main() {
    uniffi::uniffi_bindgen_main();
}
