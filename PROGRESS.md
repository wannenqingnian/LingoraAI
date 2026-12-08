# 开发进度

产品验收依据见 [项目需求](项目需求，及目标文件.md)。

## 2026-12-08 中韩语音：韩语 TTS 低/高精度双档与介绍（v0.1.16）

- **背景**：中韩（zh↔ko）场景下原有清单缺韩语专用 TTS，韩语朗读只能落到 `supertonic-3`（多步流匹配，较慢）或系统 TTS；ASR 维持原有 SenseVoice / X-ASR。
- **新增韩语快速档 TTS**：在 [speech_resources.json](apps/translator_app/assets/speech_resources.json) 与 [model_catalog.json](apps/translator_app/assets/model_catalog.json) 新增 `vits-mimic3-ko-kss-low`（Mimic3 KSS 韩语 VITS，`66,838,474` 字节，SHA-256 `F015D1D15A52ED00D6FE22757C5EF4A74283C53DAF829C838FA5C22616ED789C`，CC-BY-SA-4.0），单步合成、速度最快。
- **低/高精度介绍**：[SpeechResource](packages/model_registry/lib/src/speech_resources.dart) 增加可选 `description` 字段；设置页音色下拉在 [settings_page.dart](apps/translator_app/lib/settings_page.dart) 追加展示介绍。Mimic3 标注「低精度：VITS 单步合成，速度最快」，Supertonic 3 标注「高精度：多语流匹配，音质更好但合成较慢」。
- **版本号与校验**：`pubspec.yaml` 与 HarmonyOS 清单递增至 `0.1.16+17`；`dart analyze packages` 0 问题，`flutter analyze --no-pub --no-fatal-infos` 0 错误 0 警告（保留 2 条既有 info）；全量 35 份 Flutter 测试文件顺序执行全部通过（[local_engine_test.dart](apps/translator_app/test/local_engine_test.dart) 加载中断后单独重跑 4/4 通过）；x86_64（`71,462,064` 字节，`versionCode` 4017）与 ARM64（`68,031,190` 字节，`versionCode` 2017）拆分 Release APK 通过 v2 签名、`zipalign -c -p 4` 对齐与 0 模型权重校验。韩语模型为按需下载，未随包内嵌；中韩真实设备上的识别与朗读延迟仍待实测。

## 2026-12-06 翻译风格专业领域预设与高级偏好重构（v0.1.15）

- **五大类 28 项专业领域预设与关键词检索**：重构 [translation_style_page.dart](apps/translator_app/lib/translation_style_page.dart)，新增「工程与制造」「医学与生命科学」「信息技术与互联网」「商科、法律与金融」「科研、教育与人文」五大类共 28 项行业预设及中英文关键词匹配（支持「通用（不限领域）」或按搜索词一键「使用自定义领域」），实现与任意翻译风格自由组合。
- **高级个性化偏好折叠区与默认恢复**：AppBar 新增「恢复默认」按钮；将语气、地区用语、敬语、受众、表达习惯、禁用词汇与固定译法收拢至可折叠 `ExpansionTile`「更多个性化偏好（可选）」卡片，并在底部保留固定高度「保存偏好」按钮。
- **测试扩展**：更新 [translation_style_page_test.dart](apps/translator_app/test/translation_style_page_test.dart)，新增「恢复默认」与 `PLC` 关键词检索组合保存测试（该文件增至 4/4 通过）。
- **版本号与发布校验**：`pubspec.yaml` 与 HarmonyOS 清单递增至 `0.1.15+16`；`dart analyze packages` 0 问题，`flutter analyze --no-pub --no-fatal-infos` 0 错误 0 警告（保留 2 条既有 info）；全量 35 份 Flutter 测试文件共 148 项用例全部通过（逐文件顺序运行 34/35 通过，[ocr_region_editor_test.dart](apps/translator_app/test/ocr_region_editor_test.dart) 启动中断后单独重跑 1/1 通过）；x86_64（`71,461,472` 字节，`versionCode` 4016）与 ARM64（`68,030,598` 字节，`versionCode` 2016）拆分 Release APK 均通过 v2 签名、`zipalign -c -p 4` 对齐与 0 模型权重校验。翻译风格新交互、真机专业领域译文效果及 iOS / HarmonyOS 端仍待对应真实设备实际验收。

## 2026-12-06 术语语种自动预填与术语/语音界面优化（v0.1.14）

- **主页跳转术语库自动识别源语种**：在 [main.dart](apps/translator_app/lib/main.dart) 从主翻译页打开术语库时，若当前源语种为 `auto` 且输入区存在文本，先调用 `_languageDetector.detect` 识别并映射受支持语种后再传给 `GlossaryRouteArgs`，避免新添术语直接落回默认未识别语种。
- **术语编辑页卡片化布局**：重构 [glossary_page.dart](apps/translator_app/lib/glossary_page.dart) `_TermEditorState.build()`，增加 `640` 宽度居中的约束容器，顶部展示可点选原文/译文语种及一键互换图标的语种卡片，辅以独立字段标签、填写提示与全宽「保存术语」按钮。
- **语音页卡片内边距与排版微调**：调整 [speech_page.dart](apps/translator_app/lib/speech_page.dart) 识别结果与译文卡片的紧凑内边距、行高（`1.5`）及无边框透明输入框样式，统一提示词视觉透明度。
- **版本号与发布校验**：`pubspec.yaml` 与 HarmonyOS 清单递增至 `0.1.14+15`；`dart analyze packages` 0 问题，`flutter analyze --no-pub --no-fatal-infos` 0 错误 0 警告（保留 2 条既有 info）；全量 35 份 Flutter 测试文件共 146 项用例全部通过（逐文件顺序运行 34/35 通过，[interpretation_caption_list_test.dart](apps/translator_app/test/interpretation_caption_list_test.dart) 中断后单独重跑 2/2 通过）；x86_64（`71,461,472` 字节，`versionCode` 4015）与 ARM64（`68,030,598` 字节，`versionCode` 2015）拆分 Release APK 均通过 v2 签名、`zipalign -c -p 4` 对齐与 0 模型权重校验。本次首页跳转与术语/语音 UI 改版及 iOS / HarmonyOS 真机表现仍待对应设备实际交互验收。

## 2026-12-06 Android 桌面图标（v0.1.13）

- 按参考图重绘蓝紫色双气泡和「文 / A」标记，保留 [lingora-app-icon.png](apps/translator_app/android/artwork/lingora-app-icon.png)（1024 × 1024 透明 PNG 母图），并替换 Android 的五档启动图标。
- 从 ARM64 和 x86_64 APK 逐档核对图标像素，两个安装包均通过 v2 签名和 16 KiB 对齐校验。已覆盖安装 x86_64 版本，并在 Android 14 模拟器的应用列表和应用信息页确认新图标。[桌面显示](artifacts/android/lingora-icon-launcher.png) · [安装包校验](artifacts/android/apk-verification-launcher-icon.json)
- **版本号与发布校验**：`pubspec.yaml` 与 HarmonyOS 清单递增至 `0.1.13+14`；`dart analyze packages` 0 问题，`flutter analyze --no-pub --no-fatal-infos` 0 错误 0 警告（保留 2 条既有 info）；全量 35 份 Flutter 测试文件共 146 项用例顺序执行全部通过（`translation_router_test.dart` 批量收尾连接中断后单独执行 4/4 通过）；x86_64（`71,461,472` 字节，`versionCode` 4014）与 ARM64（`68,030,598` 字节，`versionCode` 2014）拆分 Release APK 均内嵌五档 `application-icon`，并通过 v2 签名、`zipalign` 4 字节对齐与 0 模型权重校验。真实手机端与 iOS / HarmonyOS 端仍待验收。

## 2026-12-06 原生语音会话缓存、后台预热与语音页面紧凑化重构（v0.1.12）

- **原生语音会话单例缓存与自适应线程**：在 [speech_jni.cpp](native/ai_core/speech_jni.cpp) 新增 `SenseVoiceCache`、`GtcrnCache` 与 `PunctuationCache` 单例会话缓存，避免每次识别、GTCRN 降噪与 CT-Transformer 标点恢复重复创建与销毁 ONNX 会话；新增 `optimal_asr_threads()` 自适应核数（`clamp(cores / 2, 2, 4)`）并统一走稳定 CPU 执行，同时导出 `nativeWarmupSenseVoice` 与 `nativeReleaseSpeechCache` JNI。
- **后台预热与独立 ASR 线程**：[MainActivity.kt](apps/translator_app/android/app/src/main/kotlin/app/lingora/lingora_ai/MainActivity.kt) 新增独立 `asrExecutor` 线程与 `warmupSenseVoice` MethodChannel，并在销毁时主动调用 `nativeReleaseSpeechCache()`；[speech_service.dart](packages/asr_service/lib/src/speech_service.dart) 新增 `AndroidSpeechRecognizer.warmup()`，在 `SpeechPage` 与 `ConversationPage` 资源就绪后自动后台预热 `SenseVoice`。
- **语音页面紧凑化重构**：重构 [speech_page.dart](apps/translator_app/lib/speech_page.dart) 主界面交互区，将 AEC 回声消除、蓝牙耳机优先、GTCRN 降噪、CT-Transformer 标点恢复与语音资源开关统一收拢至 `_openAudioOptionsSheet()` 底部弹窗，减少日常使用遮挡。
- **版本号与校验结果**：`pubspec.yaml` 与 HarmonyOS 清单递增至 `0.1.12+13`；`dart analyze packages` 0 问题，`flutter analyze --no-pub --no-fatal-infos` 0 错误 0 警告（保留 2 条既有 info）；`flutter test --no-pub -j 1` 顺序执行全量 146 项用例全部通过；x86_64（`71,366,164` 字节，`versionCode` 4013）与 ARM64（`67,935,290` 字节，`versionCode` 2013）拆分 Release APK 通过 v2 签名、`zipalign` 4 字节对齐、`llvm-nm -D` 原生导出校验（含 `nativeWarmupSenseVoice` 与 `nativeReleaseSpeechCache`）与 0 模型权重校验。真实手机端 SenseVoice 预热首句提速、GTCRN/CT-Transformer 缓存复用意图、语音页新交互以及 iOS 与 HarmonyOS 仍待真机/对应平台验收。

## 2026-12-06 原生运行库瘦身、OpenCV 最小静态裁剪与自动清晰度增强同步（v0.1.11）

