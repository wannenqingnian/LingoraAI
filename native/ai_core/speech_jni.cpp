#include <android/log.h>
#include <jni.h>

#include <c-api.h>

#include "hardware_probe.h"
#include "streaming_asr.h"

#include <algorithm>
#include <array>
#include <cstdint>
#include <fstream>
#include <limits>
#include <mutex>
#include <string>
#include <thread>
#include <vector>

#if defined(__ANDROID__)

namespace {
thread_local std::string speech_error;

int32_t optimal_asr_threads() {
    const auto cores = static_cast<int32_t>(std::thread::hardware_concurrency());
    if (cores <= 0) return 4;
    return std::clamp(cores / 2, 2, 4);
}

struct SenseVoiceCache {
    std::mutex mutex;
    std::string key;
    const SherpaOnnxOfflineRecognizer* recognizer = nullptr;

    const SherpaOnnxOfflineRecognizer* get_or_create(
        const std::string& model,
        const std::string& tokens,
        const std::string& language_hint) {
        const std::string lang = language_hint.empty() ? "auto" : language_hint;
        const std::string next_key = model + "\n" + tokens + "\n" + lang;
        if (recognizer != nullptr && key == next_key) {
            return recognizer;
        }
        if (recognizer != nullptr) {
            SherpaOnnxDestroyOfflineRecognizer(recognizer);
            recognizer = nullptr;
            key.clear();
        }
        SherpaOnnxOfflineRecognizerConfig config{};
        config.feat_config.sample_rate = 16000;
        config.feat_config.feature_dim = 80;
        config.model_config.sense_voice.model = model.c_str();
        config.model_config.sense_voice.language = lang.c_str();
        config.model_config.sense_voice.use_itn = 1;
        config.model_config.tokens = tokens.c_str();
        config.model_config.num_threads = optimal_asr_threads();
        config.model_config.provider = "cpu";
        config.decoding_method = "greedy_search";

        recognizer = SherpaOnnxCreateOfflineRecognizer(&config);
        if (recognizer != nullptr) {
            key = next_key;
            __android_log_print(
                ANDROID_LOG_INFO,
                "LingoraSpeech",
                "SenseVoice cached session created (cpu, threads=%d, lang=%s)",
                config.model_config.num_threads,
                lang.c_str());
        }
        return recognizer;
    }

    void release() {
        std::lock_guard<std::mutex> lock(mutex);
        if (recognizer != nullptr) {
            SherpaOnnxDestroyOfflineRecognizer(recognizer);
            recognizer = nullptr;
            key.clear();
        }
    }
};

struct GtcrnCache {
    std::mutex mutex;
    std::string model_path;
    const SherpaOnnxOfflineSpeechDenoiser* denoiser = nullptr;

    const SherpaOnnxOfflineSpeechDenoiser* get_or_create(const std::string& model) {
        if (denoiser != nullptr && model_path == model) {
            return denoiser;
        }
        if (denoiser != nullptr) {
            SherpaOnnxDestroyOfflineSpeechDenoiser(denoiser);
            denoiser = nullptr;
            model_path.clear();
        }
        SherpaOnnxOfflineSpeechDenoiserConfig config{};
        config.model.gtcrn.model = model.c_str();
        config.model.num_threads = optimal_asr_threads();
        config.model.provider = "cpu";
        config.model.debug = 0;
        denoiser = SherpaOnnxCreateOfflineSpeechDenoiser(&config);
        if (denoiser != nullptr) {
            model_path = model;
        }
        return denoiser;
    }

    void release() {
        std::lock_guard<std::mutex> lock(mutex);
        if (denoiser != nullptr) {
            SherpaOnnxDestroyOfflineSpeechDenoiser(denoiser);
            denoiser = nullptr;
            model_path.clear();
        }
    }
};

struct PunctuationCache {
    std::mutex mutex;
    std::string model_path;
    const SherpaOnnxOfflinePunctuation* punct = nullptr;

