#include "streaming_asr.h"

#include <algorithm>
#include <array>
#include <cstdio>
#include <exception>

int main(int argc, char** argv) {
    if (argc != 6) {
        std::fprintf(stderr, "usage: %s encoder decoder joiner tokens audio.wav\n", argv[0]);
        return 2;
    }
    const std::unique_ptr<const SherpaOnnxWave, decltype(&SherpaOnnxFreeWave)>
        wave(SherpaOnnxReadWave(argv[5]), SherpaOnnxFreeWave);
    if (!wave || wave->sample_rate != lingora::StreamingAsr::sample_rate) {
        std::fprintf(stderr, "Expected a 16 kHz mono WAV.\n");
        return 2;
    }
    try {
        lingora::StreamingAsr recognizer(argv[1], argv[2], argv[3], argv[4]);
        constexpr int32_t chunk = lingora::StreamingAsr::sample_rate / 5;
        int partials = 0;
        int finals = 0;
        const auto report = [&](const auto& update) {
            if (!update || update->text.empty()) return;
            if (update->is_final) {
                ++finals;
                std::printf("final: %s\n", update->text.c_str());
            } else {
                ++partials;
                std::printf("partial: %s\n", update->text.c_str());
            }
        };
        for (int32_t offset = 0; offset < wave->num_samples; offset += chunk) {
            report(recognizer.accept(wave->samples + offset,
                                     std::min(chunk, wave->num_samples - offset)));
        }
        const std::array<float, chunk> silence{};
        for (int index = 0; index < 25; ++index) {
            report(recognizer.accept(silence.data(), chunk));
        }
        if (partials < 2 || finals == 0) return 3;
        const int before_stop = finals;
        report(recognizer.finish());
        return before_stop == finals && !recognizer.finish() ? 0 : 4;
    } catch (const std::exception& error) {
        std::fprintf(stderr, "%s\n", error.what());
        return 1;
    }
}
