#include <android/log.h>
#include <jni.h>

#include <c-api.h>

#include "hardware_probe.h"

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <fstream>
#include <limits>
#include <stdexcept>
#include <string>

#if defined(__ANDROID__)

namespace {
thread_local std::string tts_error;

std::string read_string(JNIEnv* env, jstring value) {
    if (value == nullptr) return {};
    const char* bytes = env->GetStringUTFChars(value, nullptr);
    if (bytes == nullptr) throw std::runtime_error("Could not read a TTS argument.");
    std::string text(bytes);
    env->ReleaseStringUTFChars(value, bytes);
    return text;
}

void write_u16(std::ofstream& output, uint16_t value) {
    const char bytes[] = {
        static_cast<char>(value & 0xff),
        static_cast<char>((value >> 8) & 0xff),
    };
    output.write(bytes, sizeof(bytes));
}

void write_u32(std::ofstream& output, uint32_t value) {
    const char bytes[] = {
        static_cast<char>(value & 0xff),
        static_cast<char>((value >> 8) & 0xff),
        static_cast<char>((value >> 16) & 0xff),
        static_cast<char>((value >> 24) & 0xff),
    };
    output.write(bytes, sizeof(bytes));
}

void write_wav(
    const std::string& path,
    const SherpaOnnxGeneratedAudio& audio) {
    if (audio.samples == nullptr || audio.n <= 0 || audio.sample_rate <= 0) {
        throw std::runtime_error("The TTS model returned no audio.");
    }
    constexpr uint16_t channels = 1;
    constexpr uint16_t bits_per_sample = 16;
    const uint32_t data_size =
        static_cast<uint32_t>(audio.n) * sizeof(int16_t);
    if (data_size > std::numeric_limits<uint32_t>::max() - 36) {
        throw std::runtime_error("The generated audio is too large.");
    }

    std::ofstream output(path, std::ios::binary | std::ios::trunc);
    if (!output) throw std::runtime_error("Could not create the TTS output file.");
    output.write("RIFF", 4);
    write_u32(output, 36 + data_size);
    output.write("WAVEfmt ", 8);
    write_u32(output, 16);
    write_u16(output, 1);
    write_u16(output, channels);
    write_u32(output, static_cast<uint32_t>(audio.sample_rate));
    write_u32(
        output,
        static_cast<uint32_t>(audio.sample_rate) * channels * bits_per_sample / 8);
    write_u16(output, channels * bits_per_sample / 8);
    write_u16(output, bits_per_sample);
    output.write("data", 4);
    write_u32(output, data_size);
    for (int32_t index = 0; index < audio.n; ++index) {
        const auto sample = std::clamp(audio.samples[index], -1.0f, 1.0f);
        const auto pcm = static_cast<int16_t>(
            std::lrint(sample * std::numeric_limits<int16_t>::max()));
        write_u16(output, static_cast<uint16_t>(pcm));
    }
    output.flush();
    if (!output) throw std::runtime_error("Could not finish the TTS output file.");
}
}  // namespace