    const SherpaOnnxOfflinePunctuation* get_or_create(const std::string& model) {
        if (punct != nullptr && model_path == model) {
            return punct;
        }
        if (punct != nullptr) {
            SherpaOnnxDestroyOfflinePunctuation(punct);
            punct = nullptr;
            model_path.clear();
        }
        SherpaOnnxOfflinePunctuationConfig config{};
        config.model.ct_transformer = model.c_str();
        config.model.num_threads = optimal_asr_threads();
        config.model.provider = "cpu";
        config.model.debug = 0;
        punct = SherpaOnnxCreateOfflinePunctuation(&config);
        if (punct != nullptr) {
            model_path = model;
        }
        return punct;
    }

    void release() {
        std::lock_guard<std::mutex> lock(mutex);
        if (punct != nullptr) {
            SherpaOnnxDestroyOfflinePunctuation(punct);
            punct = nullptr;
            model_path.clear();
        }
    }
};

SenseVoiceCache g_sense_voice_cache;
GtcrnCache g_gtcrn_cache;
PunctuationCache g_punct_cache;

std::string read_string(JNIEnv* env, jstring value) {
    if (value == nullptr) return {};
    const char* bytes = env->GetStringUTFChars(value, nullptr);
    if (bytes == nullptr) throw std::runtime_error("Could not read a path argument.");
    std::string text(bytes);
    env->ReleaseStringUTFChars(value, bytes);
    return text;
}

std::vector<float> read_pcm16(const std::string& path) {
    std::ifstream input(path, std::ios::binary | std::ios::ate);
    if (!input) throw std::runtime_error("Could not open the recorded audio.");
    const auto end = input.tellg();
    if (end <= 0 || end % 2 != 0) {
        throw std::runtime_error("The recorded audio is not valid 16-bit PCM.");
    }
    if (end / 2 > std::numeric_limits<int32_t>::max()) {
        throw std::runtime_error("The recorded audio is too long.");
    }
    input.seekg(0);
    std::vector<std::uint8_t> bytes(static_cast<std::size_t>(end));
    if (!input.read(reinterpret_cast<char*>(bytes.data()), end)) {
        throw std::runtime_error("Could not read the recorded audio.");
    }
    std::vector<float> samples(bytes.size() / 2);
    for (std::size_t index = 0; index < samples.size(); ++index) {
        const auto sample = static_cast<std::int16_t>(
            static_cast<std::uint16_t>(bytes[index * 2]) |
            (static_cast<std::uint16_t>(bytes[index * 2 + 1]) << 8));
        samples[index] = static_cast<float>(sample) / 32768.0f;
    }
    return samples;
}

jstring response(JNIEnv* env, const std::string& text) {
    return env->NewStringUTF(text.c_str());
}

jbyteArray streaming_update(
    JNIEnv* env, const std::optional<lingora::StreamingAsrUpdate>& update) {
    if (!update) return nullptr;
    const auto size = static_cast<jsize>(update->text.size());
    const jbyte status = update->is_final ? 1 : 0;
    auto* bytes = env->NewByteArray(size + 1);
    if (bytes != nullptr) {
        env->SetByteArrayRegion(bytes, 0, 1, &status);
        env->SetByteArrayRegion(
            bytes, 1, size, reinterpret_cast<const jbyte*>(update->text.data()));
    }
    return bytes;
}

void streaming_error(JNIEnv* env, const char* message) {
    if (env->ExceptionCheck()) return;
    const auto type = env->FindClass("java/lang/IllegalStateException");
    if (type != nullptr) env->ThrowNew(type, message);
}
}

extern "C" JNIEXPORT jlong JNICALL
Java_app_lingora_lingora_1ai_StreamingSpeechCapture_nativeCreate(
    JNIEnv* env, jobject, jstring encoder, jstring decoder, jstring joiner, jstring tokens) {
    try {
        return reinterpret_cast<jlong>(new lingora::StreamingAsr(
            read_string(env, encoder), read_string(env, decoder),
            read_string(env, joiner), read_string(env, tokens)));
    } catch (const std::exception& error) {
        streaming_error(env, error.what());
        return 0;
    }
}

