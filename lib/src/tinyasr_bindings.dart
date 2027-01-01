/// dart:ffi bindings to the tinyasr C API (include/tinyasr.h, include/tinylid.h),
/// exported by `libtinyasr_kit_native.so` (Android) / the platform library.
library;

import 'dart:ffi';
import 'dart:io' show Platform;

import 'package:ffi/ffi.dart';

/// Opens the native library once per process.
class TinyAsrBindings {
  TinyAsrBindings._(this.lib) {
    version = lib.lookupFunction<Uint32 Function(), int Function()>('tinyasr_version');

    loadFile = lib.lookupFunction<
        Pointer<Void> Function(Pointer<Utf8>, Pointer<Utf8>, Pointer<Utf8>, Size),
        Pointer<Void> Function(Pointer<Utf8>, Pointer<Utf8>, Pointer<Utf8>, int)>('tinyasr_load_file');
    setParaFile = lib.lookupFunction<
        Int32 Function(Pointer<Void>, Pointer<Utf8>, Pointer<Utf8>, Size),
        int Function(Pointer<Void>, Pointer<Utf8>, Pointer<Utf8>, int)>('tinyasr_set_para_file');
    free = lib.lookupFunction<Void Function(Pointer<Void>), void Function(Pointer<Void>)>('tinyasr_free');
    chunkMs = lib.lookupFunction<Uint32 Function(Pointer<Void>), int Function(Pointer<Void>)>('tinyasr_chunk_ms');
    langCount = lib.lookupFunction<Uint32 Function(Pointer<Void>), int Function(Pointer<Void>)>('tinyasr_lang_count');
    lang = lib.lookupFunction<Pointer<Utf8> Function(Pointer<Void>, Uint32),
        Pointer<Utf8> Function(Pointer<Void>, int)>('tinyasr_lang');
    setThreads = lib.lookupFunction<Void Function(Pointer<Void>, Uint32), void Function(Pointer<Void>, int)>(
        'tinyasr_set_threads');

    sessionNew = lib.lookupFunction<
        Pointer<Void> Function(Pointer<Void>, Pointer<Utf8>, Pointer<NativeFunction<Double Function()>>, Uint32, Int32,
            Pointer<Utf8>, Size),
        Pointer<Void> Function(Pointer<Void>, Pointer<Utf8>, Pointer<NativeFunction<Double Function()>>, int, int,
            Pointer<Utf8>, int)>('tinyasr_session_new');
    sessionPush = lib.lookupFunction<
        Pointer<Utf8> Function(Pointer<Void>, Pointer<Float>, Size),
        Pointer<Utf8> Function(Pointer<Void>, Pointer<Float>, int)>('tinyasr_session_push');
    sessionFinish = lib.lookupFunction<Pointer<Utf8> Function(Pointer<Void>), Pointer<Utf8> Function(Pointer<Void>)>(
        'tinyasr_session_finish');
    sessionLang = lib.lookupFunction<Pointer<Utf8> Function(Pointer<Void>), Pointer<Utf8> Function(Pointer<Void>)>(
        'tinyasr_session_lang');
    sessionSetContext = lib.lookupFunction<
        Void Function(Pointer<Void>, Pointer<Utf8>, Pointer<Utf8>, Pointer<Utf8>, Float),
        void Function(Pointer<Void>, Pointer<Utf8>, Pointer<Utf8>, Pointer<Utf8>, double)>(
        'tinyasr_session_set_context');
    sessionFree = lib.lookupFunction<Void Function(Pointer<Void>), void Function(Pointer<Void>)>('tinyasr_session_free');

    fileNew = lib.lookupFunction<
        Pointer<Void> Function(Pointer<Void>, Pointer<Utf8>, Uint32, Pointer<Utf8>, Size),
        Pointer<Void> Function(Pointer<Void>, Pointer<Utf8>, int, Pointer<Utf8>, int)>('tinyasr_file_new');
    fileSetContext = lib.lookupFunction<
        Void Function(Pointer<Void>, Pointer<Utf8>, Pointer<Utf8>, Pointer<Utf8>, Float),
        void Function(Pointer<Void>, Pointer<Utf8>, Pointer<Utf8>, Pointer<Utf8>, double)>(
        'tinyasr_file_set_context');
    filePush = lib.lookupFunction<Void Function(Pointer<Void>, Pointer<Float>, Size),
        void Function(Pointer<Void>, Pointer<Float>, int)>('tinyasr_file_push');
    fileFinish = lib.lookupFunction<Void Function(Pointer<Void>), void Function(Pointer<Void>)>('tinyasr_file_finish');
    fileLang = lib.lookupFunction<Pointer<Utf8> Function(Pointer<Void>), Pointer<Utf8> Function(Pointer<Void>)>(
        'tinyasr_file_lang');
    fileNext = lib.lookupFunction<Pointer<Utf8> Function(Pointer<Void>), Pointer<Utf8> Function(Pointer<Void>)>(
        'tinyasr_file_next');
    fileProgress = lib.lookupFunction<Float Function(Pointer<Void>), double Function(Pointer<Void>)>('tinyasr_file_progress');
    filePosition = lib.lookupFunction<Float Function(Pointer<Void>), double Function(Pointer<Void>)>('tinyasr_file_position');
    fileFree = lib.lookupFunction<Void Function(Pointer<Void>), void Function(Pointer<Void>)>('tinyasr_file_free');

    // ---- tinylid ----
    lidLoad = lib.lookupFunction<Pointer<Void> Function(Pointer<Uint8>, Size),
        Pointer<Void> Function(Pointer<Uint8>, int)>('tinylid_load');
    lidFree = lib.lookupFunction<Void Function(Pointer<Void>), void Function(Pointer<Void>)>('tinylid_free');
    lidNumLanguages =
        lib.lookupFunction<Uint32 Function(Pointer<Void>), int Function(Pointer<Void>)>('tinylid_num_languages');
    lidLanguage = lib.lookupFunction<Pointer<Utf8> Function(Pointer<Void>, Uint32),
        Pointer<Utf8> Function(Pointer<Void>, int)>('tinylid_language');
    lidSetThreads =
        lib.lookupFunction<Void Function(Pointer<Void>, Uint32), void Function(Pointer<Void>, int)>('tinylid_set_threads');
    lidSetVad = lib.lookupFunction<Int32 Function(Pointer<Void>, Pointer<Uint8>, Size),
        int Function(Pointer<Void>, Pointer<Uint8>, int)>('tinylid_set_vad');
    lidDetect = lib.lookupFunction<
        Int32 Function(Pointer<Void>, Pointer<Float>, Size, Pointer<Utf8>, Pointer<Utf8>, Size, Pointer<Float>),
        int Function(Pointer<Void>, Pointer<Float>, int, Pointer<Utf8>, Pointer<Utf8>, int, Pointer<Float>)>(
        'tinylid_detect');
  }

