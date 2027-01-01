# Changelog

## 0.1.0 — 2027-01-01

First public release.

- Dart FFI bindings for the tinyasr / tinylid C API, pinned to upstream
  tinyasr rev `82df8aa` (`libtinyasr_kit_native.so`).
- On-demand model downloads from HuggingFace `models.json` (format v10):
  atomic writes, 24 h manifest cache, `version ≤ tinyasr_version()` resolution
  with per-code and shared (`.tzf`/variant) pack support.
- Streaming (live) recognition with end-of-turn detection and whole-file
  transcription; punctuation, capitalization and word timestamps; spoken
  language ID (tinylid) with the bundled Silero VAD.
- Android plugin: compiles the Rust wrapper with cargo + NDK (arm64-v8a,
  armeabi-v7a, x86_64) or uses prebuilt libraries from `jniLibs/`.
- `com.keshabstudios.tinyasrkit.TinyasrJni` — JNI bridge so native hosts
  (e.g. an `InputMethodService`) can drive tinyasr without Flutter.
- `ModelManager`: `ensureSpeech` / `ensureTinylid` / `ensureTinyPar`,
  `statusOf`, `uninstall`, `prune`, `refetchManifest`.
