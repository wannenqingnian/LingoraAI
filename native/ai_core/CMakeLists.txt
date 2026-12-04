cmake_minimum_required(VERSION 3.22)
project(lingora_ai LANGUAGES C CXX)
set(CMAKE_CXX_STANDARD 17)
set(CMAKE_POSITION_INDEPENDENT_CODE ON)
set(BUILD_SHARED_LIBS OFF CACHE BOOL "" FORCE)
set(LLAMA_BUILD_TESTS OFF CACHE BOOL "" FORCE)
set(LLAMA_BUILD_EXAMPLES OFF CACHE BOOL "" FORCE)
set(LLAMA_BUILD_TOOLS OFF CACHE BOOL "" FORCE)
set(LLAMA_BUILD_SERVER OFF CACHE BOOL "" FORCE)
set(LLAMA_BUILD_COMMON OFF CACHE BOOL "" FORCE)
set(LLAMA_CURL OFF CACHE BOOL "" FORCE)
if(ANDROID)
    set(LLAMA_BUILD_MTMD ON CACHE BOOL "" FORCE)
endif()
set(GGML_NATIVE OFF CACHE BOOL "" FORCE)
set(GGML_OPENMP OFF CACHE BOOL "" FORCE)
set(LINGORA_LLAMA_SOURCE "${CMAKE_CURRENT_LIST_DIR}/../../third_party/llama.cpp" CACHE PATH "Pinned llama.cpp checkout")
add_subdirectory("${LINGORA_LLAMA_SOURCE}" llama)
add_library(lingora_ai SHARED engine.cpp)
target_link_libraries(lingora_ai PRIVATE llama)
if(TARGET mtmd)
    target_compile_definitions(lingora_ai PRIVATE LINGORA_MULTIMODAL_OCR)
    target_link_libraries(lingora_ai PRIVATE mtmd)
endif()
set_target_properties(lingora_ai PROPERTIES CXX_VISIBILITY_PRESET hidden)
if(ANDROID)
    set(LINGORA_SHERPA_ROOT "${CMAKE_CURRENT_LIST_DIR}/../../.tool-cache/sherpa-2.0.3" CACHE PATH "Verified sherpa-onnx release")
    set(LINGORA_SHERPA_ABI_ROOT "${CMAKE_CURRENT_LIST_DIR}/../../apps/translator_app/android/app/src/main/jniLibs/${ANDROID_ABI}" CACHE PATH "Packaged sherpa-onnx Android libraries")
    if(NOT EXISTS "${LINGORA_SHERPA_ROOT}/c-api.h")
        message(FATAL_ERROR "Fetch the pinned sherpa-onnx release before building Android.")
    endif()
    if(NOT EXISTS "${LINGORA_SHERPA_ABI_ROOT}/libsherpa-onnx-c-api.so")
        message(FATAL_ERROR "Fetch the sherpa-onnx Android ${ANDROID_ABI} libraries before building.")
    endif()
    target_sources(lingora_ai PRIVATE speech_jni.cpp streaming_asr.cpp ocr_jni.cpp tts_jni.cpp)
    target_include_directories(lingora_ai PRIVATE
        "${LINGORA_SHERPA_ROOT}"
        "${CMAKE_CURRENT_LIST_DIR}/../../third_party/onnxruntime/include")
    target_link_libraries(lingora_ai PRIVATE
        "${LINGORA_SHERPA_ABI_ROOT}/libsherpa-onnx-c-api.so"
        "${LINGORA_SHERPA_ABI_ROOT}/libonnxruntime.so"
        log)
endif()
if(CMAKE_SYSTEM_NAME STREQUAL "iOS")
    set_target_properties(lingora_ai PROPERTIES
        FRAMEWORK TRUE
        OUTPUT_NAME LingoraEngine
        MACOSX_FRAMEWORK_IDENTIFIER app.lingora.engine
        XCODE_ATTRIBUTE_CODE_SIGNING_ALLOWED NO)
endif()

option(LINGORA_BUILD_SMOKE "Build the native translation smoke test" OFF)
if(LINGORA_BUILD_SMOKE)
    add_executable(lingora_smoke translate_smoke.cpp)
    target_link_libraries(lingora_smoke PRIVATE lingora_ai)
endif()

