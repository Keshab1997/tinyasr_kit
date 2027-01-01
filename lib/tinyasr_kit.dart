/// tinyasr_kit — on-device, offline speech recognition (75 languages) for Flutter,
/// backed by [tinyasr](https://github.com/dkaraush/tinyasr) (Rust, C API).
///
/// Setup:
/// 1. Add `tinyasr_kit` to pubspec.yaml and run `flutter pub get`. The Android build
///    compiles the Rust wrapper automatically when cargo + NDK are available
///    (they are on GitHub runners), or uses prebuilt .so files from
///    `android/src/main/jniLibs/<abi>/`.
/// 2. On first use, [ModelManager] downloads the model(s) for the chosen
///    language from HuggingFace (~30–38 MiB) plus the 2 MiB VAD model.
///
/// ```dart
/// final manager = ModelManager();
/// final (:speech, :vad) = await manager.ensureSpeech('bn', libraryVersion: TinyAsrModels.libraryVersion());
/// final models = TinyAsrModels.load(modelPath: speech.path, vadPath: vad.path);
/// final session = models.startSession('bn');
/// // ... feed Float32List pcm with session.push(pcm) ...
/// final events = session.finish();
/// ```
library;

export 'src/models_manifest.dart';
export 'src/model_manager.dart';
export 'src/tinyasr.dart';
export 'src/tinyasr_events.dart';
