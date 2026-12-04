# 已接入依赖的许可证

| 依赖 | 固定版本 | 许可证 |
| --- | --- | --- |
| Flutter | 3.47.6 | BSD-3-Clause |
| llama.cpp / GGML | v1.1.0，提交 `171527522610996f5f0acf12334e185156ca8f44` | MIT |
| Hy-MT3 1.8B GGUF | Q4_K_M，提交 `02969629feae5b30a9c084179517a5de188f8862` | Apache-2.0 |
| ffi | 2.2.0 | BSD-3-Clause |
| crypto | 3.0.8 | BSD-3-Clause |
| Unicode CLDR language names | `7d2b9cb11cec08f4d333ad73209deb3df0711c3b` | Unicode License v3 |
| characters | 1.4.1 | BSD-3-Clause |
| file_picker | 10.3.10 | MIT |
| path_provider | 2.1.6 | BSD-3-Clause |
| sqflite | 2.4.6 | BSD-2-Clause |
| ONNX Runtime | 1.28.2 | MIT |
| sherpa-onnx | 2.0.3 | Apache-2.0 |
| SenseVoice Small INT8 | 2024-07-17 | MIT |
| Silero VAD | 4.0 | MIT |
| PP-OCRv6 / PP-OCRv4 运行模型 | RapidOCR 3.10.0 打包 | Apache-2.0 |
| AISHELL-3 中文 VITS | sherpa-onnx tts-models | Apache-2.0 |
| Piper 英语音素词典 | sherpa-onnx tts-models | Apache-2.0 发布包；上游词表通知随资源保留 |
| Piper LJSpeech VITS | sherpa-onnx tts-models | Piper Apache-2.0；LJSpeech public domain |

Flutter 的 Dart 传递依赖见 [应用锁文件](../../apps/translator_app/pubspec.lock)。发布签名前需核对实际 APK、IPA、HAP 中的传递依赖及其通知文件。模型下载单独保留上游许可证和告知义务。

上游来源见 [Flutter](https://github.com/flutter/flutter/tree/3.47.6)、[llama.cpp](https://github.com/ggml-org/llama.cpp/blob/171527522610996f5f0acf12334e185156ca8f44/LICENSE)、[腾讯官方 GGUF](https://huggingface.co/tencent/Hy-MT3-1.8B-GGUF)、[ONNX Runtime](https://github.com/microsoft/onnxruntime)、[sherpa-onnx](https://github.com/k2-fsa/sherpa-onnx)、[RapidOCR](https://github.com/RapidAI/RapidOCR) 和 [Unicode CLDR JSON](https://github.com/unicode-org/cldr-json/tree/7d2b9cb11cec08f4d333ad73209deb3df0711c3b)。

模型和词典由用户按需安装，不进入 APK。商店发布前仍需把实际模型包内携带的 `LICENSE`、上游通知和词典来源文件作为独立资源审查与分发，不以本表代替上游原文。