extern "C" JNIEXPORT jboolean JNICALL
Java_app_lingora_lingora_1ai_MainActivity_nativeSynthesizeSherpaTts(
    JNIEnv* env,
    jobject,
    jstring model_path,
    jstring tokens_path,
    jstring lexicon_path,
    jstring data_dir,
    jstring rule_fsts,
    jstring supertonic_language,
    jstring text,
    jstring output_path,
    jint speaker_id,
    jfloat speed) {
    const SherpaOnnxOfflineTts* tts = nullptr;
    const SherpaOnnxGeneratedAudio* audio = nullptr;
    try {
        const auto model = read_string(env, model_path);
        const auto tokens = read_string(env, tokens_path);
        const auto lexicon = read_string(env, lexicon_path);
        const auto data = read_string(env, data_dir);
        const auto rules = read_string(env, rule_fsts);
        const auto language = read_string(env, supertonic_language);
        const auto input = read_string(env, text);
        const auto output = read_string(env, output_path);
        if (model.empty() || input.empty() || output.empty()) {
            throw std::runtime_error("The TTS model, text and output paths are required.");
        }

        SherpaOnnxOfflineTtsConfig config{};
        const auto directory = model.substr(0, model.find_last_of('/') + 1);
        const auto duration = directory + "duration_predictor.int8.onnx";
        const auto encoder = directory + "text_encoder.int8.onnx";
        const auto estimator = directory + "vector_estimator.int8.onnx";
        const auto vocoder = directory + "vocoder.int8.onnx";
        const auto tts_json = directory + "tts.json";
        const auto indexer = directory + "unicode_indexer.bin";
        const auto voice = directory + "voice.bin";
        if (language.empty()) {
            if (tokens.empty()) throw std::runtime_error("VITS requires a token table.");
            config.model.vits.model = model.c_str();
            config.model.vits.tokens = tokens.c_str();
            config.model.vits.lexicon = lexicon.empty() ? nullptr : lexicon.c_str();
            config.model.vits.data_dir = data.empty() ? nullptr : data.c_str();
        } else {
            if (language.size() != 2 ||
                language.find_first_not_of("abcdefghijklmnopqrstuvwxyz") != std::string::npos) {
                throw std::runtime_error("Supertonic requires a two-letter language code.");
            }
            auto& supertonic = config.model.supertonic;
            supertonic.duration_predictor = duration.c_str();
            supertonic.text_encoder = encoder.c_str();
            supertonic.vector_estimator = estimator.c_str();
            supertonic.vocoder = vocoder.c_str();
            supertonic.tts_json = tts_json.c_str();
            supertonic.unicode_indexer = indexer.c_str();
            supertonic.voice_style = voice.c_str();
        }
        config.model.num_threads = 2;
        config.model.debug = 0;
        config.max_num_sentences = 2;
        config.silence_scale = 0.2f;
        config.rule_fsts = rules.empty() ? nullptr : rules.c_str();

        const auto nnapi = lingora::hw::probe_nnapi();
        if (nnapi.has_npu_accelerator) {
            config.model.provider = "nnapi";
            tts = SherpaOnnxCreateOfflineTts(&config);
        }
        bool using_nnapi = tts != nullptr;
        if (tts == nullptr) {
            config.model.provider = "cpu";
            tts = SherpaOnnxCreateOfflineTts(&config);
        }
        if (tts == nullptr) {
            throw std::runtime_error("sherpa-onnx could not load the TTS model.");
        }
        __android_log_print(
            ANDROID_LOG_INFO,
            "LingoraTts",
            "TTS provider: %s",
            using_nnapi ? "nnapi" : "cpu");
        auto synthesize_once = [&](const SherpaOnnxOfflineTts* active) {
            const auto speakers = SherpaOnnxOfflineTtsNumSpeakers(active);
            const auto selected_speaker = std::clamp(
                static_cast<int32_t>(speaker_id),
                0,
                std::max(0, speakers - 1));
            const auto speech_rate = std::clamp(speed, 0.5f, 2.0f);
            if (language.empty()) {
                return SherpaOnnxOfflineTtsGenerate(
                    active, input.c_str(), selected_speaker, speech_rate);
            }
            const auto extra = "{\"lang\":\"" + language + "\"}";
            SherpaOnnxGenerationConfig generation{};
            generation.sid = selected_speaker;
            generation.speed = speech_rate;
            generation.silence_scale = config.silence_scale;
            generation.num_steps = 8;
            generation.extra = extra.c_str();
            return SherpaOnnxOfflineTtsGenerateWithConfig(
                active, input.c_str(), &generation, nullptr, nullptr);
        };
        audio = synthesize_once(tts);
        if (audio == nullptr && using_nnapi) {
            __android_log_print(
                ANDROID_LOG_WARN,
                "LingoraTts",
                "TTS NNAPI failed to synthesize; retrying with CPU.");
            SherpaOnnxDestroyOfflineTts(tts);
            tts = nullptr;
            config.model.provider = "cpu";
            tts = SherpaOnnxCreateOfflineTts(&config);
            if (tts == nullptr) {
                throw std::runtime_error("sherpa-onnx could not load the TTS model.");
            }
            audio = synthesize_once(tts);
        }
        if (audio == nullptr) {
            throw std::runtime_error("The TTS model did not generate audio.");
        }
        write_wav(output, *audio);
        SherpaOnnxDestroyOfflineTtsGeneratedAudio(audio);
        audio = nullptr;
        SherpaOnnxDestroyOfflineTts(tts);
        tts = nullptr;
        tts_error.clear();
        return JNI_TRUE;
    } catch (const std::exception& error) {
        tts_error = error.what();
        if (audio != nullptr) SherpaOnnxDestroyOfflineTtsGeneratedAudio(audio);
        if (tts != nullptr) SherpaOnnxDestroyOfflineTts(tts);
        return JNI_FALSE;
    }
}

