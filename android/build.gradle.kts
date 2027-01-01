plugins {
    id("com.android.library")
    id("org.jetbrains.kotlin.android")
}

// ---------------------------------------------------------------------------
// tinyasr_kit: packages the Rust cdylib `libtinyasr_kit_native.so` per ABI.
//
// Resolution order per ABI:
//   1. a prebuilt .so already at android/src/main/jniLibs/<abi>/ (what CI ships), or
//   2. build it from native/tinyasr_kit_native with cargo + the Android NDK
//      (works out of the box on GitHub ubuntu runners, which have both).
// If neither is possible the build fails with instructions instead of silently
// shipping an APK without the native library.
// ---------------------------------------------------------------------------

val nativeDir = file("../native/tinyasr_kit_native")
val prebuiltJniLibs = file("src/main/jniLibs")
val generatedJniLibs = layout.buildDirectory.dir("generated/jniLibs")

fun findNdkDir(): File? {
    val fromEnv = listOf("ANDROID_NDK_HOME", "ANDROID_NDK_ROOT", "ANDROID_NDK")
        .mapNotNull { System.getenv(it) }
        .map { file(it) }
        .firstOrNull { it.isDirectory }
    if (fromEnv != null) return fromEnv

    // local.properties: ndk.dir=/path/to/ndk
    val localProps = rootProject.file("local.properties")
    if (localProps.isFile) {
        val props = java.util.Properties().apply { localProps.inputStream().use(::load) }
        val ndkDir = props.getProperty("ndk.dir")
        if (ndkDir != null && file(ndkDir).isDirectory) return file(ndkDir)
    }

    val sdk = listOf("ANDROID_HOME", "ANDROID_SDK_ROOT")
        .mapNotNull { System.getenv(it) }
        .map { file(it) }
        .firstOrNull { it.isDirectory }
        ?: rootProject.file("local.properties").takeIf { it.isFile }?.let {
            val props = java.util.Properties().apply { it.inputStream().use(::load) }
            props.getProperty("sdk.dir")?.let(::file)
        }
    if (sdk == null || !sdk.isDirectory) return null

    val sideBySide = sdk.resolve("ndk")
    if (sideBySide.isDirectory) {
        return sideBySide.listFiles()?.filter { it.isDirectory }?.maxByOrNull { it.name }
    }
    val legacy = sdk.resolve("ndk-bundle")
    return legacy.takeIf { it.isDirectory }
}

fun findRustup(): File? {
    val home = System.getProperty("user.home")
    val path = System.getenv("PATH")?.split(File.pathSeparator) ?: emptyList()
    for (dir in path + listOf("$home/.cargo/bin", "/usr/local/cargo/bin")) {
        val candidate = File(dir, "rustup")
        if (candidate.isFile && candidate.canExecute()) return candidate
    }
    return null
}

fun findCargo(): File? {
    val path = System.getenv("PATH")?.split(File.pathSeparator) ?: emptyList()
    val home = System.getProperty("user.home")
    val extra = listOf("$home/.cargo/bin", "/usr/local/cargo/bin", "/usr/local/bin", "/usr/bin")
    for (dir in path + extra) {
        val candidate = File(dir, "cargo")
        if (candidate.isFile && candidate.canExecute()) return candidate
    }
    return null
}

val abisToRustTargets = mapOf(
    "arm64-v8a" to "aarch64-linux-android",
    "armeabi-v7a" to "armv7-linux-androideabi",
    "x86_64" to "x86_64-linux-android",
)

// NDK clang platform tag. 24 = first 64-bit-only, matches Flutter's default minSdk.
val ndkApi = "24"

val cargoTask = tasks.register("buildTinyasrKitNative") {
    group = "build"
    description = "Builds libtinyasr_kit_native.so for each Android ABI with cargo (skips ABIs that already have a prebuilt .so)."
    outputs.dir(generatedJniLibs)
    doLast {
        val outRoot = generatedJniLibs.get().asFile
        outRoot.mkdirs()

        val missingPrebuilt = abisToRustTargets.keys.filter { abi ->
            !File(prebuiltJniLibs, "$abi/libtinyasr_kit_native.so").isFile
        }
        if (missingPrebuilt.isEmpty()) {
            logger.lifecycle("tinyasr_kit: using prebuilt .so files for all ABIs")
            return@doLast
        }

        val cargo = findCargo()
            ?: throw GradleException(
                "tinyasr_kit: cargo not found. Install Rust (https://rustup.rs) or drop prebuilt " +
                    "libtinyasr_kit_native.so files into ${prebuiltJniLibs.absolutePath}/<abi>/.",
            )
        val ndk = findNdkDir()
            ?: throw GradleException(
                "tinyasr_kit: Android NDK not found. Set ANDROID_NDK_HOME (or sdk.dir + an installed " +
                    "NDK under \$ANDROID_HOME/ndk/), or drop prebuilt .so files into " +
                    "${prebuiltJniLibs.absolutePath}/<abi>/.",
            )
        val toolchain = ndk.resolve("toolchains/llvm/prebuilt")
        val hostDir = toolchain.listFiles()?.firstOrNull { it.isDirectory }
            ?: throw GradleException("tinyasr_kit: unexpected NDK layout under $toolchain")
        val bin = hostDir.resolve("bin")

        val rustup = findRustup()
        for (abi in missingPrebuilt) {
            val triple = abisToRustTargets.getValue(abi)
            val clang = bin.resolve("${triple}${ndkApi}-clang")
            check(clang.isFile) { "tinyasr_kit: missing NDK clang for $triple at $clang" }

            // rustup target must exist before cargo can build for the ABI.
            if (rustup != null) {
                logger.lifecycle("tinyasr_kit: rustup target add $triple")
                exec {
                    commandLine(rustup.absolutePath, "target", "add", triple)
                    isIgnoreExitValue = false
                }
            }

            logger.lifecycle("tinyasr_kit: cargo build --target $triple (ABI $abi)")
            val varName = triple.uppercase().replace('-', '_')
            val env = buildMap {
                put("CARGO_TARGET_${varName}_LINKER", clang.absolutePath)
                put("CC_${triple.replace('-', '_')}", clang.absolutePath)
                if (triple == "armv7-linux-androideabi") {
                    // tinyasr's ARM kernels use NEON intrinsics; armv7 needs +neon explicitly.
                    put("CARGO_TARGET_${varName}_RUSTFLAGS", "-C target-feature=+neon")
                }
            }
            val execResult = exec {
                workingDir = nativeDir
                commandLine(
                    cargo.absolutePath, "build", "--release",
                    "--target", triple,
                )
                environment(env)
            }
            check(execResult.exitValue == 0) { "tinyasr_kit: cargo build failed for $triple" }

            val so = nativeDir.resolve("target/$triple/release/libtinyasr_kit_native.so")
            check(so.isFile) { "tinyasr_kit: expected cargo output $so" }
            val dest = File(outRoot, "$abi/libtinyasr_kit_native.so")
            dest.parentFile.mkdirs()
            so.copyTo(dest, overwrite = true)
        }
    }
}

android {
    namespace = "com.keshabstudios.tinyasrkit"
    compileSdk = 36

    defaultConfig {
        minSdk = 24
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    sourceSets["main"].jniLibs.srcDir(generatedJniLibs)

    // The Rust build must run before jniLibs are picked up.
    tasks.matching { it.name == "mergeDebugJniLibFolders" || it.name == "mergeReleaseJniLibFolders" }.configureEach {
        dependsOn(cargoTask)
    }
    tasks.matching { it.name == "preBuild" }.configureEach {
        dependsOn(cargoTask)
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}