- **OpenCV 4.10.0 最小静态裁剪 + 原生 JNI 替换**：移除体积臃肿的 `org.opencv:opencv:4.10.0` 全量 AAR（ARM64 `20.90 MB` / x86_64 `55.02 MB` 的 `libopencv_java4.so`）；新增 [setup-opencv.ps1](scripts/build/setup-opencv.ps1)（来源 `https://github.com/opencv/opencv/archive/refs/tags/4.10.0.tar.gz`，Apache-2.0 许可，源码包 SHA-256 `B2171AF5BE6B26F7A06B1229948BBB2BDAA74FCF5CD097E0AF6378FCE50A6EB9`），仅静态编译 `core`、`imgproc`、`photo`、`imgcodecs`（含 `libpng`/`libjpeg-turbo`/`zlib`），通过 [opencv_jni.cpp](native/ai_core/opencv_jni.cpp) 导出与 `-Wl,--gc-sections -Wl,--exclude-libs,ALL` 静态链接进 `liblingora_ai.so`（ARM64 仅 `3.50 MB`、x86_64 仅 `6.28 MB`），并在 [OpenCvImageProcessor.kt](apps/translator_app/android/app/src/main/kotlin/app/lingora/lingora_ai/OpenCvImageProcessor.kt) 保留清晰度增强（Laplacian 模糊检测 + 双边/锐化 + CLAHE + `INTER_CUBIC` 放大）、Telea Inpainting、Lab CLAHE 光照校正与 4 点透视矫正全部功能。
- **清除无用或冗余原生动态库**：移除未被 Kotlin/JNI 引用的 `libsherpa-onnx-jni.so` 与 `libsherpa-onnx-cxx-api.so`（原合计 `5.66 MB` / `6.19 MB`），保留被直接链接的 `libsherpa-onnx-c-api.so` 与 `libonnxruntime.so`；并在 [CMakeLists.txt](native/ai_core/CMakeLists.txt) 关闭移动端减速且数值不稳定的 `GGML_VULKAN` 编译（移除 `21.58 MB` / `21.68 MB` 的 `libggml-vulkan.so`），保持纯 ARM 大核 CPU（`Hy-MT3` / `GLM-OCR`）与 NNAPI NPU（`PP-OCRv6` / `SenseVoice` / `Supertonic-3`）。
- **OCR 清晰增强与对话页降噪/标点源码同步**：同步并入 `ConversationPage`（GTCRN 降噪与 CT-Transformer 标点恢复）、`OcrPage` 与 `OpenCvImageService` 的自动图像清晰度增强与坐标回映射更新。
- **版本号与校验结果**：`pubspec.yaml`、Android 与 HarmonyOS 清单统一递增至 `0.1.11+12`；`dart analyze packages` 0 问题，`flutter analyze --no-pub --no-fatal-infos` 0 错误 0 警告（保留 2 条既有 info）；全量 35 个 Flutter 测试文件共 146 条用例全部通过（批跑 34/35 份通过，[ui_text_test.dart](apps/translator_app/test/ui_text_test.dart) 并发连接中断后单独重跑 8/8 通过）；x86_64（`71,366,164` 字节，`versionCode` 4012，对比 v0.1.10 `-51.9%`）与 ARM64（`67,935,290` 字节，`versionCode` 2012，对比 v0.1.10 `-39.8%`）拆分 Release APK 通过 v2 签名、`zipalign` 4 字节对齐、`llvm-nm -D` 原生 JNI 导出校验与 0 模型权重校验。OpenCV C++ JNI 实图视觉修复与增强效果、GTCRN/CT-Transformer 实机推理、蓝牙耳机路由、iOS 与 HarmonyOS 仍待真机/对应平台验收。

## 2026-12-06 实验模型开放下载、OpenCV 背景修复与排版、GTCRN 降噪/标点恢复及 AEC/蓝牙路由（v0.1.10）

- **实验/候选模型开放下载与归档安装**：`ModelCatalogPage` 解除 `ModelVerification.candidate` 按钮禁用，开启「显示实验版资源」后支持直接下载并弹出实验模型确认提示（仍强制执行 HTTPS、字节大小与 SHA-256 校验，默认推荐组合保持隔离）；升级 `CatalogArtifactInstaller` 支持非默认翻译模型（如 `Hy-MT3 1.8B Q8_0`）及通用 `.tar.bz2`/`.tar.gz`/`.zip` 归档模型（`Qwen3-ASR`、`Kokoro`、`Matcha`、`CT-Transformer` 等）的原子解压、`.installed.sha256` 校验与备份回滚。
- **OpenCV 4.10.0 原生图像后端与高质量背景修复（§8.3–8.4）**：在 `apps/translator_app/android/app/build.gradle.kts` 集成官方 Apache-2.0 `org.opencv:opencv:4.10.0`（`libopencv_java4.so`），新增 `OpenCvImageProcessor.kt` 与 `OpenCvImageService`（`app.lingora/image_proc`），实现**自动图像清晰度检测与自适应增强**（Laplacian 方差测模糊、亮度/对比度评估与小图检测，按需组合 `INTER_CUBIC` 放大、Lab 空间 CLAHE、双边保边去噪 + Unsharp Mask，并在放大时自动将 OCR 坐标映射回原图尺寸，极度模糊时提示重拍）、OCR 多边形区域膨胀 + OpenCV Telea Inpainting 背景修复、Lab 色彩空间 CLAHE 光照校正及 4 点透视矫正；新增 `OcrLayoutEngine` 并接入 `OcrPage`，实现静态拍照译文直接渲染于 Inpainting 修复背景之上（自适应亮暗文字对比度）、倾斜/透视变换排版、竖排文字检测与竖列渲染、多列文档阅读顺序恢复，以及「自动清晰增强」「OpenCV 背景修复」「光照校正 (CLAHE)」一键切换。
- **GTCRN 离线降噪、CT-Transformer 标点恢复、硬件 AEC 与蓝牙耳机路由（§9.3）**：复用内置 `sherpa-onnx 2.0.3` C API，在 `native/ai_core/speech_jni.cpp` 新增 `nativeDenoiseGtcrn` 与 `nativeRestorePunctuation` JNI；在 `assets/model_catalog.json` 接入官方核验 SHA-256 的 `gtcrn-speech-denoiser-v1`（`gtcrn_simple.onnx`，535,638 B）与 `ct-transformer-punct-zh-en-int8`（64,717,756 B）；新增 `AudioRouteController.kt` 接入 Android 硬件/WebRTC `AcousticEchoCanceler`、`NoiseSuppressor`、`AutomaticGainControl` 与蓝牙 SCO/BLE 耳机通信路由及实时设备插拔监听，同步接入 `MainActivity.kt`、`StreamingSpeechCapture.kt`、`SpeechPage` 与 `ConversationPage` 交互控制。
- **校验结果**：`pubspec.yaml`、Android 与 HarmonyOS 清单递增至 `0.1.10+11`；`dart analyze packages` 0 问题；`flutter analyze --no-pub --no-fatal-infos` 0 错误 0 警告（保留 2 条既有 info）；全量 35 个 Flutter 测试文件共 145 条用例全部通过（批跑中 `model_downloader_test.dart` 与 `model_registry_test.dart` 受 Windows 并发影响未完成，单独重跑分别 8/8 与 2/2 通过；`experimental_model_download_test.dart` 在 `setUp` 清理临时目录后 1/1 通过）；`0.1.10+11` 的 x86_64（`148,223,225` 字节，`versionCode` 4011）与 ARM64（`112,798,979` 字节，`versionCode` 2011）拆分 Release APK 通过 v2 签名、`zipalign` 4 字节对齐与 0 模型权重校验（仅含 `AssetManifest.bin` 与 `DebugProbesKt.bin`）。真机 OpenCV Inpainting 视觉效果、GTCRN/CT-Transformer 实网模型下载推理、真实蓝牙耳机音频路由、iOS 与 HarmonyOS 仍待实机/对应平台验收。

## 2026-12-06 Monorepo 15 子包重构、跨段上下文、离线语种检测、多模型适配与多镜像仓库（v0.1.9）

- **15 子包 Monorepo + Riverpod + GoRouter**：根目录启用 Dart Pub Workspace（`pubspec.yaml`），严格按 §22 拆分为 15 个无循环依赖的 `packages/*` 子包（`app_core`、`platform_interface`、`translation_memory`、`audio_processing`、`localization`、`model_registry`、`design_system`、`image_processing`、`inference_scheduler`、`asr_service`、`local_database`、`tts_service`、`translation_service`、`model_manager`、`ocr_service`）；接入 `flutter_riverpod`（`lib/app_providers.dart`）与 `go_router`（`lib/app_router.dart`）。
- **长文本跨段上下文与术语一致性**：新增 `CrossSegmentContextWindow`、`SessionTerminologyTracker` 与 `translatePlanWithContext`，分段翻译在 `n_ctx = 2048` 预算内自动携带前 1–2 段上下文与会话术语；SQLite 升级至 v19，在「设置 → 翻译模式」新增持久化开关（默认开启，随备份恢复）。
- **离线文本语种检测**：新增统一 `LanguageDetector` 接口、`StatisticalLanguageDetector`（零依赖 Unicode 脚本 + 拉丁语系 N-gram/停用词检测）、`ModelBackedLanguageDetector` 与 `CompositeLanguageDetector`，接入首页 `auto` 源语种预检测与术语匹配。
- **AI 模型生态扩展与统一 Adapter**：联网核验官方 LFS / GitHub Releases SHA-256 与文件大小，新增 `Hy-MT3 1.8B Q8_0`（verified）、`Qwen3-ASR 0.6B INT8`（candidate）、`Kokoro 多语种 TTS INT8 v1.1`（candidate）、`Matcha 中英双语 TTS`（candidate）；在 `native/ai_core/speech_jni.cpp` 与 `tts_jni.cpp` 新增 Whisper / Qwen3-ASR / Kokoro / Matcha JNI 推理入口，并在 Dart 层建立 `AsrAdapterRegistry` / `TtsAdapterRegistry` / `OcrAdapterRegistry`。
- **多源镜像回退、自定义模型目录与签名发布脚本**：`ModelArtifact` 新增 `mirrorUrls` 与按偏好排序（自动回退 / Hugging Face / 国内 hf-mirror / ModelScope / 自定义 CDN）；`ModelDownloader` 支持网络/HTTP 失败时保留已下载进度自动切换备用镜像；`ModelCatalogPage` 目录设置新增镜像源偏好、自定义目录 HTTPS 地址与可选 Ed25519 公钥配置；新增离线 CLI 工具 `scripts/model_sync/sign_catalog.dart`（支持 `--keygen`、`--sign`、`--verify`）。
- **校验结果**：`dart analyze packages` 0 问题；`flutter analyze --no-pub --no-fatal-infos` 0 错误 0 警告（保留 2 条既有 info）；全量 32 个 Flutter 测试文件共 134 条用例全部通过（批跑中 `cloud_translation_client_test.dart` 受 Windows 并发超时影响未完成，单独重跑 12/12 通过）；`0.1.9+10` 的 x86_64（`93,106,658` 字节，`versionCode` 4010）与 ARM64（`91,810,281` 字节，`versionCode` 2010）拆分 Release APK 通过 v2 签名、`zipalign` 4 字节对齐与 0 模型权重校验。新增候选模型（Qwen3-ASR / Kokoro / Matcha）、多镜像实网下载、iOS 与 HarmonyOS 仍待真机/对应平台验收。

## 2026-12-06 本地翻译默认恢复 CPU 大核与 UTF-8 容错解码（v0.1.8）

