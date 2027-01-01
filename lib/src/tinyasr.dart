/// High-level Dart API: load models, run live (streaming) or file transcription,
/// detect spoken language with tinylid. All audio is mono 16 kHz float in [-1, 1].
library;

import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import 'tinyasr_bindings.dart';
import 'tinyasr_events.dart';

class TinyAsrException implements Exception {
  TinyAsrException(this.message);
  final String message;
  @override
  String toString() => 'TinyAsrException: $message';
}

/// Loaded recognizer model (.tzf) + silero VAD. One instance can serve many
/// sessions; calls must still happen from one thread at a time per object.
class TinyAsrModels {
  TinyAsrModels._(this._ptr, this.languages, this.chunkMilliseconds);

  final Pointer<Void> _ptr;

  /// The model's language codes, in the file's order (e.g. "en", "ru", "uk").
  final List<String> languages;

  /// Audio block size the model consumes per step.
  final int chunkMilliseconds;

  /// Loads from unpacked file paths (see ModelManager.ensureSpeech).
  static TinyAsrModels load({required String modelPath, required String vadPath}) {
    final b = TinyAsrBindings.instance;
    final err = calloc<Uint8>(512).cast<Utf8>();
    final model = modelPath.toNativeUtf8();
    final vad = vadPath.toNativeUtf8();
    try {
      final ptr = b.loadFile(model, vad, err, 512);
      if (ptr == nullptr) {
        throw TinyAsrException(readErr(err, 512));
      }
      final count = b.langCount(ptr);
      final languages = [
        for (var i = 0; i < count; i++) b.lang(ptr, i).toDartString(),
      ];
      return TinyAsrModels._(ptr, languages, b.chunkMs(ptr));
    } finally {
      calloc.free(model);
      calloc.free(vad);
      calloc.free(err);
    }
  }

  /// Optional paragraph/line-break model (.tpar). Call while no session/file runs.
  bool setParagraphModel(String paraPath) {
    final b = TinyAsrBindings.instance;
    final err = calloc<Uint8>(512).cast<Utf8>();
    final para = paraPath.toNativeUtf8();
    try {
      return b.setParaFile(_ptr, para, err, 512) == 1;
    } finally {
      calloc.free(para);
      calloc.free(err);
    }
  }

  /// Give the library's own parallel steps [threads] threads (0/1: calling thread).
  /// Pin the calling thread to the big cores first on Android (see tinyasr.h).
  void setThreads(int threads) => TinyAsrBindings.instance.setThreads(_ptr, threads);

  /// Opens a live session for exactly one language (a code from [languages]).
  /// [beam]: 0 = library default (4), 1 = greedy (fastest). [lowCpu]: hint for
  /// battery-constrained devices.
  TinyAsrSession startSession(String language, {int beam = 0, bool lowCpu = false}) {
    final b = TinyAsrBindings.instance;
    final err = calloc<Uint8>(512).cast<Utf8>();
    final lang = language.toNativeUtf8();
    try {
      final ptr = b.sessionNew(_ptr, lang, nullptr, beam, lowCpu ? 1 : 0, err, 512);
      if (ptr == nullptr) {
        throw TinyAsrException(readErr(err, 512));
      }
      return TinyAsrSession._(ptr);
    } finally {
      calloc.free(lang);
      calloc.free(err);
    }
  }

  /// Opens a file transcription (highest accuracy; constant ~2–3 MiB audio RAM).
  TinyAsrFile startFile(String language, {int beam = 0}) {
    final b = TinyAsrBindings.instance;
    final err = calloc<Uint8>(512).cast<Utf8>();
    final lang = language.toNativeUtf8();
    try {
      final ptr = b.fileNew(_ptr, lang, beam, err, 512);
      if (ptr == nullptr) {
        throw TinyAsrException(readErr(err, 512));
      }
      return TinyAsrFile._(ptr);
    } finally {
      calloc.free(lang);
      calloc.free(err);
    }
  }

  /// Version of the library (its API and the model files it reads).
  static int libraryVersion() => TinyAsrBindings.instance.version();

  void dispose() {
    TinyAsrBindings.instance.free(_ptr);
  }
}

/// A live (streaming) session. Audio goes in with [push]; the events that come
/// back carry the final and tentative words.
class TinyAsrSession {
  TinyAsrSession._(this._ptr);

  final Pointer<Void> _ptr;
  bool _closed = false;

  String get language => TinyAsrBindings.instance.sessionLang(_ptr).toDartString();

  /// Context biasing from raw text (any may be null/empty; all empty clears it).
  /// [score] <= 0 uses the library default (1.5).
  void setContext({String? title, String? description, String? caption, double score = 0}) {
    final b = TinyAsrBindings.instance;
    final t = (title ?? '').toNativeUtf8();
    final d = (description ?? '').toNativeUtf8();
    final c = (caption ?? '').toNativeUtf8();
    try {
      b.sessionSetContext(_ptr, t, d, c, score);
    } finally {
      calloc.free(t);
      calloc.free(d);
      calloc.free(c);
    }
  }

  /// Feed mono 16 kHz float samples in [-1, 1]; returns the events.
  List<TinyAsrEvent> push(Float32List pcm) {
    final b = TinyAsrBindings.instance;
    final native = calloc<Float>(pcm.length);
    final view = native.asTypedList(pcm.length);
    view.setAll(0, pcm);
    try {
      final json = b.sessionPush(_ptr, native, pcm.length);
      return parseEvents(json.address == 0 ? null : json.toDartString());
    } finally {
      calloc.free(native);
    }
  }

