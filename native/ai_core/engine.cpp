#include "engine.h"

#include <ggml-backend.h>
#include <ggml-cpu.h>
#include <llama.h>

#if defined(__ANDROID__)
#include "hardware_probe.h"
#include <android/api-level.h>
#include <android/log.h>
#include <dlfcn.h>
#include <jni.h>
#include <sys/stat.h>
#include <unistd.h>
#endif

#ifdef LINGORA_MULTIMODAL_OCR
#include <mtmd-helper.h>
#include <mtmd.h>
#include <array>
#endif

#include <algorithm>
#include <atomic>
#include <cerrno>
#include <cstring>
#include <fstream>
#include <memory>
#include <mutex>
#include <optional>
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
std::atomic<uint64_t> cancelled_up_to{0};
std::once_flag initialization;
thread_local std::string last_error;
constexpr int batch_size = 512;

struct RequestAborted final {};

std::atomic<bool> gpu_offload_failed{false};
std::atomic<bool> experimental_gpu_enabled{false};
std::once_flag vulkan_probe_once;
std::once_flag vulkan_load_once;
bool hardware_gpu_available = false;
bool vulkan_backend_loaded = false;
std::string vulkan_gpu_name;

#ifdef LINGORA_ANDROID_DYNAMIC_BACKENDS
std::string backend_directory() {
    Dl_info library{};
    if (dladdr(reinterpret_cast<const void*>(&backend_directory), &library) &&
        library.dli_fname) {
        const std::string name(library.dli_fname);
        return name.substr(0, name.find_last_of('/') + 1);
    }
    return {};
}
#endif

void probe_vulkan_hardware() {
#if defined(__ANDROID__) && defined(LINGORA_ANDROID_DYNAMIC_BACKENDS) && defined(LINGORA_VULKAN_BACKEND)
    std::call_once(vulkan_probe_once, []() {
        const auto directory = backend_directory();
        if (directory.empty()) return;
        const auto probed = lingora::hw::probe_vulkan_gpu(directory + "libggml-vulkan.so");
        hardware_gpu_available = probed.available;
        vulkan_gpu_name = probed.device_name;
    });
#endif
}

bool ensure_vulkan_backend_loaded() {
    probe_vulkan_hardware();
    if (!hardware_gpu_available) return false;
#if defined(__ANDROID__) && defined(LINGORA_ANDROID_DYNAMIC_BACKENDS) && defined(LINGORA_VULKAN_BACKEND)
    std::call_once(vulkan_load_once, []() {
        const auto directory = backend_directory();
        if (directory.empty() || android_get_device_api_level() < 28) return;
        const auto vk_path = directory + "libggml-vulkan.so";
        if (!ggml_backend_load(vk_path.c_str())) {
            __android_log_print(
                ANDROID_LOG_WARN,
                "LingoraEngine",
                "Could not load libggml-vulkan.so; continuing with CPU backend.");
            return;
        }
        if (auto* gpu_dev = ggml_backend_dev_by_type(GGML_BACKEND_DEVICE_TYPE_GPU)) {
            const char* desc = ggml_backend_dev_description(gpu_dev);
            const std::string name = desc ? desc : "";
            if (!lingora::hw::is_software_gpu_description(name)) {
                vulkan_gpu_name = name;
                vulkan_backend_loaded = true;
                size_t free_bytes = 0;
                size_t total_bytes = 0;
                ggml_backend_dev_memory(gpu_dev, &free_bytes, &total_bytes);
                __android_log_print(
                    ANDROID_LOG_INFO,
                    "LingoraEngine",
                    "Vulkan GPU backend: %s (free=%.0f MiB, total=%.0f MiB)",
                    vulkan_gpu_name.c_str(),
                    free_bytes / (1024.0 * 1024.0),
                    total_bytes / (1024.0 * 1024.0));
            } else {
                __android_log_print(
                    ANDROID_LOG_INFO,
                    "LingoraEngine",
                    "Skipping software Vulkan device: %s",
                    name.c_str());
            }
        }
    });
#endif
    return vulkan_backend_loaded;
}

