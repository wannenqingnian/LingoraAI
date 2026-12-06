# Lingora AI

Lingora AI 是一款以端侧推理为核心的多语言翻译应用。当前真实可运行范围为 **Android**，已接入 Hy-MT3 文本翻译、云端翻译与智能切换、PP-OCRv6 图片文字识别与原位覆盖、SenseVoice 语音识别、Silero VAD、VITS/Piper 离线语音合成、面对面对话、模型中心、历史、术语、翻译记忆、风格偏好、备份恢复、严格离线策略和硬件自适应调度。详细验收范围与未完成项见 [开发进度](PROGRESS.md)。

APK 不内置模型权重。GGUF、ONNX、词典和音色均由用户在应用内按需下载或导入；包内置的只有 SQLite、清单、公钥和推理运行库。当前已生成 x86_64 与 ARM64 两个 AOT 发布验收包，二者包内模型权重数量均为 `0`。

## Android 开发构建

使用 Flutter 3.47.6、JDK 21、Android NDK 28.2.13676358 和 CMake 3.22.1。从项目根目录运行：

```powershell
pwsh -File scripts/build/setup-llama.ps1
powershell -ExecutionPolicy Bypass -File scripts/build/setup-opencv.ps1
$sherpaHeader = '.tool-cache/sherpa-2.0.3/c-api.h'
New-Item -ItemType Directory -Force (Split-Path $sherpaHeader) | Out-Null
Invoke-WebRequest 'https://raw.githubusercontent.com/k2-fsa/sherpa-onnx/v2.0.3/sherpa-onnx/c-api/c-api.h' -OutFile $sherpaHeader
if ((Get-FileHash $sherpaHeader).Hash -ne '1F738DE63A206328253FF471EDDA96B011FA1BD6F2A028F82967A7761ABC2EDD') {
  throw 'sherpa-onnx C API header SHA-256 mismatch.'
}
Set-Location apps/translator_app
flutter pub get
flutter analyze --no-fatal-infos
flutter test
flutter build apk --debug
```

