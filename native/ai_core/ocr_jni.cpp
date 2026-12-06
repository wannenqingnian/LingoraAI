#ifndef LINGORA_MULTIMODAL_OCR
#define STB_IMAGE_IMPLEMENTATION
#endif
#include "../../third_party/llama.cpp/vendor/stb/stb_image.h"

#include "hardware_probe.h"
#include <onnxruntime/core/session/onnxruntime_c_api.h>

#include <dlfcn.h>
#include <jni.h>
#include <android/api-level.h>
#include <android/log.h>
#include <sys/stat.h>

#include <algorithm>
#include <array>
#include <cmath>
#include <cstdint>
#include <deque>
#include <functional>
#include <limits>
#include <memory>
#include <mutex>
#include <stdexcept>
#include <string>
#include <utility>
#include <vector>

#if defined(__ANDROID__)

namespace {

thread_local std::string ocr_error;

struct RgbImage {
    int width = 0;
    int height = 0;
    std::vector<std::uint8_t> pixels;
};

struct Point {
    float x = 0;
    float y = 0;
};

struct Box {
    std::array<Point, 4> points{};
    float confidence = 0;
    float scale = 1;
};

struct Detection {
    Box box;
    std::string text;
    float confidence = 0;
    std::string background;
};

std::string read_string(JNIEnv* env, jstring value) {
    if (value == nullptr) return {};
    const char* bytes = env->GetStringUTFChars(value, nullptr);
    if (bytes == nullptr) throw std::runtime_error("Could not read a path argument.");
    std::string text(bytes);
    env->ReleaseStringUTFChars(value, bytes);
    return text;
}

jstring response(JNIEnv* env, const std::string& text) {
    jbyteArray bytes = env->NewByteArray(static_cast<jsize>(text.size()));
    if (bytes == nullptr) return nullptr;
    env->SetByteArrayRegion(
        bytes, 0, static_cast<jsize>(text.size()),
        reinterpret_cast<const jbyte*>(text.data()));
    jclass string_class = env->FindClass("java/lang/String");
    jmethodID constructor =
        string_class == nullptr
            ? nullptr
            : env->GetMethodID(
                  string_class, "<init>", "([BLjava/lang/String;)V");
    jstring charset = env->NewStringUTF("UTF-8");
    jstring result =
        constructor == nullptr || charset == nullptr
            ? nullptr
            : static_cast<jstring>(
                  env->NewObject(string_class, constructor, bytes, charset));
    if (charset != nullptr) env->DeleteLocalRef(charset);
    if (string_class != nullptr) env->DeleteLocalRef(string_class);
    env->DeleteLocalRef(bytes);
    return result;
}

void require_status(const OrtApi* api, OrtStatus* status, const char* action) {
    if (status == nullptr) return;
    const std::string detail = api->GetErrorMessage(status);
    api->ReleaseStatus(status);
    throw std::runtime_error(std::string(action) + ": " + detail);
}

const OrtApi* ort_api() {
    static const OrtApi* api = OrtGetApiBase()->GetApi(ORT_API_VERSION);
    if (api == nullptr) throw std::runtime_error("ONNX Runtime API is unavailable.");
    return api;
}

RgbImage decode_image(const std::string& path) {
    int channels = 0;
    int width = 0;
    int height = 0;
    std::unique_ptr<unsigned char, decltype(&stbi_image_free)> decoded(
        stbi_load(path.c_str(), &width, &height, &channels, 3), stbi_image_free);
    if (!decoded || width <= 0 || height <= 0) {
        throw std::runtime_error(
            "Could not decode the image. Use a PNG, JPEG or WebP file.");
    }
    if (width > 4096 || height > 4096 ||
        static_cast<std::int64_t>(width) * height > 24 * 1024 * 1024) {
        throw std::runtime_error("The image dimensions exceed the on-device limit.");
    }
    RgbImage image;
    image.width = width;
    image.height = height;
    image.pixels.assign(decoded.get(), decoded.get() + width * height * 3);
    return image;
}

std::array<std::uint8_t, 3> sample_rgb(
    const RgbImage& image, float x, float y) {
    x = std::clamp(x, 0.0f, static_cast<float>(image.width - 1));
    y = std::clamp(y, 0.0f, static_cast<float>(image.height - 1));
    const int x0 = static_cast<int>(std::floor(x));
    const int y0 = static_cast<int>(std::floor(y));
    const int x1 = std::min(x0 + 1, image.width - 1);
    const int y1 = std::min(y0 + 1, image.height - 1);
    const float fx = x - x0;
    const float fy = y - y0;
    std::array<std::uint8_t, 3> color{};
    for (int channel = 0; channel < 3; ++channel) {
        const auto at = [&](int px, int py) {
            return static_cast<float>(
                image.pixels[(static_cast<std::size_t>(py) * image.width + px) * 3 +
                             channel]);
        };
        const float top = at(x0, y0) * (1 - fx) + at(x1, y0) * fx;
        const float bottom = at(x0, y1) * (1 - fx) + at(x1, y1) * fx;
        color[channel] = static_cast<std::uint8_t>(
            std::clamp(top * (1 - fy) + bottom * fy, 0.0f, 255.0f));
    }
    return color;
}

RgbImage resize_image(const RgbImage& source, int width, int height) {
    if (width <= 0 || height <= 0) throw std::runtime_error("Invalid resize target.");
    RgbImage result;
    result.width = width;
    result.height = height;
    result.pixels.resize(static_cast<std::size_t>(width) * height * 3);
    const float sx = static_cast<float>(source.width) / width;
    const float sy = static_cast<float>(source.height) / height;
    for (int y = 0; y < height; ++y) {
        for (int x = 0; x < width; ++x) {
            const auto color = sample_rgb(
                source, (x + 0.5f) * sx - 0.5f, (y + 0.5f) * sy - 0.5f);
            const auto offset = (static_cast<std::size_t>(y) * width + x) * 3;
            std::copy(color.begin(), color.end(), result.pixels.begin() + offset);
        }
    }
    return result;
}

RgbImage perspective_crop(const RgbImage& source, const Box& box, int width) {
    const int height = 48;
    const auto& p = box.points;
    RgbImage result;
    result.width = width;
    result.height = height;
    result.pixels.resize(static_cast<std::size_t>(width) * height * 3);
    for (int y = 0; y < height; ++y) {
        const float v = height == 1 ? 0 : static_cast<float>(y) / (height - 1);
        for (int x = 0; x < width; ++x) {
            const float u = width == 1 ? 0 : static_cast<float>(x) / (width - 1);
            const float top_x = p[0].x * (1 - u) + p[1].x * u;
            const float top_y = p[0].y * (1 - u) + p[1].y * u;
            const float bottom_x = p[3].x * (1 - u) + p[2].x * u;
            const float bottom_y = p[3].y * (1 - u) + p[2].y * u;
            const auto color = sample_rgb(
                source, top_x * (1 - v) + bottom_x * v,
                top_y * (1 - v) + bottom_y * v);
            const auto offset = (static_cast<std::size_t>(y) * width + x) * 3;
            std::copy(color.begin(), color.end(), result.pixels.begin() + offset);
        }
    }
    return result;
}

std::vector<float> normalized_chw(const RgbImage& image) {
    const auto plane = static_cast<std::size_t>(image.width) * image.height;
    std::vector<float> input(plane * 3);
    for (std::size_t index = 0; index < plane; ++index) {
        for (int channel = 0; channel < 3; ++channel) {
            input[channel * plane + index] =
                static_cast<float>(image.pixels[index * 3 + channel]) / 127.5f - 1.0f;
        }
    }
    return input;
}

template <typename T>
using OrtPtr = std::unique_ptr<T, std::function<void(T*)>>;
using OrtValuePtr = OrtPtr<OrtValue>;
using OrtSessionPtr = OrtPtr<OrtSession>;
using OrtSessionOptionsPtr = OrtPtr<OrtSessionOptions>;
using OrtEnvPtr = OrtPtr<OrtEnv>;
using OrtMemoryInfoPtr = OrtPtr<OrtMemoryInfo>;
using OrtTensorInfoPtr = OrtPtr<OrtTensorTypeAndShapeInfo>;
using OrtModelMetadataPtr = OrtPtr<OrtModelMetadata>;

struct RunResult {
    std::vector<int64_t> shape;
    std::vector<float> values;
};

class OnnxModel {
public:
    explicit OnnxModel(const std::string& path) : path_(path) {
        const auto* api = ort_api();
        OrtEnv* raw_env = nullptr;
        require_status(api, api->CreateEnv(ORT_LOGGING_LEVEL_ERROR, "lingora", &raw_env),
                       "Could not create the ONNX Runtime environment");
        env_.reset(raw_env);

        bool loaded = false;
        const auto nnapi = lingora::hw::probe_nnapi();
        const int api_level = android_get_device_api_level();
        const bool can_try_nnapi =
            nnapi.has_ort_nnapi &&
            (api_level < 29 || nnapi.has_npu_accelerator || nnapi.has_nnapi_gpu);
        if (can_try_nnapi) {
            loaded = try_create_session(true);
        }
        if (!loaded) {
            create_cpu_session();
        }
        __android_log_print(
            ANDROID_LOG_INFO,
            "LingoraOcr",
            "OCR session ready (%s): %s",
            using_nnapi_ ? "nnapi-fp16" : "cpu",
            path_.c_str());

        OrtAllocator* allocator = nullptr;
        require_status(api, api->GetAllocatorWithDefaultOptions(&allocator),
                       "Could not access the ONNX allocator");
        char* raw_input = nullptr;
        require_status(api, api->SessionGetInputName(session_.get(), 0, allocator,
                                                     &raw_input),
                       "Could not read the OCR input name");
        input_name_ = raw_input == nullptr ? "" : raw_input;
        allocator->Free(allocator, raw_input);

        char* raw_output = nullptr;
        require_status(api, api->SessionGetOutputName(session_.get(), 0, allocator,
                                                      &raw_output),
                       "Could not read the OCR output name");
        output_name_ = raw_output == nullptr ? "" : raw_output;
        allocator->Free(allocator, raw_output);
        if (input_name_.empty() || output_name_.empty()) {
            throw std::runtime_error("The OCR model has no usable input or output.");
        }
    }