extern "C" JNIEXPORT jbyteArray JNICALL
Java_app_lingora_lingora_1ai_StreamingSpeechCapture_nativeAccept(
    JNIEnv* env, jobject, jlong handle, jshortArray audio, jint count) {
    try {
        auto* recognizer = reinterpret_cast<lingora::StreamingAsr*>(handle);
        if (recognizer == nullptr || audio == nullptr || count <= 0 ||
            count > lingora::StreamingAsr::sample_rate || count > env->GetArrayLength(audio)) {
            throw std::invalid_argument("Invalid streaming ASR audio chunk.");
        }
        std::vector<jshort> pcm(static_cast<std::size_t>(count));
        env->GetShortArrayRegion(audio, 0, count, pcm.data());
        if (env->ExceptionCheck()) return nullptr;
        std::vector<float> samples(pcm.size());
        for (std::size_t index = 0; index < samples.size(); ++index) {
            samples[index] = static_cast<float>(pcm[index]) / 32768.0f;
        }
        return streaming_update(env, recognizer->accept(samples.data(), count));
    } catch (const std::exception& error) {
        streaming_error(env, error.what());
        return nullptr;
    }
}

extern "C" JNIEXPORT jbyteArray JNICALL
Java_app_lingora_lingora_1ai_StreamingSpeechCapture_nativeFinish(
    JNIEnv* env, jobject, jlong handle) {
    try {
        auto* recognizer = reinterpret_cast<lingora::StreamingAsr*>(handle);
        return recognizer == nullptr ? nullptr : streaming_update(env, recognizer->finish());
    } catch (const std::exception& error) {
        streaming_error(env, error.what());
        return nullptr;
    }
}

extern "C" JNIEXPORT void JNICALL
Java_app_lingora_lingora_1ai_StreamingSpeechCapture_nativeDestroy(
    JNIEnv*, jobject, jlong handle) {
    delete reinterpret_cast<lingora::StreamingAsr*>(handle);
}

extern "C" JNIEXPORT jboolean JNICALL
Java_app_lingora_lingora_1ai_MainActivity_nativeWarmupSenseVoice(
    JNIEnv* env,
    jobject,
    jstring model_path,
    jstring tokens_path,
    jstring language) {
    try {
        const auto model = read_string(env, model_path);
        const auto tokens = read_string(env, tokens_path);
        const auto language_hint = read_string(env, language);
        if (model.empty() || tokens.empty()) {
            return JNI_FALSE;
        }
        std::lock_guard<std::mutex> lock(g_sense_voice_cache.mutex);
        const auto* recognizer =
            g_sense_voice_cache.get_or_create(model, tokens, language_hint);
        return recognizer != nullptr ? JNI_TRUE : JNI_FALSE;
    } catch (const std::exception& error) {
        speech_error = error.what();
        return JNI_FALSE;
    }
}

extern "C" JNIEXPORT void JNICALL
Java_app_lingora_lingora_1ai_MainActivity_nativeReleaseSpeechCache(
    JNIEnv*,
    jobject) {
    g_sense_voice_cache.release();
    g_gtcrn_cache.release();
    g_punct_cache.release();
}

