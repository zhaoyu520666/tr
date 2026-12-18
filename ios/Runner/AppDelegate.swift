import Flutter
import UIKit
import WebKit

// MARK: - WKWebView 请求通道
//
// 借助 WebKit 的真实浏览器 TLS 指纹请求 HTTPS API，绕过 Cloudflare
// 对 Dart HttpClient 的指纹校验（例如 api.iwara.tv 的 403）。
// 仅被 JS 规则的 triomi.browserFetch 调用；普通请求不受影响。
private final class BrowserFetchHandler: NSObject, WKNavigationDelegate {
    private var webView: WKWebView?
    private var completion: (([String: Any]) -> Void)?
    private var timeoutWork: DispatchWorkItem?
    private var finished = false
    private let targetURL: URL
    private let extraHeaders: [String: String]

    init(url: URL, headers: [String: String]) {
        self.targetURL = url
        self.extraHeaders = headers
        super.init()
    }

    static let sharedPool = WKProcessPool()

    func run(completion: @escaping ([String: Any]) -> Void) {
        self.completion = completion
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()   // 复用 cookie / CF clearance
        config.processPool = BrowserFetchHandler.sharedPool

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = self
        webView.isHidden = true
        self.webView = webView

        // 附着到窗口，避免部分 iOS 版本挂起不可见 WebView 的加载。
        if let window = UIApplication.shared.windows.first {
            window.addSubview(webView)
        }

        var request = URLRequest(url: targetURL)
        request.httpMethod = "GET"
        request.setValue("application/json, text/plain, */*", forHTTPHeaderField: "Accept")
        request.setValue("zh-CN,zh;q=0.9,en;q=0.8", forHTTPHeaderField: "Accept-Language")
        for (k, v) in extraHeaders {
            request.setValue(v, forHTTPHeaderField: k)
        }

        let timeout = DispatchWorkItem { [weak self] in
            self?.finish(status: 0, body: "TIMEOUT")
        }
        timeoutWork = timeout
        DispatchQueue.main.asyncAfter(deadline: .now() + 30, execute: timeout)

        webView.load(request)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        // JSON 响应在 WebKit 里要么渲染为 <pre>，要么作为 body 纯文本。
        // 优先取 innerText（已是解码后的纯文本），规则侧两种都能解析。
        webView.evaluateJavaScript(
            "(function(){var t=document.body&&document.body.innerText;"
                + "return (t&&t.trim().length)?document.documentElement.outerHTML"
                + ":(document.documentElement.outerHTML||'');})()"
        ) { [weak self] html, _ in
            self?.finish(status: 200, body: (html as? String) ?? "")
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        finish(status: 0, body: "NAV_FAILED: \(error.localizedDescription)")
    }

    func webView(_ webView: WKWebView,
                 didFailProvisionalNavigation navigation: WKNavigation!,
                 withError error: Error) {
        finish(status: 0, body: "PROVISIONAL_FAILED: \(error.localizedDescription)")
    }

    private func finish(status: Int, body: String) {
        guard !finished else { return }
        finished = true
        timeoutWork?.cancel()
        timeoutWork = nil
        let result: [String: Any] = [
            "status": status,
            "body": body,
            "url": targetURL.absoluteString,
        ]
        completion?(result)
        completion = nil
        webView?.stopLoading()
        webView?.navigationDelegate = nil
        webView?.removeFromSuperview()
        webView = nil
    }
}

// MARK: - AppDelegate
@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
    private var browserFetchHandlers: [BrowserFetchHandler] = []

    override func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        return super.application(application, didFinishLaunchingWithOptions: launchOptions)
    }

    func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
        GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
        registerBrowserFetch(messenger: engineBridge.pluginRegistry.messenger)
    }

    private func registerBrowserFetch(messenger: FlutterBinaryMessenger) {
        let channel = FlutterMethodChannel(name: "triomi/platform", binaryMessenger: messenger)
        channel.setMethodCallHandler { [weak self] call, result in
            guard call.method == "browserFetch" else {
                result(FlutterMethodNotImplemented)
                return
            }
            guard let args = call.arguments as? [String: Any],
                  let urlString = args["url"] as? String,
                  let url = URL(string: urlString),
                  url.scheme?.lowercased() == "https" else {
                result(["status": 0, "body": "INVALID_URL", "url": ""])
                return
            }
            let headers = args["headers"] as? [String: String] ?? [:]
            DispatchQueue.main.async {
                guard let self = self else {
                    result(["status": 0, "body": "APP_DEALLOCATED", "url": urlString])
                    return
                }
                let handler = BrowserFetchHandler(url: url, headers: headers)
                self.browserFetchHandlers.append(handler)
                handler.run { [weak self] response in
                    guard let self = self else { return }
                    self.browserFetchHandlers.removeAll { $0 === handler }
                    result(response)
                }
            }
        }
    }
}