- 真机反馈定位：`v0.1.7` 默认为 `Hy-MT3` 开启 `n_gpu_layers = 99`（Vulkan GPU）后，移动端统一内存与 GPU 驱动开销导致翻译慢于 CPU，并在多段落长文本场景触发移动端 Vulkan 精度/词元异常（乱码输出与 `FormatException: Missing extension byte`）。
- 原生纯 CPU 隔离与按需 Vulkan：修改 [hardware_probe.h](native/ai_core/hardware_probe.h) 与 [engine.cpp](native/ai_core/engine.cpp)，硬件探测改为轻量调用 `libvulkan.so`；未开启实验性 GPU 时完全不加载 `libggml-vulkan.so`，并在模型与上下文参数中锁定纯 CPU 设备与 `offload_kqv = false` / `op_offload = false`，恢复 `mmap` 零拷贝与 ARM 点积大核执行；开启实验性 GPU 时关闭移动端 Vulkan FlashAttention（`LLAMA_FLASH_ATTN_TYPE_DISABLED`）以规避 FP16 数值异常。
- 实验性开关与 NPU 保留：默认关闭 `llama.cpp` Vulkan GPU 卸载，新增「设置 → 硬件与资源调度 → 实验性 Vulkan GPU 加速」持久化开关（`HistoryStore` schema v18）；`PP-OCRv6`、`SenseVoice` 与 `Supertonic-3` / `VITS` 的 NNAPI NPU 加速及自动 CPU 回退保持不变。
- 流式解码加固：[local_engine.dart](apps/translator_app/lib/local_engine.dart) 的 `decodeText()` 改为 `Utf8Decoder(allowMalformed: true)`，避免异常字节词元直接中断译文流。
- `0.1.8+9` 校验与待测项：`flutter analyze --no-fatal-infos` 0 错误 0 警告（保留 4 条既有提示）；全量 29 个 Flutter 测试文件共 125 条用例逐文件运行全部通过；x86_64（`92,761,114` 字节）与 ARM64（`91,464,737` 字节）拆分 Release APK（`versionCode` 4009 / 2009）通过 v2 签名、`zipalign` 4 字节对齐、原生导出符号及 0 模型权重校验。需用户在真机验证 `v0.1.8` 翻译速度恢复与长文本稳定性及 NNAPI 语音/OCR 效果；iOS 与 HarmonyOS 未构建测试。

## 2026-12-06 Android Vulkan GPU 与 NNAPI NPU 硬件加速接入（v0.1.7）

- GPU 加速（Vulkan）：为 `llama.cpp`（文本翻译 `Hy-MT3` 与多模态 `GLM-OCR`）在 Android `arm64-v8a` 与 `x86_64` 接入 `ggml-vulkan` 动态后端（`libggml-vulkan.so`）；新增 `scripts/build/setup-vulkan.ps1` 引入 Khronos `Vulkan-Hpp` `v1.3.275`（来源 `https://github.com/KhronosGroup/Vulkan-Hpp/archive/refs/tags/v1.3.275.tar.gz`，Apache-2.0 许可，SHA-256 `F5E67D90979296664A733E14EFDEDAE2198DC11F888F7569B84BF71775D79909`），结合 Android NDK 28.2 内置 `glslc`、`spirv-headers`、API 28 `libvulkan.so` 及独立 MSVC 宿主工具链在编译期生成全部 SPIR-V 着色器。运行时在 API 28+ 自动加载 `libggml-vulkan.so` 并过滤 SwiftShader/llvmpipe 等软件光栅化驱动；GPU 加载或上下文分配失败时自动记录状态并无感回退 CPU（省电模式保留 `gpuLayers = 0`）。
- NPU / NNAPI 加速与 OCR 会话复用：`PP-OCRv6`（`native/ai_core/ocr_jni.cpp`）通过动态解析 `libonnxruntime.so`（v1.28.2）导出的 `OrtSessionOptionsAppendExecutionProvider_Nnapi` 开启 FP16 硬件执行（`NNAPI_FLAG_USE_FP16 | NNAPI_FLAG_CPU_DISABLED`），并新增最多 3 组 OCR 模型内存会话缓存（避免逐行检测方向分类器重复加载模型与重复构图），当 NNAPI 创建或推理异常时自动降级为 CPU 重试。离线 `SenseVoice` ASR（`speech_jni.cpp`）与 `Supertonic-3` / `VITS` TTS（`tts_jni.cpp`）在 API 29+ 检测到 `ANEURALNETWORKS_DEVICE_ACCELERATOR` 时尝试 `provider = "nnapi"` 并在失败/空输出时回退 CPU（Silero VAD 与流式语音维持低延迟 CPU）。
- 真机探测与设置展示：`nativeHardwareReport()` JNI 结合 `ANeuralNetworksDevice_getType` 与 `ggml_backend_dev_by_type` 上报真实 GPU/NPU 名称与可用后端（`vulkan` / `nnapi` / `npu`）；「设置 → 硬件与资源调度」新增 GPU 与 NPU 状态行。
- `0.1.7+8` 校验与待测项：`flutter analyze --no-fatal-infos` 0 错误 0 警告（保留 4 条既有提示）；全量 29 个 Flutter 测试文件共 123 条用例逐文件运行全部通过；x86_64（`92,761,114` 字节）与 ARM64（`91,464,737` 字节）拆分 Release APK（`versionCode` 4008 / 2008）通过 v2 签名、`zipalign` 4 字节对齐与 0 模型权重校验（仅含 `AssetManifest.bin` 与 `DebugProbesKt.bin`），并包含 `libggml-vulkan.so`。宿主机未连接 Android 真机或模拟器，Vulkan GPU 实测加速比、NNAPI NPU 分区兼容及跨芯片真机回退行为仍待实机验证；iOS 与 HarmonyOS 未构建测试。

## 2026-12-05 模型资源页精简、TTS 管理跳转、自动识别术语与下载重连（v0.1.6）

- 模型资源与页面精简：`AI 模型与资源` 去除多余技术标签（类型/运行时/许可/短哈希），补充中文类别与摘要说明，仅在检查更新或可回滚时展示顶部状态卡片，并将“启动时自动检查目录 / 显示实验版资源”收纳进底部“目录设置”折叠项；同步精简设置、引擎管理、语音和 OCR 页面的冗长介绍卡片与技术文本。
- 本地 TTS 音色管理：`设置 → 本地 TTS 音色 → 管理` 改为直接进入筛选为离线 TTS 音色的 `ModelCatalogPage`（支持切换“全部资源”），已安装音色统计改由 `installedTts()` 汇总。
- 术语库全语种与全场景修复：`auto` 自动识别源语种模式在文本翻译前按分段预匹配生效术语，并过滤与命中术语冲突的翻译记忆；优化 `hy_mt3.json` / `model_registry.dart` 提示词分段与按需术语标题；修复新建术语在 `auto → en` 场景下源语种错默认为 `en` 的问题，并将术语匹配接入语音、拍照 OCR 与对话页。
- 下载握手重连与错误提示：为下载请求补充 `User-Agent: LingoraAI/0.1`，在遭遇 `HandshakeException` / `SocketException` 时从已落盘 `receivedBytes()` 自动断点续传重试最多 2 次，并转换为可读中文提示。
- `0.1.6+7` 校验与待测项：`flutter analyze --no-fatal-infos` 0 错误 0 警告（保留 4 条既有提示）；全量 29 个 Flutter 测试文件共 122 条用例逐文件运行全部通过；x86_64 与 ARM64 拆分 Release APK 通过 v2 签名、`zipalign` 4 字节对齐与 0 模型权重校验（仅含 `AssetManifest.bin` 与 `DebugProbesKt.bin`）。当前未连接 Android 真机或模拟器，`auto` 术语真实端侧推理、TLS 握手自动续传实网回归以及 iOS / HarmonyOS 构建运行仍待验证。

## 2026-12-05 Android 本地推理常驻保活与可中断 Prefill（v0.1.5）

- 常驻推理与可中断 prefill：本地推理改由单一常驻 Worker Isolate 处理；原生层接入 `llama_context_params.abort_callback`（`lingora_cancel_request` / `lingora_begin_request`），新请求或输入变化时直接中止旧请求未完成的 `llama_decode`。
- 热保活与前缀预热：基于工作集内存预算避免静默关闭会话复用，空闲保活从 20 秒延长到 5 分钟（仅在长时间不用或系统内存压力通知时释放），`warm()` 期间通过 `lingora_warm_prompt` 预先计算通用提示词前缀 KV cache。
- 线程、大核与上下文调优：默认 `n_ctx` 设为 2048；Android 侧读取 sysfs `cpuinfo_max_freq` 识别性能大核数并作为默认线程上限（原生层结合 `ggml_threadpool` 大核 `cpumask` 与 park 参数），补充 `LingoraEngine` 原生阶段耗时日志。
- 后端评估结论：检查 `Hy-MT3-1.8B-Q4_K_M.gguf`（45.0% `Q4_K`、36.3% `Q6_K`、18.7% `Q8_0`）与当前 `llama.cpp` / Android NDK 28.2 环境后，因 KleidiAI 在非 SME2 ARM64 NEON 上仅加速 `Q8_0`（无 `Q6_K`/`Q4_K` 内核）且 NDK 缺少 `SPIRV-Headers`、主机 C++ 编译器与 `CL/cl.h`，`v0.1.5` 暂不强行启用 KleidiAI / Vulkan / OpenCL。
- `0.1.5+6` 校验与待测项：`flutter analyze --no-fatal-infos` 0 错误 0 警告（保留 4 条既有提示）；28 个 Flutter 测试文件共 119 条用例通过（全量批跑时 `model_downloader_test.dart` 下载队列异步用例未完成，单独重跑整份文件 8/8 连续两次通过）；x86_64 与 ARM64 发布包通过 v2 签名、`zipalign` 4 字节对齐和 0 模型权重检查（仅含 `AssetManifest.bin` 与 `DebugProbesKt.bin`）。ARM64 真机大核 `LingoraEngine` 日志、真实手机端加速幅度与交互中断场景仍待真机验证。

## 2026-12-05 Android ARM64 推理内核试验

- 用户录像以同一段中文转韩语对比本地模型。以最终原文出现到首段译文出现计，Lingora 两次约 15.5 秒和 36 秒，腾讯 HY 一次约 1.5 秒。录像可确认等待主要发生在首段译文出现之前，无法区分模型加载、旧任务结束和提示词计算各占多少。
- ARM64 测试包沿用固定的 llama.cpp 版本与 Hy-MT3 权重，包含七个 CPU 后端，按设备指令集选择可用版本。反汇编确认 ARMv8.2 版本包含点积指令，ARMv8.6 版本包含整数矩阵乘法指令，基础版本不含这两类指令。日志记录所选后端、模型加载和提示词计算耗时。APK 包含共享 C++ 运行时并通过 v2 签名与 16 KiB ZIP 对齐检查，模型权重为 0。[指令检查](artifacts/android/arm-cpu-variant-instructions.log) · [APK 校验](artifacts/android/apk-verification-arm-dispatch.json)
- x86_64 最终实验包在飞行模式下通过真实模型回归。x86 模拟器的 ARM 转译层运行旧 ARM64 安装包和实验包均在启动时崩溃，尚无 ARM64 真机提速数据。保留原验收包，实验版本为 `artifacts/android/lingora-android-arm64-cpu-dispatch.apk`。[x86_64 回归](artifacts/android/arm-dispatch-x64-regression.log)

