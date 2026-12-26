import UIKit
import WebKit

enum RecorderError: Error {
    case micUnavailable(String)
    case notPrepared
}

/// Records audio inside the keyboard extension through a hidden WKWebView
/// (getUserMedia + MediaRecorder), since the extension can't use the microphone directly.
///
/// The web view only ever loads the bundled `recorder.html` (CSP blocks all network),
/// and it is never given the API key or any other secret.
@MainActor
final class WebAudioRecorder: NSObject {
    var onLevel: ((Float) -> Void)?
    var onChunk: ((Data) -> Void)?
    /// The sound itself (16 bit, mono, `LiveSession.rate`), after `start(withSound: true)`.
    var onSound: ((Data) -> Void)?
    /// The recording ended by itself: nothing more will be recorded until the next `start()`.
    var onFailure: (() -> Void)?
    private(set) var mimeType: String?
    /// Bumped by every `start()`; level/chunk messages tagged with an older generation (a previous recording
    /// whose stop was abandoned) are dropped, so they can never reach the new recording's callbacks.
    private var generation = 0

    private let webView: WKWebView
    private var isLoaded = false
    private var isLoading = false
    /// Every prepare() caller waiting on the in-flight load; all are resumed when it ends.
    private var loadWaiters: [CheckedContinuation<Void, Never>] = []

    init(hostView: UIView) {
        let contentController = WKUserContentController()
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.websiteDataStore = .nonPersistent()
        config.userContentController = contentController

        webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 1, height: 1), configuration: config)
        webView.alpha = 0.01
        webView.isUserInteractionEnabled = false
        webView.isOpaque = false
        webView.backgroundColor = .clear

        super.init()

        // The content controller retains its handlers, so go through a weak proxy to avoid a cycle.
        contentController.add(WeakScriptMessageHandler(self), name: "rec")
        webView.uiDelegate = self
        webView.navigationDelegate = self
        hostView.addSubview(webView)
    }

    /// Loads recorder.html. Call when the keyboard appears; safe to call repeatedly.
    func prepare() async {
        guard !isLoaded else { return }
        guard let url = Bundle(for: WebAudioRecorder.self).url(forResource: "recorder", withExtension: "html") else {
            assertionFailure("recorder.html missing from the keyboard bundle")
            return
        }
        // Concurrent callers all wait for the same load instead of returning early.
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            loadWaiters.append(continuation)
            if !isLoading {
                isLoading = true
                webView.loadFileURL(url, allowingReadAccessTo: url)
            }
        }
    }

    /// Starts recording. Throws `.micUnavailable` if getUserMedia/MediaRecorder fails.
    func start(withSound: Bool = false) async throws {
        guard isLoaded else { throw RecorderError.notPrepared }
        generation += 1
        let result = try await callRecorder("return await window.recStart(gen, live);", arguments: ["gen": generation, "live": withSound])
        guard result["ok"] as? Bool == true else {
            throw RecorderError.micUnavailable(result["msg"] as? String ?? "unknown error")
        }
        mimeType = result["mime"] as? String
    }

    /// Stops recording after the final chunk has been delivered; returns the duration in seconds.
    func stop() async throws -> TimeInterval {
        guard isLoaded else { throw RecorderError.notPrepared }
        let result = try await callRecorder("return await window.recStop();")
        guard result["ok"] as? Bool == true else {
            throw RecorderError.micUnavailable(result["msg"] as? String ?? "unknown error")
        }
        let ms = (result["ms"] as? NSNumber)?.doubleValue ?? 0
        return ms / 1000
    }

    private func callRecorder(_ body: String, arguments: [String: Any] = [:]) async throws -> [String: Any] {
        let value = try await webView.callAsyncJavaScript(body, arguments: arguments, in: nil, contentWorld: .page)
        return value as? [String: Any] ?? [:]
    }

    private func finishLoading(success: Bool) {
        isLoaded = success
        isLoading = false
        let waiters = loadWaiters
        loadWaiters = []
        for waiter in waiters { waiter.resume() }
    }

    fileprivate func handle(_ message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], let type = body["type"] as? String else { return }
        if let gen = body["gen"] as? NSNumber, gen.intValue != generation { return }
        switch type {
        case "level":
            if let v = body["v"] as? NSNumber { onLevel?(v.floatValue) }
        case "chunk":
            if let b64 = body["b64"] as? String, let data = Data(base64Encoded: b64) { onChunk?(data) }
        case "sound":
            if let b64 = body["b64"] as? String, let data = Data(base64Encoded: b64) { onSound?(data) }
        case "started":
            mimeType = body["mime"] as? String
        case "failed":
            onFailure?()
        case "stopped", "error":
            // Results are returned to start()/stop() directly; nothing else to do here.
            break
        default:
            break
        }
    }
}

extension WebAudioRecorder: WKNavigationDelegate {
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        finishLoading(success: true)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) {
        finishLoading(success: false)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) {
        finishLoading(success: false)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        // The page (and its JS state) is gone. WebKit may not send didFail* after a crash,
        // so end any in-flight load here; the next prepare() reloads the page.
        finishLoading(success: false)
        onFailure?()
    }

    /// Only the bundled file may load; block any other navigation.
    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void
    ) {
        decisionHandler(navigationAction.request.url?.isFileURL == true ? .allow : .cancel)
    }
}

extension WebAudioRecorder: WKUIDelegate {
    func webView(
        _ webView: WKWebView,
        requestMediaCapturePermissionFor origin: WKSecurityOrigin,
        initiatedByFrame frame: WKFrameInfo,
        type: WKMediaCaptureType,
        decisionHandler: @escaping @MainActor @Sendable (WKPermissionDecision) -> Void
    ) {
        decisionHandler(type == .microphone && frame.isMainFrame ? .grant : .deny)
    }
}

/// Forwards script messages to the recorder without retaining it.
@MainActor
private final class WeakScriptMessageHandler: NSObject, WKScriptMessageHandler {
    weak var target: WebAudioRecorder?

    init(_ target: WebAudioRecorder) {
        self.target = target
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.handle(message)
    }
}