extern "C" JNIEXPORT jstring JNICALL
Java_app_lingora_lingora_1ai_MainActivity_nativeRecognizeSenseVoice(
    JNIEnv* env,
    jobject,
    jstring model_path,
    jstring tokens_path,
    jstring audio_path,
    jstring language) {
    const SherpaOnnxOfflineStream* stream = nullptr;
    const SherpaOnnxOfflineRecognizerResult* result = nullptr;
    try {
        const auto model = read_string(env, model_path);
        const auto tokens = read_string(env, tokens_path);
        const auto audio = read_string(env, audio_path);
        const auto language_hint = read_string(env, language);
        if (model.empty() || tokens.empty() || audio.empty()) {
            throw std::runtime_error("The ASR model, tokens and audio paths are required.");
        }
        auto samples = read_pcm16(audio);

        std::lock_guard<std::mutex> lock(g_sense_voice_cache.mutex);
        const auto* recognizer =
            g_sense_voice_cache.get_or_create(model, tokens, language_hint);
        if (recognizer == nullptr) {
            throw std::runtime_error("sherpa-onnx could not load the SenseVoice model.");
        }
        stream = SherpaOnnxCreateOfflineStream(recognizer);
        if (stream == nullptr) {
            throw std::runtime_error("sherpa-onnx could not create a SenseVoice stream.");
        }
        SherpaOnnxAcceptWaveformOffline(
            stream,
            16000,
            samples.data(),
            static_cast<int32_t>(samples.size()));
        SherpaOnnxDecodeOfflineStream(recognizer, stream);
        result = SherpaOnnxGetOfflineStreamResult(stream);
        std::string transcript;
        if (result != nullptr && result->text != nullptr) {
            transcript = result->text;
        }
        if (result != nullptr) {
            SherpaOnnxDestroyOfflineRecognizerResult(result);
            result = nullptr;
        }
        SherpaOnnxDestroyOfflineStream(stream);
        stream = nullptr;
        if (transcript.empty()) {
            throw std::runtime_error("The ASR model returned an empty transcript.");
        }
        speech_error.clear();
        return response(env, transcript);
    } catch (const std::exception& error) {
        speech_error = error.what();
        if (result != nullptr) SherpaOnnxDestroyOfflineRecognizerResult(result);
        if (stream != nullptr) SherpaOnnxDestroyOfflineStream(stream);
        return nullptr;
    }
}

extern "C" JNIEXPORT jstring JNICALL
Java_app_lingora_lingora_1ai_MainActivity_nativeSpeechError(
    JNIEnv* env,
    jobject) {
    return response(env, speech_error);
}

extern "C" JNIEXPORT jlong JNICALL
Java_app_lingora_lingora_1ai_MainActivity_nativeCreateVad(
    JNIEnv* env,
    jobject,
    jstring model_path,
    jfloat threshold,
    jfloat minimum_silence_seconds,
    jfloat minimum_speech_seconds,
    jint window_size) {
    try {
        const auto model = read_string(env, model_path);
        if (model.empty()) {
            throw std::runtime_error("The Silero VAD model path is required.");
        }
        if (threshold <= 0.0f || threshold >= 1.0f ||
            minimum_silence_seconds <= 0.0f ||
            minimum_speech_seconds <= 0.0f ||
            window_size != 512) {
            throw std::runtime_error("The Silero VAD configuration is invalid.");
        }
        SherpaOnnxVadModelConfig config{};
        config.silero_vad.model = model.c_str();
        config.silero_vad.threshold = threshold;
        config.silero_vad.min_silence_duration = minimum_silence_seconds;
        config.silero_vad.min_speech_duration = minimum_speech_seconds;
        config.silero_vad.window_size = window_size;
        config.silero_vad.max_speech_duration = 30.0f;
        config.sample_rate = 16000;
        config.num_threads = 1;
        config.provider = "cpu";
        config.debug = 0;
        const auto* detector = SherpaOnnxCreateVoiceActivityDetector(&config, 60.0f);
        if (detector == nullptr) {
            throw std::runtime_error("sherpa-onnx could not load the Silero VAD model.");
        }
        speech_error.clear();
        return reinterpret_cast<jlong>(detector);
    } catch (const std::exception& error) {
        speech_error = error.what();
        return 0;
    }
}