  /// Finish the session; returns the final events (a trailing open sentence may
  /// arrive as a [ReplaceEvent] with tinypar, plus an [EndOfTurnEvent] with p ≤ 0.5).
  List<TinyAsrEvent> finish() {
    _closed = true;
    final json = TinyAsrBindings.instance.sessionFinish(_ptr);
    return parseEvents(json.address == 0 ? null : json.toDartString());
  }

  void dispose() {
    if (_closed) return;
    _closed = true;
    TinyAsrBindings.instance.sessionFree(_ptr);
  }
}

/// File (batch) transcription, fed in chunks.
class TinyAsrFile {
  TinyAsrFile._(this._ptr);

  final Pointer<Void> _ptr;
  bool _closed = false;

  String get language => TinyAsrBindings.instance.fileLang(_ptr).toDartString();

  /// 0..1 of the audio pushed so far.
  double get progress => TinyAsrBindings.instance.fileProgress(_ptr);

  /// Decoded position in seconds.
  double get positionSeconds => TinyAsrBindings.instance.filePosition(_ptr);

  void setContext({String? title, String? description, String? caption, double score = 0}) {
    final b = TinyAsrBindings.instance;
    final t = (title ?? '').toNativeUtf8();
    final d = (description ?? '').toNativeUtf8();
    final c = (caption ?? '').toNativeUtf8();
    try {
      b.fileSetContext(_ptr, t, d, c, score);
    } finally {
      calloc.free(t);
      calloc.free(d);
      calloc.free(c);
    }
  }

  /// Feed a chunk; then drain ready pieces with [nextWords] until it returns empty.
  void push(Float32List pcm) {
    final b = TinyAsrBindings.instance;
    final native = calloc<Float>(pcm.length);
    final view = native.asTypedList(pcm.length);
    view.setAll(0, pcm);
    try {
      b.filePush(_ptr, native, pcm.length);
    } finally {
      calloc.free(native);
    }
  }

  /// Words ready now (empty list when more audio is needed). Valid until the
  /// next native call — copied out immediately.
  List<TinyAsrWord> nextWords() {
    final json = TinyAsrBindings.instance.fileNext(_ptr);
    return parseFileWords(json.address == 0 ? null : json.toDartString());
  }

  /// Finish input; then drain [nextWords] until it returns empty.
  void finish() => TinyAsrBindings.instance.fileFinish(_ptr);

  /// Drains all remaining words after [finish].
  List<TinyAsrWord> drain() {
    final words = <TinyAsrWord>[];
    while (true) {
      final chunk = nextWords();
      if (chunk.isEmpty) break;
      words.addAll(chunk);
    }
    return words;
  }

  void dispose() {
    if (_closed) return;
    _closed = true;
    TinyAsrBindings.instance.fileFree(_ptr);
  }
}

/// Spoken language identification (tinylid). One model instance is immutable
/// after load and can be shared between threads.
class TinyAsrLid {
  TinyAsrLid._(this._ptr);

  final Pointer<Void> _ptr;

  static TinyAsrLid load({required String lidPath}) {
    final bytes = Uint8List.fromList(_readAll(lidPath));
    final b = TinyAsrBindings.instance;
    final native = calloc<Uint8>(bytes.length);
    try {
      native.asTypedList(bytes.length).setAll(0, bytes);
      final ptr = b.lidLoad(native, bytes.length);
      if (ptr == nullptr) {
        throw TinyAsrException('tinylid: could not load $lidPath');
      }
      return TinyAsrLid._(ptr);
    } finally {
      calloc.free(native);
    }
  }

  static Uint8List _readAll(String path) => File(path).readAsBytesSync();

  /// Recommended: let tinylid hear only the speech (music/noise/silence excluded).
  /// [vadPath]: unpacked silero_vad.onnx. Returns true on success.
  bool setVad({required String vadPath}) {
    final b = TinyAsrBindings.instance;
    final bytes = _readAll(vadPath);
    final native = calloc<Uint8>(bytes.length);
    try {
      native.asTypedList(bytes.length).setAll(0, bytes);
      return b.lidSetVad(_ptr, native, bytes.length) == 0;
    } finally {
      calloc.free(native);
    }
  }

  void setThreads(int threads) => TinyAsrBindings.instance.lidSetThreads(_ptr, threads);

  /// Which of [candidates] (comma-separated codes) is spoken, from mono 16 kHz
  /// float audio in [-1, 1]. Returns null when there is no speech or none of the
  /// candidates is recognized; otherwise the winning code and its probability.
  ({String language, double probability})? detect(
    Float32List pcm, {
    required String candidates,
  }) {
    final b = TinyAsrBindings.instance;
    final native = calloc<Float>(pcm.length);
    final candidate = candidates.toNativeUtf8();
    final langOut = calloc<Uint8>(32).cast<Utf8>();
    final pOut = calloc<Float>();
    try {
      native.asTypedList(pcm.length).setAll(0, pcm);
      final rc = b.lidDetect(_ptr, native, pcm.length, candidate, langOut, 32, pOut);
      if (rc != 1) return null;
      final lang = langOut.toDartString();
      if (lang.isEmpty) return null;
      return (language: lang, probability: pOut.value);
    } finally {
      calloc.free(native);
      calloc.free(candidate);
      calloc.free(langOut);
      calloc.free(pOut);
    }
  }

  void dispose() => TinyAsrBindings.instance.lidFree(_ptr);
}
