package com.keshabstudios.tinyasrkit

import io.flutter.embedding.engine.plugins.FlutterPlugin

/**
 * No-op plugin: all functionality goes through dart:ffi (`libtinyasr_kit_native.so`,
 * built by the gradle task in build.gradle.kts or taken from src/main/jniLibs).
 * The class exists so Flutter treats this as an Android plugin and packages the .so.
 */
class TinyasrKitPlugin : FlutterPlugin {
    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        // Nothing to register: no method channels.
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        // Nothing to unregister.
    }
}
