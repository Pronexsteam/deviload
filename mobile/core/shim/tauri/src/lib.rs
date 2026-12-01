//! A stand-in for the `tauri` crate in Devil Music's native core (`mobile/core`). The desktop music modules in
//! `src-tauri/src` are compiled unchanged; they name only these Tauri items:
//! - `#[tauri::command]`, which here returns the function as written;
//! - `tauri::State<'_, T>`, a shared reference to the app state, which the core builds itself;
//! - `tauri::WebviewWindow`, whose label the home feed checks (the core always answers "main");
//! - `tauri::async_runtime::spawn_blocking`, which runs the blocking work on its own thread;
//! - `tauri::AppHandle` with `Emitter::emit` and `Manager::{try_state, asset_protocol_scope}` (offline.rs): events
//!   go to the one sink the core installs (`set_event_sink`), state to a small registry (`AppHandle::manage`);
//! - `tauri::http`, which in Tauri is the `http` crate.
//!
//! The core is imported as `tauri = { package = "devil-music-tauri-shim", ... }`, so the paths match.
pub use devil_music_tauri_shim_macros::command;
pub use http;

use std::{any::{Any, TypeId}, collections::HashMap, sync::{Mutex, OnceLock, RwLock}};

/// Tauri's error type, as far as the shared code uses it: something with words.
#[derive(Debug)]
pub struct Error(pub String);
impl std::fmt::Display for Error {
    fn fmt(&self, formatter: &mut std::fmt::Formatter<'_>) -> std::fmt::Result { formatter.write_str(&self.0) }
}
impl std::error::Error for Error {}
pub type Result<T> = std::result::Result<T, Error>;

type Sink = Box<dyn Fn(&str, serde_json::Value) + Send + Sync>;
static SINK: RwLock<Option<Sink>> = RwLock::new(None);
static STATES: OnceLock<Mutex<HashMap<TypeId, &'static (dyn Any + Send + Sync)>>> = OnceLock::new();

/// Where `emit` delivers events: the core forwards them to the app.
pub fn set_event_sink(sink: impl Fn(&str, serde_json::Value) + Send + Sync + 'static) {
    *SINK.write().unwrap_or_else(|poisoned| poisoned.into_inner()) = Some(Box::new(sink));
}

/// The app, as commands and worker threads hold it. There is one app, so the handle carries nothing.
#[derive(Clone, Copy, Debug, Default)]
pub struct AppHandle;

impl AppHandle {
    /// Keeps `value` for `try_state`, for the life of the process (as Tauri's managed state). The first value of a
    /// type stays.
    pub fn manage<T: Send + Sync + 'static>(&self, value: T) {
        let mut states = STATES.get_or_init(Default::default).lock().unwrap_or_else(|poisoned| poisoned.into_inner());
        states.entry(TypeId::of::<T>()).or_insert_with(|| Box::leak(Box::new(value)));
    }
}

pub trait Emitter {
    fn emit<S: serde::Serialize + Clone>(&self, event: &str, payload: S) -> Result<()>;
}
impl Emitter for AppHandle {
    fn emit<S: serde::Serialize + Clone>(&self, event: &str, payload: S) -> Result<()> {
        let value = serde_json::to_value(payload).map_err(|error| Error(error.to_string()))?;
        if let Some(sink) = SINK.read().unwrap_or_else(|poisoned| poisoned.into_inner()).as_ref() { sink(event, value); }
        Ok(())
    }
}

/// The asset protocol's file scope. The native app plays files by path itself, so every allowance succeeds.
pub struct Scope;
impl Scope {
    pub fn allow_file<P: AsRef<std::path::Path>>(&self, _path: P) -> Result<()> { Ok(()) }
}

pub trait Manager {
    fn try_state<T: Send + Sync + 'static>(&self) -> Option<State<'static, T>>;
    fn asset_protocol_scope(&self) -> Scope { Scope }
}
impl Manager for AppHandle {
    fn try_state<T: Send + Sync + 'static>(&self) -> Option<State<'static, T>> {
        let states = STATES.get()?.lock().unwrap_or_else(|poisoned| poisoned.into_inner());
        let value: &'static (dyn Any + Send + Sync) = *states.get(&TypeId::of::<T>())?;
        value.downcast_ref::<T>().map(State::new)
    }
}