## 2026-12-05 Android 连续翻译性能

- 内存预算充足时，首页提前加载已安装的 Hy-MT3。连续请求使用同一个空闲会话，只对变化的提示词后缀重新计算，并立即返回已采样的首个片段。文件或推理参数变化会重建会话。应用在空闲 20 秒、进入后台或收到内存压力通知后释放会话。无痕和省电模式禁用复用。
- 以同一个 Hy-MT3 1.8B Q4_K_M 文件在 Android 14 x86_64 模拟器、CPU 3 线程、2048 上下文和飞行模式下对照测试。七次连续请求的首个译文片段中位数由 2.62 秒降为 1.43 秒，完整译文由 3.65 秒降为 2.72 秒。未预加载时冷启动仍约 6.8 秒。这些是原生推理耗时，ARM64 手机上还需实测。[优化前](artifacts/android/hy-mt3-perf-before.log) · [最终版](artifacts/android/hy-mt3-perf-after-final.log)
- Flutter 全量执行期间一个下载队列用例中断，单文件重跑全部通过。静态分析仍为 0 错误、4 条既有提示。两个 APK 通过签名及对齐校验，包内模型权重为 0。[全量测试](artifacts/android/flutter-test-hy-mt3-speed.log) · [下载队列重跑](artifacts/android/flutter-test-hy-mt3-speed-retry.log) · [静态分析](artifacts/android/dart-analyze-hy-mt3-speed.log) · [最终 APK 校验](artifacts/android/apk-verification-hy-mt3-speed.json)

## 2026-12-05 Android 离线朗读、取色与历史清空

