//! `#[tauri::command]` for the native core. The desktop modules mark their commands with it; without the Tauri
//! runtime there is no command table to register them in, so the attribute returns the function as written and
//! its arguments (`async`, `rename = ...`) are ignored.
use proc_macro::TokenStream;

#[proc_macro_attribute]
pub fn command(_arguments: TokenStream, item: TokenStream) -> TokenStream { item }