Android 构建支持 ARM64 和 x86_64。如需专门构建模拟器 APK，可在最后一条命令后加 `--target-platform android-x64`。安装后打开 Lingora AI，在「设置 → 模型中心」确认下载腾讯官方 Hy-MT3 1.8B Q4_K_M，也可通过模型中心导入已下载的权重。文件约 1.35 GB，下载和导入均在安装前检查大小与 SHA-256。模型安装后，选择目标语言并输入文本即可实时翻译。[官方模型文件](https://huggingface.co/tencent/Hy-MT3-1.8B-GGUF/resolve/02969629feae5b30a9c084179517a5de188f8862/Hy-MT3-1.8B-Q4_K_M.gguf)

下载页会显示已接收大小、下载速度和预计剩余时间。点击「暂停下载」或切到后台会暂停传输，回到「模型中心」可继续下载。若服务器无法续传，页面会要求重新确认整份模型的下载量。完整的暂存文件可离线校验并安装，安装后可在飞行模式下翻译。

「设置 → 翻译模式」里的实时翻译默认开启。输入停顿并完成组字后，应用按当前翻译模式处理。键盘弹出时首页隐藏底栏并缩短原文输入区，译文紧接在原文下方。

Android 在可用内存充足时会通过单一常驻推理 Isolate 提前打开本地翻译模型，并在连续翻译时复用会话和提示词前缀 KV cache；新请求到达时可立即中止旧请求未完成的 prefill。空闲 5 分钟或收到系统内存压力通知时释放会话。省电和无痕模式禁用复用。

文字翻译可在「设置 → 翻译模式」选择云端或智能切换，并配置 Google Cloud Translation、微软 Azure Translator（Bing）、百度翻译、DeepL API Free / Pro 或自定义 HTTPS 服务。所选渠道会保存，访问密钥仅在当前会话使用。严格离线模式会阻止在线请求。

Android 拍照翻译默认使用 PP-OCR。实验性的 GLM-OCR 复核需要用户先下载约 1.43 GB 的两个 GGUF，再通过「拍照翻译 → 导入 AI OCR 模型」导入。文件通过 SHA-256 校验后，可选择逐区域复核或仅复核低置信度区域。真实模型推理仍待验收。[模型权重](https://huggingface.co/ggml-org/GLM-OCR-GGUF/resolve/65a42de1148dbed2297e922b5dbc7d9b70c36578/GLM-OCR-Q8_0.gguf) · [视觉组件](https://huggingface.co/ggml-org/GLM-OCR-GGUF/resolve/65a42de1148dbed2297e922b5dbc7d9b70c36578/mmproj-GLM-OCR-Q8_0.gguf)

Android 应用可在设备上合成朗读。中文使用 AISHELL-3，英文可使用 LJSpeech，韩语、日语等语言可使用 Supertonic 3。在「设置 → AI 模型与资源」按需下载对应音色，再点击原文或译文旁的扬声器图标。Supertonic 3 的 INT8 压缩包约 123 MiB，权重采用 OpenRAIL-M 许可。[Supertonic 3 模型说明与许可](https://huggingface.co/Supertone/supertonic-3)

当前发布验收包如下。

| 架构 | 文件 | 大小 | SHA-256 |
| --- | --- | --- | --- |
| x86_64 | `artifacts/android/lingora-android-x64-release-final.apk` | 71,461,472 字节 | `E9B952C9B0A964F86643D48097948A95897A260B145B141EEA391C7D9602B068` |
| ARM64 | `artifacts/android/lingora-android-arm64-release-final.apk` | 68,030,598 字节 | `307766262EB0B23802CB9367EF04FBFBF41E6C8027697D56C0C628ECEA15ED85` |

两个验收包均为 AOT 构建，使用 Android Debug 证书签名，通过 APK v2 签名和 `zipalign -c -p 4` 检查。模型权重由用户按需下载或导入。

### 独立验收原生推理

使用 Android NDK 工具链配置 `native/ai_core` 时加入 `-DLINGORA_BUILD_SMOKE=ON`，构建 `lingora_smoke` 和 `liblingora_ai.so`。从项目根目录运行下例，参数分别指向 ADB、模拟器序列号、CMake 构建目录及已下载的官方 GGUF。脚本会暂时开启飞行模式，运行中英双向测试，然后恢复原先状态。

```powershell
pwsh -File scripts/build/test-android-translation.ps1 -AdbPath $adb -Serial emulator-5554 -NativeBuild $build -ModelPath $gguf
```

## iOS 开发构建

在 macOS 上安装 Xcode、Flutter 3.47.6 和 CMake 3.22 或以上版本。从项目根目录获取引擎源代码，再构建模拟器：

```bash
git clone --depth 1 --branch v1.1.0 https://github.com/ggml-org/llama.cpp.git third_party/llama.cpp
test "$(git -C third_party/llama.cpp rev-parse HEAD)" = 171527522610996f5f0acf12334e185156ca8f44
cd apps/translator_app
flutter pub get
flutter build ios --simulator --debug
```

Runner 的构建阶段会生成并嵌入 `LingoraEngine.framework`。设备构建需要配置签名。iOS 构建和推理待在 macOS 验证。

## 本地翻译历史

翻译成功后，原文和译文默认写入本机 SQLite。从首页的历史图标进入，可搜索原文或译文、按语种或日期筛选、查看收藏及批量删除。历史页的「清空翻译历史」会删除翻译记录及收藏，保留主题、语向和其他偏好。「保存新翻译」开关在应用重启后仍然有效。首页的无痕模式对当前会话生效，开启期间的翻译不写入历史。

Android 与 iOS 的历史目录配置了系统备份排除规则。数据库级加密和手动备份恢复仍待接入。

## 语种选择

点击原文或译文语种，可用中文名、英文名或模型代码搜索。置顶语种、最近选择以及首页当前语向保存在本机。应用重启时恢复原文和译文语种。无痕模式下暂停写入最近使用记录和首页语向。历史筛选使用同一搜索界面。模型能力和提示词继续以模型清单为准。

应用界面支持简体中文、繁体中文、英语、日语、韩语、法语、德语、西班牙语、俄语、阿拉伯语和葡萄牙语。非简体中文目录包含 903 条已生成或人工校正的文案，语言名称来自固定版本的 Unicode CLDR 数据。系统中文会按 `Hans`/`Hant` 区分简繁，手动选择优先于系统语言。「外观与主题」支持预设色和带实时预览的可视化取色。液态玻璃的实时高斯模糊默认关闭。当前仍需要各语种母语审校，尤其是新增的主题、硬件状态和错误说明。

首页顶部显示翻译可用状态和术语库等入口。模型管理位于设置页。原文栏提供朗读、翻译风格、粘贴和清空，清空按钮在无文本时禁用。

## 术语库

从翻译页顶部的「术语库」创建词条，选择语向并填写原文术语和固定译法。优先级越大，同一段中的重叠词条越优先。领域可留空。词条保存在本机，使用对应语向翻译时会自动提供命中的参考译法。

术语库支持版本 1 的 JSON 导入导出。导入时同一语向和领域的同名词条保留已有版本。单个导入文件上限为 1 MiB 和 1000 条。其它术语文件格式待接入。

## 翻译风格与个性化

从首页输入框标题栏的调节图标进入「翻译风格」。内置智能自然、日常口语、商务正式、学术专业、新闻报道、文学表达、旅行交流、网络用语、简洁直译和自定义风格。还可设置表达语气、地区用语、敬语等级、专业领域、目标受众、表达习惯、禁用词汇和固定译法。

非默认风格及偏好会通过模型清单中的 `styleTemplate` 写入 Hy-MT3 提示词，并保存在本机 SQLite 的 `translation_preferences` 表中。首页启动时恢复已保存设置，重启后仍显示当前风格。模板占位符采用单次替换，用户输入中的 `{target}`、`{text}`、`{terms}` 和 `{style}` 会保持原文。

Hy-MT3 1.8B 对风格指令的遵循能力有限。商务正式风格的提示词已实际进入推理请求，但当前样例输出与默认风格的可见差异不明显。应用提供的是提示词级个性化，不是独立的风格分类模型。

## 云端翻译与智能切换

设置页支持本地离线、云端翻译和本地优先智能切换三种模式。本地模式不会调用云端；云端模式只连接用户配置的 HTTPS JSON 接口；智能切换优先使用已安装本地模型，仅在本地不可用或失败时回退云端。严格离线模式会在创建连接前阻止云端请求，也不会自动回退。

云端接口支持原文、语向、术语、翻译记忆、风格偏好和可选服务/模型标识。API 密钥只保留在当前应用会话，不写入数据库、备份或日志。请求、响应和限制见 [云端翻译 API](docs/CLOUD_TRANSLATION_API.md)。

## 验证状态

Flutter 静态分析为 `0 error / 4 info`。全量 Flutter 测试以单文件单并发执行，`28/28` 个测试文件、`110` 个用例通过。Android x86_64 模拟器分别验证系统英文、系统简体中文、系统繁体中文和系统繁体中文下手动选择简体中文，并验证实时模糊开关及旧数据库升级。最终主界面、输入框三图标、清空按钮状态和 10 个内置风格也已通过运行时界面检查。Android x86_64 模拟器使用官方 Hy-MT3、PP-OCRv6、SenseVoice、Silero VAD 和 VITS/Piper 完成真实推理。OCR 原位覆盖、复制、保存相册和分享，ASR 正常语音与静音门控，TTS 原文/译文朗读、缓存、暂停、继续、停止和严格离线拒绝回退均有界面或运行证据。模型目录更新候选、候选资源隔离、目录回滚、分段同传字幕状态，以及云端翻译设置、HTTPS 校验、取消和智能切换均有专项测试或 Android 界面证据。

真实连续移动文字轨迹、GLM-OCR 实际推理、复杂版面与表格、高质量 Inpainting、长时连续同传真机稳定性、iOS 实机及 HarmonyOS NEXT 原生 HAP 仍待完成或验收。Qwen3-ASR、Whisper、Fun-ASR-Nano、Kokoro、Supertonic、Matcha、GTCRN/RNNoise 和 WebRTC AEC 尚未接入。Google、Azure/Bing 和百度渠道已通过模拟协议测试，真实账号调用仍待凭据联调。Android 真机性能、功耗、温度、NPU 和正式签名也待验证。

## 项目文档

- [原始产品需求](项目需求，及目标文件.md)
- [工程约定](AGENTS.md)
- [架构与原生接口](ARCHITECTURE.md)
- [阶段计划](DEVELOPMENT_PLAN.md)
- [模型兼容性](MODEL_COMPATIBILITY.md)
- [云端翻译 API](docs/CLOUD_TRANSLATION_API.md)
- [验证记录](PROGRESS.md)
- [许可证清单](docs/licenses/DEPENDENCIES.md)