void initialize_backend() {
#ifdef LINGORA_ANDROID_DYNAMIC_BACKENDS
    const auto directory = backend_directory();
#ifdef LINGORA_ANDROID_ARM_CPU_VARIANTS
    // Each backend checks the CPU features it needs before registration.
    const char* variants[] = {
        "android_armv9.2_2", "android_armv9.2_1", "android_armv8.6_1",
        "android_armv9.0_1", "android_armv8.2_2", "android_armv8.2_1",
        "android_armv8.0_1",
    };
    for (const auto* variant : variants) {
        const auto path = directory + "libggml-cpu-" + variant + ".so";
        if (ggml_backend_load(path.c_str())) {
            __android_log_print(ANDROID_LOG_INFO, "LingoraEngine",
                                "ARM CPU backend: %s", variant);
            break;
        }
    }
#else
    if (!directory.empty()) {
        const auto cpu_path = directory + "libggml-cpu.so";
        if (ggml_backend_load(cpu_path.c_str())) {
            __android_log_print(ANDROID_LOG_INFO, "LingoraEngine",
                                "CPU backend loaded: libggml-cpu.so");
        }
    }
#endif
    if (!ggml_backend_dev_by_type(GGML_BACKEND_DEVICE_TYPE_CPU)) {
        throw std::runtime_error("Could not load a compatible CPU backend.");
    }
#endif
    llama_backend_init();
}

struct EngineLease {
    bool owned = !engine_busy.test_and_set(std::memory_order_acquire);
    ~EngineLease() { release(); }
    void release() {
        if (!owned) return;
        owned = false;
        engine_busy.clear(std::memory_order_release);
    }
};

struct Session {
    EngineLease lease;
    std::unique_ptr<llama_model, decltype(&llama_model_free)> model{nullptr, llama_model_free};
    std::unique_ptr<llama_context, decltype(&llama_free)> context{nullptr, llama_free};
    std::unique_ptr<llama_sampler, decltype(&llama_sampler_free)> sampler{nullptr, llama_sampler_free};
    const llama_vocab* vocab = nullptr;
    int context_size = 2048;
    int remaining = 0;
    std::optional<llama_token> pending_token;
    std::atomic<uint64_t> active_request_id{0};
    ggml_threadpool_t threadpool = nullptr;
    void (*threadpool_free_fn)(ggml_threadpool_t) = nullptr;
    void (*threadpool_pause_fn)(ggml_threadpool_t) = nullptr;
#if defined(__ANDROID__)
    std::optional<struct stat> model_file;
    std::vector<llama_token> prompt_tokens;
    int threads = 0;
    int gpu_layers = 0;
    int64_t prompt_started_us = 0;
    bool first_token_logged = true;
#endif

    ~Session() {
        if (context) {
            llama_detach_threadpool(context.get());
            context.reset();
        }
        if (threadpool && threadpool_free_fn) {
            threadpool_free_fn(threadpool);
            threadpool = nullptr;
        }
    }
};

bool session_aborted(void* data) {
    const auto* session = static_cast<const Session*>(data);
    if (!session) return false;
    const uint64_t request_id = session->active_request_id.load(std::memory_order_acquire);
    return request_id != 0 && cancelled_up_to.load(std::memory_order_acquire) >= request_id;
}

#if defined(__ANDROID__)
std::mutex idle_mutex;
std::unique_ptr<Session> idle_session;

bool same_file(const struct stat& left, const struct stat& right) {
    return left.st_dev == right.st_dev && left.st_ino == right.st_ino &&
        left.st_size == right.st_size &&
        left.st_mtim.tv_sec == right.st_mtim.tv_sec &&
        left.st_mtim.tv_nsec == right.st_mtim.tv_nsec;
}

int64_t read_sysfs_int64(const std::string& path, int64_t fallback = -1) {
    std::ifstream file(path);
    if (!file) return fallback;
    int64_t value = fallback;
    file >> value;
    return file.fail() ? fallback : value;
}

