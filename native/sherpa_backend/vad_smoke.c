#include "c-api.h"

#include <stdio.h>

int main(int argc, char **argv) {
    if (argc != 3) {
        fprintf(stderr, "Usage: vad_smoke MODEL.onnx SPEECH_16KHZ_MONO.wav\n");
        return 2;
    }

    const SherpaOnnxWave *speech = SherpaOnnxReadWave(argv[2]);
    if (!speech) {
        fprintf(stderr, "Could not read the speech fixture.\n");
        return 2;
    }

    enum { sample_rate = 16000, window = 512 };
    int passed = 0;
    if (speech->sample_rate == sample_rate && speech->num_samples >= window) {
        SherpaOnnxVadModelConfig config = {0};
        config.silero_vad.model = argv[1];
        config.silero_vad.threshold = 0.5f;
        config.silero_vad.min_silence_duration = 0.25f;
        config.silero_vad.min_speech_duration = 0.25f;
        config.silero_vad.max_speech_duration = 10.0f;
        config.silero_vad.window_size = window;
        config.sample_rate = sample_rate;
        config.num_threads = 1;
        config.provider = "cpu";

        const SherpaOnnxVoiceActivityDetector *vad =
            SherpaOnnxCreateVoiceActivityDetector(&config, 10.0f);
        if (vad) {
            const float silence[window] = {0};
            int silence_detected = 0;
            int speech_detected = 0;
            for (int i = 0; i < 64; ++i) {
                SherpaOnnxVoiceActivityDetectorAcceptWaveform(vad, silence, window);
                silence_detected |= SherpaOnnxVoiceActivityDetectorDetected(vad);
            }
            for (int offset = 0; offset <= speech->num_samples - window; offset += window) {
                SherpaOnnxVoiceActivityDetectorAcceptWaveform(
                    vad, speech->samples + offset, window);
                speech_detected |= SherpaOnnxVoiceActivityDetectorDetected(vad);
            }
            passed = !silence_detected && speech_detected;
            printf("sherpa-onnx %s, ONNX Runtime %s, silence=%d, speech=%d\n",
                   SherpaOnnxGetVersionStr(), SherpaOnnxGetOnnxruntimeVersionStr(),
                   silence_detected, speech_detected);
            SherpaOnnxDestroyVoiceActivityDetector(vad);
        }
    }
    SherpaOnnxFreeWave(speech);
    if (!passed) fprintf(stderr, "Silero VAD did not pass the two input checks.\n");
    return passed ? 0 : 1;
}