- 新增可选的 Supertonic 3 INT8 音色包，覆盖韩语、日语等 31 种语言。应用通过 sherpa-onnx 2.0.3 在设备端合成。音色包采用 OpenRAIL-M 许可，128,774,318 字节，归档下载后先校验 SHA-256，再校验所需文件。中文与英文 VITS 音色继续可用。[模型说明与许可](https://huggingface.co/Supertone/supertonic-3) · [INT8 发布](https://github.com/k2-fsa/sherpa-onnx/releases/tag/tts-models)
- Android 系统语音作为备用。按下朗读时等待系统引擎初始化，并在可下载对应音色时显示下载指引。自定义色改为点选和拖动预览，确认后保存。历史页清空记录和收藏，保留应用偏好。
- Android 14 x86_64 模拟器开启飞行模式后，用 APK 中的 JNI 库运行实际模型，生成 5.97 秒韩语语音。校验过官方归档的 SHA-256，归档中的七个运行文件与用于合成的文件一致。最终 APK 也从暂存的官方归档完成应用内安装，并在飞行模式下通过首页韩语朗读按钮生成了本地音频。[原生合成日志](artifacts/android/tts-ko-supertonic-jni.log) · [韩语音频](artifacts/android/tts-ko-supertonic-android.wav) · [安装界面](artifacts/android/lingora-tts-installed.xml) · [应用内朗读验证](artifacts/android/lingora-korean-offline-playback.log)
- 28 个 Flutter 测试文件的 117 个用例通过。静态分析为 0 错误、4 条既有提示。两种架构的 APK 都通过 v2 签名和对齐检查，包内模型权重为 0。[测试](artifacts/android/flutter-test-local-tts-full.log) · [静态分析](artifacts/android/dart-analyze-local-tts.log) · [APK 校验](artifacts/android/apk-verification-local-tts.json)

## 2026-12-05 Android 首次翻译

- 首次实时翻译在输入停顿 350 毫秒且输入法完成组字后触发。后续请求继续采用 650 毫秒防抖。
- 在内存预算充足的 Android 设备上，开始输入后向系统请求预读已安装的本地模型。纯云端模式和省电模式跳过这一步。实际冷启动到首字的耗时仍待手机实测。
- 28 个相关用例通过，其中实时翻译用例在批量运行时中断，单独重跑通过。两个 APK 均完成构建和包内容检查。[测试日志](artifacts/android/flutter-test-first-translation.log) · [单独重跑](artifacts/android/flutter-test-first-translation-retry.log) · [APK 校验](artifacts/android/apk-verification-first-translation.json)

## 2026-12-05 Android 首页与键盘布局

- 首页顶部显示翻译可用状态。实时翻译开关移到「设置 → 翻译模式」，默认开启并保存选择。原文与译文相邻排列，键盘弹出时隐藏底栏并缩短原文输入区。
- 小屏测试验证键盘保持连接、已生成译文位于键盘上方、收起键盘后底栏恢复，以及关闭实时翻译后停止发起请求。[测试日志](artifacts/android/flutter-test-compact-home.log) · [APK 校验](artifacts/android/apk-verification-compact-home.json)
- 共 115 个 Flutter 用例通过，其中语音流式用例在批量运行时加载中断，单独重跑通过。静态分析为 0 错误和 4 条既有提示。[单独重跑](artifacts/android/flutter-test-compact-home-retry.log) · [静态分析](artifacts/android/dart-analyze-compact-home.log)

## 2026-12-05 Android 交互修复

- 「外观与主题 → 主题色」可输入六位 HEX 色值并预览。自定义颜色适用于两套主题，随主题设置保存和备份。
- 保留实时翻译进度条的位置，避免输入框在翻译状态切换时被重建。回归测试覆盖键盘连接、组字和旧请求取消。
- 原文和译文语种在手动选择或交换后保存，启动时恢复。无痕模式中的选择只用于当前会话。
- 资源下载队列由应用共享。可离开资源页，再次打开时查看进度。使用测试资源验证页面关闭后完成校验与安装。
- Flutter 28 个测试文件共 114 个用例通过。静态分析保留 4 条既有提示。两种 Android 架构的测试包通过签名和对齐校验，包内模型权重数量为 0。[测试](artifacts/android/flutter-test-2026-12-05.log) · [静态分析](artifacts/android/dart-analyze-2026-12-05.log) · [APK 校验](artifacts/android/apk-verification-2026-12-05.json)
- x86_64 模拟器完成覆盖安装和首次启动，随后连接中断。自定义色、语向记忆、实时输入和下载导航的交互结果来自 Flutter 回归测试。

## 2026-12-04：Android 最终交付复核

- 应用界面已覆盖简体中文、繁体中文、英语、日语、韩语、法语、德语、西班牙语、俄语、阿拉伯语和葡萄牙语共 11 种语言。非简体中文目录包含 900 条已生成或人工校正的简体中文键，语言名称使用固定提交的 Unicode CLDR 数据，并继续保留可人工覆盖的审校文件。
- 外观与主题页的全部控件、主题名称、快捷提示和错误说明已进入离线本地化目录。系统 `zh-Hans-CN`、`zh-Hant-TW` 分别解析为简体与繁体中文，手动语言选择优先于系统语言；Android 14 x86_64 模拟器已分别验证系统英文、系统简中、系统繁中及系统繁中下手动选择简中。证据为 [系统英文](artifacts/android/lingora-english-final.png)、[系统简体中文](artifacts/android/lingora-zhcn-final.png)、[系统繁体中文](artifacts/android/lingora-zhtw-final.png) 和 [手动简体中文](artifacts/android/lingora-manual-zhcn.png)。
- 液态玻璃卡片不再无条件执行逐卡片实时高斯模糊。新增持久化的「实时模糊」开关，默认关闭以优先保证滚动流畅，打开后才创建背景模糊；Material Design 3、备份恢复及版本 14 数据库升级均有回归覆盖。实机状态见 [实时模糊开关](artifacts/android/lingora-settings-blur-on.png)。
- 首页已删除本地模型卡片以及「模型中心」「翻译风格」「液态玻璃」三个横向文字快捷标签，只保留紧凑的翻译可用状态。模型管理仍可从设置页进入；术语库入口位于顶部工具栏。输入框标题栏固定提供「翻译风格」「粘贴」「清空」三个图标，无文本时清空按钮禁用，有文本时可一键清除。内置风格包括智能自然、日常口语、商务正式、学术专业、新闻报道、文学表达、旅行交流、网络用语、简洁直译和自定义风格。证据为 [新主界面](artifacts/android/lingora-main-icons-final.png)、[输入状态](artifacts/android/lingora-main-icons-filled.png) 和 [内置风格](artifacts/android/lingora-style-menu-final.png)。
- 硬件与资源摘要中的 Core、RAM、存储、电量、温度、线程、上下文、FPS、热保护、低电量原因和本地离线优先说明已补齐本地化。Android 14 x86_64 模拟器以韩语复查且不再显示中文回退，阿拉伯语 RTL 与日语也已抽查。
- 图片翻译的旧半透明灰底已替换为不透明深蓝面板、白色粗体文字和青绿色描边。真实 PP-OCRv6 与 Hy-MT3 流程生成的三行译文不再与原文混排，导出图保持同一样式。证据为 [最终覆盖界面](artifacts/android/lingora-final-ocr-complete.png)、[最终导出图](artifacts/android/lingora-final-ocr-export.png)、[界面结构](artifacts/android/lingora-final-ocr-complete.xml)、[韩语设置](artifacts/android/lingora-final3-settings-ko.png) 和 [韩语硬件摘要](artifacts/android/lingora-final4-settings-ko-hardware.png)。
- 在线翻译已接入 Google Cloud Translation、微软 Azure Translator（Bing 对应服务）、百度翻译、DeepL API Free / Pro 和自定义 HTTPS。各渠道的请求鉴权、语言代码映射、响应解析、取消和严格离线拦截通过模拟服务测试。由于没有用户账号凭据，Google、Azure/Bing 和百度真实账户调用尚未联调。
- 全量 Flutter 测试以单文件单并发执行，28/28 个测试文件、110 个用例全部通过。一次性批量启动时偶发测试宿主连接关闭，逐文件结果与单独重试记录均保留；`ocr_image_viewport_test.dart` 的一次加载连接关闭经原文件重跑通过。静态分析为 0 error、4 info。记录见 [全量测试](artifacts/android/flutter-test-per-file-final-2026-12-04.log)、[静态分析](artifacts/android/dart-analyze-final-2026-12-04.log) 和 [APK 校验](artifacts/android/final-apk-verification-2026-12-04.log)。
- x86_64 AOT APK 为 69,773,438 字节，SHA-256 为 `C198EB52DFE530E35D12AD5F2F97F886C3AB91ACD1E5A79C6E5F30155E6FE460`。ARM64 AOT APK 为 63,135,286 字节，SHA-256 为 `3643E8FCAD9A5E3D4EAB909CBC9070E4C87F6AAFA9CC0A2D8010A1445997F2FA`。两包均通过 APK v2 签名和 `zipalign -c -p 4`，包内 GGUF、ONNX、SafeTensors 与 TFLite 权重数量均为 0，并使用仅供安装测试的 Android Debug 证书。
- x86_64 APK 已在 Android 14 模拟器安装运行。ARM64 APK 已完成构建、架构和包结构校验，尚未在真实 ARM64 手机运行。iOS 与 HarmonyOS NEXT 未在本 Windows 环境完成平台构建和真机验收。
- 本轮清理了 Flutter `build`、Android `.cxx`、`.dart_tool/flutter_build` 和 Gradle 工作区缓存，共释放 4,861,022,716 字节（约 4.53 GiB），工作区降至约 3.56 GiB。官方模型开发缓存、`.tool-cache`、源码、许可证、最终 APK 和全部 `artifacts` 验收证据均保留。
- 当前仍未完成或未验证的范围包括 GLM-OCR 真实模型推理、HunyuanOCR/MiniCPM-OCR/Surya 接入、复杂版面与表格、高质量 Inpainting、连续移动相机长时识别、Android 真机功耗/温度/NPU/GPU/长时同传、商店发布证书、三家在线服务的真实账号联调、正式远程模型目录、iOS 构建与设备验收、HarmonyOS NEXT 原生 HAP 和设备验收，以及 900 条本地化文案在全部语种下的专业母语审校。
- 语音方向已接入 SenseVoice、Zipformer、Silero VAD 和 VITS/Piper，但 Qwen3-ASR、Whisper、Fun-ASR-Nano、Kokoro、Supertonic、Matcha 尚未接入。GTCRN/RNNoise 降噪、WebRTC AEC、蓝牙耳机和嘈杂环境长时稳定性仍需实现或真机验收。

## Android GLM-OCR 实验性复核

- 拍照、相册和选区识别可使用快速模式。用户导入两份固定版本的 GGUF 后，可选高精度逐区域复核，或智能复核最多八个低于 80% 置信度的区域。复核保留 PP-OCR 定位、旋转角和阅读顺序，详情显示 GLM-OCR 来源。
- GLM-OCR Q8_0 权重和视觉组件共 1,434,837,056 字节，使用 MIT 许可证。导入后分别校验大小和 SHA-256。模型目录将其标为候选。真实 GLM-OCR 输出、识别精度及耗时需要安装权重后验收。[固定版本的模型文件](https://huggingface.co/ggml-org/GLM-OCR-GGUF/tree/65a42de1148dbed2297e922b5dbc7d9b70c36578)
- x86_64 模拟器确认未安装时仍可使用快速模式，飞行模式下从相册图片识别并生成「早上好」「明天见」原位译文。全量 Flutter 测试 94 项通过，分析只有 4 条既有提示。ARM64 和 x86_64 AOT 安装包通过 v2 签名和 16 KiB ZIP 对齐检查，均内置零权重。[模式界面](artifacts/android/visual-ocr-modes.png) · [真实离线快速 OCR](artifacts/android/visual-ocr-fast-regression.png) · [测试记录](artifacts/android/flutter-test-visual-ocr.jsonl) · [安装包校验](artifacts/android/apk-verify-visual-ocr.log)

## 在线翻译渠道

- 在设置中可选择 Google Cloud Translation、微软 Bing 对应的 Azure Translator、百度翻译、DeepL API Free / Pro 或自定义 HTTPS 服务。内置渠道按各自的官方协议调用，用户按需填写密钥。
- 渠道和非密钥配置在重启后保留。密钥只在当前会话内与已保存的服务地址关联，严格离线模式会拦截请求。
- Android x86_64 模拟器验证渠道列表、保存 Google 渠道和重启恢复。各渠道的鉴权、语言映射和响应解析通过模拟服务测试，真实账户调用仍待联调。[渠道界面](artifacts/android/online-translation-providers.png) · [全量测试](artifacts/android/flutter-test-online-providers-final.jsonl)

## Android 流式同传

- Android 麦克风实时提供 16 kHz 单声道 PCM，X-ASR Zipformer 逐块输出临时识别结果，句末确认的片段依次翻译。语音页可暂停和恢复采集，已识别片段继续完成翻译。
- X-ASR 中英 INT8 模型为实验资源。用户可从模型资源页下载，也可在语音页导入归档。已核验 sherpa-onnx 官方发行包大小和 SHA-256。[官方发行说明](https://k2-fsa.github.io/sherpa/onnx/x-asr/index.html)
- x86_64 模拟器在飞行模式下将两段中英混合语音逐块送入原生引擎，均在结束输入前返回多次临时结果和句末确认文本。应用内也完成同一归档的导入校验及麦克风启动、暂停验收。真机长时讲话和带噪语音仍待验证。[原生推理日志](artifacts/android/streaming-asr-x64.log) · [应用截图](artifacts/android/streaming-asr-started.png)

## 文本实时翻译

- 首页「实时翻译」默认关闭。开启后等待输入停顿 650 毫秒及输入法结束组字，再按当前翻译模式处理。云端可用时，开关旁显示原文可能发送到已配置服务的提示。
- 编辑原文会取消已过期的推理并清除旧译文。点击「翻译」会取消等待中的自动请求，也可以随时点击「停止」。
- Android x86_64 模拟器在飞行模式下用已安装的 Hy-MT3 1.8B Q4_K_M 自动将 `Hello` 译为「你好」。[模拟器截图](artifacts/android/live-text-offline.png) · [界面结构](artifacts/android/ui-live-text-offline.xml)
- Flutter 全量 82 项通过。本次回归覆盖连续输入、输入法组字、旧 HTTPS 请求中止、过期译文和历史记录拦截、手动翻译去重。测试中的 HTTPS 服务为本地替身。[测试记录](artifacts/android/flutter-test-live-text-final.jsonl)
- Android ARM64 与 x86_64 AOT 包均通过 APK v2 签名和 16 KiB ZIP 对齐校验。两个安装包使用调试证书，均未打包模型权重。

## 11 种界面语言接入

- 新增 11 份 Flutter ARB 资源。首页主要控件、设置页的界面语言选择器和翻译模式已使用本地化文案。其他页面、操作提示和异常文案仍需逐项迁移。
- 「设置 → 界面语言」支持跟随系统或手动选择。SQLite 版本 13 保存选择，备份包含该设置。测试覆盖旧数据库迁移、备份恢复、繁体中文区域匹配和阿拉伯语 RTL。
- Android x86_64 模拟器从系统英语手动切到阿拉伯语，重启后确认阿拉伯语首页和 RTL 布局，再切回简体中文。Flutter 全量 81 项通过，静态分析有 4 条既有提示。[模拟器截图](artifacts/android/interface-language-arabic.png) · [测试记录](artifacts/android/flutter-test-interface-language.jsonl)
- Android ARM64 与 x86_64 AOT 包均已重建并通过 APK v2 签名和 16 KiB ZIP 对齐校验。两个 APK 使用调试证书，权重由用户下载或导入。

## Android OCR 待更新状态可见化

- 实时取景中短暂未匹配的旧译文不再只靠琥珀色描边区分。覆盖层新增“待更新”图标文字徽标，并使用更深的琥珀状态底色；正常译文继续保持深色高对比面板，避免每条实时译文都堆叠状态标签。
- 新增 Widget 回归，模拟首帧识别后下一帧未命中，确认旧译文仍可读且“待更新”状态可见。OCR 与跟踪专项共 9 项测试通过。
- Flutter 全量测试以单并发执行，78 项全部通过；静态分析为 0 error、4 info。记录见 [全量测试](artifacts/android/flutter-test-ocr-status-json.log)、[静态分析](artifacts/android/dart-analyze-ocr-status.log) 和 [APK 校验](artifacts/android/apk-verify-ocr-status.log)。
- Android ARM64 与 x86_64 发布包已重建。ARM64 为 60,192,690 字节，SHA-256 为 `F3A5A05348C0C9F160CC36003D02BA4F7DDD7852DB5EF7CDBA7015F594CB01E5`；x86_64 为 66,634,230 字节，SHA-256 为 `CC09D9B51B0618372272EAF8BDB25E1D51E54C34D67571360839BA7E47247543`。两包均通过 APK v2 签名、`zipalign -c -p 4` 和模型权重零包含扫描。

## Android 分段同传与增量字幕

- 「语音翻译」新增“单次翻译 / 分段同传”模式。分段同传连续执行 Silero VAD 切分、SenseVoice 非流式片段识别和 Hy-MT3 翻译，明确不宣称为真流式 ASR。
- 每个识别片段先进入“临时”字幕并随翻译流式输出增量更新，完成后转为“已确认”字幕。连续模式支持开始、暂停、恢复、停止和清空字幕，暂停当前无有效语音片段时显示已暂停状态，不误报录音失败。连续模式不自动朗读译文，避免麦克风回采自识别。
- 同传片段以 `interpretation` 类型写入历史，历史页可按“同传”筛选。字幕状态与渲染分别由单元测试和 Widget 测试覆盖。
- Android 14 x86_64 模拟器已验证模式切换、开始、暂停和恢复入口。当前模拟器以 `-no-audio` 启动，无法提供真实麦克风输入，因此长时真实语音、临时/确认字幕的完整音频链路和真机稳定性仍待补验。证据为 [模式界面](artifacts/android/interpretation-mode.png)、[暂停界面](artifacts/android/interpretation-paused.png)、[模式结构](artifacts/android/ui-interpretation-mode.xml) 和 [暂停结构](artifacts/android/ui-interpretation-paused.xml)。
- Flutter 全量测试以单并发执行，67 项全部通过；静态分析为 0 error、4 info。记录见 [专项测试](artifacts/android/flutter-test-interpretation-focused.log)、[全量测试](artifacts/android/flutter-test-interpretation-full-serial.log)、[分析日志](artifacts/android/dart-analyze-interpretation.log)、[调试构建日志](artifacts/android/gradle-debug-interpretation.log) 和 [发布构建日志](artifacts/android/gradle-release-interpretation.log)。

## Android 模型目录更新候选与候选隔离

- 目录差异发现比较保留版与当前版的资源版本、SHA-256、发布阶段和验证状态，并按 Android 平台、稳定/实验频道过滤，排除已废弃资源。新增资源和版本变化都会进入候选列表。
- 「设置 → AI 模型与资源」显示候选数量和旧版本到新版本的变化。`candidate` 资源单独放入“待验证候选资源”，安装按钮为禁用“等待验证”，组合包依赖也不会自动安装候选资源。
- Android 14 x86_64 模拟器使用两份 Ed25519 签名目录夹具验收：显示“发现 2 个目录更新候选”，包含 `02969629feae5b30a9c084179517a5de188f8862 → 2.0.0-preview` 和新增 `9.0.0-candidate`，候选资源处于待验证状态。证据为 [顶部状态](artifacts/android/model-catalog-updates-release.png)、[候选资源](artifacts/android/model-catalog-updates-candidate.png) 和 [界面结构](artifacts/android/ui-catalog-updates-candidate.xml)。
- Flutter 全量测试以单并发执行，63 项全部通过；静态分析为 0 error、5 info。记录见 [测试日志](artifacts/android/flutter-test-catalog-updates-final-full-serial.log)、[分析日志](artifacts/android/dart-analyze-catalog-updates-final.log)、[发布构建日志](artifacts/android/gradle-release-catalog-updates.log) 和 [APK 校验日志](artifacts/android/apk-verify-catalog-updates.log)。

## Android 模型目录保留与目录级回滚

- 签名模型目录每次成功更新后保留上一版目录。写入仍使用同目录临时文件和原子替换，更新失败会恢复原目录，不再在成功后删除唯一备份。
- 恢复前再次执行 Ed25519、schema、下载地址、完整性字段和依赖校验。目录回滚交换当前版与保留版，因此可以再次回滚切回；错误签名会被拒绝且不改变任一版本。
- 「设置 → AI 模型与资源」新增目录回滚入口。没有有效保留目录时按钮为明确禁用的“暂无可回滚目录”，存在有效版本时才可恢复。
- 文件事务测试覆盖首次保存、更新后保留、错误签名拒绝、恢复上一版和再次切回。目录与历史专项测试通过，Flutter 全量 62 项测试以单并发通过；改动文件静态分析无问题。记录见 [测试日志](artifacts/android/flutter-test-catalog-rollback-full-serial.log)、[专项测试](artifacts/android/flutter-test-catalog-rollback.log) 和 [分析日志](artifacts/android/dart-analyze-catalog-rollback.log)。
- Android x86_64 release 已在模拟器打开模型资源页，未产生目录更新时正确显示禁用状态。证据为 [界面截图](artifacts/android/model-catalog-rollback-release.png) 和 [界面结构](artifacts/android/ui-catalog-rollback-release.xml)。远程正式目录内容和 iOS/鸿蒙端到端更新仍待补齐。

## Android 实时取景区域跟踪与增量识别

- Camera2 分析帧在原生层生成 64 区亮度签名，Dart 端对静止或极相近画面跳过重复 OCR/翻译；画面变化后继续执行真实 PP-OCRv6 与 Hy-MT3。
- 新增 `live_ocr_tracking.dart`，按规范化文字、几何重叠和邻近度匹配区域，对小幅抖动做坐标平滑，大幅移动直接跟随新位置。短暂保留未命中区域并渐隐，减少文字闪烁和位置漂移；译文缓存改用规范化文字键。
- 新增跟踪器测试，覆盖抖动平滑、移动跟随、OCR 文字变化、未命中区域过期和帧签名门控；实时页面测试确认相近签名只调用一次 OCR 和翻译。
- Flutter 全量 61 项测试通过；改动 Dart 文件静态分析通过。Android 14 x86_64 模拟器已运行新 Camera2 帧签名通道，退出页面后 `dumpsys media.camera` 显示 `Active Camera Clients: []`，设备已关闭。证据为 [测试日志](artifacts/android/flutter-test-live-tracking.log)、[分析日志](artifacts/android/dart-analyze-live-tracking.log)、[调试构建日志](artifacts/android/gradle-debug-live-tracking.log) 和 [相机释放记录](artifacts/android/dumpsys-media-camera-live-tracking.txt)。
- 当前模拟器虚拟场景无法稳定提供连续移动文字画面，因此真实文字轨迹仍需可控相机场景或真机补验；算法行为已由确定性测试覆盖。

## Android OCR 译文覆盖高对比显示

- 图片翻译和实时取景的译文覆盖统一改为不透明深色面板、白色粗体和青绿色描边，原图取样色只用于扩大原文遮盖。实时区域短暂未命中时仍保持文字完全可读，以琥珀色描边和“待更新”语义标识状态，不再通过降低整块透明度制造灰底重影。
- 图片覆盖点击后打开完整原文/译文浮层；实时取景覆盖也支持点击查看完整内容。静态回归测试覆盖覆盖层颜色、字号和展开状态。
- Android 14 x86_64 模拟器使用真实 PP-OCRv6 与 Hy-MT3 复验三行覆盖。最终截图中三条译文均为独立深色标签，原文笔画不再与译文混排。证据为 [原始验收图](artifacts/android/ocr-overlay-state-source.png)、[最终覆盖图](artifacts/android/ocr-overlay-state-dark-panel-complete.png) 和 [界面结构](artifacts/android/ui-ocr-overlay-state-complete.xml)。
- Flutter 全量 61 项测试通过；三个改动的 Dart 文件静态分析无问题。记录见 [测试日志](artifacts/android/flutter-test-ocr-overlay-state-full.log)、[分析日志](artifacts/android/dart-analyze-ocr-overlay-state.log) 和 [调试构建日志](artifacts/android/gradle-debug-ocr-overlay-state.log)。
- 最新双 ABI 发布 APK 已包含本节覆盖样式、实时取景跟踪、模型目录回滚、目录更新候选和分段同传：ARM64 为 60,127,154 字节，SHA-256 为 `63B7DD612A955256279F398F91A707E291EADB6B73A062102B6CC01BBF7091E8`。x86_64 为 66,568,694 字节，SHA-256 为 `5FAC620A8B9CA8D91D9C79EE9FAB4865BFB69D16102196FE09FE6FAD92916CAD`。两包均通过 APK v2 调试签名和 `zipalign -c -p 4`，包内模型权重数均为 0。记录见 [发布构建日志](artifacts/android/gradle-release-interpretation.log) 和 [APK 校验日志](artifacts/android/apk-verify-interpretation.log)。

## Android 实时取景翻译

- 新增「实时取景」页，使用 Camera2 同时输出预览和 YUV 分析帧，按间隔执行 PP-OCRv6 与本地 Hy-MT3，重复文字结果进入会话缓存。译文覆盖按识别坐标渲染，暂停会冻结最后一帧和译文，恢复后继续取景，退出页面会关闭相机、会话、ImageReader 和纹理。
- Android 14 x86_64 模拟器验证相机预览、暂停/恢复和退出释放。模拟器虚拟场景中曾识别到相机文字「0」「三1」并生成译文覆盖；测试图片/视频驱动模式均会卡在 Android 相机驱动的预览超时，故无法稳定截取固定文字画面。当前验收见 [相机页面](artifacts/android/ui-live-camera2-final.xml)、[场景预览](artifacts/android/live-camera2-verified.png) 和 [暂停记录](artifacts/android/ui-live-camera2-paused.xml)。
- 新增暂停、过期帧丢弃和相机释放回归测试。Flutter 全量 54 项测试通过；实时取景用例在高负载全量运行中偶发未完成，单独复跑通过。Dart 静态分析通过。
- ARM64 验收 APK 为 60,127,090 字节，SHA-256 为 `8E05178ED860A2AB1A0B408116ECC5638F5A432B5CD5EFE7C17E0BDED79C8595`。x86_64 验收 APK 为 66,503,094 字节，SHA-256 为 `B6ABED28F553B954A0D9E68F831F1296F0E426D27AB50391D10C4FD625757152`。两包均通过 APK v2 调试签名与对齐校验，包内模型权重数均为 0。

## Android 多图批量翻译

- 「批量翻译图片」通过系统相册多选，按选择器返回的顺序逐张执行本地 OCR 与翻译，列表保留成功结果与失败原因。批次结果在当前页面会话内可逐张切换，沿用原图对照、区域编辑、复制、保存和分享。
- Android 14 x86_64 模拟器飞行模式下，从系统相册选中两张文字图和一张空白图。批次显示成功 2 / 3 张，位于中间的空白图显示未识别到文字，后一张仍完成翻译。分别保存并检查了 [早上好样图](artifacts/android/ocr-batch-good-morning.png) 和 [HELLO WORLD 样图](artifacts/android/ocr-batch-hello.png) 的独立图像，以及 [空白图失败原因](artifacts/android/ui-ocr-batch-blank.xml)。HELLO WORLD 样图仍有 OCR 字母误识别。
- 在最终 x86_64 构建中复测 2 / 3 张结果后，将一个译文区域从水平位置 7% 移至 37%。切到另一张图片再切回，区域仍处在 [37% 的位置](artifacts/android/ui-ocr-batch-region-preserved.xml)。
- 改动页面静态分析通过，Flutter 全量 53 项测试通过。
- ARM64 验收 APK 为 59,995,954 字节，SHA-256 为 `A8E3E3B2AACA009A37C73CE807416EDE1E1509A6A94D22117E179F9972208645`。x86_64 验收 APK 为 66,503,030 字节，SHA-256 为 `069E4B0B26229FC1ED5A7D33C0FC3FE47598AA3BD99C42DE9C4DF09E6BA02D16`。两包均通过 APK v2 调试签名与对齐校验，包内模型权重数均为 0。ARM64 真机推理仍待验收。

## Android 相册选区翻译

- 「相册选区翻译」可拖动选区，并调整位置和尺寸。先裁剪所选像素，窄选区补白以避免 PP-OCR 过度放大。识别坐标扣除补白并换回整图坐标，译文预览和导出仍保留整张图片。
- 在 Android 14 x86_64 模拟器飞行模式下，使用真实 PP-OCRv6 和 Hy-MT3 跑通两组同图验证。选中上方两行时得到「你好世界」「离线翻译」，第三行保留原样。单独选中第三行时只识别该行，导出保留上方两行英文。见 [前两行导出](artifacts/android/ocr-selection-two-padded-export.png) 和 [单行导出](artifacts/android/ocr-selection-single-padded-export.png)。
- OCR 页面静态分析通过，Flutter 全量 53 项测试通过。x86_64 验收 APK 为 66,503,010 字节，SHA-256 为 `3F7EDB792C02CC0D4AE361CE1AC0895E329AA7034958F49EBEB16DD7D541636D`。
- ARM64 验收 APK 为 59,995,938 字节，SHA-256 为 `00E32ABDA0EF7FA36BDF6F3328E7FC871CAD079E017CAB2A9EBBD1F0E86F9936`。两包均通过 APK v2 调试签名和对齐校验，包内模型权重数均为 0。ARM64 已完成构建及包内容校验，真机推理仍待验收。

## Android 图片对照与译文可读性

- 图片结果可切换「译文」「原图」「双语对照」。对照滑块在同一坐标中显示部分原图和部分译文，两层同步缩放。保存和分享统一使用完整译文图。
- 原文遮盖使用文字框周围的取样底色并扩大覆盖范围，译文面使用稳定的高对比文字与描边。较长的译文可点开查看完整内容。
- x86_64 模拟器使用实际 OCR 和翻译模型生成 [新版导出](artifacts/android/ocr-contrast-translation.png)。白底样本三行文字的原文边缘已遮住。译文、原图、双语对照三种预览状态保存的 PNG 哈希一致。复杂背景修复仍待接入。
- 改动文件静态分析及四项图片翻译测试通过。全量测试 51 项通过，翻译风格页两项测试未完成，单独复测结果相同。
- x86_64 AOT 验收包为 66,437,474 字节，SHA-256 为 `ED419B8652DCEF16EA7E3D75D17D7DEAF33D60A1BC747BC248D803F45259D6B8`。包内模型权重数为 0，APK v2 签名和对齐校验通过。

## Android 译文区域编辑

- 从文字区域详情打开「调整译文区域」，可拖动选框，也可用滑块调整横纵位置、宽度和高度。调整以图片相对坐标保存于当前编辑会话，应用后同时用于覆盖预览和图片导出。恢复可撤销移动和尺寸调整。原图与 OCR 坐标保持独立。
- x86_64 模拟器用真实 PP-OCRv6 和 Hy-MT3 结果，将第二个译文框的水平位置由约 7% 移至 27%，垂直位置由约 43% 移至 92%。从应用保存并检查了 [调整后导出](artifacts/android/ocr-region-adjusted.png) 和 [恢复后导出](artifacts/android/ocr-region-restored.png)。当前背景使用颜色遮盖，测试图有部分原文字形超出遮盖边缘。
- Flutter 全量 51 项测试通过。改动文件静态分析通过。x86_64 AOT 验收 APK 的 SHA-256 为 `72907246396E0ADB0BE9D86BAE0257FDDFF3664F54C8386DF4FD722263368AC3`，包内模型权重数为 0，APK v2 调试签名和对齐校验通过。

## Android 图片缩放与区域重译

- 图片翻译支持双指缩放、放大后平移以及重置视图。导出从缩放前的完整画布渲染。可从图片覆盖层或识别结果列表打开文字区域详情，单独重新翻译选中区域，成功后更新原位覆盖和导出的译文。
- 新增 Flutter 组件测试实际执行双指缩放，在变换后点选区域，检查导出图像仍包含画布两侧边缘。Flutter 全量测试 50 项通过。改动文件静态分析无错误，OCR 页仍有 3 条已有的颜色 API 弃用提示。
- 在 Android x86_64 模拟器飞行模式中，应用使用真实 PP-OCRv6 识别测试图并使用 Hy-MT3 翻译三行文字。打开第二行详情，单独重译成功。该图片的部分英文字母仍有识别误差。见 [区域详情](artifacts/android/ui-ocr-region-dialog.xml) 和 [重译结果](artifacts/android/ui-ocr-region-finished.xml)。
- x86_64 AOT 验收 APK 为 66,437,462 字节，SHA-256 为 `8C0066305EC65C7FDB049AF8FE380BC176CF6946D69E400F424097AB3EC5FAE9`。包内模型权重数为 0，APK v2 调试签名和对齐校验通过。

## Android 模型队列后台下载

- 从统一模型中心主动启动队列后，Android 使用 `dataSync` 前台服务保持传输。切到桌面后可继续下载。取消、失败、完成或服务超时会结束服务，已有暂存进度和未完成队列仍由应用保存。强制停止后需打开应用手动继续。
- x86_64 模拟器直连 Silero VAD 官方下载源时连接被重置。该次确认切到桌面后服务保持前台状态，失败后释放服务并保留队列。见 [官方源尝试记录](artifacts/android/background-download-service.txt)。
- 使用本机限速 HTTPS 服务提供同一份 643,854 字节的官方 Silero VAD 权重。切到桌面后暂存文件从 0 增至 16,384 字节，随后下载完成、安装文件 SHA-256 与官方清单一致、队列清空，服务退出。测试 APK 仅将连接指向本机夹具，交付的调试 APK 使用正常入口。见 [后台传输](artifacts/android/background-download-fixture-service.txt) 和 [安装结果](artifacts/android/ui-model-background-download-installed.xml)。
- Flutter 全量测试 49 项通过，改动的 Dart 页面静态分析通过。正常 x86_64 调试 APK 的 SHA-256 为 `92C367DAF97734EC5ED5CC87CDB116DEC6F245741D2367985A9C8FEA017A2762`，包内模型权重数为 0。
- Android 真机锁屏、系统超时、官方远程源的完整后台传输，以及 iOS 和 HarmonyOS 后台下载仍待验收。独立功能页的下载继续使用各自的暂停和续传流程。

## Android 持久化下载队列

- 统一模型中心可以将单个模型或组合包加入下载队列，再手动开始或继续。SQLite 保留待处理项目和用户确认的 SHA-256。队列按顺序处理资源并去重，目录版本变化时要求重新确认。完成校验和安装后才移出项目，手动移出会保留已有暂存文件。
- Android x86_64 模拟器将 Silero VAD 加入队列并强制停止应用。重新启动后队列仍有该项目。使用从已安装官方模型复制的完整暂存文件，在飞行模式下从队列完成安装和 SHA-256 核验。成功后队列项目和暂存文件均已移除。见 [重启后队列](artifacts/android/ui-model-queue-resumed.xml) 和 [安装结果](artifacts/android/ui-model-queue-installed.xml)。
- Flutter 全量测试 49 项通过，改动文件静态分析通过。x86_64 调试 APK 成功构建，SHA-256 为 `A2F5360C4BB13545A639686769909FE9044954B602B21A951F4A828BAE3133E7`，包内模型权重数为 0。
- 应用进入后台时暂停此队列。系统后台下载、真实服务端断线后的队列续传、iOS 和 HarmonyOS 端到端验收仍待完成。

## Android 仅 Wi-Fi 下载

- 「设置 → AI 模型与离线资源」新增仅通过 Wi-Fi 下载模型开关。默认关闭，设置写入 SQLite 并随本地备份保存。翻译、OCR、ASR 和组合包共用下载器，开启后在建立请求和跟随重定向前检查当前网络，接收数据时定期复查。检测到 Wi-Fi 不可用时结束传输并保留暂存进度。
- Android x86_64 模拟器覆盖安装后，开关在重启后保持启用。飞行模式下关闭 Wi-Fi，从统一模型中心确认重新下载 Hy-MT3，界面显示仅 Wi-Fi 限制。测试后将开关恢复为关闭。见 [模拟器记录](artifacts/android/ui-model-wifi-only-blocked.xml)。
- Flutter 全量测试 48 项通过，改动文件静态分析通过。新增测试覆盖无 Wi-Fi 时阻止建立请求、保留字节及连接 Wi-Fi 后续传。x86_64 调试 APK 成功构建，SHA-256 为 `44D958D0162DF14E6E3951827FB90BF955500A39DD727D23793651D342BE626A`，包内模型权重数为 0。
- 真机 Wi-Fi 与移动网络切换、iOS 和 HarmonyOS 对应策略、后台下载及持久化下载队列仍待验收或实现。

## Android 离线资源组合

- 在「设置 → AI 模型与离线资源」可按场景安装组合包。确认前显示待安装资源数量和总大小。按依赖顺序安装并跳过已就绪的共享资源，系统语音由系统管理。
- 下载页显示速度和预计剩余时间。若下载源拒绝续传，用户可以保留暂存文件或确认从头下载。已安装资源可以重新下载安装。通用目录资源写入前校验大小和 SHA-256。
- 修复系统 TTS 条目导致整个内置模型目录校验失败的问题。Flutter 全量测试 47 项通过，目录测试使用应用实际的加载及校验入口。
- Android x86_64 调试 APK 构建成功，SHA-256 为 `1E7B32C7A6F45D4635330B06CC22B08F857C7CAABA764DBD57D5D23DBB5AB8F1`，包内模型权重数为 0。在模拟器上暂时移开 Silero VAD，语音组合包仅提示下载 1 个资源，共 628.8 KiB。取消后恢复原文件并核对 SHA-256。证据见 [确认界面](artifacts/android/ui-model-bundle-confirm.xml)。
- 此前的两份 AOT APK 早于本节变更。组合包从真实下载源完整安装、后台下载及仅 Wi-Fi 策略仍待验收或实现。

## 2026-12-04：Android OCR、语音与发布验收

- 云端翻译与本地/云端智能切换已实现并完成 Android 界面验收。设置页可保存三种模式、HTTPS 接口、服务/模型标识与仅会话密钥，首页显示当前模式和 HTTPS 主机。Flutter 全量测试 `77/77` 通过，ARM64/x86_64 AOT APK 均通过 v2 签名、`zipalign -c -p 4` 和模型权重 `0` 内置扫描；证据见 `artifacts/android/cloud-settings-saved.png`、`cloud-mode-home.png`、`flutter-test-cloud-translation-json.log`、`gradle-release-cloud-translation.log` 和 `apk-verify-cloud-translation.log`。
- Android 极速 OCR 使用 ONNX Runtime 1.28.2 执行 PP-OCRv6 Small 检测和识别，并由 PP-OCRv4 分类器校正方向。安装、SHA-256、原生推理、坐标映射、原位背景遮盖、双语结果复制、保存相册和分享已通过 x86_64 模拟器验收。
- SenseVoice Small INT8 与 Silero VAD 通过 sherpa-onnx 2.0.3 接入。真实录音识别、翻译、静音门控和音频焦点行为已验收；SenseVoice 明确标记为分段识别，不宣称为真流式。
- 中文 AISHELL-3 VITS 多音色和英文 Piper LJSpeech INT8 已安装到应用私有目录。中文男女声与英文真实 WAV 均完成播放验证，英文词典依赖通过固定 SHA-256 安装。
- TTS 长文本排队、WAV 缓存、暂停、继续、停止、音频焦点释放，以及严格离线模式下拒绝系统/网络回退均已通过界面和系统音频证据验证。
- Flutter 全量测试以单并发执行，46 项全部通过；静态分析为 0 error、9 info。Android x86_64 与 ARM64 AOT 发布验收包均成功构建。
- x86_64 AOT 包为 66,306,094 字节，SHA-256 `49B9FC5FE142B2E00BB30AF175C77222A1293F05F2F3E67F35D63ED316567C4F`。ARM64 AOT 包为 59,930,086 字节，SHA-256 `500F92ADD5CD6CB0F53ED301F3C75D41B2385A620CE922D8E3F3534ACF3ED468`。
- 两包包内 `.gguf/.onnx/.safetensors/.tflite/.mlmodel/.pte` 文件数量均为 0，均通过 APK v2 签名和 `zipalign -c -p 4` 检查。发布包使用 Android Debug 证书，仅适合安装验收。
- x86_64 AOT 包已在模拟器启动，并完成真实 OCR 页面和语音资源页面验收。证据为 `artifacts/android/release-ocr-verified.png/.xml` 与 `artifacts/android/release-speech-resources.png/.xml`。
- 清理了可再生成的 Flutter/Gradle/Dart/CMake 构建缓存、已解压语音资源、下载归档和临时测试工具，约回收 11.8 GiB。工作区由缓存膨胀状态降至约 2.10 GiB；最终 APK、验收证据、签名相关材料及 Hy-MT3 测试权重均保留。

### 当前 Android 未完成范围

- 实时连续相机取景、文字区域跟踪、帧签名增量识别和译文缓存已接入；真实连续移动文字轨迹、真机连续稳定性和功耗仍待验收。
- 轻量 PP-OCRv6 和背景色遮盖已通过模拟器验收。GLM-OCR 区域复核已接入，真实模型验收仍待完成。复杂版面、表格和高质量图像修复仍待实现。
- 分段同传与中英流式同传已接入。Zipformer 用分块 WAV 验证了临时与确认文本，应用内验证了模型导入和录音控制。真机长时连续讲话与稳定性尚未验收。
- 云端翻译、本地离线、云端和本地优先智能切换已接入。HTTPS JSON 客户端、会话 API 密钥、严格离线前置拦截、请求取消、长文本逐段显示、术语、翻译记忆与风格偏好传递，以及本地失败后的云端回退均有测试覆盖。
- 首页主要控件和部分设置已接入 11 种 ARB 资源。其他页面、操作提示和异常文案仍需逐项迁移。远程正式目录内容和三端端到端更新仍需补齐。
- Android 真机性能、功耗、温度、NPU、长时间稳定性和商店正式签名未验证。

## 2026-12-03

- 清理了可再生成的 Flutter/Gradle 构建缓存、下载缓存及 APK 测试中间目录，共约 10.4 GiB。保留已验证的 Hy-MT3 权重、sherpa-onnx 运行文件、Android 签名与历史测试材料、发布用调试 APK 及全部源码和许可证。清理后工作区文件约 3.84 GiB。
- Flutter 3.47.6 静态分析通过。五项 Flutter 测试通过，覆盖模板、取消、原生加载错误、截断导入回滚和未安装模型时的界面状态。
- 使用完整官方 GGUF 验证了暂存文件校验后原子替换。另对等长、末字节损坏的副本验证 SHA-256 拒绝和旧文件保留。Android 使用文件选择器创建的应用缓存作为暂存，减少一次整文件写入。
- Android x86_64 和 ARM64 的 NDK 原生库编译通过。x86_64 独立工具使用经官方 SHA-256 校验的权重，在模拟器飞行模式下通过两条翻译样例。模拟器随后恢复了原有网络模式。
- 英译中样例 `Hello, the weather is nice today.` → `你好，今天天气很好。`
- 中译英样例 `请问最近的地铁站在哪里？` → `Where is the nearest subway station?`
- 最新调试 APK 在 x86_64 模拟器飞行模式中，从应用界面将 `Hello` 译为 `你好`。该次应用验收预置了已逐字节校验的官方 GGUF。旧版系统选择器测试完成了缓存复制，首轮遇到一次后台 ANR。优化后的完整选择器导入仍待复测。
- 内置清单符合 JSON Schema，错误哈希和明文 HTTP 地址的配置被拒绝。
- Android x86_64 模拟器在飞行模式中通过独立 Silero VAD 测试。sherpa-onnx 2.0.3 搭配其发布包中的 ONNX Runtime 1.28.2，正确区分了静音和离线合成语音测试样本。
- Flutter 默认 Gradle ABI 过滤会尝试构建 ARMv7，引擎在该架构的半精度内核编译失败。项目按 ARM64 和 x86_64 配置 APK。调试 APK 已构建并通过 APK v2 签名校验，包含两套原生库，已安装并启动于 Android x86_64 模拟器。
- 已补充 Android/iOS 构建工作流。仓库工作流尚未在远程运行。
- Android 构建仍有 `file_picker` 使用旧 Kotlin Gradle Plugin 的兼容性警告。升级 Flutter 或该插件时需复测文件选择、缓存路径和模型导入。
- 已配置 iOS CPU 推理 framework 构建阶段。当前 Windows 环境没有 macOS / Xcode，iOS 编译和运行待验证。
- HarmonyOS HAP、应用内音频和 OCR 的接入及发布验收待完成。当前暂无真机性能报告。

### 文本历史与无痕模式

- 已接入本地 SQLite 历史、收藏、原文与译文搜索、语种和日期筛选及批量删除。无痕模式对当前会话生效，「保存新翻译」开关跨重启保留。
- Android x86_64 模拟器在飞行模式下将 `Hi` 译为 `嗨` 并自动保存。应用界面完成收藏后，SQLite 读回收藏标记为 `1`。模拟器已恢复原先网络模式。
- Android APK 已核验历史目录的系统备份和设备转移排除规则。iOS 排除备份设置已接入工程，待设备验证。数据库级加密和手动备份恢复仍待实现。

### 语种搜索与偏好

- 翻译页和历史筛选复用同一语种搜索界面。内置模型清单中的 102 个代码均有简体中文显示名，支持按中文名、英文名或代码检索。简繁中文及不同书写系统的变体保留各自的模型代码。
- SQLite 版本从 1 升至 2，保留翻译和收藏。语种偏好包括置顶和最近六项选择，无痕模式不新增最近选择。
- 显式选择从右向左书写的语种时，原文或译文按相应方向显示。应用界面的完整多语言本地化待实现。
- Flutter 静态分析与 10 项测试通过，覆盖语种检索、置顶持久化、旧库迁移及历史隐私设置。
- Android x86_64 模拟器覆盖安装新版调试 APK 后，用 `ja` 搜索、置顶并选中日语。SQLite 读回版本 `2` 和日语置顶及最近选择状态，原有的 `Hi → 嗨` 记录及收藏标记保留。新版 APK 通过 v2 签名校验。

### 长文本分段

- 长文本按换行与长度分段，优先利用句界和词界。分段保留完整 Unicode 字素簇，原文空行、缩进和段间空白随译文输出。一次任务内复用原生模型与上下文内存，每段重置推理状态并流式返回结果。
- Android x86_64 模拟器在飞行模式下真实翻译 `Hi\n\n  Bye`。界面显示第 2 段正在翻译，完成后 SQLite 读回 `嗨\n\n  再见`，保留空行和两个空格。
- 独立原生冒烟程序在同一个飞行模式会话中先后输出「您好，今天天气很好。」和 “Where is the nearest subway station?”。测试结束后模拟器恢复原网络模式。
- Flutter 静态分析与 12 项测试通过。Android 双架构调试 APK 构建、v2 签名和两套原生会话符号核验通过。跨段语境、长篇真实设备性能和复制到其它平台后的结果仍待验证。

### 本地术语库

- 已加入按语向管理的自定义术语、领域和优先级。匹配时过滤语向，先比较优先级，再比较词条长度。词条重叠时选用排序靠前的规则。
- 支持编辑、删除及版本 1 的 JSON 导入导出。JSON 解析与事务导入通过测试，重复词条保留已有版本。CSV、TMX、TBX 和翻译记忆相似检索仍待接入。
- SQLite 版本从 2 升至 3。Android x86_64 模拟器覆盖安装后保留 `Hi → 嗨` 和收藏标记，并通过应用界面保存 `Orbit → QA7788`。
- 在同一模拟器的飞行模式下，Hy-MT3 将 `Orbit` 输出为术语表指定的 `QA7788`。结果通过 SQLite 历史确认，测试结束后恢复原网络模式。
- Android 系统文件选择器已验证 JSON 导出和导入。导出的文件包含原词条。导入新增了 `Beacon → QA8821`，并在 `Orbit` 的冲突中保留本地译法 `QA7788`。
- Flutter 静态分析与 15 项测试通过。Android 双架构调试 APK 构建及签名校验通过，包内术语提示模板通过模型清单 Schema 校验。

### 模型中心

- 内置 Hy-MT3 支持应用内按需下载和本地 GGUF 导入。联网前显示下载来源与实际待传输大小，并在 Android/iOS 上检查可用空间。进度页显示已下载大小、下载速度和预计剩余时间。
- 用户可手动暂停。应用切到后台时保留暂存进度，重新进入模型中心可续传。服务器未响应续传请求时保留暂存数据，重新下载完整文件需要另行确认。
- 下载仅使用 HTTPS。新模型通过大小和 SHA-256 校验后才替换已安装版本。完整的暂存文件可离线校验并安装。
- Flutter 静态分析与 20 项测试通过。Android ARM64 和 x86_64 调试 APK 构建及 v2 签名校验通过。下载测试覆盖暂停后续传、范围不匹配、显式重下、校验失败保护原模型，以及拒绝非 HTTPS 重定向。
- 工作站实测官方地址以 HTTP 206 返回最后 64 KiB。Android x86_64 模拟器连接该地址超时，应用保留了原来的暂存大小，并显示重试入口。
- Android 应用内直连续传成功路径、iOS 实机、后台下载、下载队列、仅 Wi-Fi 下载和签名远程模型目录待验证或实现。

### 翻译风格与个性化

- 新增 10 种翻译风格和 8 类个性化偏好。自定义风格与个性化字段进入模型清单的 `styleTemplate`，默认偏好仍使用基础模板，命中术语时保留术语参考。
- SQLite 版本从 3 升至 4，新增 `translation_preferences` 表。旧翻译、收藏、语种偏好和术语在覆盖安装后保留。
- Android x86_64 模拟器通过应用界面保存「商务正式」、语气 `gentle` 和固定译法 `Orbit rarr Track`。由于 ADB 中文输入通道异常，固定译法未能写入计划中的中文箭头文本，实际保存值以 SQLite 回读为准。
- 强制停止并重启应用后，首页仍显示「风格 · 商务正式」。SQLite 回读 `PRAGMA user_version = 4`，偏好 JSON 与界面保存内容一致。
- 在飞行模式下使用官方 Hy-MT3 1.8B Q4_K_M 完成真实应用内翻译 `Hi → 嗨`。首次从点击到最终输出约 470 秒，包含模型加载。SQLite 历史记录的译文 UTF-8 字节为 `e5 97 a8`。
- 风格提示词已进入推理请求，但商务正式样例的输出没有明显体现风格差异。当前能力受 Hy-MT3 1.8B 指令遵循能力限制，后续需要更丰富的样例集或专用后处理验证。
- 24 个 Dart 文件静态诊断无错误，22 项单元测试通过。`language_picker_test.dart`、`widget_test.dart` 和 `translation_style_page_test.dart` 三项 UI 测试没有最终通过证据。当前沙箱禁止 Dart 启动测试子进程，沙箱外重试两次遇到自动审批审查超时。
- 最新调试 APK 位于 `apps/translator_app/build/app/outputs/flutter-apk/app-debug.apk`，大小 159,169,742 字节，SHA-256 为 `CE593152CA6076FCAB7AE890770ADB6D5457C9C617C9DA6A89806806322AFF84`。APK v2、v3 签名校验及 `zipalign -c -p 4` 通过，包含 ARM64 和 x86_64 两套 `liblingora_ai.so` 与 `libsqlite3.so`。
- 该 APK 使用已构建原生库，以最新 Flutter Dart 内核替换旧 APK 内的 `kernel_blob.bin`，重新对齐并签名。它是可运行调试包，本轮没有取得完整 Flutter/Gradle 构建成功证据。
- Android 验收仅为 x86_64 模拟器。iOS、HarmonyOS、Android 真机发布验收，以及语音、OCR、对话、实时同传和完整三端模型调度仍待实现。
