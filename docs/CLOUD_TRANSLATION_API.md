# 云端翻译 API

在「设置 → 翻译模式」选择「云端翻译」或「本地优先 · 智能切换」，再选择在线翻译渠道并保存。各渠道使用用户自己的密钥。密钥只保留在当前应用会话，切换服务地址时重新填写。

| 渠道 | 需要填写 |
| --- | --- |
| Google Cloud Translation | 已启用 Cloud Translation API 的 Google Cloud API 密钥 |
| 微软翻译（Bing / Azure） | Azure Translator 资源密钥。区域资源或多服务资源还需填写资源所在区域 |
| 百度翻译 | 通用文本翻译 APP ID 和密钥 |
| DeepL API Free、DeepL API Pro | 对应 API 套餐的 DeepL 密钥 |
| 自定义 HTTPS 服务 | 服务地址及该服务要求的密钥 |

内置渠道的请求包含原文和语种，以及供应商要求的认证信息。自定义服务也可接收术语、翻译记忆和风格设置。严格离线模式会拦截所有在线渠道。

接口说明见 [Google Cloud Translation](https://docs.cloud.google.com/translate/docs/reference/rest/v2/translate)、[Azure Translator](https://learn.microsoft.com/azure/ai-services/translator/text-translation/reference/v3/translate)、[百度翻译开放平台](https://api.fanyi.baidu.com/product/11) 和 [DeepL API](https://developers.deepl.com/api-reference/translate/request-translation)。

## 自定义 HTTPS 接口

## 请求

```http
POST /v1/translate HTTP/1.1
Content-Type: application/json; charset=utf-8
Accept: application/json
Accept-Encoding: identity
Authorization: Bearer <session-api-key>
```

```json
{
  "text": "Hello world",
  "source_language": "en",
  "target_language": "zh",
  "provider": "optional-provider-id",
  "model": "optional-model-id",
  "glossary": [
    {
      "source": "world",
      "target": "世界"
    }
  ],
  "translation_memory": [
    {
      "source": "Hello",
      "target": "你好"
    }
  ],
  "preferences": {
    "style": "natural",
    "tone": "",
    "region": "",
    "honorifics": "",
    "domain": "",
    "audience": "",
    "writingHabits": "",
    "bannedTerms": "",
    "fixedTranslations": "",
    "customInstruction": ""
  }
}
```

`provider`、`model`、`glossary`、`translation_memory` 和 `preferences` 均可省略。`source_language` 可使用 `auto`。

## 响应

服务端返回 HTTP 200 和以下任一 JSON 结构：

```json
{
  "translation": "你好，世界"
}
```

```json
{
  "data": {
    "translation": "你好，世界"
  }
}
```

也接受顶层 `translated_text` 或 `translatedText` 字段。译文必须是非空字符串。

## 错误与限制

- 非 200 状态码按请求失败处理。
- JSON 结构错误、译文为空或响应超过 4 MiB 时请求失败。
- 单次原文不超过 1 MiB；长文本由应用分段后依次请求。
- 客户端连接超时为 20 秒，响应超时为 30 秒。
- 只允许不含用户信息的 HTTPS 地址，重定向和 HTTP 地址不会被接受。
- 严格离线模式会在创建网络连接前阻止请求。
- API 密钥只在当前应用会话中保留，不写入 SQLite、本地备份或日志。
