# Triomi Iwara 改版补丁

让 Triomi 的 **JS 规则**能访问 `iwara.tv`（其 API `api.iwara.tv` 受 Cloudflare TLS 指纹校验，官方 Dart HttpClient 会被 403）。

## 原理

1. 新增 JS 规则 API `triomi.browserFetch(url)`：走宿主 WebView（iOS = WKWebView，WebKit 真实浏览器 TLS 指纹），绕过 Cloudflare 指纹校验。
2. iOS 端原本不启用 JS 规则引擎，本补丁让 iOS 使用进程内 `FlutterJsRuntime`，从而能加载 JS 规则。
3. 平台不支持 WebView 时自动降级为普通 `fetch`，不影响其它来源。

## 改动清单（相对官方 commit 19554d6）

- `lib/core/source/js/runtime/flutter_js_runtime.dart` — JS preamble 暴露 `browserFetch`，`_dispatch` 增加分支
- `lib/core/source/js/js_runtime.dart` — `JsHostBridge` 接口加默认实现 `browserFetch`
- `lib/core/source/js/js_source.dart` — 桥实现调用平台通道
- `lib/core/platform/platform_channel.dart` — 增加 `browserFetch` 平台调用
- `lib/core/source/js/runtime/js_worker_entrypoint.dart` / `process_js_runtime.dart` — Android/Windows 子进程转发
- `lib/core/source/js/runtime/js_runtime_factory_io.dart` — iOS/macOS 启用进程内 JS 引擎
- `ios/Runner/AppDelegate.swift` — 注册 WKWebView 请求通道
- `assets/rules/iwara_triomi.json` — 使用 `browserFetch` 的 Iwara 规则

## 获取 IPA

本仓库的 GitHub Actions `Build Triomi Iwara IPA` 支持手动触发：

1. 打开 Actions → 选中该工作流 → Run workflow。
2. 编译完成后在本次运行的 Artifacts 下载 `triomi-iwara-ipa`。
3. 里面有未签名的 `.ipa` 和 `iwara_triomi.json` 规则。

## 安装与使用

- IPA 未签名，需自行签名侧载（AltStore / Sideloadly / 巨魔 / 开发者证书等）。
- 安装后在 Triomi「来源与规则 → 导入 → 从 URL 拉取」导入 `iwara_triomi.json`，或本地文件导入。

## 已知限制

- 搜索/详情走 WebView 能过 Cloudflare；**视频播放**由播放器原生发起，是否过 CF 取决于直链域名，未在此环境中验证。
- WKWebView 对 JSON 响应渲染成 `<pre>`，规则已做提取兼容。
- 需要 Flutter 3.47.5（与项目 README 一致）。
