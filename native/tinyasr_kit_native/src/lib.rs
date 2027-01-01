//! tinyasr_kit_native: cdylib wrapper around tinyasr's C API.
//!
//! The wrapper only re-exports the crate so its `#[unsafe(no_mangle)] extern "C"`
//! symbols land in the final shared library; `pub use` is what makes the linker
//! keep them (same trick as the upstream web/wasm build).
#![allow(unsafe_code)]

pub use tinyasr;