  final DynamicLibrary lib;

  late final int Function() version;

  late final Pointer<Void> Function(Pointer<Utf8>, Pointer<Utf8>, Pointer<Utf8>, int) loadFile;
  late final int Function(Pointer<Void>, Pointer<Utf8>, Pointer<Utf8>, int) setParaFile;
  late final void Function(Pointer<Void>) free;
  late final int Function(Pointer<Void>) chunkMs;
  late final int Function(Pointer<Void>) langCount;
  late final Pointer<Utf8> Function(Pointer<Void>, int) lang;
  late final void Function(Pointer<Void>, int) setThreads;

  late final Pointer<Void> Function(Pointer<Void>, Pointer<Utf8>, Pointer<NativeFunction<Double Function()>>, int, int,
      Pointer<Utf8>, int) sessionNew;
  late final Pointer<Utf8> Function(Pointer<Void>, Pointer<Float>, int) sessionPush;
  late final Pointer<Utf8> Function(Pointer<Void>) sessionFinish;
  late final Pointer<Utf8> Function(Pointer<Void>) sessionLang;
  late final void Function(Pointer<Void>, Pointer<Utf8>, Pointer<Utf8>, Pointer<Utf8>, double) sessionSetContext;
  late final void Function(Pointer<Void>) sessionFree;

  late final Pointer<Void> Function(Pointer<Void>, Pointer<Utf8>, int, Pointer<Utf8>, int) fileNew;
  late final void Function(Pointer<Void>, Pointer<Utf8>, Pointer<Utf8>, Pointer<Utf8>, double) fileSetContext;
  late final void Function(Pointer<Void>, Pointer<Float>, int) filePush;
  late final void Function(Pointer<Void>) fileFinish;
  late final Pointer<Utf8> Function(Pointer<Void>) fileLang;
  late final Pointer<Utf8> Function(Pointer<Void>) fileNext;
  late final double Function(Pointer<Void>) fileProgress;
  late final double Function(Pointer<Void>) filePosition;
  late final void Function(Pointer<Void>) fileFree;

  late final Pointer<Void> Function(Pointer<Uint8>, int) lidLoad;
  late final void Function(Pointer<Void>) lidFree;
  late final int Function(Pointer<Void>) lidNumLanguages;
  late final Pointer<Utf8> Function(Pointer<Void>, int) lidLanguage;
  late final void Function(Pointer<Void>, int) lidSetThreads;
  late final int Function(Pointer<Void>, Pointer<Uint8>, int) lidSetVad;
  late final int Function(Pointer<Void>, Pointer<Float>, int, Pointer<Utf8>, Pointer<Utf8>, int, Pointer<Float>) lidDetect;

  static TinyAsrBindings? _instance;

  /// Shared instance; opens the library lazily on first use.
  static TinyAsrBindings get instance => _instance ??= TinyAsrBindings._(_open());

  /// Test hook: build bindings over an explicitly opened library.
  static void debugOverride(DynamicLibrary lib) => _instance = TinyAsrBindings._(lib);

  static DynamicLibrary _open() {
    if (Platform.isAndroid) return DynamicLibrary.open('libtinyasr_kit_native.so');
    if (Platform.isLinux) return DynamicLibrary.open('libtinyasr_kit_native.so');
    if (Platform.isMacOS) return DynamicLibrary.open('libtinyasr_kit_native.dylib');
    if (Platform.isWindows) return DynamicLibrary.open('tinyasr_kit_native.dll');
    if (Platform.isIOS) return DynamicLibrary.process();
    throw UnsupportedError('tinyasr_kit: no native library for this platform');
  }
}

/// Reads a `char err[n]` buffer the C API fills on failure.
String readErr(Pointer<Utf8> buffer, int length) {
  final bytes = buffer.cast<Uint8>().asTypedList(length);
  var end = bytes.indexOf(0);
  if (end < 0) end = length;
  return String.fromCharCodes(bytes.sublist(0, end));
}
