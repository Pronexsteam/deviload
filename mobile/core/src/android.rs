//! What only Android needs: the app's context, handed over once before the first request.
//!
//! The HTTP client checks certificates with the system's trust store, which on Android is reached through Java.
//! Without this call the first HTTPS request panics.
use jni::{errors::ThrowRuntimeExAndDefault, objects::{JClass, JObject}, EnvUnowned};

/// `NativeCore.attach(context)` in the app (com.pronexsteam.devilmusic.NativeCore).
#[no_mangle]
pub extern "system" fn Java_com_pronexsteam_devilmusic_NativeCore_attach<'local>(mut env: EnvUnowned<'local>, _class: JClass<'local>, context: JObject<'local>) {
    env.with_env(|env| -> jni::errors::Result<()> {
        rustls_platform_verifier::android::init_with_env(env, context)
    }).resolve::<ThrowRuntimeExAndDefault>()
}
