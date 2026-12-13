#include <jni.h>
#include <android/log.h>
#include <atomic>
#include <cstdio>
#include <string>
#include "whisper.h"

#define TAG "AriaWhisperJNI"
#define LOGI(...) __android_log_print(ANDROID_LOG_INFO, TAG, __VA_ARGS__)
#define LOGE(...) __android_log_print(ANDROID_LOG_ERROR, TAG, __VA_ARGS__)

struct AriaWhisperHandle {
    whisper_context *ctx = nullptr;
    std::atomic<bool> abort_requested{false};
};

static bool aria_abort_callback(void *user_data) {
    auto *flag = static_cast<std::atomic<bool> *>(user_data);
    return flag != nullptr && flag->load(std::memory_order_acquire);
}

extern "C" {

JNIEXPORT jlong JNICALL
Java_com_aicompanion_app_ai_1companion_voice_WhisperCppEngine_nativeInitContext(
        JNIEnv *env,
        jobject /* thiz */,
        jstring model_path_str) {
    if (model_path_str == nullptr) return 0;
    const char *model_path = env->GetStringUTFChars(model_path_str, nullptr);
    if (model_path == nullptr) return 0;

    whisper_context_params cparams = whisper_context_default_params();
    cparams.use_gpu = false;
    whisper_context *ctx = whisper_init_from_file_with_params(model_path, cparams);
    env->ReleaseStringUTFChars(model_path_str, model_path);

    if (ctx == nullptr) {
        LOGE("whisper_init_from_file_with_params returned null");
        return 0;
    }
    LOGI("Initialized whisper_context successfully | sys: %s", whisper_print_system_info());
    auto *handle = new AriaWhisperHandle();
    handle->ctx = ctx;
    handle->abort_requested.store(false, std::memory_order_release);
    return reinterpret_cast<jlong>(handle);
}

JNIEXPORT void JNICALL
Java_com_aicompanion_app_ai_1companion_voice_WhisperCppEngine_nativeFreeContext(
        JNIEnv * /* env */,
        jobject /* thiz */,
        jlong context_ptr) {
    auto *handle = reinterpret_cast<AriaWhisperHandle *>(context_ptr);
    if (handle != nullptr) {
        if (handle->ctx != nullptr) {
            whisper_free(handle->ctx);
            handle->ctx = nullptr;
        }
        delete handle;
        LOGI("Freed whisper_context safely");
    }
}

JNIEXPORT void JNICALL
Java_com_aicompanion_app_ai_1companion_voice_WhisperCppEngine_nativeRequestAbort(
        JNIEnv * /* env */,
        jobject /* thiz */,
        jlong context_ptr) {
    auto *handle = reinterpret_cast<AriaWhisperHandle *>(context_ptr);
    if (handle != nullptr) {
        handle->abort_requested.store(true, std::memory_order_release);
    }
}

JNIEXPORT jobjectArray JNICALL
Java_com_aicompanion_app_ai_1companion_voice_WhisperCppEngine_nativeTranscribe(
        JNIEnv *env,
        jobject /* thiz */,
        jlong context_ptr,
        jfloatArray audio_data,
        jint num_threads,
        jstring language_str,
        jstring initial_prompt_str,
        jboolean no_timestamps,
        jboolean single_segment,
        jint best_of,
        jfloat temperature_inc,
        jint audio_ctx,
        jint max_tokens) {
    auto *handle = reinterpret_cast<AriaWhisperHandle *>(context_ptr);
    if (handle == nullptr || handle->ctx == nullptr || audio_data == nullptr) {
        return nullptr;
    }

    handle->abort_requested.store(false, std::memory_order_release);
    whisper_context *ctx = handle->ctx;

    const jsize n_samples = env->GetArrayLength(audio_data);
    jfloat *samples = env->GetFloatArrayElements(audio_data, nullptr);
    if (samples == nullptr) return nullptr;

    const char *lang_c = language_str != nullptr
            ? env->GetStringUTFChars(language_str, nullptr)
            : nullptr;
    const char *prompt_c = initial_prompt_str != nullptr
            ? env->GetStringUTFChars(initial_prompt_str, nullptr)
            : nullptr;

    whisper_full_params params = whisper_full_default_params(WHISPER_SAMPLING_GREEDY);
    params.print_realtime = false;
    params.print_progress = false;
    params.print_timestamps = false;
    params.print_special = false;
    params.translate = false; // Always preserve original spoken language
    params.n_threads = num_threads > 0 ? num_threads : 4;
    params.offset_ms = 0;
    params.no_context = true;
    params.no_timestamps = (no_timestamps == JNI_TRUE);
    params.single_segment = (single_segment == JNI_TRUE);
    params.greedy.best_of = best_of > 0 ? best_of : 1;
    params.temperature_inc = temperature_inc;
    params.audio_ctx = audio_ctx > 0 ? audio_ctx : 0;
    params.max_tokens = max_tokens > 0 ? max_tokens : 0;
    params.abort_callback = aria_abort_callback;
    params.abort_callback_user_data = &handle->abort_requested;

    std::string lang_copy = (lang_c != nullptr && lang_c[0] != '\0') ? lang_c : "auto";
    params.language = lang_copy.c_str();
    params.detect_language = false;

    std::string prompt_copy;
    if (prompt_c != nullptr && prompt_c[0] != '\0') {
        prompt_copy = prompt_c;
        params.initial_prompt = prompt_copy.c_str();
    }

    whisper_reset_timings(ctx);
    const int rc = whisper_full(ctx, params, samples, n_samples);

    env->ReleaseFloatArrayElements(audio_data, samples, JNI_ABORT);
    if (lang_c != nullptr) env->ReleaseStringUTFChars(language_str, lang_c);
    if (prompt_c != nullptr) env->ReleaseStringUTFChars(initial_prompt_str, prompt_c);

    if (rc != 0 || handle->abort_requested.load(std::memory_order_acquire)) {
        LOGE("whisper_full failed or aborted (rc=%d)", rc);
        return nullptr;
    }

    const int n_segments = whisper_full_n_segments(ctx);
    std::string transcript;
    for (int i = 0; i < n_segments; ++i) {
        const char *seg = whisper_full_get_segment_text(ctx, i);
        if (seg != nullptr) {
            transcript += seg;
        }
    }

    const int lang_id = whisper_full_lang_id(ctx);
    const char *detected_lang = (lang_id >= 0) ? whisper_lang_str(lang_id) : lang_copy.c_str();
    if (detected_lang == nullptr) detected_lang = "";

    const whisper_timings *t = whisper_get_timings(ctx);
    char timings_buf[256];
    if (t != nullptr) {
        std::snprintf(
                timings_buf,
                sizeof(timings_buf),
                "sample=%.1f;prompt=%.1f;encode=%.1f;decode=%.1f;batchd=%.1f",
                t->sample_ms,
                t->prompt_ms,
                t->encode_ms,
                t->decode_ms,
                t->batchd_ms);
    } else {
        timings_buf[0] = '\0';
    }

    const char *sys_info = whisper_print_system_info();
    if (sys_info == nullptr) sys_info = "";

    jclass str_cls = env->FindClass("java/lang/String");
    jobjectArray out = env->NewObjectArray(4, str_cls, nullptr);
    env->SetObjectArrayElement(out, 0, env->NewStringUTF(detected_lang));
    env->SetObjectArrayElement(out, 1, env->NewStringUTF(transcript.c_str()));
    env->SetObjectArrayElement(out, 2, env->NewStringUTF(timings_buf));
    env->SetObjectArrayElement(out, 3, env->NewStringUTF(sys_info));
    return out;
}

} // extern "C"