extern "C" JNIEXPORT jboolean JNICALL
Java_app_lingora_lingora_1ai_MainActivity_nativeSynthesizeKokoroTts(
    JNIEnv* env,
    jobject,
    jstring model_path,
    jstring voices_path,
    jstring tokens_path,
    jstring lexicon_path,
    jstring lang,
    jstring text,
    jstring output_path,
    jint speaker_id,
    jfloat speed) {
    const SherpaOnnxOfflineTts* tts = nullptr;
    const SherpaOnnxGeneratedAudio* audio = nullptr;
    try {
        const auto model = read_string(env, model_path);
        const auto voices = read_string(env, voices_path);
        const auto tokens = read_string(env, tokens_path);
        const auto lexicon = read_string(env, lexicon_path);
        const auto language = read_string(env, lang);
        const auto input = read_string(env, text);
        const auto output = read_string(env, output_path);
        if (model.empty() || voices.empty() || tokens.empty() || input.empty() || output.empty()) {
            throw std::runtime_error("Kokoro model, voices, tokens, text and output paths are required.");
        }
        SherpaOnnxOfflineTtsConfig config{};
        config.model.kokoro.model = model.c_str();
        config.model.kokoro.voices = voices.c_str();
        config.model.kokoro.tokens = tokens.c_str();
        config.model.kokoro.lexicon = lexicon.empty() ? nullptr : lexicon.c_str();
        config.model.kokoro.lang = language.empty() ? nullptr : language.c_str();
        config.model.kokoro.length_scale = 1.0f;
        config.model.num_threads = 2;
        config.model.provider = "cpu";
        config.max_num_sentences = 2;
        config.silence_scale = 0.2f;

        tts = SherpaOnnxCreateOfflineTts(&config);
        if (tts == nullptr) {
            throw std::runtime_error("sherpa-onnx could not load the Kokoro TTS model.");
        }
        const auto speakers = SherpaOnnxOfflineTtsNumSpeakers(tts);
        const auto selected_speaker = std::clamp(
            static_cast<int32_t>(speaker_id), 0, std::max(0, speakers - 1));
        const auto speech_rate = std::clamp(speed, 0.5f, 2.0f);
        audio = SherpaOnnxOfflineTtsGenerate(
            tts, input.c_str(), selected_speaker, speech_rate);
        if (audio == nullptr) {
            throw std::runtime_error("Kokoro TTS did not generate audio.");
        }
        write_wav(output, *audio);
        SherpaOnnxDestroyOfflineTtsGeneratedAudio(audio);
        SherpaOnnxDestroyOfflineTts(tts);
        tts_error.clear();
        return JNI_TRUE;
    } catch (const std::exception& error) {
        tts_error = error.what();
        if (audio != nullptr) SherpaOnnxDestroyOfflineTtsGeneratedAudio(audio);
        if (tts != nullptr) SherpaOnnxDestroyOfflineTts(tts);
        return JNI_FALSE;
    }
}

extern "C" JNIEXPORT jboolean JNICALL
Java_app_lingora_lingora_1ai_MainActivity_nativeSynthesizeMatchaTts(
    JNIEnv* env,
    jobject,
    jstring acoustic_model_path,
    jstring vocoder_path,
    jstring lexicon_path,
    jstring tokens_path,
    jstring text,
    jstring output_path,
    jint speaker_id,
    jfloat speed) {
    const SherpaOnnxOfflineTts* tts = nullptr;
    const SherpaOnnxGeneratedAudio* audio = nullptr;
    try {
        const auto acoustic = read_string(env, acoustic_model_path);
        const auto vocoder = read_string(env, vocoder_path);
        const auto lexicon = read_string(env, lexicon_path);
        const auto tokens = read_string(env, tokens_path);
        const auto input = read_string(env, text);
        const auto output = read_string(env, output_path);
        if (acoustic.empty() || vocoder.empty() || tokens.empty() || input.empty() || output.empty()) {
            throw std::runtime_error("Matcha acoustic_model, vocoder, tokens, text and output paths are required.");
        }
        SherpaOnnxOfflineTtsConfig config{};
        config.model.matcha.acoustic_model = acoustic.c_str();
        config.model.matcha.vocoder = vocoder.c_str();
        config.model.matcha.lexicon = lexicon.empty() ? nullptr : lexicon.c_str();
        config.model.matcha.tokens = tokens.c_str();
        config.model.matcha.noise_scale = 0.667f;
        config.model.matcha.length_scale = 1.0f;
        config.model.num_threads = 2;
        config.model.provider = "cpu";
        config.max_num_sentences = 2;
        config.silence_scale = 0.2f;

        tts = SherpaOnnxCreateOfflineTts(&config);
        if (tts == nullptr) {
            throw std::runtime_error("sherpa-onnx could not load the Matcha TTS model.");
        }
        const auto speakers = SherpaOnnxOfflineTtsNumSpeakers(tts);
        const auto selected_speaker = std::clamp(
            static_cast<int32_t>(speaker_id), 0, std::max(0, speakers - 1));
        const auto speech_rate = std::clamp(speed, 0.5f, 2.0f);
        audio = SherpaOnnxOfflineTtsGenerate(
            tts, input.c_str(), selected_speaker, speech_rate);
        if (audio == nullptr) {
            throw std::runtime_error("Matcha TTS did not generate audio.");
        }
        write_wav(output, *audio);
        SherpaOnnxDestroyOfflineTtsGeneratedAudio(audio);
        SherpaOnnxDestroyOfflineTts(tts);
        tts_error.clear();
        return JNI_TRUE;
    } catch (const std::exception& error) {
        tts_error = error.what();
        if (audio != nullptr) SherpaOnnxDestroyOfflineTtsGeneratedAudio(audio);
        if (tts != nullptr) SherpaOnnxDestroyOfflineTts(tts);
        return JNI_FALSE;
    }
}

extern "C" JNIEXPORT jstring JNICALL
Java_app_lingora_lingora_1ai_MainActivity_nativeTtsError(
    JNIEnv* env,
    jobject) {
    return env->NewStringUTF(tts_error.c_str());
}

#endif
