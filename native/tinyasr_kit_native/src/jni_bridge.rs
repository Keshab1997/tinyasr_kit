//! JNI bridge for `com.keshabstudios.tinyasrkit.TinyasrJni` (Android).
//!
//! Mirrors the C API (include/tinyasr.h, include/tinylid.h) with JVM-friendly
//! signatures so an Android app (or IME) can load the library and drive the
//! recognizer without any extra C code of its own.
//!
//! Conventions:
//! - native pointers cross the boundary as `Long` (0 = NULL / failure).
//! - on failure, functions return 0 (or "" where a String is expected) and the
//!   reason is available via `nativeLastError()` (thread-local).
//! - returned JSON strings are owned by the native object and copied into a
//!   fresh `String` immediately.

use core::ffi::c_char;
use core::ffi::c_void;
use std::cell::RefCell;
use std::ffi::CString;

use jni::JNIEnv;
use jni::errors::Error;
use jni::objects::{JByteArray, JClass, JFloatArray, JString};
use jni::sys::{jfloat, jint, jlong, jstring};

thread_local! {
    static LAST_ERROR: RefCell<String> = const { RefCell::new(String::new()) };
}

extern "C" {
    fn tinyasr_version() -> u32;

    fn tinyasr_load_file(asr_path: *const c_char, vad_path: *const c_char, err: *mut c_char, err_len: usize) -> *mut c_void;
    fn tinyasr_set_para_file(m: *mut c_void, para_path: *const c_char, err: *mut c_char, err_len: usize) -> i32;
    fn tinyasr_free(m: *mut c_void);
    fn tinyasr_chunk_ms(m: *const c_void) -> u32;
    fn tinyasr_lang_count(m: *const c_void) -> u32;
    fn tinyasr_lang(m: *const c_void, i: u32) -> *const c_char;
    fn tinyasr_set_threads(m: *mut c_void, threads: u32);

    fn tinyasr_session_new(
        m: *const c_void,
        lang: *const c_char,
        clock: *const c_void,
        beam: u32,
        low_cpu: i32,
        err: *mut c_char,
        err_len: usize,
    ) -> *mut c_void;
    fn tinyasr_session_push(s: *mut c_void, pcm: *const f32, n: usize) -> *const c_char;
    fn tinyasr_session_finish(s: *mut c_void) -> *const c_char;
    fn tinyasr_session_lang(s: *const c_void) -> *const c_char;
    fn tinyasr_session_set_context(
        s: *mut c_void,
        title: *const c_char,
        description: *const c_char,
        caption: *const c_char,
        score: f32,
    );
    fn tinyasr_session_free(s: *mut c_void);

    fn tinylid_load(model: *const u8, len: usize) -> *mut c_void;
    fn tinylid_free(m: *mut c_void);
    fn tinylid_num_languages(m: *const c_void) -> u32;
    fn tinylid_language(m: *const c_void, i: u32) -> *const c_char;
    fn tinylid_set_threads(m: *mut c_void, threads: u32);
    fn tinylid_set_vad(m: *mut c_void, vad: *const u8, len: usize) -> i32;
    fn tinylid_detect(
        m: *const c_void,
        audio: *const f32,
        n: usize,
        candidates: *const c_char,
        lang_out: *mut c_char,
        lang_len: usize,
        p_out: *mut f32,
    ) -> i32;
}

fn set_last_error(message: String) {
    LAST_ERROR.with(|e| *e.borrow_mut() = message);
}

fn err_message(err: &[u8]) -> String {
    let end = err.iter().position(|&b| b == 0).unwrap_or(err.len());
    String::from_utf8_lossy(&err[..end]).into_owned()
}

fn jstring_to_c(env: &mut JNIEnv, value: &JString) -> Result<CString, Error> {
    let s: String = env.get_string(value)?.into();
    Ok(CString::new(s).unwrap_or_default())
}