extern "C" JNIEXPORT jint JNICALL
Java_app_lingora_lingora_1ai_MainActivity_nativeVadAccept(
    JNIEnv* env,
    jobject,
    jlong handle,
    jshortArray audio,
    jint length) {
    auto* detector = reinterpret_cast<const SherpaOnnxVoiceActivityDetector*>(handle);
    if (detector == nullptr || audio == nullptr || length <= 0) {
        speech_error = "The Silero VAD handle or audio buffer is invalid.";
        return -1;
    }
    try {
        const jsize available = env->GetArrayLength(audio);
        if (length > available || length > 16000 * 30) {
            throw std::runtime_error("The Silero VAD audio chunk is too large.");
        }
        std::vector<jshort> pcm(static_cast<std::size_t>(length));
        env->GetShortArrayRegion(audio, 0, length, pcm.data());
        if (env->ExceptionCheck()) throw std::runtime_error("Could not read PCM samples.");
        for (int32_t offset = 0; offset + 512 <= length; offset += 512) {
            std::array<float, 512> samples{};
            for (int32_t index = 0; index < 512; ++index) {
                samples[static_cast<std::size_t>(index)] =
                    static_cast<float>(pcm[static_cast<std::size_t>(offset + index)]) /
                    32768.0f;
            }
            SherpaOnnxVoiceActivityDetectorAcceptWaveform(
                detector, samples.data(), 512);
        }
        const int result = SherpaOnnxVoiceActivityDetectorEmpty(detector) == 0
                               ? 2
                               : (SherpaOnnxVoiceActivityDetectorDetected(detector) != 0
                                      ? 1
                                      : 0);
        if (result == 2) {
            SherpaOnnxVoiceActivityDetectorPop(detector);
        }
        speech_error.clear();
        return result;
    } catch (const std::exception& error) {
        speech_error = error.what();
        return -1;
    }
}

extern "C" JNIEXPORT void JNICALL
Java_app_lingora_lingora_1ai_MainActivity_nativeDestroyVad(
    JNIEnv*,
    jobject,
    jlong handle) {
    auto* detector = reinterpret_cast<const SherpaOnnxVoiceActivityDetector*>(handle);
    if (detector != nullptr) {
        SherpaOnnxDestroyVoiceActivityDetector(detector);
    }
}

extern "C" JNIEXPORT jstring JNICALL
Java_app_lingora_lingora_1ai_MainActivity_nativeRecognizeWhisper(
    JNIEnv* env,
    jobject,
    jstring encoder_path,
    jstring decoder_path,
    jstring tokens_path,
    jstring audio_path,
    jstring language) {
    const SherpaOnnxOfflineRecognizer* recognizer = nullptr;
    const SherpaOnnxOfflineStream* stream = nullptr;
    const SherpaOnnxOfflineRecognizerResult* result = nullptr;
    try {
        const auto encoder = read_string(env, encoder_path);
        const auto decoder = read_string(env, decoder_path);
        const auto tokens = read_string(env, tokens_path);
        const auto audio = read_string(env, audio_path);
        const auto language_hint = read_string(env, language);
        if (encoder.empty() || decoder.empty() || tokens.empty() || audio.empty()) {
            throw std::runtime_error("Whisper encoder, decoder, tokens and audio paths are required.");
        }
        auto samples = read_pcm16(audio);

        SherpaOnnxOfflineRecognizerConfig config{};
        config.feat_config.sample_rate = 16000;
        config.feat_config.feature_dim = 80;
        config.model_config.whisper.encoder = encoder.c_str();
        config.model_config.whisper.decoder = decoder.c_str();
        config.model_config.whisper.language =
            language_hint.empty() || language_hint == "auto" ? "" : language_hint.c_str();
        config.model_config.whisper.task = "transcribe";
        config.model_config.whisper.tail_paddings = -1;
        config.model_config.tokens = tokens.c_str();
        config.model_config.num_threads = 2;
        config.model_config.provider = "cpu";
        config.decoding_method = "greedy_search";

        recognizer = SherpaOnnxCreateOfflineRecognizer(&config);
        if (recognizer == nullptr) {
            throw std::runtime_error("sherpa-onnx could not load the Whisper model.");
        }
        stream = SherpaOnnxCreateOfflineStream(recognizer);
        if (stream == nullptr) {
            throw std::runtime_error("sherpa-onnx could not create a Whisper stream.");
        }
        SherpaOnnxAcceptWaveformOffline(
            stream, 16000, samples.data(), static_cast<int32_t>(samples.size()));
        SherpaOnnxDecodeOfflineStream(recognizer, stream);
        result = SherpaOnnxGetOfflineStreamResult(stream);
        std::string transcript;
        if (result != nullptr && result->text != nullptr) {
            transcript = result->text;
        }
        if (result != nullptr) SherpaOnnxDestroyOfflineRecognizerResult(result);
        SherpaOnnxDestroyOfflineStream(stream);
        SherpaOnnxDestroyOfflineRecognizer(recognizer);
        speech_error.clear();
        return response(env, transcript);
    } catch (const std::exception& error) {
        speech_error = error.what();
        if (result != nullptr) SherpaOnnxDestroyOfflineRecognizerResult(result);
        if (stream != nullptr) SherpaOnnxDestroyOfflineStream(stream);
        if (recognizer != nullptr) SherpaOnnxDestroyOfflineRecognizer(recognizer);
        return nullptr;
    }
}

