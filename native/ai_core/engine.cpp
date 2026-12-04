#include "engine.h"

#include <llama.h>

#ifdef LINGORA_MULTIMODAL_OCR
#include <mtmd-helper.h>
#include <mtmd.h>
#include <array>
#endif

#include <algorithm>
#include <atomic>
#include <cstring>
#include <memory>
#include <mutex>
#include <stdexcept>
#include <string>
#include <vector>

#if defined(_WIN32)
#define LINGORA_EXPORT __declspec(dllexport)
#else
#define LINGORA_EXPORT __attribute__((visibility("default")))
#endif

namespace {
std::atomic_flag engine_busy = ATOMIC_FLAG_INIT;
std::once_flag initialization;
thread_local std::string last_error;
constexpr int batch_size = 512;

struct EngineLease {
    const bool owned = !engine_busy.test_and_set(std::memory_order_acquire);
    ~EngineLease() { if (owned) engine_busy.clear(std::memory_order_release); }
};

struct Session {
    EngineLease lease;
    std::unique_ptr<llama_model, decltype(&llama_model_free)> model{nullptr, llama_model_free};
    std::unique_ptr<llama_context, decltype(&llama_free)> context{nullptr, llama_free};
    std::unique_ptr<llama_sampler, decltype(&llama_sampler_free)> sampler{nullptr, llama_sampler_free};
    const llama_vocab* vocab = nullptr;
    int context_size = 4096;
    int remaining = 0;
};

void decode(llama_context* context, llama_token* tokens, int32_t count) {
    if (llama_decode(context, llama_batch_get_one(tokens, count)) != 0) {
        throw std::runtime_error("llama.cpp could not decode the current batch.");
    }
}
}

extern "C" LINGORA_EXPORT const char* lingora_error() {
    return last_error.c_str();
}

void* load_session(
    const char* path,
    int32_t requested_threads,
    int32_t requested_context,
    int32_t requested_gpu_layers) {
    try {
        auto session = std::make_unique<Session>();
        if (!session->lease.owned) {
            throw std::runtime_error("Another translation is still releasing the engine.");
        }
        std::call_once(initialization, [] { llama_backend_init(); });
        const auto threads = std::clamp(requested_threads, 1, 32);
        const auto context_length = std::clamp(requested_context, 512, 4096);
        const auto gpu_layers = std::max(0, requested_gpu_layers);
        auto model_params = llama_model_default_params();
        model_params.n_gpu_layers = gpu_layers;
        session->model.reset(llama_model_load_from_file(path, model_params));
        if (!session->model) throw std::runtime_error("Could not load the GGUF model.");
        session->vocab = llama_model_get_vocab(session->model.get());
        auto params = llama_context_default_params();
        params.n_ctx = context_length;
        params.n_batch = batch_size;
        params.n_ubatch = batch_size;
        params.n_threads = threads;
        params.n_threads_batch = threads;
        session->context_size = context_length;
        session->context.reset(llama_init_from_model(session->model.get(), params));
        if (!session->context) throw std::runtime_error("Could not allocate the inference context.");
        session->sampler.reset(llama_sampler_chain_init(llama_sampler_chain_default_params()));
        if (!session->sampler) throw std::runtime_error("Could not initialize sampling.");
        auto* sampler = session->sampler.get();
        const auto vocabulary_size = llama_vocab_n_tokens(session->vocab);
        llama_sampler_chain_add(sampler, llama_sampler_init_penalties(vocabulary_size, 64, 1.05f, 0.0f, 0.0f));
        llama_sampler_chain_add(sampler, llama_sampler_init_top_k(20));
        llama_sampler_chain_add(sampler, llama_sampler_init_top_p(0.6f, 1));
        llama_sampler_chain_add(sampler, llama_sampler_init_temp(0.7f));
        llama_sampler_chain_add(sampler, llama_sampler_init_dist(LLAMA_DEFAULT_SEED));
        return session.release();
    } catch (const std::exception& error) {
        last_error = error.what();
        return nullptr;
    }
}

extern "C" LINGORA_EXPORT void* lingora_load(const char* path) {
    return load_session(path, 4, 4096, 0);
}

