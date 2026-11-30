//! A stand-in for the `tauri` crate in Devil Music's native core (`mobile/core`). The desktop music modules in
//! `src-tauri/src` are compiled unchanged; they name only these Tauri items:
//! - `#[tauri::command]`, which here returns the function as written;
//! - `tauri::State<'_, T>`, a shared reference to the app state, which the core builds itself;
//! - `tauri::WebviewWindow`, whose label the home feed checks (the core always answers "main");
//! - `tauri::async_runtime::spawn_blocking`, which runs the blocking work on its own thread.
//!
//! The core is imported as `tauri = { package = "devil-music-tauri-shim", ... }`, so the paths match.
pub use devil_music_tauri_shim_macros::command;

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