extern "C" JNIEXPORT jstring JNICALL
Java_app_lingora_lingora_1ai_MainActivity_nativeRecognizeQwen3Asr(
    JNIEnv* env,
    jobject,
    jstring conv_frontend_path,
    jstring encoder_path,
    jstring decoder_path,
    jstring tokenizer_dir,
    jstring audio_path) {
    const SherpaOnnxOfflineRecognizer* recognizer = nullptr;
    const SherpaOnnxOfflineStream* stream = nullptr;
    const SherpaOnnxOfflineRecognizerResult* result = nullptr;
    try {
        const auto conv_frontend = read_string(env, conv_frontend_path);
        const auto encoder = read_string(env, encoder_path);
        const auto decoder = read_string(env, decoder_path);
        const auto tokenizer = read_string(env, tokenizer_dir);
        const auto audio = read_string(env, audio_path);
        if (conv_frontend.empty() || encoder.empty() || decoder.empty() ||
            tokenizer.empty() || audio.empty()) {
            throw std::runtime_error("Qwen3-ASR conv_frontend, encoder, decoder, tokenizer and audio paths are required.");
        }
        auto samples = read_pcm16(audio);

        SherpaOnnxOfflineRecognizerConfig config{};
        config.feat_config.sample_rate = 16000;
        config.feat_config.feature_dim = 80;
        config.model_config.qwen3_asr.conv_frontend = conv_frontend.c_str();
        config.model_config.qwen3_asr.encoder = encoder.c_str();
        config.model_config.qwen3_asr.decoder = decoder.c_str();
        config.model_config.qwen3_asr.tokenizer = tokenizer.c_str();
        config.model_config.qwen3_asr.max_total_len = 512;
        config.model_config.qwen3_asr.max_new_tokens = 128;
        config.model_config.qwen3_asr.temperature = 1e-6f;
        config.model_config.qwen3_asr.top_p = 0.8f;
        config.model_config.qwen3_asr.seed = 42;
        config.model_config.num_threads = 2;
        config.model_config.provider = "cpu";
        config.decoding_method = "greedy_search";

        recognizer = SherpaOnnxCreateOfflineRecognizer(&config);
        if (recognizer == nullptr) {
            throw std::runtime_error("sherpa-onnx could not load the Qwen3-ASR model.");
        }
        stream = SherpaOnnxCreateOfflineStream(recognizer);
        if (stream == nullptr) {
            throw std::runtime_error("sherpa-onnx could not create a Qwen3-ASR stream.");
        }
        SherpaOnnxAcceptWaveformOffline(
            stream, 16000, samples.data(), static_cast<int32_t>(samples.size()));
        SherpaOnnxDecodeOfflineStream(recognizer, stream);
        result = SherpaOnnxGetOfflineStreamResult(stream);
        std::string transcript;
        if (result != nullptr && result->text != nullptr) {
            transcript = result->text;
        }
        if (result != nullptr) SherpaOnnxDestroyOfflineRecognizerResult(result);
        SherpaOnnxDestroyOfflineStream(stream);
        SherpaOnnxDestroyOfflineRecognizer(recognizer);
        speech_error.clear();
        return response(env, transcript);
    } catch (const std::exception& error) {
        speech_error = error.what();
        if (result != nullptr) SherpaOnnxDestroyOfflineRecognizerResult(result);
        if (stream != nullptr) SherpaOnnxDestroyOfflineStream(stream);
        if (recognizer != nullptr) SherpaOnnxDestroyOfflineRecognizer(recognizer);
        return nullptr;
    }
}

