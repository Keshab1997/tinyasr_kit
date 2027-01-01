//! Android/iOS cdylib: tinyasr's C API (via `pub use`) plus the JNI bridge.
#![allow(unsafe_code)]

pub use tinyasr;

mod jni_bridge;