std::vector<int> detect_performance_cpus() {
    struct CpuFreq {
        int id;
        int64_t max_freq_khz;
    };
    std::vector<CpuFreq> online;
    int64_t min_freq = -1;
    int64_t max_freq = -1;
    for (int cpu = 0; cpu < GGML_MAX_N_THREADS; ++cpu) {
        const std::string base = "/sys/devices/system/cpu/cpu" + std::to_string(cpu);
        const int64_t is_online = read_sysfs_int64(base + "/online", cpu == 0 ? 1 : -1);
        if (is_online == 0) continue;
        const int64_t freq = read_sysfs_int64(base + "/cpufreq/cpuinfo_max_freq", -1);
        if (freq <= 0) continue;
        online.push_back({cpu, freq});
        min_freq = min_freq < 0 ? freq : std::min(min_freq, freq);
        max_freq = std::max(max_freq, freq);
    }
    if (online.empty() || max_freq <= min_freq) {
        return {};
    }
    std::vector<int> fast;
    for (const auto& entry : online) {
        if ((entry.max_freq_khz * 100 >= max_freq * 75) ||
            (entry.max_freq_khz > min_freq && entry.max_freq_khz * 100 >= min_freq * 115)) {
            fast.push_back(entry.id);
        }
    }
    return fast;
}

int64_t current_rss_bytes() {
    std::ifstream statm("/proc/self/statm");
    int64_t size_pages = 0;
    int64_t resident_pages = 0;
    if (!(statm >> size_pages >> resident_pages) || resident_pages <= 0) {
        return -1;
    }
    const long page_size = sysconf(_SC_PAGESIZE);
    return page_size > 0 ? resident_pages * static_cast<int64_t>(page_size) : -1;
}
#endif

