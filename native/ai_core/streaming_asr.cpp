#include "streaming_asr.h"

#include <array>
#include <fstream>
#include <stdexcept>
#include <utility>

namespace lingora {

StreamingAsr::StreamingAsr(const std::string& encoder, const std::string& decoder,
                           const std::string& joiner, const std::string& tokens) {
    for (const auto* path : {&encoder, &decoder, &joiner, &tokens}) {
        std::ifstream input(*path, std::ios::binary | std::ios::ate);
        if (!input || input.tellg() <= 0) {
            throw std::runtime_error("A streaming ASR model file is missing or empty.");
        }
    }

    SherpaOnnxOnlineRecognizerConfig config{};
    config.feat_config.sample_rate = sample_rate;
    config.feat_config.feature_dim = 80;
    config.model_config.transducer.encoder = encoder.c_str();
    config.model_config.transducer.decoder = decoder.c_str();
    config.model_config.transducer.joiner = joiner.c_str();
    config.model_config.tokens = tokens.c_str();
    config.model_config.provider = "cpu";
    config.model_config.num_threads = 2;
    config.decoding_method = "greedy_search";
    config.enable_endpoint = 1;
    config.rule1_min_trailing_silence = 2.4f;
    config.rule2_min_trailing_silence = 1.2f;
    config.rule3_min_utterance_length = 20.0f;

    recognizer_.reset(SherpaOnnxCreateOnlineRecognizer(&config));
    if (!recognizer_) throw std::runtime_error("Could not load the streaming ASR model.");
    stream_.reset(SherpaOnnxCreateOnlineStream(recognizer_.get()));
    if (!stream_) throw std::runtime_error("Could not create the streaming ASR session.");
}

std::optional<StreamingAsrUpdate> StreamingAsr::accept(const float* samples, int32_t count) {
    if (finished_) throw std::logic_error("The streaming ASR session has finished.");
    if (samples == nullptr || count <= 0 || count > sample_rate) {
        throw std::invalid_argument("Expected up to one second of mono audio.");
    }
    SherpaOnnxOnlineStreamAcceptWaveform(stream_.get(), sample_rate, samples, count);
    if (!decode()) return std::nullopt;

    auto current = text();
    if (SherpaOnnxOnlineStreamIsEndpoint(recognizer_.get(), stream_.get())) {
        SherpaOnnxOnlineStreamReset(recognizer_.get(), stream_.get());
        partial_.clear();
        if (current.empty()) return std::nullopt;
        return StreamingAsrUpdate{std::move(current), true};
    }
    if (current == partial_) return std::nullopt;
    partial_ = current;
    return StreamingAsrUpdate{std::move(current), false};
}

std::optional<StreamingAsrUpdate> StreamingAsr::finish() {
    if (finished_) return std::nullopt;
    finished_ = true;
    // The encoder needs right context to emit the tokens at the end of speech.
    const std::array<float, sample_rate / 2> silence{};
    SherpaOnnxOnlineStreamAcceptWaveform(
        stream_.get(), sample_rate, silence.data(), static_cast<int32_t>(silence.size()));
    SherpaOnnxOnlineStreamInputFinished(stream_.get());
    decode();
    auto current = text();
    if (current.empty()) return std::nullopt;
    return StreamingAsrUpdate{std::move(current), true};
}

bool StreamingAsr::decode() {
    bool decoded = false;
    while (SherpaOnnxIsOnlineStreamReady(recognizer_.get(), stream_.get())) {
        SherpaOnnxDecodeOnlineStream(recognizer_.get(), stream_.get());
        decoded = true;
    }
    return decoded;
}

std::string StreamingAsr::text() const {
    const std::unique_ptr<const SherpaOnnxOnlineRecognizerResult,
                          decltype(&SherpaOnnxDestroyOnlineRecognizerResult)>
        result(SherpaOnnxGetOnlineStreamResult(recognizer_.get(), stream_.get()),
               SherpaOnnxDestroyOnlineRecognizerResult);
    return result && result->text ? result->text : "";
}

}  // namespace lingora
