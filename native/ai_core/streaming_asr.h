#pragma once

#include <c-api.h>

#include <cstdint>
#include <memory>
#include <optional>
#include <string>

namespace lingora {

struct StreamingAsrUpdate {
    std::string text;
    bool is_final;
};

// A microphone session owns one recognizer and stream. Use it from one thread.
class StreamingAsr {
public:
    static constexpr int32_t sample_rate = 16000;

    StreamingAsr(const std::string& encoder, const std::string& decoder,
                 const std::string& joiner, const std::string& tokens);

    std::optional<StreamingAsrUpdate> accept(const float* samples, int32_t count);
    std::optional<StreamingAsrUpdate> finish();

private:
    bool decode();
    std::string text() const;

    std::unique_ptr<const SherpaOnnxOnlineRecognizer,
                    decltype(&SherpaOnnxDestroyOnlineRecognizer)>
        recognizer_{nullptr, SherpaOnnxDestroyOnlineRecognizer};
    std::unique_ptr<const SherpaOnnxOnlineStream,
                    decltype(&SherpaOnnxDestroyOnlineStream)>
        stream_{nullptr, SherpaOnnxDestroyOnlineStream};
    std::string partial_;
    bool finished_ = false;
};

}  // namespace lingora