/// The app state handed to a command, as `tauri::State` does: it dereferences to the state.
pub struct State<'r, T: Send + Sync + 'static>(&'r T);

impl<'r, T: Send + Sync + 'static> State<'r, T> {
    pub fn new(value: &'r T) -> Self { Self(value) }
    pub fn inner(&self) -> &'r T { self.0 }
}
impl<T: Send + Sync + 'static> Clone for State<'_, T> {
    fn clone(&self) -> Self { *self }
}
impl<T: Send + Sync + 'static> Copy for State<'_, T> {}
impl<T: Send + Sync + 'static> std::ops::Deref for State<'_, T> {
    type Target = T;
    fn deref(&self) -> &T { self.0 }
}

/// The window a command came from. The native app has a single screen, which the desktop code calls "main".
#[derive(Clone, Debug)]
pub struct WebviewWindow { label: String }

impl WebviewWindow {
    pub fn main() -> Self { Self { label: "main".into() } }
    pub fn label(&self) -> &str { &self.label }
}

pub mod async_runtime {
    use std::{fmt, future::Future, pin::Pin, sync::{Arc, Mutex}, task::{Context, Poll, Waker}};

    /// The blocking work stopped with a panic before it returned.
    #[derive(Debug)]
    pub struct JoinError;
    impl fmt::Display for JoinError {
        fn fmt(&self, formatter: &mut fmt::Formatter<'_>) -> fmt::Result { formatter.write_str("The task stopped unexpectedly") }
    }
    impl std::error::Error for JoinError {}

    struct Slot<T> { result: Option<Result<T, JoinError>>, waker: Option<Waker> }

    /// Resolves to what the blocking function returned, once its thread is done.
    pub struct JoinHandle<T> { slot: Arc<Mutex<Slot<T>>> }

    impl<T> Future for JoinHandle<T> {
        type Output = Result<T, JoinError>;
        fn poll(self: Pin<&mut Self>, context: &mut Context<'_>) -> Poll<Self::Output> {
            let mut slot = self.slot.lock().unwrap_or_else(|poisoned| poisoned.into_inner());
            match slot.result.take() {
                Some(result) => Poll::Ready(result),
                None => {
                    slot.waker = Some(context.waker().clone());
                    Poll::Pending
                }
            }
        }
    }

    /// Runs `work` on a new thread. The music commands block on network requests, and each call is a deliberate
    /// action of the listener, so one short-lived thread per call is enough.
    pub fn spawn_blocking<F, T>(work: F) -> JoinHandle<T>
    where
        F: FnOnce() -> T + Send + 'static,
        T: Send + 'static,
    {
        let slot = Arc::new(Mutex::new(Slot { result: None, waker: None }));
        let shared = slot.clone();
        let started = std::thread::Builder::new().name("devil-music-core".into()).spawn(move || {
            let result = std::panic::catch_unwind(std::panic::AssertUnwindSafe(work)).map_err(|_| JoinError);
            let waker = {
                let mut slot = shared.lock().unwrap_or_else(|poisoned| poisoned.into_inner());
                slot.result = Some(result);
                slot.waker.take()
            };
            if let Some(waker) = waker { waker.wake(); }
        });
        if started.is_err() {
            slot.lock().unwrap_or_else(|poisoned| poisoned.into_inner()).result = Some(Err(JoinError));
        }
        JoinHandle { slot }
    }

    #[cfg(test)]
    mod tests {
        use super::*;
        use std::task::Wake;

        struct Flag(std::sync::atomic::AtomicBool);
        impl Wake for Flag {
            fn wake(self: Arc<Self>) { self.0.store(true, std::sync::atomic::Ordering::SeqCst); }
        }

        fn block_on<F: Future>(future: F) -> F::Output {
            let flag = Arc::new(Flag(Default::default()));
            let waker = Waker::from(flag.clone());
            let mut context = Context::from_waker(&waker);
            let mut future = std::pin::pin!(future);
            loop {
                if let Poll::Ready(value) = future.as_mut().poll(&mut context) { return value; }
                std::thread::sleep(std::time::Duration::from_millis(1));
            }
        }

        #[test]
        fn the_handle_returns_the_value_and_turns_a_panic_into_an_error() {
            assert_eq!(block_on(spawn_blocking(|| 40 + 2)).unwrap(), 42);
            assert!(block_on(spawn_blocking(|| -> u8 { panic!("stopped") })).is_err());
        }
    }
}