extern "C" LINGORA_EXPORT void* lingora_load_with_config(
    const char* path,
    int32_t threads,
    int32_t context_length,
    int32_t gpu_layers) {
    return load_session(path, threads, context_length, gpu_layers);
}

extern "C" LINGORA_EXPORT int32_t lingora_begin(void* opaque, const char* prompt) {
    try {
        auto& session = *static_cast<Session*>(opaque);
        session.remaining = 0;
        const int input_limit = std::max(1, session.context_size - 1);
        std::vector<llama_token> tokens(input_limit);
        const int count = llama_tokenize(session.vocab, prompt, std::strlen(prompt), tokens.data(), tokens.size(), false, true);
        if (count <= 0) throw std::runtime_error("The input exceeds the supported context length.");
        llama_memory_clear(llama_get_memory(session.context.get()), false);
        llama_sampler_reset(session.sampler.get());
        for (int offset = 0; offset < count; offset += batch_size) {
            decode(session.context.get(), tokens.data() + offset, std::min(batch_size, count - offset));
        }
        session.remaining = session.context_size - count - 1;
        return 0;
    } catch (const std::exception& error) {
        last_error = error.what();
        return -1;
    }
}

extern "C" LINGORA_EXPORT void* lingora_open(const char* path, const char* prompt) {
    std::unique_ptr<void, decltype(&lingora_close)> session(
        lingora_load(path), lingora_close);
    if (!session || lingora_begin(session.get(), prompt) != 0) return nullptr;
    return session.release();
}

extern "C" LINGORA_EXPORT int32_t lingora_next(void* opaque, uint8_t* output, int32_t capacity) {
    try {
        auto& session = *static_cast<Session*>(opaque);
        if (session.remaining-- <= 0) throw std::runtime_error("The translation reached the context limit.");
        auto token = llama_sampler_sample(session.sampler.get(), session.context.get(), -1);
        if (llama_vocab_is_eog(session.vocab, token)) return -1;
        const int size = llama_token_to_piece(session.vocab, token, reinterpret_cast<char*>(output), capacity, 0, false);
        if (size < 0) throw std::runtime_error("The token exceeds the output buffer.");
        decode(session.context.get(), &token, 1);
        return size;
    } catch (const std::exception& error) {
        last_error = error.what();
        return -2;
    }
}

extern "C" LINGORA_EXPORT void lingora_close(void* opaque) {
    delete static_cast<Session*>(opaque);
}

#ifdef LINGORA_MULTIMODAL_OCR
namespace {
constexpr int ocr_context = 4096;
constexpr int ocr_batch = 1024;
constexpr int ocr_output_limit = 512;

struct VisionOcrSession {
    EngineLease lease;
    std::unique_ptr<llama_model, decltype(&llama_model_free)> model{nullptr, llama_model_free};
    std::unique_ptr<llama_context, decltype(&llama_free)> context{nullptr, llama_free};
    std::unique_ptr<mtmd_context, decltype(&mtmd_free)> vision{nullptr, mtmd_free};
    std::string text;
};
}

extern "C" LINGORA_EXPORT void* lingora_ocr_load(
    const char* model, const char* projector, int32_t threads) {
    try {
        if (!model || !*model || !projector || !*projector) {
            throw std::invalid_argument("The OCR model and vision projector are required.");
        }
        auto session = std::make_unique<VisionOcrSession>();
        if (!session->lease.owned) {
            throw std::runtime_error("Another inference session is still using the engine.");
        }
        std::call_once(initialization, [] { llama_backend_init(); });

        auto model_params = llama_model_default_params();
        model_params.n_gpu_layers = 0;
        session->model.reset(llama_model_load_from_file(model, model_params));
        if (!session->model) throw std::runtime_error("Could not load the OCR GGUF model.");

        auto context_params = llama_context_default_params();
        context_params.n_ctx = ocr_context;
        context_params.n_batch = ocr_batch;
        context_params.n_ubatch = ocr_batch;
        context_params.n_threads = std::clamp(threads, 1, 8);
        context_params.n_threads_batch = context_params.n_threads;
        session->context.reset(llama_init_from_model(session->model.get(), context_params));
        if (!session->context) throw std::runtime_error("Could not allocate the OCR context.");

        auto vision_params = mtmd_context_params_default();
        vision_params.use_gpu = false;
        vision_params.n_threads = context_params.n_threads;
        vision_params.warmup = false;
        vision_params.image_max_tokens = ocr_batch;
        session->vision.reset(mtmd_init_from_file(projector, session->model.get(), vision_params));
        if (!session->vision || !mtmd_support_vision(session->vision.get())) {
            throw std::runtime_error("Could not load the OCR vision projector.");
        }
        return session.release();
    } catch (const std::exception& error) {
        last_error = error.what();
        return nullptr;
    }
}