    RunResult run(std::vector<float>& input, const std::vector<int64_t>& shape) {
        std::lock_guard<std::mutex> lock(run_mutex_);
        try {
            return run_locked(input, shape);
        } catch (const std::exception& error) {
            if (!using_nnapi_) throw;
            __android_log_print(
                ANDROID_LOG_WARN,
                "LingoraOcr",
                "NNAPI execution failed (%s); falling back to CPU for %s",
                error.what(),
                path_.c_str());
            create_cpu_session();
            return run_locked(input, shape);
        }
    }

    RunResult run_locked(std::vector<float>& input, const std::vector<int64_t>& shape) {
        const auto* api = ort_api();
        OrtMemoryInfo* raw_memory = nullptr;
        require_status(api, api->CreateCpuMemoryInfo(OrtArenaAllocator, OrtMemTypeDefault,
                                                     &raw_memory),
                       "Could not create ONNX CPU memory");
        OrtMemoryInfoPtr memory(raw_memory, [api](OrtMemoryInfo* value) {
            if (value != nullptr) api->ReleaseMemoryInfo(value);
        });

        std::size_t input_size = sizeof(float);
        for (const auto dimension : shape) {
            if (dimension <= 0) throw std::runtime_error("The OCR input shape is invalid.");
            input_size *= static_cast<std::size_t>(dimension);
        }
        if (input.size() * sizeof(float) != input_size) {
            throw std::runtime_error("The OCR input tensor size does not match its shape.");
        }

        OrtValue* raw_input_value = nullptr;
        require_status(api, api->CreateTensorWithDataAsOrtValue(
                                memory.get(), input.data(), input_size, shape.data(),
                                shape.size(), ONNX_TENSOR_ELEMENT_DATA_TYPE_FLOAT,
                                &raw_input_value),
                       "Could not create the OCR input tensor");
        OrtValuePtr input_value(raw_input_value, [api](OrtValue* value) {
            if (value != nullptr) api->ReleaseValue(value);
        });
        const char* input_names[] = {input_name_.c_str()};
        const char* output_names[] = {output_name_.c_str()};
        const OrtValue* inputs[] = {input_value.get()};
        OrtValue* raw_output_value = nullptr;
        require_status(api, api->Run(session_.get(), nullptr, input_names, inputs, 1,
                                     output_names, 1, &raw_output_value),
                       "OCR inference failed");
        OrtValuePtr output_value(raw_output_value, [api](OrtValue* value) {
            if (value != nullptr) api->ReleaseValue(value);
        });

        OrtTensorTypeAndShapeInfo* raw_info = nullptr;
        require_status(api, api->GetTensorTypeAndShape(output_value.get(), &raw_info),
                       "Could not inspect the OCR output");
        OrtTensorInfoPtr info(
            raw_info, [api](OrtTensorTypeAndShapeInfo* value) {
                if (value != nullptr) api->ReleaseTensorTypeAndShapeInfo(value);
            });
        std::size_t rank = 0;
        require_status(api, api->GetDimensionsCount(info.get(), &rank),
                       "Could not read the OCR output rank");
        std::vector<int64_t> result_shape(rank);
        require_status(api, api->GetDimensions(info.get(), result_shape.data(), rank),
                       "Could not read the OCR output shape");
        std::size_t count = 0;
        require_status(api, api->GetTensorShapeElementCount(info.get(), &count),
                       "Could not count the OCR output");
        void* raw_data = nullptr;
        require_status(api, api->GetTensorMutableData(output_value.get(), &raw_data),
                       "Could not access the OCR output");
        const auto* values = static_cast<const float*>(raw_data);
        return {std::move(result_shape),
                std::vector<float>(values, values + count)};
    }

