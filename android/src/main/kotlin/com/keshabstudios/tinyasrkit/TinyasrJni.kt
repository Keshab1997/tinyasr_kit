package com.keshabstudios.tinyasrkit

/**
 * JNI access to the tinyasr C API, for Android hosts (e.g. an InputMethodService)
 * that want on-device recognition without going through Flutter/Dart.
 *
 * Conventions (mirror the C API in include/tinyasr.h):
 * - native pointers cross the boundary as [Long] (0 = NULL / failure);
 * - on failure, call [lastError] for a human-readable reason (thread-local);
 * - methods returning String may return null on error;
 * - JSON payloads (from push/finish) are the same strings the C API returns.
 *
 * The library is bundled into the consuming app's APK as
 * `libtinyasr_kit_native.so` (arm64-v8a / armeabi-v7a / x86_64).
 */
object TinyasrJni {
    init {
        System.loadLibrary("tinyasr_kit_native")
    }

    /** Human-readable last error for this thread; "" when unset. */
    @JvmStatic external fun nativeLastError(): String

    /** tinyasr library version (API + model file compatibility). */
    @JvmStatic external fun nativeVersion(): Int

    /**
     * Loads a recognizer model + silero VAD from unpacked file paths.
     * Returns the models pointer, or 0 on failure (see [nativeLastError]).
     */
    @JvmStatic external fun nativeLoad(modelPath: String, vadPath: String): Long

    /** Optional paragraph model (.tpar). 1 on success, 0 on failure. */
    @JvmStatic external fun nativeSetParaFile(models: Long, paraPath: String): Int

    @JvmStatic external fun nativeFree(models: Long)

    @JvmStatic external fun nativeChunkMs(models: Long): Int

    @JvmStatic external fun nativeLangCount(models: Long): Int

    /** The model's language codes, in file order; null when out of range. */
    @JvmStatic external fun nativeLang(models: Long, index: Int): String?

    /** Threads for the library's own parallel steps (0/1: calling thread). */
    @JvmStatic external fun nativeSetThreads(models: Long, threads: Int)

    /**
     * Opens a live session for exactly one language. [beam] 0 = default (4),
     * 1 = greedy. Returns the session pointer, or 0 on failure.
     */
    @JvmStatic external fun nativeSessionNew(models: Long, language: String, beam: Int, lowCpu: Boolean): Long

    /**
     * Feeds mono 16 kHz float samples in [-1, 1]. Returns the events JSON array
     * (commit/partial/replace/eou), valid until the next native call — copy it.
     */
    @JvmStatic external fun nativeSessionPush(session: Long, pcm: FloatArray): String?

    /** Ends the session; returns the final events JSON array. */
    @JvmStatic external fun nativeSessionFinish(session: Long): String?

    @JvmStatic external fun nativeSessionLang(session: Long): String?

    /** Context biasing from raw text (any may be ""; score <= 0 = default). */
    @JvmStatic external fun nativeSessionSetContext(
        session: Long,
        title: String,
        description: String,
        caption: String,
        score: Float,
    )

    @JvmStatic external fun nativeSessionFree(session: Long)

    // ------------------------------------------------------------ tinylid

    /** Loads tinylid.bin bytes (copied). Returns the lid pointer, or 0. */
    @JvmStatic external fun nativeLidLoad(modelBytes: ByteArray): Long

    @JvmStatic external fun nativeLidFree(lid: Long)

    @JvmStatic external fun nativeLidNumLanguages(lid: Long): Int

    @JvmStatic external fun nativeLidLanguage(lid: Long, index: Int): String?

    @JvmStatic external fun nativeLidSetThreads(lid: Long, threads: Int)

    /** Lets tinylid hear only the speech (silero_vad.onnx bytes). 0 on success. */
    @JvmStatic external fun nativeLidSetVad(lid: Long, vadBytes: ByteArray): Int

    /**
     * Detects which of [candidates] (comma-separated codes) is spoken in the
     * mono 16 kHz float audio. Returns "lang,p" (e.g. "bn,0.87") or "" when
     * there is no speech / no candidate matched.
     */
    @JvmStatic external fun nativeLidDetect(lid: Long, pcm: FloatArray, candidates: String): String?

    /** Convenience: last error as a Kotlin String, never null. */
    fun lastError(): String = nativeLastError()

    /** True when the offline recognizer can run (library loads). */
    fun isAvailable(): Boolean = runCatching { nativeVersion() > 0 }.getOrDefault(false)
}
