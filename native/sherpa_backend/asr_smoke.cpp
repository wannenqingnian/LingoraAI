#include <c-api.h>

#include <cstdio>
#include <cstring>

int main(int argc, char** argv) {
    if (argc != 4) {
        std::fprintf(
            stderr,
            "usage: %s model.int8.onnx tokens.txt audio.wav\n",
            argv[0]);
        return 2;
    }

    const SherpaOnnxWave* wave = SherpaOnnxReadWave(argv[3]);
    if (wave == nullptr) {
        std::fprintf(stderr, "Could not read the speech fixture.\n");
        return 3;
    }

    SherpaOnnxOfflineRecognizerConfig config{};
    config.feat_config.sample_rate = 16000;
    config.feat_config.feature_dim = 80;
    config.model_config.sense_voice.model = argv[1];
    config.model_config.sense_voice.language = "auto";
    config.model_config.sense_voice.use_itn = 1;
    config.model_config.tokens = argv[2];
    config.model_config.provider = "cpu";
    config.model_config.num_threads = 2;
    config.decoding_method = "greedy_search";

    const SherpaOnnxOfflineRecognizer* recognizer =
        SherpaOnnxCreateOfflineRecognizer(&config);
    if (recognizer == nullptr) {
        std::fprintf(stderr, "Could not load the SenseVoice model.\n");
        SherpaOnnxFreeWave(wave);
        return 4;
    }
    const SherpaOnnxOfflineStream* stream =
        SherpaOnnxCreateOfflineStream(recognizer);
    if (stream == nullptr) {
        std::fprintf(stderr, "Could not create the ASR stream.\n");
        SherpaOnnxDestroyOfflineRecognizer(recognizer);
        SherpaOnnxFreeWave(wave);
        return 5;
    }

    SherpaOnnxAcceptWaveformOffline(
        stream,
        wave->sample_rate,
        wave->samples,
        wave->num_samples);
    SherpaOnnxDecodeOfflineStream(recognizer, stream);
    const SherpaOnnxOfflineRecognizerResult* result =
        SherpaOnnxGetOfflineStreamResult(stream);
    if (result == nullptr || result->text == nullptr || result->text[0] == '\0') {
        std::fprintf(stderr, "The model returned an empty transcript.\n");
        SherpaOnnxDestroyOfflineStream(stream);
        SherpaOnnxDestroyOfflineRecognizer(recognizer);
        SherpaOnnxFreeWave(wave);
        return 6;
    }

    std::printf(
        "language=%s emotion=%s event=%s text=%s\n",
        result->lang == nullptr ? "" : result->lang,
        result->emotion == nullptr ? "" : result->emotion,
        result->event == nullptr ? "" : result->event,
        result->text);

    SherpaOnnxDestroyOfflineRecognizerResult(result);
    SherpaOnnxDestroyOfflineStream(stream);
    SherpaOnnxDestroyOfflineRecognizer(recognizer);
    SherpaOnnxFreeWave(wave);
    return 0;
}