extern "C" JNIEXPORT jboolean JNICALL
Java_app_lingora_lingora_1ai_MainActivity_nativeDenoiseGtcrn(
    JNIEnv* env,
    jobject,
    jstring model_path,
    jstring input_pcm_path,
    jstring output_pcm_path) {
    const SherpaOnnxDenoisedAudio* denoised = nullptr;
    try {
        const auto model = read_string(env, model_path);
        const auto input_pcm = read_string(env, input_pcm_path);
        const auto output_pcm = read_string(env, output_pcm_path);
        if (model.empty() || input_pcm.empty() || output_pcm.empty()) {
            throw std::runtime_error("GTCRN model, input PCM, and output PCM paths are required.");
        }
        auto samples = read_pcm16(input_pcm);

        std::lock_guard<std::mutex> lock(g_gtcrn_cache.mutex);
        const auto* denoiser = g_gtcrn_cache.get_or_create(model);
        if (denoiser == nullptr) {
            throw std::runtime_error("sherpa-onnx could not load the GTCRN speech denoiser model.");
        }
        denoised = SherpaOnnxOfflineSpeechDenoiserRun(
            denoiser,
            samples.data(),
            static_cast<int32_t>(samples.size()),
            16000);
        if (denoised == nullptr || denoised->samples == nullptr || denoised->n <= 0) {
            throw std::runtime_error("GTCRN denoiser returned empty audio.");
        }

        std::ofstream out(output_pcm, std::ios::binary | std::ios::trunc);
        if (!out) {
            throw std::runtime_error("Could not open output PCM path for GTCRN denoised audio.");
        }
        std::vector<int16_t> pcm16(static_cast<size_t>(denoised->n));
        for (int32_t i = 0; i < denoised->n; ++i) {
            float v = denoised->samples[i];
            if (v > 1.0f) v = 1.0f;
            if (v < -1.0f) v = -1.0f;
            pcm16[static_cast<size_t>(i)] = static_cast<int16_t>(v * 32767.0f);
        }
        out.write(
            reinterpret_cast<const char*>(pcm16.data()),
            static_cast<std::streamsize>(pcm16.size() * sizeof(int16_t)));
        if (!out) {
            throw std::runtime_error("Failed writing GTCRN denoised PCM audio.");
        }

        SherpaOnnxDestroyDenoisedAudio(denoised);
        speech_error.clear();
        return JNI_TRUE;
    } catch (const std::exception& error) {
        speech_error = error.what();
        if (denoised != nullptr) SherpaOnnxDestroyDenoisedAudio(denoised);
        return JNI_FALSE;
    }
}

extern "C" JNIEXPORT jstring JNICALL
Java_app_lingora_lingora_1ai_MainActivity_nativeRestorePunctuation(
    JNIEnv* env,
    jobject,
    jstring model_path,
    jstring text_arg) {
    const char* result_text = nullptr;
    try {
        const auto model = read_string(env, model_path);
        const auto input_text = read_string(env, text_arg);
        if (model.empty()) {
            throw std::runtime_error("Punctuation model path is required.");
        }
        if (input_text.empty()) {
            speech_error.clear();
            return response(env, "");
        }

        std::lock_guard<std::mutex> lock(g_punct_cache.mutex);
        const auto* punct = g_punct_cache.get_or_create(model);
        if (punct == nullptr) {
            throw std::runtime_error("sherpa-onnx could not load the CT-Transformer punctuation model.");
        }
        result_text = SherpaOfflinePunctuationAddPunct(punct, input_text.c_str());
        std::string output = result_text != nullptr ? result_text : input_text;
        if (result_text != nullptr) SherpaOfflinePunctuationFreeText(result_text);
        speech_error.clear();
        return response(env, output);
    } catch (const std::exception& error) {
        speech_error = error.what();
        if (result_text != nullptr) SherpaOfflinePunctuationFreeText(result_text);
        return nullptr;
    }
}

#endif