    std::vector<std::string> character_map() const {
        const auto* api = ort_api();
        OrtModelMetadata* raw_metadata = nullptr;
        require_status(api, api->SessionGetModelMetadata(session_.get(), &raw_metadata),
                       "Could not read OCR model metadata");
        OrtModelMetadataPtr metadata(raw_metadata, [api](OrtModelMetadata* value) {
            if (value != nullptr) api->ReleaseModelMetadata(value);
        });
        OrtAllocator* allocator = nullptr;
        require_status(api, api->GetAllocatorWithDefaultOptions(&allocator),
                       "Could not access the ONNX allocator");
        char* raw_characters = nullptr;
        require_status(api, api->ModelMetadataLookupCustomMetadataMap(
                                metadata.get(), allocator, "character", &raw_characters),
                       "Could not read the OCR character map");
        std::unique_ptr<char, std::function<void(char*)>> characters(
            raw_characters, [allocator](char* value) {
                if (value != nullptr) allocator->Free(allocator, value);
            });
        if (!characters) {
            throw std::runtime_error(
                "The OCR model does not contain its UTF-8 character map.");
        }
        std::vector<std::string> result;
        const std::string source(characters.get());
        std::size_t start = 0;
        while (start <= source.size()) {
            const auto end = source.find('\n', start);
            const auto token = source.substr(
                start, end == std::string::npos ? std::string::npos : end - start);
            result.push_back(token.empty() ? " " : token);
            if (end == std::string::npos) break;
            start = end + 1;
        }
        if (result.empty()) throw std::runtime_error("The OCR character map is empty.");
        return result;
    }

private:
    OrtEnvPtr env_{nullptr, [](OrtEnv* value) {
        if (value != nullptr) ort_api()->ReleaseEnv(value);
    }};
    OrtSessionOptionsPtr options_{nullptr, [](OrtSessionOptions* value) {
        if (value != nullptr) ort_api()->ReleaseSessionOptions(value);
    }};
    OrtSessionPtr session_{nullptr, [](OrtSession* value) {
        if (value != nullptr) ort_api()->ReleaseSession(value);
    }};
    std::string path_;
    std::string input_name_;
    std::string output_name_;
    bool using_nnapi_ = false;
    std::mutex run_mutex_;

