#pragma once

#include <cstdint>

extern "C" {
const char* lingora_error();
#if defined(__ANDROID__)
void* lingora_load_reusable(
    const char* path,
    int32_t threads,
    int32_t context_length,
    int32_t gpu_layers);
void lingora_close_reusable(void* session);
void lingora_drop_idle_translation();
#endif
void* lingora_load(const char* path);
void* lingora_load_with_config(
    const char* path,
    int32_t threads,
    int32_t context_length,
    int32_t gpu_layers);
int32_t lingora_begin(void* session, const char* prompt);
void* lingora_open(const char* path, const char* prompt);
int32_t lingora_next(void* session, uint8_t* output, int32_t capacity);
void lingora_close(void* session);

#ifdef LINGORA_MULTIMODAL_OCR
void* lingora_ocr_load(const char* model, const char* projector, int32_t threads);
const char* lingora_ocr_read(void* session, const char* image, const char* prompt_template);
void lingora_ocr_close(void* session);
#endif
}
