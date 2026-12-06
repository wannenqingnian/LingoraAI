#pragma once

#if defined(__ANDROID__)

#include <android/api-level.h>
#include <dlfcn.h>

#include <cctype>
#include <cstdint>
#include <cstring>
#include <string>
#include <vector>

namespace lingora::hw {

// Mirror ONNX Runtime's C NnapiFlags enum (`neural_networks/nnapi_provider_factory.h`)
// so `libonnxruntime.so` can be invoked dynamically without an extra provider header.
inline constexpr uint32_t kOrtNnapiFlagUseFp16 = 0x001;
inline constexpr uint32_t kOrtNnapiFlagCpuDisabled = 0x004;

// Mirror Android NNAPI DeviceTypeCode (`ANEURALNETWORKS_DEVICE_ACCELERATOR`).
inline constexpr int32_t kNnapiDeviceTypeGpu = 2;
inline constexpr int32_t kNnapiDeviceTypeAccelerator = 3;

struct NnapiProbeResult {
    bool has_ort_nnapi = false;
    bool has_npu_accelerator = false;
    bool has_nnapi_gpu = false;
    std::string npu_devices;
};

inline bool is_software_gpu_description(const std::string& description) {
    if (description.empty()) return true;
    std::string lower;
    lower.reserve(description.size());
    for (unsigned char ch : description) {
        lower.push_back(static_cast<char>(std::tolower(ch)));
    }
    return lower.find("swiftshader") != std::string::npos ||
        lower.find("llvmpipe") != std::string::npos ||
        lower.find("softpipe") != std::string::npos ||
        lower.find("lavapipe") != std::string::npos;
}

inline NnapiProbeResult probe_nnapi() {
    NnapiProbeResult result;
    const int api_level = android_get_device_api_level();
    if (api_level < 27) return result;

    if (dlsym(RTLD_DEFAULT, "OrtSessionOptionsAppendExecutionProvider_Nnapi") != nullptr) {
        result.has_ort_nnapi = true;
    } else if (void* ort = dlopen("libonnxruntime.so", RTLD_LAZY | RTLD_NOLOAD)) {
        result.has_ort_nnapi =
            dlsym(ort, "OrtSessionOptionsAppendExecutionProvider_Nnapi") != nullptr;
    } else if (void* ort_loaded = dlopen("libonnxruntime.so", RTLD_LAZY | RTLD_LOCAL)) {
        result.has_ort_nnapi =
            dlsym(ort_loaded, "OrtSessionOptionsAppendExecutionProvider_Nnapi") != nullptr;
    }

    if (api_level < 29) return result;

    void* nn = dlopen("libneuralnetworks.so", RTLD_LAZY | RTLD_LOCAL);
    if (nn == nullptr) return result;

    struct ANeuralNetworksDevice;
    using GetDeviceCountFn = int (*)(uint32_t*);
    using GetDeviceFn = int (*)(uint32_t, ANeuralNetworksDevice**);
    using GetTypeFn = int (*)(const ANeuralNetworksDevice*, int32_t*);
    using GetNameFn = int (*)(const ANeuralNetworksDevice*, const char**);

    auto* get_count = reinterpret_cast<GetDeviceCountFn>(dlsym(nn, "ANeuralNetworks_getDeviceCount"));
    auto* get_device = reinterpret_cast<GetDeviceFn>(dlsym(nn, "ANeuralNetworks_getDevice"));
    auto* get_type = reinterpret_cast<GetTypeFn>(dlsym(nn, "ANeuralNetworksDevice_getType"));
    auto* get_name = reinterpret_cast<GetNameFn>(dlsym(nn, "ANeuralNetworksDevice_getName"));
    if (!get_count || !get_device || !get_type || !get_name) return result;

    uint32_t count = 0;
    if (get_count(&count) != 0) return result;

    std::vector<std::string> accelerators;
    for (uint32_t i = 0; i < count; ++i) {
        ANeuralNetworksDevice* dev = nullptr;
        if (get_device(i, &dev) != 0 || dev == nullptr) continue;
        int32_t dev_type = 0;
        if (get_type(dev, &dev_type) != 0) continue;
        const char* name = nullptr;
        get_name(dev, &name);
        if (dev_type == kNnapiDeviceTypeAccelerator) {
            result.has_npu_accelerator = true;
            if (name != nullptr && *name != '\0') {
                accelerators.emplace_back(name);
            }
        } else if (dev_type == kNnapiDeviceTypeGpu) {
            result.has_nnapi_gpu = true;
        }
    }
    for (std::size_t i = 0; i < accelerators.size(); ++i) {
        if (i > 0) result.npu_devices += ", ";
        result.npu_devices += accelerators[i];
    }
    return result;
}

inline std::string json_escape_ascii(const std::string& value) {
    std::string out;
    out.reserve(value.size());
    for (unsigned char ch : value) {
        switch (ch) {
            case '"':
                out += "\\\"";
                break;
            case '\\':
                out += "\\\\";
                break;
            case '\n':
                out += "\\n";
                break;
            case '\r':
                out += "\\r";
                break;
            case '\t':
                out += "\\t";
                break;
            default:
                if (ch >= 0x20) out.push_back(static_cast<char>(ch));
                break;
        }
    }
    return out;
}

}  // namespace lingora::hw

#endif
