# tinyasr_kit

On-device, **offline** speech recognition for Flutter — 75 languages, ~30–38 MiB per model — backed by [tinyasr](https://github.com/dkaraush/tinyasr) (Rust, Apache-2.0) through its C API over `dart:ffi`. No audio ever leaves the device.

- Streaming (live) recognition with end-of-turn detection, or whole-file transcription (best accuracy, constant ~2–3 MiB audio RAM)
- Spoken language ID (`tinylid`, 78 languages, ~4 MiB) with the bundled Silero VAD
- Punctuation, capitalization, word timestamps; optional paragraph splitting (`tinypar`)
- Models downloaded **on demand** from HuggingFace (`models.json`), never bundled in the APK

## Install

```yaml
dependencies:
  tinyasr_kit:
    git:
      url: https://github.com/Keshab1997/tinyasr_kit.git
      ref: main
```

The app must request `RECORD_AUDIO` itself — the plugin never touches the microphone. Audio into the API is **mono, 16 kHz, float in [−1, 1]**.

## Android build

The Rust wrapper (`native/tinyasr_kit_native`, pinned upstream rev `82df8aa`) builds automatically during the gradle build when **cargo + Android NDK** are available — both are preinstalled on GitHub-hosted `ubuntu-latest` runners, so no workflow changes are needed for apps that build there.

Locally, either install Rust (`rustup`) + an NDK, or drop prebuilt libraries into `android/src/main/jniLibs/<abi>/libtinyasr_kit_native.so` (`arm64-v8a`, `armeabi-v7a`, `x86_64`). If neither is present the build fails with instructions.

## Usage

```dart
import 'package:tinyasr_kit/tinyasr_kit.dart';
import 'dart:typed_data';

final manager = ModelManager();

// First launch: downloads silero-vad (~2 MiB) + the speech model for the code.
final (:speech, :vad) = await manager.ensureSpeech(
  'bn',
  libraryVersion: TinyAsrModels.libraryVersion(),
);

final models = TinyAsrModels.load(modelPath: speech.path, vadPath: vad.path);
models.setThreads(2); // big cores; pin the calling thread first (see tinyasr.h)

// Optional: paragraph splitting
final par = await manager.ensureTinyPar(TinyAsrModels.libraryVersion());
models.setParagraphModel(par.path);

// --- Live dictation ---
final session = models.startSession('bn');         // one language per session
session.setContext(title: chatTitle);              // optional context biasing
for (final pcm in micChunks) {                     // Float32List, 16 kHz mono
  for (final event in session.push(pcm)) {
    switch (event) {
      case CommitEvent(:final words):  // final: append
      case PartialEvent(:final open, :final tail):  // tentative: replace
      case ReplaceEvent(:final words):  // finish-time full-context pass
      case EndOfTurnEvent(:final p):  // p > 0.5: sentence ended
    }
  }
}
session.finish();
session.dispose();

// --- File transcription ---
final file = models.startFile('bn', beam: 4);
file.push(chunk);                       // any chunk size
while (true) {
  final words = file.nextWords();       // drain after every push
  if (words.isEmpty) break;
}
file.finish();
final allWords = file.drain();

// --- Language auto-detection ---
final lid = await manager.ensureTinylid(TinyAsrModels.libraryVersion());
final tinylid = TinyAsrLid.load(lidPath: lid.path);
tinylid.setVad(vadPath: vad.path);      // recommended
final guess = tinylid.detect(pcm, candidates: 'bn,hi,en');

models.dispose();
```

### Language list & auto-detect candidates

`ModelsManifest` implements the `models.json` rules from the upstream INTEGRATION guide: per-code resolution by the highest `version` ≤ `tinyasr_version()`, variant grouping (`uz-Latn` / `uz-Cyrl` → one Uzbek row), and candidate ordering for `tinylid` (enabled keyboards → app → system → country → downloaded). See `example/` in your app for wiring it into a picker.

## JNI from Kotlin (for Android IMEs / native code)

The plugin's Android library bundles the same `libtinyasr_kit_native.so` plus a ready-made JNI class `com.keshabstudios.tinyasrkit.TinyasrJni` (`object TinyasrJni`) exposing the C API with JVM-friendly types (Long pointers, String, FloatArray, ByteArray) — an InputMethodService can load and drive the recognizer without Flutter. On failure functions return 0 / null; `TinyasrJni.lastError()` gives the reason. `models` pointer ↔ session pointer are separate objects (`nativeLoad` → `nativeSessionNew`).

## Model updates

`ModelManager.manifest()` caches `models.json` for 24 h; `prune(libraryVersion)` deletes files no resolved code uses anymore. Refetch daily / after app updates (`refetchManifest()`), swap models in the background on Wi-Fi.

## License & attribution

- Code: Apache-2.0 (this wrapper) — tinyasr itself is Apache-2.0 (c) its authors, and is fetched unmodified from the pinned upstream rev at build time.
- Models: downloaded from HuggingFace [`TelegramMessenger/TinyASR`](https://huggingface.co/TelegramMessenger/TinyASR), hosted there by the upstream author. They are not redistributed by this package.
