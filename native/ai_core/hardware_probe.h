#pragma once

#if defined(__ANDROID__)

#include <android/api-level.h>
#include <dlfcn.h>
#include <unistd.h>
#if defined(LINGORA_VULKAN_BACKEND)
#define VK_NO_PROTOTYPES
#include <vulkan/vulkan.h>
#endif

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

struct VulkanProbeResult {
    bool available = false;
    std::string device_name;
};

inline VulkanProbeResult probe_vulkan_gpu(const std::string& ggml_vulkan_path) {
    VulkanProbeResult result;
#if defined(LINGORA_VULKAN_BACKEND)
    if (android_get_device_api_level() < 28 ||
        ggml_vulkan_path.empty() ||
        access(ggml_vulkan_path.c_str(), F_OK) != 0) {
        return result;
    }
    void* libvk = dlopen("libvulkan.so", RTLD_LAZY | RTLD_LOCAL);
    if (!libvk) return result;

    auto* get_proc = reinterpret_cast<PFN_vkGetInstanceProcAddr>(
        dlsym(libvk, "vkGetInstanceProcAddr"));
    if (!get_proc) {
        dlclose(libvk);
        return result;
    }

    auto* enum_version = reinterpret_cast<PFN_vkEnumerateInstanceVersion>(
        get_proc(VK_NULL_HANDLE, "vkEnumerateInstanceVersion"));
    uint32_t api_version = VK_API_VERSION_1_0;
    if (!enum_version || enum_version(&api_version) != VK_SUCCESS ||
        api_version < VK_API_VERSION_1_2) {
        dlclose(libvk);
        return result;
    }

    auto* create_instance = reinterpret_cast<PFN_vkCreateInstance>(
        get_proc(VK_NULL_HANDLE, "vkCreateInstance"));
    if (!create_instance) {
        dlclose(libvk);
        return result;
    }

    VkApplicationInfo app_info{};
    app_info.sType = VK_STRUCTURE_TYPE_APPLICATION_INFO;
    app_info.pApplicationName = "LingoraAI";
    app_info.apiVersion = VK_API_VERSION_1_2;

    VkInstanceCreateInfo create_info{};
    create_info.sType = VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO;
    create_info.pApplicationInfo = &app_info;

    VkInstance instance = VK_NULL_HANDLE;
    if (create_instance(&create_info, nullptr, &instance) != VK_SUCCESS ||
        instance == VK_NULL_HANDLE) {
        dlclose(libvk);
        return result;
    }

    auto* destroy_instance = reinterpret_cast<PFN_vkDestroyInstance>(
        get_proc(instance, "vkDestroyInstance"));
    auto* enum_devices = reinterpret_cast<PFN_vkEnumeratePhysicalDevices>(
        get_proc(instance, "vkEnumeratePhysicalDevices"));
    auto* get_props = reinterpret_cast<PFN_vkGetPhysicalDeviceProperties>(
        get_proc(instance, "vkGetPhysicalDeviceProperties"));

    if (enum_devices && get_props) {
        uint32_t count = 0;
        if (enum_devices(instance, &count, nullptr) == VK_SUCCESS && count > 0) {
            std::vector<VkPhysicalDevice> devices(count);
            if (enum_devices(instance, &count, devices.data()) == VK_SUCCESS) {
                for (uint32_t i = 0; i < count; ++i) {
                    VkPhysicalDeviceProperties props{};
                    get_props(devices[i], &props);
                    if (props.deviceType == VK_PHYSICAL_DEVICE_TYPE_CPU) continue;
                    const std::string name(props.deviceName);
                    if (is_software_gpu_description(name)) continue;
                    result.available = true;
                    result.device_name = name;
                    break;
                }
            }
        }
    }

    if (destroy_instance) {
        destroy_instance(instance, nullptr);
    }
    dlclose(libvk);
#else
    (void) ggml_vulkan_path;
#endif
    return result;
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