fn chars_to_jstring(env: &mut JNIEnv, ptr: *const c_char) -> jstring {
    if ptr.is_null() {
        return std::ptr::null_mut();
    }
    // SAFETY: the C API documents the returned string is NUL-terminated and valid.
    let s = unsafe { std::ffi::CStr::from_ptr(ptr) }.to_string_lossy();
    match env.new_string(s) {
        Ok(s) => s.into_raw(),
        Err(_) => std::ptr::null_mut(),
    }
}

fn floats<'a>(env: &'a mut JNIEnv, array: &'a JFloatArray) -> Result<Vec<f32>, Error> {
    let len = env.get_array_length(array)? as usize;
    let mut buffer = vec![0f32; len];
    env.get_float_array_region(array, 0, &mut buffer)?;
    Ok(buffer)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_keshabstudios_tinyasrkit_TinyasrJni_nativeLastError(
    env: JNIEnv,
    _class: JClass,
) -> jstring {
    let message = LAST_ERROR.with(|e| e.borrow().clone());
    match env.new_string(message) {
        Ok(s) => s.into_raw(),
        Err(_) => std::ptr::null_mut(),
    }
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_keshabstudios_tinyasrkit_TinyasrJni_nativeVersion(
    _env: JNIEnv,
    _class: JClass,
) -> jint {
    unsafe { tinyasr_version() as jint }
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_keshabstudios_tinyasrkit_TinyasrJni_nativeLoad(
    mut env: JNIEnv,
    _class: JClass,
    model_path: JString,
    vad_path: JString,
) -> jlong {
    let model_c = match jstring_to_c(&mut env, &model_path) {
        Ok(c) => c,
        Err(_) => return 0,
    };
    let vad_c = match jstring_to_c(&mut env, &vad_path) {
        Ok(c) => c,
        Err(_) => return 0,
    };
    let mut err = vec![0u8; 512];
    let ptr = unsafe { tinyasr_load_file(model_c.as_ptr(), vad_c.as_ptr(), err.as_mut_ptr() as *mut c_char, err.len()) };
    if ptr.is_null() {
        set_last_error(err_message(&err));
        return 0;
    }
    ptr as jlong
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_keshabstudios_tinyasrkit_TinyasrJni_nativeSetParaFile(
    mut env: JNIEnv,
    _class: JClass,
    models: jlong,
    para_path: JString,
) -> jint {
    if models == 0 {
        set_last_error("null models".into());
        return 0;
    }
    let para_c = match jstring_to_c(&mut env, &para_path) {
        Ok(c) => c,
        Err(_) => return 0,
    };
    let mut err = vec![0u8; 512];
    let rc = unsafe { tinyasr_set_para_file(models as *mut c_void, para_c.as_ptr(), err.as_mut_ptr() as *mut c_char, err.len()) };
    if rc != 1 {
        set_last_error(err_message(&err));
    }
    rc
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_keshabstudios_tinyasrkit_TinyasrJni_nativeFree(
    _env: JNIEnv,
    _class: JClass,
    models: jlong,
) {
    if models == 0 {
        return;
    }
    unsafe { tinyasr_free(models as *mut c_void) };
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_keshabstudios_tinyasrkit_TinyasrJni_nativeChunkMs(
    _env: JNIEnv,
    _class: JClass,
    models: jlong,
) -> jint {
    if models == 0 {
        return 0;
    }
    unsafe { tinyasr_chunk_ms(models as *const c_void) as jint }
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_keshabstudios_tinyasrkit_TinyasrJni_nativeLangCount(
    _env: JNIEnv,
    _class: JClass,
    models: jlong,
) -> jint {
    if models == 0 {
        return 0;
    }
    unsafe { tinyasr_lang_count(models as *const c_void) as jint }
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_keshabstudios_tinyasrkit_TinyasrJni_nativeLang(
    mut env: JNIEnv,
    _class: JClass,
    models: jlong,
    index: jint,
) -> jstring {
    if models == 0 {
        return std::ptr::null_mut();
    }
    let ptr = unsafe { tinyasr_lang(models as *const c_void, index as u32) };
    chars_to_jstring(&mut env, ptr)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_keshabstudios_tinyasrkit_TinyasrJni_nativeSetThreads(
    _env: JNIEnv,
    _class: JClass,
    models: jlong,
    threads: jint,
) {
    if models == 0 {
        return;
    }
    unsafe { tinyasr_set_threads(models as *mut c_void, threads as u32) };
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_keshabstudios_tinyasrkit_TinyasrJni_nativeSessionNew(
    mut env: JNIEnv,
    _class: JClass,
    models: jlong,
    language: JString,
    beam: jint,
    low_cpu: bool,
) -> jlong {
    if models == 0 {
        set_last_error("null models".into());
        return 0;
    }
    let lang_c = match jstring_to_c(&mut env, &language) {
        Ok(c) => c,
        Err(_) => return 0,
    };
    let mut err = vec![0u8; 512];
    let ptr = unsafe {
        tinyasr_session_new(
            models as *const c_void,
            lang_c.as_ptr(),
            std::ptr::null(),
            beam as u32,
            i32::from(low_cpu),
            err.as_mut_ptr() as *mut c_char,
            err.len(),
        )
    };
    if ptr.is_null() {
        set_last_error(err_message(&err));
        return 0;
    }
    ptr as jlong
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_keshabstudios_tinyasrkit_TinyasrJni_nativeSessionPush(
    mut env: JNIEnv,
    _class: JClass,
    session: jlong,
    pcm: JFloatArray,
) -> jstring {
    if session == 0 {
        set_last_error("null session".into());
        return std::ptr::null_mut();
    }
    let samples = match floats(&mut env, &pcm) {
        Ok(s) => s,
        Err(_) => return std::ptr::null_mut(),
    };
    let json = unsafe { tinyasr_session_push(session as *mut c_void, samples.as_ptr(), samples.len()) };
    chars_to_jstring(&mut env, json)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_keshabstudios_tinyasrkit_TinyasrJni_nativeSessionFinish(
    mut env: JNIEnv,
    _class: JClass,
    session: jlong,
) -> jstring {
    if session == 0 {
        set_last_error("null session".into());
        return std::ptr::null_mut();
    }
    let json = unsafe { tinyasr_session_finish(session as *mut c_void) };
    chars_to_jstring(&mut env, json)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_keshabstudios_tinyasrkit_TinyasrJni_nativeSessionLang(
    mut env: JNIEnv,
    _class: JClass,
    session: jlong,
) -> jstring {
    if session == 0 {
        return std::ptr::null_mut();
    }
    let ptr = unsafe { tinyasr_session_lang(session as *const c_void) };
    chars_to_jstring(&mut env, ptr)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_keshabstudios_tinyasrkit_TinyasrJni_nativeSessionSetContext(
    mut env: JNIEnv,
    _class: JClass,
    session: jlong,
    title: JString,
    description: JString,
    caption: JString,
    score: jfloat,
) {
    if session == 0 {
        return;
    }
    let t = jstring_to_c(&mut env, &title).unwrap_or_default();
    let d = jstring_to_c(&mut env, &description).unwrap_or_default();
    let c = jstring_to_c(&mut env, &caption).unwrap_or_default();
    unsafe { tinyasr_session_set_context(session as *mut c_void, t.as_ptr(), d.as_ptr(), c.as_ptr(), score) };
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_keshabstudios_tinyasrkit_TinyasrJni_nativeSessionFree(
    _env: JNIEnv,
    _class: JClass,
    session: jlong,
) {
    if session == 0 {
        return;
    }
    unsafe { tinyasr_session_free(session as *mut c_void) };
}

// ------------------------------------------------------------------ tinylid

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_keshabstudios_tinyasrkit_TinyasrJni_nativeLidLoad(
    env: JNIEnv,
    _class: JClass,
    model_bytes: JByteArray,
) -> jlong {
    let len = match env.get_array_length(&model_bytes) {
        Ok(l) => l as usize,
        Err(_) => return 0,
    };
    let mut buffer = vec![0i8; len];
    if env.get_byte_array_region(&model_bytes, 0, &mut buffer).is_err() {
        return 0;
    }
    let ptr = unsafe { tinylid_load(buffer.as_ptr() as *const u8, len) };
    if ptr.is_null() {
        set_last_error("tinylid_load failed (invalid model file)".into());
        return 0;
    }
    ptr as jlong
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_keshabstudios_tinyasrkit_TinyasrJni_nativeLidFree(
    _env: JNIEnv,
    _class: JClass,
    lid: jlong,
) {
    if lid == 0 {
        return;
    }
    unsafe { tinylid_free(lid as *mut c_void) };
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_keshabstudios_tinyasrkit_TinyasrJni_nativeLidNumLanguages(
    _env: JNIEnv,
    _class: JClass,
    lid: jlong,
) -> jint {
    if lid == 0 {
        return 0;
    }
    unsafe { tinylid_num_languages(lid as *const c_void) as jint }
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_keshabstudios_tinyasrkit_TinyasrJni_nativeLidLanguage(
    mut env: JNIEnv,
    _class: JClass,
    lid: jlong,
    index: jint,
) -> jstring {
    if lid == 0 {
        return std::ptr::null_mut();
    }
    let ptr = unsafe { tinylid_language(lid as *const c_void, index as u32) };
    chars_to_jstring(&mut env, ptr)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_keshabstudios_tinyasrkit_TinyasrJni_nativeLidSetThreads(
    _env: JNIEnv,
    _class: JClass,
    lid: jlong,
    threads: jint,
) {
    if lid == 0 {
        return;
    }
    unsafe { tinylid_set_threads(lid as *mut c_void, threads as u32) };
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_keshabstudios_tinyasrkit_TinyasrJni_nativeLidSetVad(
    env: JNIEnv,
    _class: JClass,
    lid: jlong,
    vad_bytes: JByteArray,
) -> jint {
    if lid == 0 {
        set_last_error("null lid".into());
        return -1;
    }
    let len = match env.get_array_length(&vad_bytes) {
        Ok(l) => l as usize,
        Err(_) => return -1,
    };
    let mut buffer = vec![0i8; len];
    if env.get_byte_array_region(&vad_bytes, 0, &mut buffer).is_err() {
        return -1;
    }
    unsafe { tinylid_set_vad(lid as *mut c_void, buffer.as_ptr() as *const u8, len) }
}

/// Detect which of `candidates` (comma-separated) is spoken.
/// Returns "lang,p" or "" when there is no speech / no candidate matched.
#[unsafe(no_mangle)]
pub extern "system" fn Java_com_keshabstudios_tinyasrkit_TinyasrJni_nativeLidDetect(
    mut env: JNIEnv,
    _class: JClass,
    lid: jlong,
    pcm: JFloatArray,
    candidates: JString,
) -> jstring {
    if lid == 0 {
        set_last_error("null lid".into());
        return std::ptr::null_mut();
    }
    let samples = match floats(&mut env, &pcm) {
        Ok(s) => s,
        Err(_) => return std::ptr::null_mut(),
    };
    let candidates_c = match jstring_to_c(&mut env, &candidates) {
        Ok(c) => c,
        Err(_) => return std::ptr::null_mut(),
    };
    let mut lang_out = vec![0u8; 32];
    let mut p_out: f32 = 0.0;
    let rc = unsafe {
        tinylid_detect(
            lid as *const c_void,
            samples.as_ptr(),
            samples.len(),
            candidates_c.as_ptr(),
            lang_out.as_mut_ptr() as *mut c_char,
            lang_out.len(),
            &mut p_out,
        )
    };
    let output = if rc == 1 {
        let lang = err_message(&lang_out);
        if lang.is_empty() {
            String::new()
        } else {
            format!("{lang},{p_out}")
        }
    } else {
        String::new()
    };
    match env.new_string(output) {
        Ok(s) => s.into_raw(),
        Err(_) => std::ptr::null_mut(),
    }
}