void decode_tokens(llama_context* context, llama_token* tokens, int32_t count, Session* session = nullptr) {
    if (session && session_aborted(session)) {
        throw RequestAborted{};
    }
    const int status = llama_decode(context, llama_batch_get_one(tokens, count));
    if (session && session_aborted(session)) {
        throw RequestAborted{};
    }
    if (status != 0) {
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
    int32_t requested_gpu_layers,
    bool reusable = false) {
    try {
        auto session = std::make_unique<Session>();
        if (!session->lease.owned) {
            throw std::runtime_error("Another translation is still releasing the engine.");
        }
        std::call_once(initialization, initialize_backend);
#if defined(__ANDROID__)
        const auto load_started = ggml_time_us();
        const auto perf_cpus = detect_performance_cpus();
        int32_t threads = std::clamp(requested_threads, 1, 32);
        if (!perf_cpus.empty()) {
            threads = std::clamp(requested_threads, 1, static_cast<int32_t>(perf_cpus.size()));
        }
#else
        const auto threads = std::clamp(requested_threads, 1, 32);
#endif
        const auto context_length = std::clamp(requested_context, 512, 4096);
        int32_t gpu_layers = 0;
        if (requested_gpu_layers > 0 &&
            !gpu_offload_failed.load(std::memory_order_acquire) &&
            ensure_vulkan_backend_loaded()) {
            gpu_layers = requested_gpu_layers;
        }
#if defined(__ANDROID__)
        struct stat file_info{};
        if (reusable && stat(path, &file_info) == 0) {
            session->model_file = file_info;
        }
        {
            std::lock_guard<std::mutex> lock(idle_mutex);
            if (idle_session && session->model_file && idle_session->model_file &&
                same_file(*session->model_file, *idle_session->model_file) &&
                idle_session->threads == threads &&
                idle_session->context_size == context_length &&
                idle_session->gpu_layers == gpu_layers) {
                std::swap(session->lease.owned, idle_session->lease.owned);
                idle_session->active_request_id.store(0, std::memory_order_release);
                __android_log_print(ANDROID_LOG_INFO, "LingoraEngine",
                                    "Model session reused in %.1f ms (threads=%d, ctx=%d, gpu_layers=%d)",
                                    (ggml_time_us() - load_started) / 1000.0,
                                    threads, context_length, gpu_layers);
                return idle_session.release();
            }
            idle_session.reset();
        }
        session->threads = threads;
        session->gpu_layers = gpu_layers;
#else
        (void) reusable;
#endif
        auto open_with_gpu_layers = [&](int32_t active_gpu_layers) -> bool {
            session->context.reset();
            session->model.reset();
            ggml_backend_dev_t cpu_only_devs[2] = {nullptr, nullptr};
            auto model_params = llama_model_default_params();
            model_params.n_gpu_layers = active_gpu_layers;
            if (active_gpu_layers <= 0) {
                if (auto* cpu_dev = ggml_backend_dev_by_type(GGML_BACKEND_DEVICE_TYPE_CPU)) {
                    cpu_only_devs[0] = cpu_dev;
                    model_params.devices = cpu_only_devs;
                }
            }
            session->model.reset(llama_model_load_from_file(path, model_params));
            if (!session->model) return false;
            session->vocab = llama_model_get_vocab(session->model.get());
            auto params = llama_context_default_params();
            params.n_ctx = context_length;
            params.n_batch = batch_size;
            params.n_ubatch = batch_size;
            params.n_threads = threads;
            params.n_threads_batch = threads;
            params.offload_kqv = active_gpu_layers > 0;
            params.op_offload = active_gpu_layers > 0;
#if defined(__ANDROID__)
            if (active_gpu_layers > 0) {
                params.flash_attn_type = LLAMA_FLASH_ATTN_TYPE_DISABLED;
            }
#endif
            params.abort_callback = session_aborted;
            params.abort_callback_data = session.get();
            session->context_size = context_length;
            session->context.reset(llama_init_from_model(session->model.get(), params));
            return static_cast<bool>(session->context);
        };

        if (!open_with_gpu_layers(gpu_layers)) {
            if (gpu_layers > 0) {
#if defined(__ANDROID__)
                __android_log_print(
                    ANDROID_LOG_WARN,
                    "LingoraEngine",
                    "GPU offload failed (gpu_layers=%d); falling back to CPU.",
                    gpu_layers);
#endif
                gpu_offload_failed.store(true, std::memory_order_release);
                gpu_layers = 0;
#if defined(__ANDROID__)
                session->gpu_layers = 0;
#endif
                if (!open_with_gpu_layers(0)) {
                    throw std::runtime_error(
                        session->model
                            ? "Could not allocate the inference context."
                            : "Could not load the GGUF model.");
                }
            } else {
                throw std::runtime_error(
                    session->model
                        ? "Could not allocate the inference context."
                        : "Could not load the GGUF model.");
            }
        }
        if (auto* cpu_dev = ggml_backend_dev_by_type(GGML_BACKEND_DEVICE_TYPE_CPU)) {
            if (auto* cpu_reg = ggml_backend_dev_backend_reg(cpu_dev)) {
                using threadpool_new_t = ggml_threadpool_t (*)(struct ggml_threadpool_params*);
                using threadpool_free_t = void (*)(ggml_threadpool_t);
                using threadpool_pause_t = void (*)(ggml_threadpool_t);
                auto* new_fn = reinterpret_cast<threadpool_new_t>(
                    ggml_backend_reg_get_proc_address(cpu_reg, "ggml_threadpool_new"));
                auto* free_fn = reinterpret_cast<threadpool_free_t>(
                    ggml_backend_reg_get_proc_address(cpu_reg, "ggml_threadpool_free"));
                auto* pause_fn = reinterpret_cast<threadpool_pause_t>(
                    ggml_backend_reg_get_proc_address(cpu_reg, "ggml_threadpool_pause"));
                if (new_fn && free_fn) {
                    struct ggml_threadpool_params ttp = ggml_threadpool_params_default(threads);
#if defined(__ANDROID__)
                    for (const int cpu : perf_cpus) {
                        if (cpu >= 0 && cpu < GGML_MAX_N_THREADS) {
                            ttp.cpumask[cpu] = true;
                        }
                    }
#endif
                    if (auto* pool = new_fn(&ttp)) {
                        session->threadpool = pool;
                        session->threadpool_free_fn = free_fn;
                        session->threadpool_pause_fn = pause_fn;
                        llama_attach_threadpool(session->context.get(), pool, pool);
                    }
                }
            }
        }
        session->sampler.reset(llama_sampler_chain_init(llama_sampler_chain_default_params()));
        if (!session->sampler) throw std::runtime_error("Could not initialize sampling.");
        auto* sampler = session->sampler.get();
        const auto vocabulary_size = llama_vocab_n_tokens(session->vocab);
        llama_sampler_chain_add(sampler, llama_sampler_init_penalties(vocabulary_size, 64, 1.05f, 0.0f, 0.0f));
        llama_sampler_chain_add(sampler, llama_sampler_init_top_k(20));
        llama_sampler_chain_add(sampler, llama_sampler_init_top_p(0.6f, 1));
        llama_sampler_chain_add(sampler, llama_sampler_init_temp(0.7f));
        llama_sampler_chain_add(sampler, llama_sampler_init_dist(LLAMA_DEFAULT_SEED));
#if defined(__ANDROID__)
        std::string cpu_mask_log = "default";
        if (!perf_cpus.empty()) {
            cpu_mask_log.clear();
            for (size_t i = 0; i < perf_cpus.size(); ++i) {
                if (i > 0) cpu_mask_log += ',';
                cpu_mask_log += std::to_string(perf_cpus[i]);
            }
        }
        const int64_t rss_bytes = current_rss_bytes();
        __android_log_print(
            ANDROID_LOG_INFO,
            "LingoraEngine",
            "Model session loaded in %.1f ms (threads=%d, big_cores=%s, ctx=%d, gpu_layers=%d, rss=%.1f MiB)",
            (ggml_time_us() - load_started) / 1000.0,
            threads,
            cpu_mask_log.c_str(),
            context_length,
            gpu_layers,
            rss_bytes > 0 ? rss_bytes / (1024.0 * 1024.0) : -1.0);
#endif
        return session.release();
    } catch (const std::exception& error) {
        last_error = error.what();
        return nullptr;
    }
}

extern "C" LINGORA_EXPORT void* lingora_load(const char* path) {
    return load_session(path, 4, 2048, 0);
}

extern "C" LINGORA_EXPORT void* lingora_load_with_config(
    const char* path,
    int32_t threads,
    int32_t context_length,
    int32_t gpu_layers) {
    return load_session(path, threads, context_length, gpu_layers);
}

extern "C" LINGORA_EXPORT void lingora_cancel_request(uint64_t request_id) {
    if (request_id == 0) return;
    uint64_t current = cancelled_up_to.load(std::memory_order_relaxed);
    while (current < request_id &&
           !cancelled_up_to.compare_exchange_weak(
               current, request_id, std::memory_order_release, std::memory_order_relaxed)) {
    }
}

extern "C" LINGORA_EXPORT int64_t lingora_process_rss_bytes() {
#if defined(__ANDROID__)
    return current_rss_bytes();
#elif defined(__linux__)
    std::ifstream statm("/proc/self/statm");
    int64_t size_pages = 0;
    int64_t resident_pages = 0;
    if (!(statm >> size_pages >> resident_pages) || resident_pages <= 0) {
        return -1;
    }
    const long page_size = sysconf(_SC_PAGESIZE);
    return page_size > 0 ? resident_pages * static_cast<int64_t>(page_size) : -1;
#else
    return -1;
#endif
}

namespace {
int32_t begin_session(void* opaque, const char* prompt, uint64_t request_id, bool warm_only) {
    if (!opaque || !prompt) {
        last_error = "Invalid translation session or prompt.";
        return -1;
    }
    auto& session = *static_cast<Session*>(opaque);
#if defined(__ANDROID__)
    const auto prompt_started = ggml_time_us();
#endif
    session.active_request_id.store(request_id, std::memory_order_release);
    try {
        session.remaining = 0;
        session.pending_token.reset();
        if (session_aborted(&session)) {
            throw RequestAborted{};
        }
        const int input_limit = std::max(1, session.context_size - 1);
        std::vector<llama_token> tokens(input_limit);
        const int count = llama_tokenize(
            session.vocab, prompt, std::strlen(prompt), tokens.data(), tokens.size(), false, true);
        if (count <= 0) throw std::runtime_error("The input exceeds the supported context length.");
#if defined(__ANDROID__)
        if (warm_only &&
            session.prompt_tokens.size() >= static_cast<size_t>(count) &&
            std::equal(tokens.begin(), tokens.begin() + count, session.prompt_tokens.begin())) {
            session.active_request_id.store(0, std::memory_order_release);
            return 0;
        }
#endif
        const auto memory = llama_get_memory(session.context.get());
        int cached = 0;
#if defined(__ANDROID__)
        const int match_limit = warm_only ? count : std::max(0, count - 1);
        const auto common = std::mismatch(
            tokens.begin(), tokens.begin() + match_limit,
            session.prompt_tokens.begin(), session.prompt_tokens.end());
        cached = static_cast<int>(common.first - tokens.begin());
        session.prompt_tokens.clear();
        if (cached && !llama_memory_seq_rm(memory, 0, cached, -1)) cached = 0;
#endif
        if (!cached) llama_memory_clear(memory, false);
        llama_sampler_reset(session.sampler.get());
        for (int offset = cached; offset < count; offset += batch_size) {
            decode_tokens(session.context.get(), tokens.data() + offset, std::min(batch_size, count - offset), &session);
        }
#if defined(__ANDROID__)
        if (session.model_file) {
            tokens.resize(count);
            session.prompt_tokens = std::move(tokens);
        }
#endif
        session.remaining = warm_only ? 0 : (session.context_size - count - 1);
        if (warm_only) {
            session.active_request_id.store(0, std::memory_order_release);
        }
#if defined(__ANDROID__)
        session.prompt_started_us = prompt_started;
        session.first_token_logged = warm_only;
        __android_log_print(
            ANDROID_LOG_INFO,
            "LingoraEngine",
            "%s in %.1f ms (%d tokens, %d reused)",
            warm_only ? "Warm prompt cached" : "Prompt evaluated",
            (ggml_time_us() - prompt_started) / 1000.0,
            count,
            cached);
#endif
        return 0;
    } catch (const RequestAborted&) {
#if defined(__ANDROID__)
        session.prompt_tokens.clear();
        __android_log_print(
            ANDROID_LOG_INFO,
            "LingoraEngine",
            "%s aborted in %.1f ms (request=%llu)",
            warm_only ? "Warm prompt" : "Prompt",
            (ggml_time_us() - prompt_started) / 1000.0,
            static_cast<unsigned long long>(request_id));
#endif
        if (auto* memory = llama_get_memory(session.context.get())) {
            llama_memory_clear(memory, false);
        }
        session.pending_token.reset();
        session.remaining = 0;
        session.active_request_id.store(0, std::memory_order_release);
        return 1;
    } catch (const std::exception& error) {
        if (auto* memory = llama_get_memory(session.context.get())) {
            llama_memory_clear(memory, false);
        }
#if defined(__ANDROID__)
        session.prompt_tokens.clear();
#endif
        session.active_request_id.store(0, std::memory_order_release);
        last_error = error.what();
        return -1;
    }
}
}

extern "C" LINGORA_EXPORT int32_t lingora_begin_request(void* opaque, const char* prompt, uint64_t request_id) {
    return begin_session(opaque, prompt, request_id, false);
}

extern "C" LINGORA_EXPORT int32_t lingora_warm_prompt(void* opaque, const char* prompt_prefix, uint64_t request_id) {
    if (!prompt_prefix || !*prompt_prefix) return 0;
    return begin_session(opaque, prompt_prefix, request_id, true);
}

extern "C" LINGORA_EXPORT int32_t lingora_begin(void* opaque, const char* prompt) {
    return begin_session(opaque, prompt, 0, false);
}

extern "C" LINGORA_EXPORT void* lingora_open(const char* path, const char* prompt) {
    std::unique_ptr<void, decltype(&lingora_close)> session(
        lingora_load(path), lingora_close);
    if (!session || lingora_begin(session.get(), prompt) != 0) return nullptr;
    return session.release();
}

extern "C" LINGORA_EXPORT int32_t lingora_next(void* opaque, uint8_t* output, int32_t capacity) {
    auto& session = *static_cast<Session*>(opaque);
    try {
        if (session_aborted(&session)) {
            throw RequestAborted{};
        }
        if (session.remaining-- <= 0) throw std::runtime_error("The translation reached the context limit.");
        if (session.pending_token) {
            decode_tokens(session.context.get(), &*session.pending_token, 1, &session);
            session.pending_token.reset();
        }
        auto token = llama_sampler_sample(session.sampler.get(), session.context.get(), -1);
        if (llama_vocab_is_eog(session.vocab, token)) {
            session.active_request_id.store(0, std::memory_order_release);
            return -1;
        }
        const int size = llama_token_to_piece(session.vocab, token, reinterpret_cast<char*>(output), capacity, 0, false);
        if (size < 0) throw std::runtime_error("The token exceeds the output buffer.");
        session.pending_token = token;
#if defined(__ANDROID__)
        if (!session.first_token_logged && session.prompt_started_us > 0) {
            session.first_token_logged = true;
            __android_log_print(
                ANDROID_LOG_INFO,
                "LingoraEngine",
                "First token in %.1f ms from prompt start",
                (ggml_time_us() - session.prompt_started_us) / 1000.0);
        }
#endif
        return size;
    } catch (const RequestAborted&) {
        session.pending_token.reset();
        session.remaining = 0;
        session.active_request_id.store(0, std::memory_order_release);
        return -3;
    } catch (const std::exception& error) {
        session.active_request_id.store(0, std::memory_order_release);
        last_error = error.what();
        return -2;
    }
}

extern "C" LINGORA_EXPORT void lingora_close(void* opaque) {
    delete static_cast<Session*>(opaque);
}

#if defined(__ANDROID__)
extern "C" LINGORA_EXPORT void* lingora_load_reusable(
    const char* path, int32_t threads, int32_t context_length, int32_t gpu_layers) {
    return load_session(path, threads, context_length, gpu_layers, true);
}

extern "C" LINGORA_EXPORT void lingora_close_reusable(void* opaque) {
    std::unique_ptr<Session> session(static_cast<Session*>(opaque));
    if (!session || !session->model_file) return;
    llama_synchronize(session->context.get());
    session->active_request_id.store(0, std::memory_order_release);
    session->pending_token.reset();
    if (session->threadpool && session->threadpool_pause_fn) {
        session->threadpool_pause_fn(session->threadpool);
    }
    std::lock_guard<std::mutex> lock(idle_mutex);
    session->lease.release();
    idle_session = std::move(session);
}

extern "C" LINGORA_EXPORT void lingora_drop_idle_translation() {
    std::lock_guard<std::mutex> lock(idle_mutex);
    idle_session.reset();
}

extern "C" LINGORA_EXPORT void lingora_set_experimental_gpu_enabled(int32_t enabled) {
    experimental_gpu_enabled.store(enabled != 0, std::memory_order_release);
}

extern "C" LINGORA_EXPORT const char* lingora_gpu_device_name() {
    try {
        std::call_once(initialization, initialize_backend);
        probe_vulkan_hardware();
        return vulkan_gpu_name.c_str();
    } catch (const std::exception&) {
        return "";
    }
}

extern "C" JNIEXPORT jstring JNICALL
Java_app_lingora_lingora_1ai_MainActivity_nativeHardwareReport(
    JNIEnv* env,
    jobject) {
    bool has_vulkan_gpu = false;
    std::string gpu_name;
    try {
        std::call_once(initialization, initialize_backend);
        probe_vulkan_hardware();
        has_vulkan_gpu = hardware_gpu_available;
        gpu_name = vulkan_gpu_name;
    } catch (const std::exception&) {
        has_vulkan_gpu = false;
        gpu_name.clear();
    }
    const auto nnapi = lingora::hw::probe_nnapi();
    const std::string json =
        std::string("{\"hasVulkanGpu\":") + (has_vulkan_gpu ? "true" : "false") +
        ",\"vulkanGpu\":\"" + lingora::hw::json_escape_ascii(gpu_name) + "\"" +
        ",\"hasNnapi\":" + (nnapi.has_ort_nnapi ? "true" : "false") +
        ",\"hasNpuAccelerator\":" + (nnapi.has_npu_accelerator ? "true" : "false") +
        ",\"npuDevice\":\"" + lingora::hw::json_escape_ascii(nnapi.npu_devices) + "\"}";
    return env->NewStringUTF(json.c_str());
}
#endif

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
        std::call_once(initialization, initialize_backend);
#if defined(__ANDROID__)
        lingora_drop_idle_translation();
#endif

        const bool try_gpu =
            experimental_gpu_enabled.load(std::memory_order_acquire) &&
            !gpu_offload_failed.load(std::memory_order_acquire) &&
            ensure_vulkan_backend_loaded();
        auto open_vision = [&](bool use_gpu) -> bool {
            session->vision.reset();
            session->context.reset();
            session->model.reset();
            ggml_backend_dev_t cpu_only_devs[2] = {nullptr, nullptr};
            auto model_params = llama_model_default_params();
            model_params.n_gpu_layers = use_gpu ? 99 : 0;
            if (!use_gpu) {
                if (auto* cpu_dev = ggml_backend_dev_by_type(GGML_BACKEND_DEVICE_TYPE_CPU)) {
                    cpu_only_devs[0] = cpu_dev;
                    model_params.devices = cpu_only_devs;
                }
            }
            session->model.reset(llama_model_load_from_file(model, model_params));
            if (!session->model) return false;

            auto context_params = llama_context_default_params();
            context_params.n_ctx = ocr_context;
            context_params.n_batch = ocr_batch;
            context_params.n_ubatch = ocr_batch;
            context_params.n_threads = std::clamp(threads, 1, 8);
            context_params.n_threads_batch = context_params.n_threads;
            context_params.offload_kqv = use_gpu;
            context_params.op_offload = use_gpu;
#if defined(__ANDROID__)
            if (use_gpu) {
                context_params.flash_attn_type = LLAMA_FLASH_ATTN_TYPE_DISABLED;
            }
#endif
            session->context.reset(llama_init_from_model(session->model.get(), context_params));
            if (!session->context) return false;

            auto vision_params = mtmd_context_params_default();
            vision_params.use_gpu = use_gpu;
            vision_params.n_threads = context_params.n_threads;
            vision_params.warmup = false;
            vision_params.image_max_tokens = ocr_batch;
            session->vision.reset(
                mtmd_init_from_file(projector, session->model.get(), vision_params));
            return session->vision && mtmd_support_vision(session->vision.get());
        };

        if (!open_vision(try_gpu)) {
            if (try_gpu) {
#if defined(__ANDROID__)
                __android_log_print(
                    ANDROID_LOG_WARN,
                    "LingoraEngine",
                    "Multimodal OCR GPU offload failed; falling back to CPU.");
#endif
                gpu_offload_failed.store(true, std::memory_order_release);
                if (!open_vision(false)) {
                    throw std::runtime_error(
                        !session->model
                            ? "Could not load the OCR GGUF model."
                            : !session->context
                                  ? "Could not allocate the OCR context."
                                  : "Could not load the OCR vision projector.");
                }
            } else {
                throw std::runtime_error(
                    !session->model
                        ? "Could not load the OCR GGUF model."
                        : !session->context
                              ? "Could not allocate the OCR context."
                              : "Could not load the OCR vision projector.");
            }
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
            decode_tokens(session.context.get(), &token, 1);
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