extern "C" LINGORA_EXPORT const char* lingora_ocr_read(
    void* opaque, const char* image, const char* prompt_template) {
    try {
        if (!opaque || !image || !*image || !prompt_template) {
            throw std::invalid_argument("The OCR session, image and prompt are required.");
        }
        auto& session = *static_cast<VisionOcrSession*>(opaque);
        std::string prompt(prompt_template);
        constexpr auto placeholder = "{image}";
        const auto marker = prompt.find(placeholder);
        if (marker == std::string::npos || prompt.find(placeholder, marker + 1) != std::string::npos) {
            throw std::invalid_argument("The OCR prompt must have one image placeholder.");
        }
        prompt.replace(marker, std::strlen(placeholder), mtmd_default_marker());

        const auto media = mtmd_helper_bitmap_init_from_file(
            session.vision.get(), image, false, mtmd_helper_init_opt_default());
        const std::unique_ptr<mtmd_bitmap, decltype(&mtmd_bitmap_free)>
            bitmap(media.bitmap, mtmd_bitmap_free);
        const std::unique_ptr<mtmd_helper_video, decltype(&mtmd_helper_video_free)>
            video(media.video_ctx, mtmd_helper_video_free);
        if (!bitmap || video || mtmd_bitmap_is_audio(bitmap.get())) {
            throw std::runtime_error("Could not read the OCR image.");
        }

        const std::unique_ptr<mtmd_input_chunks, decltype(&mtmd_input_chunks_free)>
            chunks(mtmd_input_chunks_init(), mtmd_input_chunks_free);
        const mtmd_input_text input{prompt.c_str(), prompt.size(), false, true};
        const mtmd_bitmap* images[] = {bitmap.get()};
        if (!chunks || mtmd_tokenize(session.vision.get(), chunks.get(), &input, images, 1) != 0) {
            throw std::runtime_error("Could not encode the OCR image and prompt.");
        }
        if (mtmd_helper_get_n_tokens(chunks.get()) + ocr_output_limit > ocr_context) {
            throw std::runtime_error("The OCR image exceeds the context limit.");
        }

        session.text.clear();
        llama_memory_clear(llama_get_memory(session.context.get()), true);
        llama_pos position = 0;
        if (mtmd_helper_eval_chunks(session.vision.get(), session.context.get(),
                                    chunks.get(), 0, 0, ocr_batch, true, &position) != 0) {
            throw std::runtime_error("Could not evaluate the OCR image and prompt.");
        }
        const auto* vocabulary = llama_model_get_vocab(session.model.get());
        const std::unique_ptr<llama_sampler, decltype(&llama_sampler_free)>
            sampler(llama_sampler_init_greedy(), llama_sampler_free);
        if (!sampler) throw std::runtime_error("Could not initialize OCR token selection.");
        for (int index = 0; index < ocr_output_limit; ++index) {
            auto token = llama_sampler_sample(sampler.get(), session.context.get(), -1);
            if (llama_vocab_is_eog(vocabulary, token)) return session.text.c_str();
            std::array<char, 256> bytes{};
            const int count = llama_token_to_piece(
                vocabulary, token, bytes.data(), static_cast<int32_t>(bytes.size()), 0, false);
            if (count < 0) throw std::runtime_error("The OCR token exceeds the output buffer.");
            session.text.append(bytes.data(), count);
            decode(session.context.get(), &token, 1);
        }
        throw std::runtime_error("The OCR text exceeded the region output limit.");
    } catch (const std::exception& error) {
        last_error = error.what();
        return nullptr;
    }
}

extern "C" LINGORA_EXPORT void lingora_ocr_close(void* opaque) {
    delete static_cast<VisionOcrSession*>(opaque);
}
#endif