    bool try_create_session(bool enable_nnapi) {
        const auto* api = ort_api();
        OrtSessionOptions* raw_options = nullptr;
        OrtStatus* opt_status = api->CreateSessionOptions(&raw_options);
        if (opt_status != nullptr) {
            api->ReleaseStatus(opt_status);
            return false;
        }
        OrtSessionOptionsPtr opts(raw_options, [api](OrtSessionOptions* value) {
            if (value != nullptr) api->ReleaseSessionOptions(value);
        });
        if (OrtStatus* s = api->SetIntraOpNumThreads(opts.get(), 2)) {
            api->ReleaseStatus(s);
            return false;
        }
        if (OrtStatus* s = api->SetSessionGraphOptimizationLevel(opts.get(), ORT_ENABLE_ALL)) {
            api->ReleaseStatus(s);
            return false;
        }
        if (enable_nnapi) {
            using AppendNnapiFn = OrtStatus* (*)(OrtSessionOptions*, uint32_t);
            auto* append_nnapi = reinterpret_cast<AppendNnapiFn>(
                dlsym(RTLD_DEFAULT, "OrtSessionOptionsAppendExecutionProvider_Nnapi"));
            if (!append_nnapi) {
                if (void* ort = dlopen("libonnxruntime.so", RTLD_LAZY | RTLD_NOLOAD)) {
                    append_nnapi = reinterpret_cast<AppendNnapiFn>(
                        dlsym(ort, "OrtSessionOptionsAppendExecutionProvider_Nnapi"));
                }
            }
            if (!append_nnapi) return false;
            const uint32_t flags =
                lingora::hw::kOrtNnapiFlagUseFp16 | lingora::hw::kOrtNnapiFlagCpuDisabled;
            if (OrtStatus* s = append_nnapi(opts.get(), flags)) {
                api->ReleaseStatus(s);
                return false;
            }
        }
        OrtSession* raw_session = nullptr;
        OrtStatus* create_status =
            api->CreateSession(env_.get(), path_.c_str(), opts.get(), &raw_session);
        if (create_status != nullptr) {
            __android_log_print(
                ANDROID_LOG_INFO,
                "LingoraOcr",
                "NNAPI session unavailable for %s (%s); trying CPU.",
                path_.c_str(),
                api->GetErrorMessage(create_status));
            api->ReleaseStatus(create_status);
            return false;
        }
        options_ = std::move(opts);
        session_.reset(raw_session);
        using_nnapi_ = enable_nnapi;
        return true;
    }

