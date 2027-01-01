// Example: offline speech recognition with tinyasr_kit.
//
// On Android, the plugin builds `libtinyasr_kit_native.so` automatically when
// cargo + Android NDK are available, so a Flutter app that shows a mic button
// can transcribe fully on-device.
//
// Models are NOT bundled with the app — they are downloaded on demand
// (~30–38 MiB for the speech pack plus ~2 MiB VAD) from HuggingFace.
import 'package:tinyasr_kit/tinyasr_kit.dart';

Future<void> main() async {
  final manager = ModelManager();

  // 1) Download the speech pack for Bengali + the VAD (first launch only).
  final (:speech, :vad) = await manager.ensureSpeech(
    'bn',
    libraryVersion: TinyAsrModels.libraryVersion(),
  );

  // 2) Load the models and open a session for one language.
  final models = TinyAsrModels.load(
    modelPath: speech.path,
    vadPath: vad.path,
  );
  models.setThreads(2);
  final session = models.startSession('bn');

  // 3) Feed 16 kHz mono float PCM from your audio source.
  //    for (final pcm in micChunks) {
  //      for (final event in session.push(pcm)) { ... }
  //    }

  // 4) Finish: returns the final events JSON (commit/partial/replace/eou).
  session.finish();
  session.dispose();
  models.dispose();
}
