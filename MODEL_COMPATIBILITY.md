# 模型兼容性

## 已接入清单

| 项目 | 当前值 |
| --- | --- |
| 模型 | 腾讯 Hy-MT3 1.8B Q4_K_M |
| 权重版本 | `02969629feae5b30a9c084179517a5de188f8862` |
| 格式与大小 | GGUF，1,348,432,160 字节 |
| SHA-256 | `bae6e591103654ff43ef0de7d1492f6e6df1f955505f6bb2cc52e86fc399a942` |
| 模型许可证 | Apache 2.0 |
| 引擎 | llama.cpp v1.1.0，提交 `171527522610996f5f0acf12334e185156ca8f44`，MIT |
| 文本语言 | 基于清单的 102 种目标语种。逐语种输出质量待验证。 |
| 上下文 | 当前原生桥接使用 4096 token 上下文，输入模板和原文合计最多 3072 token。 |
| 个性化 | 非默认风格和偏好通过 `styleTemplate` 注入提示词。已保存设置并验证提示词生成，模型对风格的实际遵循能力有限。 |

模型源和模板依据 [腾讯 Hy-MT3](https://github.com/Tencent-Hunyuan/Hy-MT3) 与 [官方 GGUF 仓库](https://huggingface.co/tencent/Hy-MT3-1.8B-GGUF)。引擎来源见 [llama.cpp](https://github.com/ggml-org/llama.cpp/tree/171527522610996f5f0acf12334e185156ca8f44)。

内置 GGUF 模型配置遵循 [JSON Schema](models/schemas/translation-model.schema.json)。

当前清单包含基础翻译、术语参考和风格偏好三套模板。风格模板可以携带语气、地区用语、敬语等级、领域、受众、表达习惯、禁用词汇和固定译法，但 Hy-MT3 1.8B 对指令的遵循不等于确定的译文转换。Android 飞行模式样例 `Hi → 嗨` 已完成真实推理，商务正式风格没有产生明显的可见差异。

## 三端与其他模型

| 能力 | 工程状态 |
| --- | --- |
| Android 文本翻译 | 已接入 Dart FFI 和 NDK。按 [验证记录](PROGRESS.md) 核对模拟器与真机覆盖。 |
| iOS 文本翻译 | 已配置 CPU 推理 framework 的生成和嵌入。Xcode 构建、签名、运行和 Metal 待验证。 |
| HarmonyOS 文本翻译 | 原生 HAP、插件和原生库装载待实现。已确认 [Flutter OHOS 适配分支](https://gitcode.com/CPF-Flutter/flutter_flutter/tree/oh-3.41.9-dev) 可作为选型候选。 |
| Android 极速 OCR | PP-OCRv6 Small 检测、识别与 PP-OCRv4 方向分类通过 ONNX Runtime 1.28.2 和 JNI 接入，x86_64 模拟器真实图片识别、翻译、原位覆盖、复制、保存和分享已验证。 |
| Android ASR | SenseVoice Small INT8、tokens 和 Silero VAD 通过 sherpa-onnx 2.0.3 接入。真实录音识别、静音门控和翻译已验证；该模型使用分段识别，不标记为真流式。 |
| Android TTS | AISHELL-3 中文 VITS 男女声和 Piper LJSpeech 英文 VITS 已接入 sherpa-onnx。中文、英文真实 WAV 与播放、缓存、暂停、继续、停止及严格离线策略已验证。英文模型依赖官方 `lexicon-en-us.txt`。 |
| AI OCR | GLM-OCR Q8_0 与视觉组件的按需导入、SHA-256 校验、逐区域复核和低置信度智能复核适配已接入，真实 GLM-OCR 推理、复杂版面及表格效果仍待验收。HunyuanOCR、MiniCPM-OCR 和 Surya 尚未接入。 |

选定的语音和视觉资源需要按模型、词典及音色单独核查许可证。当前参与 VAD 测试的 Silero ONNX 文件使用 MIT 许可证，SHA-256 为 `9e2449e1087496d8d4caba907f23e0bd3f78d91fa552479bb9c23ac09cbb1fd6`。

### Android 语音与 OCR 固化资源

| 资源 | 文件或归档 | 大小 | SHA-256 | 许可证 |
| --- | --- | --- | --- | --- |
| SenseVoice Small INT8 | `sherpa-onnx-sense-voice-zh-en-ja-ko-yue-int8-2024-07-17.tar.bz2` | 163,002,883 | `7d1efa2138a65b0b488df37f8b89e3d91a60676e416f515b952358d83dfd347e` | MIT |
| Silero VAD | `silero_vad.onnx` | 643,854 | `9e2449e1087496d8d4caba907f23e0bd3f78d91fa552479bb9c23ac09cbb1fd6` | MIT |
| AISHELL-3 中文 VITS | `vits-icefall-zh-aishell3.tar.bz2` | 31,559,701 | `ab468db3a3308cdd861495e0db2f25d79418a0c00639f74944c7cdf5dd8c6ec1` | Apache-2.0 |
| 英语 Piper lexicon | `lexicon-en-us.txt` | 6,305,773 | `8b67ae549a465eee78f92ecb74644ad90c3c58ce65f19c68baf85878a10ef73a` | Apache-2.0 发布包，上游词表通知随资源保留 |
| LJSpeech 英语 VITS INT8 | `vits-piper-en_US-ljspeech-medium-int8.tar.bz2` | 21,090,429 | `24dc3bd77dd48c291e52c297878d3437c9492f245d823d7f6a06c4bbb67f4b6b` | LJSpeech public domain + Piper Apache-2.0 |
| PP-OCRv6 检测 | `PP-OCRv6_det_small.onnx` | 9,929,594 | `090f04abcd9d9a7498bc4ebf677e4cb9bdce1fe4197ddb7e529f1ef44e1ff94f` | Apache-2.0 |
| PP-OCRv6 识别 | `PP-OCRv6_rec_small.onnx` | 21,234,383 | `6f327246b50388f3c176ae304bd95767ea6dc0c9ae92153ef8cbe210b3c14884` | Apache-2.0 |
| PP-OCRv4 方向分类 | `ch_ppocr_mobile_v2.0_cls_mobile.onnx` | 585,532 | `e47acedf663230f8863ff1ab0e64dd2d82b838fceb5957146dab185a89d6215c` | Apache-2.0 |

上述权重不进入 APK。用户安装后保存在应用私有目录，未安装时对应功能明确提示下载或导入。

### 复现 Android VAD 验证

从 sherpa-onnx 2.0.3 Releases 获取 `sherpa-onnx-v2.0.3-android.tar.bz2`，核对 SHA-256 `2a30b222abae6d5cf544df4a1c27944279449c25dbb9c755097189cb45db1df0`。使用同一标签的 `c-api.h` 和发布包中的 `jniLibs/x86_64` 编译 [测试程序](native/sherpa_backend/vad_smoke.c)，链接 `sherpa-onnx-c-api` 和 `onnxruntime`。

把程序、这两个共享库、Silero 权重和一段 16 kHz 单声道 PCM WAV 语音放到模拟器的同一目录，执行：

```sh
LD_LIBRARY_PATH=. ./vad_smoke silero_vad.onnx speech-fixture.wav
```

成功时会打印运行时版本和 `silence=0, speech=1`。