    void create_cpu_session() {
        const auto* api = ort_api();
        OrtSessionOptions* raw_options = nullptr;
        require_status(api, api->CreateSessionOptions(&raw_options),
                       "Could not create ONNX Runtime options");
        options_.reset(raw_options);
        require_status(api, api->SetIntraOpNumThreads(options_.get(), 2),
                       "Could not set ONNX Runtime threads");
        require_status(api, api->SetSessionGraphOptimizationLevel(
                                options_.get(), ORT_ENABLE_ALL),
                       "Could not enable ONNX graph optimization");
        OrtSession* raw_session = nullptr;
        require_status(api, api->CreateSession(env_.get(), path_.c_str(), options_.get(),
                                               &raw_session),
                       "Could not load an OCR model");
        session_.reset(raw_session);
        using_nnapi_ = false;
    }
};

struct CachedOcrModelEntry {
    std::string path;
    int64_t size = -1;
    int64_t mtime_sec = -1;
    int64_t mtime_nsec = -1;
    std::shared_ptr<OnnxModel> model;
};

std::shared_ptr<OnnxModel> cached_ocr_model(const std::string& path) {
    static std::mutex cache_mutex;
    static std::deque<CachedOcrModelEntry> cache;
    struct stat file_info{};
    const int stat_ok = stat(path.c_str(), &file_info);
    const int64_t size = stat_ok == 0 ? static_cast<int64_t>(file_info.st_size) : -1;
    const int64_t mtime_sec = stat_ok == 0 ? static_cast<int64_t>(file_info.st_mtim.tv_sec) : -1;
    const int64_t mtime_nsec = stat_ok == 0 ? static_cast<int64_t>(file_info.st_mtim.tv_nsec) : -1;
    {
        std::lock_guard<std::mutex> lock(cache_mutex);
        for (const auto& entry : cache) {
            if (entry.path == path && entry.size == size &&
                entry.mtime_sec == mtime_sec && entry.mtime_nsec == mtime_nsec) {
                return entry.model;
            }
        }
    }
    auto model = std::make_shared<OnnxModel>(path);
    std::lock_guard<std::mutex> lock(cache_mutex);
    for (auto it = cache.begin(); it != cache.end();) {
        if (it->path == path) {
            it = cache.erase(it);
        } else {
            ++it;
        }
    }
    cache.push_back({path, size, mtime_sec, mtime_nsec, model});
    while (cache.size() > 3) {
        cache.pop_front();
    }
    return model;
}

std::vector<Box> detect_boxes(const std::string& model_path, const RgbImage& source) {
    const int shortest = std::min(source.width, source.height);
    const float ratio = shortest < 736 ? 736.0f / shortest : 1.0f;
    const int resized_width =
        std::max(32, static_cast<int>(std::round(source.width * ratio / 32.0f)) * 32);
    const int resized_height =
        std::max(32, static_cast<int>(std::round(source.height * ratio / 32.0f)) * 32);
    const auto resized = resize_image(source, resized_width, resized_height);
    auto input = normalized_chw(resized);
    const auto detector = cached_ocr_model(model_path);
    auto output = detector->run(input, {1, 3, resized_height, resized_width});
    if (output.shape.size() != 4 || output.shape[1] < 1 ||
        output.shape[2] != resized_height || output.shape[3] != resized_width) {
        throw std::runtime_error("The detector returned an unsupported output shape.");
    }

    const std::size_t plane =
        static_cast<std::size_t>(resized_width) * resized_height;
    const auto channels = static_cast<std::size_t>(output.shape[1]);
    if (output.values.size() < plane * channels) {
        throw std::runtime_error("The detector output is smaller than its shape.");
    }
    const auto probability = [&](std::size_t index) {
        const auto offset = channels == 1 ? index : plane + index;
        return std::clamp(output.values[offset], 0.0f, 1.0f);
    };
    std::vector<std::uint8_t> mask(plane);
    for (std::size_t index = 0; index < plane; ++index) {
        mask[index] = probability(index) >= 0.3f ? 1 : 0;
    }
    auto dilated = mask;
    for (int pass = 0; pass < 2; ++pass) {
        for (int y = 1; y < resized_height - 1; ++y) {
            for (int x = 1; x < resized_width - 1; ++x) {
                if (!mask[static_cast<std::size_t>(y) * resized_width + x]) continue;
                for (int dy = -1; dy <= 1; ++dy) {
                    for (int dx = -1; dx <= 1; ++dx) {
                        const auto index =
                            static_cast<std::size_t>(y + dy) * resized_width + x + dx;
                        dilated[index] = 1;
                    }
                }
            }
        }
        mask.swap(dilated);
        std::fill(dilated.begin(), dilated.end(), 0);
    }

    std::vector<std::uint8_t> visited(plane);
    std::vector<Box> boxes;
    constexpr std::array<std::pair<int, int>, 8> neighbors{{
        {-1, -1}, {0, -1}, {1, -1}, {-1, 0},
        {1, 0},   {-1, 1}, {0, 1},  {1, 1},
    }};
    for (int start_y = 0; start_y < resized_height; ++start_y) {
        for (int start_x = 0; start_x < resized_width; ++start_x) {
            const auto start = static_cast<std::size_t>(start_y) * resized_width + start_x;
            if (!mask[start] || visited[start]) continue;
            std::deque<std::pair<int, int>> pending{{start_x, start_y}};
            visited[start] = 1;
            std::vector<std::pair<int, int>> pixels;
            while (!pending.empty()) {
                const auto point = pending.front();
                pending.pop_front();
                pixels.push_back(point);
                for (const auto [dx, dy] : neighbors) {
                    const int x = point.first + dx;
                    const int y = point.second + dy;
                    if (x < 0 || y < 0 || x >= resized_width || y >= resized_height) {
                        continue;
                    }
                    const auto index =
                        static_cast<std::size_t>(y) * resized_width + x;
                    if (!mask[index] || visited[index]) continue;
                    visited[index] = 1;
                    pending.emplace_back(x, y);
                }
            }
            if (pixels.size() < 8 || pixels.size() > 200000) continue;
            double mean_x = 0;
            double mean_y = 0;
            for (const auto [x, y] : pixels) {
                mean_x += x;
                mean_y += y;
            }
            mean_x /= pixels.size();
            mean_y /= pixels.size();
            double xx = 0;
            double yy = 0;
            double xy = 0;
            for (const auto [x, y] : pixels) {
                const double dx = x - mean_x;
                const double dy = y - mean_y;
                xx += dx * dx;
                yy += dy * dy;
                xy += dx * dy;
            }
            const double angle = 0.5 * std::atan2(2 * xy, xx - yy);
            const double axis_x = std::cos(angle);
            const double axis_y = std::sin(angle);
            const double cross_x = -axis_y;
            const double cross_y = axis_x;
            double min_axis = std::numeric_limits<double>::max();
            double max_axis = std::numeric_limits<double>::lowest();
            double min_cross = std::numeric_limits<double>::max();
            double max_cross = std::numeric_limits<double>::lowest();
            for (const auto [x, y] : pixels) {
                const double dx = x - mean_x;
                const double dy = y - mean_y;
                const double on_axis = dx * axis_x + dy * axis_y;
                const double on_cross = dx * cross_x + dy * cross_y;
                min_axis = std::min(min_axis, on_axis);
                max_axis = std::max(max_axis, on_axis);
                min_cross = std::min(min_cross, on_cross);
                max_cross = std::max(max_cross, on_cross);
            }
            // DB boxes need a small expansion beyond the shrunk text mask.
            min_axis -= 2.0;
            max_axis += 2.0;
            min_cross -= 2.0;
            max_cross += 2.0;
            const int raw_width = static_cast<int>(std::ceil(max_axis - min_axis));
            const int raw_height = static_cast<int>(std::ceil(max_cross - min_cross));
            if (raw_width < 8 || raw_height < 6) continue;
            const auto corner = [&](double along_axis, double along_cross) {
                return Point{
                    static_cast<float>(mean_x + axis_x * along_axis + cross_x * along_cross),
                    static_cast<float>(mean_y + axis_y * along_axis + cross_y * along_cross),
                };
            };
            std::array<Point, 4> points{
                corner(min_axis, min_cross), corner(max_axis, min_cross),
                corner(max_axis, max_cross), corner(min_axis, max_cross),
            };
            float confidence = 0;
            for (const auto [x, y] : pixels) {
                confidence += probability(
                    static_cast<std::size_t>(y) * resized_width + x);
            }
            confidence /= pixels.size();
            if (confidence < 0.5f) continue;
            const float scale_x = static_cast<float>(source.width) / resized_width;
            const float scale_y = static_cast<float>(source.height) / resized_height;
            for (auto& point : points) {
                point.x = std::clamp(point.x * scale_x, 0.0f, source.width - 1.0f);
                point.y = std::clamp(point.y * scale_y, 0.0f, source.height - 1.0f);
            }
            boxes.push_back({
                points, confidence,
                std::min(raw_width * scale_x, raw_height * scale_y),
            });
        }
    }
    std::sort(boxes.begin(), boxes.end(), [](const Box& left, const Box& right) {
        const float left_y =
            std::min({left.points[0].y, left.points[1].y, left.points[2].y, left.points[3].y});
        const float right_y =
            std::min({right.points[0].y, right.points[1].y, right.points[2].y, right.points[3].y});
        if (std::abs(left_y - right_y) >= 10) return left_y < right_y;
        const float left_x =
            std::min({left.points[0].x, left.points[1].x, left.points[2].x, left.points[3].x});
        const float right_x =
            std::min({right.points[0].x, right.points[1].x, right.points[2].x, right.points[3].x});
        return left_x < right_x;
    });
    return boxes;
}

Box rotate_180(const Box& box) {
    Box result = box;
    std::swap(result.points[0], result.points[2]);
    std::swap(result.points[1], result.points[3]);
    return result;
}

bool needs_rotation(
    const std::string& classifier_path, const RgbImage& crop) {
    if (classifier_path.empty()) return false;
    const auto normalized_image = resize_image(crop, 192, 48);
    auto input = normalized_chw(normalized_image);
    const auto classifier = cached_ocr_model(classifier_path);
    auto output = classifier->run(input, {1, 3, 48, 192});
    if (output.values.size() < 2) {
        throw std::runtime_error("The OCR orientation classifier returned a bad shape.");
    }
    return output.values[1] > output.values[0] && output.values[1] >= 0.9f;
}

std::string decode_recognition(
    const RunResult& output, const std::vector<std::string>& characters,
    float* confidence) {
    if (output.shape.size() != 3 || output.shape[0] != 1) {
        throw std::runtime_error("The recognizer returned an unsupported shape.");
    }
    const auto steps = static_cast<std::size_t>(output.shape[1]);
    const auto classes = static_cast<std::size_t>(output.shape[2]);
    if (classes > characters.size() + 2) {
        throw std::runtime_error("The OCR character map is smaller than the model output.");
    }
    std::string text;
    int previous = 0;
    double score_sum = 0;
    int score_count = 0;
    for (std::size_t step = 0; step < steps; ++step) {
        const float* row = output.values.data() + step * classes;
        const int index = static_cast<int>(
            std::max_element(row, row + classes) - row);
        const float score = row[index];
        if (index != 0 && index != previous) {
            if (index == static_cast<int>(characters.size()) + 1) {
                text.push_back(' ');
            } else if (index > 0 &&
                       static_cast<std::size_t>(index - 1) < characters.size()) {
                text += characters[static_cast<std::size_t>(index - 1)];
            }
            score_sum += score;
            ++score_count;
        }
        previous = index;
    }
    *confidence =
        score_count == 0 ? 0 : static_cast<float>(score_sum / score_count);
    return text;
}

std::string json_escape(const std::string& value) {
    std::string output;
    output.reserve(value.size() + 8);
    for (const unsigned char character : value) {
        switch (character) {
            case '"': output += "\\\""; break;
            case '\\': output += "\\\\"; break;
            case '\b': output += "\\b"; break;
            case '\f': output += "\\f"; break;
            case '\n': output += "\\n"; break;
            case '\r': output += "\\r"; break;
            case '\t': output += "\\t"; break;
            default:
                if (character < 0x20) {
                    static constexpr char hex[] = "0123456789abcdef";
                    output += "\\u00";
                    output.push_back(hex[character >> 4]);
                    output.push_back(hex[character & 0x0f]);
                } else {
                    output.push_back(static_cast<char>(character));
                }
        }
    }
    return output;
}

std::string background_color(const RgbImage& image, const Box& box) {
    std::array<std::vector<std::uint8_t>, 3> channels;
    const float center_x = (box.points[0].x + box.points[2].x) * 0.5f;
    const float center_y = (box.points[0].y + box.points[2].y) * 0.5f;
    const float margin = std::clamp(
        std::hypot(box.points[3].x - box.points[0].x,
                   box.points[3].y - box.points[0].y) * 0.4f,
        4.0f, 24.0f);
    for (int side = 0; side < 4; ++side) {
        const auto& first = box.points[side];
        const auto& second = box.points[(side + 1) % 4];
        const float dx = second.x - first.x;
        const float dy = second.y - first.y;
        const float length = std::hypot(dx, dy);
        if (length < 1.0f) continue;
        const float normal_x = -dy / length;
        const float normal_y = dx / length;
        const float toward_center =
            normal_x * (center_x - first.x) + normal_y * (center_y - first.y);
        const float distance = toward_center > 0 ? -margin : margin;
        const int samples =
            std::max(2, static_cast<int>(length / 8));
        for (int index = 0; index <= samples; ++index) {
            const float t = static_cast<float>(index) / samples;
            const auto color = sample_rgb(
                image, first.x + dx * t + normal_x * distance,
                first.y + dy * t + normal_y * distance);
            for (int channel = 0; channel < 3; ++channel) {
                channels[channel].push_back(color[channel]);
            }
        }
    }
    const auto median = [](auto& samples) -> unsigned {
        if (samples.empty()) return 255;
        const auto middle = samples.begin() + samples.size() / 2;
        std::nth_element(samples.begin(), middle, samples.end());
        return *middle;
    };
    char result[8];
    std::snprintf(result, sizeof(result), "#%02x%02x%02x",
                  median(channels[0]), median(channels[1]), median(channels[2]));
    return result;
}

std::string recognize(
    const std::string& detector_path, const std::string& recognizer_path,
    const std::string& classifier_path, const std::string& image_path) {
    if (detector_path.empty() || recognizer_path.empty() || image_path.empty()) {
        throw std::runtime_error(
            "Detector, recognizer and image paths are required.");
    }
    const auto image = decode_image(image_path);
    const auto boxes = detect_boxes(detector_path, image);
    const auto recognizer = cached_ocr_model(recognizer_path);
    const auto characters = recognizer->character_map();
    std::vector<Detection> detections;
    for (auto box : boxes) {
        float actual_width =
            std::max(std::hypot(box.points[1].x - box.points[0].x,
                                box.points[1].y - box.points[0].y),
                     std::hypot(box.points[2].x - box.points[3].x,
                                box.points[2].y - box.points[3].y));
        float actual_height =
            std::max(std::hypot(box.points[3].x - box.points[0].x,
                                box.points[3].y - box.points[0].y),
                     std::hypot(box.points[2].x - box.points[1].x,
                                box.points[2].y - box.points[1].y));
        if (actual_width < 6 || actual_height < 4) continue;
        const int target_width = std::clamp(
            static_cast<int>(std::ceil(48.0f * actual_width / actual_height)),
            32, 1600);
        auto crop = perspective_crop(image, box, target_width);
        if (needs_rotation(classifier_path, crop)) {
            box = rotate_180(box);
            crop = perspective_crop(image, box, target_width);
        }
        auto input = normalized_chw(crop);
        auto output = recognizer->run(input, {1, 3, 48, target_width});
        float text_confidence = 0;
        auto text = decode_recognition(output, characters, &text_confidence);
        if (text.empty() || text_confidence < 0.15f) continue;
        detections.push_back({
            box, std::move(text), text_confidence,
            background_color(image, box),
        });
    }

    std::string json =
        "{\"width\":" + std::to_string(image.width) +
        ",\"height\":" + std::to_string(image.height) +
        ",\"modelFamily\":\"PP-OCRv6 Small\"" +
        ",\"modelVersion\":\"3.10.0\"" +
        ",\"engine\":\"onnxruntime\"" +
        ",\"lines\":[";
    int paragraph = 0;
    float previous_bottom = 0;
    float previous_height = 0;
    for (std::size_t index = 0; index < detections.size(); ++index) {
        if (index != 0) json.push_back(',');
        const auto& detection = detections[index];
        const float top =
            std::min({detection.box.points[0].y, detection.box.points[1].y,
                      detection.box.points[2].y, detection.box.points[3].y});
        const float bottom =
            std::max({detection.box.points[0].y, detection.box.points[1].y,
                      detection.box.points[2].y, detection.box.points[3].y});
        const float height = bottom - top;
        if (index != 0 &&
            top - previous_bottom > std::max(24.0f, previous_height * 0.9f)) {
            ++paragraph;
        }
        previous_bottom = bottom;
        previous_height = height;
        const float angle = static_cast<float>(std::atan2(
            detection.box.points[1].y - detection.box.points[0].y,
            detection.box.points[1].x - detection.box.points[0].x) *
            180.0 / std::acos(-1.0));
        json += "{\"id\":\"line-" + std::to_string(index) +
                "\",\"text\":\"" + json_escape(detection.text) +
                "\",\"language\":\"auto\"" +
                ",\"confidence\":" + std::to_string(detection.confidence) +
                ",\"background\":\"" + detection.background +
                "\",\"angle\":" + std::to_string(angle) +
                ",\"readingOrder\":" + std::to_string(index) +
                ",\"paragraph\":" + std::to_string(paragraph) +
                ",\"textDirection\":\"auto\",\"points\":[";
        for (std::size_t point = 0; point < 4; ++point) {
            if (point != 0) json.push_back(',');
            json += "{\"x\":" + std::to_string(detection.box.points[point].x) +
                    ",\"y\":" + std::to_string(detection.box.points[point].y) + "}";
        }
        json += "]}";
    }
    json += "]}";
    return json;
}

}  // namespace

extern "C" JNIEXPORT jstring JNICALL
Java_app_lingora_lingora_1ai_MainActivity_nativeRecognizePpOcr(
    JNIEnv* env,
    jobject,
    jstring detector_path,
    jstring recognizer_path,
    jstring classifier_path,
    jstring image_path) {
    try {
        const auto detector = read_string(env, detector_path);
        const auto recognizer = read_string(env, recognizer_path);
        const auto classifier = read_string(env, classifier_path);
        const auto image = read_string(env, image_path);
        const auto output = recognize(detector, recognizer, classifier, image);
        const auto result = response(env, output);
        if (result == nullptr) {
            throw std::runtime_error("Could not return the OCR result to Dart.");
        }
        ocr_error.clear();
        return result;
    } catch (const std::exception& error) {
        __android_log_print(ANDROID_LOG_ERROR, "LingoraOcr", "%s", error.what());
        ocr_error = error.what();
        return nullptr;
    }
}

extern "C" JNIEXPORT jstring JNICALL
Java_app_lingora_lingora_1ai_MainActivity_nativeOcrError(
    JNIEnv* env,
    jobject) {
    return response(env, ocr_error);
}

#endif
