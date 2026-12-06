if(NOT TARGET SPIRV-Headers::SPIRV-Headers)
    add_library(SPIRV-Headers::SPIRV-Headers INTERFACE IMPORTED)
endif()

set(_lingora_spirv_includes)
if(DEFINED GGML_VULKAN_SPIRV_INCLUDE_DIR AND EXISTS "${GGML_VULKAN_SPIRV_INCLUDE_DIR}")
    list(APPEND _lingora_spirv_includes "${GGML_VULKAN_SPIRV_INCLUDE_DIR}")
endif()
if(DEFINED LINGORA_VULKAN_HPP_INCLUDE AND EXISTS "${LINGORA_VULKAN_HPP_INCLUDE}")
    list(APPEND _lingora_spirv_includes "${LINGORA_VULKAN_HPP_INCLUDE}")
endif()

if(_lingora_spirv_includes)
    set_target_properties(SPIRV-Headers::SPIRV-Headers PROPERTIES
        INTERFACE_INCLUDE_DIRECTORIES "${_lingora_spirv_includes}")
endif()
set(SPIRV-Headers_FOUND TRUE)
