rustls-platform-verifier-0.2.0-classes.jar

The Kotlin half of the Rust crate rustls-platform-verifier (MIT OR Apache-2.0, https://github.com/rustls/rustls-platform-verifier):
classes.jar taken unchanged from rustls-platform-verifier-0.2.0.aar in the project's Maven archive
(org.rustls:rustls-platform-verifier:0.2.0, AAR sha256 aa021794230fbc2f0be355999e2cf67398dd563de066a2e17001ffbd0b69101b).

reqwest in ../../../src-tauri verifies TLS certificates through it. The version must equal the version of the crate
`rustls-platform-verifier-android` in ../../../src-tauri/Cargo.lock; replace this jar when that changes.
Only the classes are vendored: the AAR's network security config (cleartext access to CRL hosts) is not applied.
