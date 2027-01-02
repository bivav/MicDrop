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
    /// Some of the sound for `onSound` is missing: only the recording has all of it.
    var onGap: (() -> Void)?
    /// The recording ended by itself: nothing more will be recorded until the next `start()`.
    var onFailure: (() -> Void)?
    private(set) var mimeType: String?
    /// Bumped by every `start()`; level/chunk messages tagged with an older generation (a previous recording
    /// whose stop was abandoned) are dropped, so they can never reach the new recording's callbacks.
    private(set) var generation = 0

    /// While the keyboard sleeps, iOS can freeze or end what is behind it, and then nothing in it answers any more: `renew`.
    private(set) var webView: WKWebView
    private weak var hostView: UIView?
    /// How long it may take to answer at all, to load and to start. On an iPhone 15 a start takes about half a second; with a
    /// Bluetooth microphone it can take some more.
    private static let answerTimeout: Duration = .milliseconds(700), loadTimeout: Duration = .seconds(3), startTimeout: Duration = .seconds(5)
    /// From the start until it has stopped: what was said is still on its way, so it is not thrown away meanwhile.
    private var isInUse = false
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

        webView = WKWebView(frame: Self.frame, configuration: config)
        self.hostView = hostView
        super.init()

        // The content controller retains its handlers, so go through a weak proxy to avoid a cycle.
        contentController.add(WeakScriptMessageHandler(self), name: "rec")
        show()
    }

    private static let frame = CGRect(x: 0, y: 0, width: 1, height: 1)

    private func show() {
        webView.alpha = 0.01
        webView.isUserInteractionEnabled = false
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.uiDelegate = self
        webView.navigationDelegate = self
        hostView?.addSubview(webView)
    }

    /// A new web view in the place of `old`, which doesn't answer. Only once: more than one may have been waiting for it.
    private func renew(_ old: WKWebView) {
        guard old === webView else { return }
        old.uiDelegate = nil
        old.navigationDelegate = nil
        old.stopLoading()
        old.removeFromSuperview()
        webView = WKWebView(frame: Self.frame, configuration: old.configuration)
        show()
        isInUse = false
        finishLoading(success: false)
    }

    /// Loads recorder.html. Call when the keyboard appears; safe to call repeatedly.
    func prepare() async {
        guard !isInUse else { return }
        let old = webView
        if isLoaded, await !answers(), !isInUse { renew(old) }
        let new = webView, loading = Task { await load() }
        if await !Deadline.wait(for: loading, timeout: Self.loadTimeout), !isLoaded { renew(new) }
    }

    private func load() async {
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

    private func answers() async -> Bool {
        await callRecorder("return { ok: true };", within: Self.answerTimeout)?.ok == true
    }

    /// Starts recording. Throws `.micUnavailable` if getUserMedia/MediaRecorder fails. Without an answer it tries once more
    /// with a new web view: the one from before the keyboard slept may be frozen.
    func start(withSound: Bool = false) async throws {
        mimeType = try await begin("return await window.recStart(gen, live);", ["live": withSound]).mime
    }

    /// Only passes the sound on to `onSound`, until `stop()`: nothing is recorded. `clean`: iOS takes echo and noise out, and with them
    /// a whistle.
    func listen(clean: Bool) async throws {
        _ = try await begin("return await window.recListen(gen, clean);", ["clean": clean])
    }

    private func begin(_ script: String, _ arguments: [String: Any]) async throws -> Answer {
        generation += 1
        let mine = generation
        if isInUse { renew(webView) } // its stop never ended
        for _ in 0..<2 {
            await prepare()
            guard mine == generation else { throw RecorderError.notPrepared }
            guard isLoaded else { continue }
            isInUse = true
            let page = webView
            let answer = await callRecorder(script, arguments: arguments.merging(["gen": mine]) { $1 }, within: Self.startTimeout)
            guard mine == generation else { throw RecorderError.notPrepared }
            if let answer {
                guard answer.ok else {
                    isInUse = false
                    throw RecorderError.micUnavailable(answer.message ?? "unknown error")
                }
                return answer
            }
            renew(page)
        }
        throw RecorderError.micUnavailable("no answer")
    }

    /// Stops recording after the final chunk has been delivered; returns the duration in seconds.
    func stop() async throws -> TimeInterval {
        guard isLoaded else { throw RecorderError.notPrepared }
        let mine = generation
        let answer = await callRecorder("return await window.recStop();")
        if mine == generation { isInUse = false }
        guard let answer, answer.ok else {
            throw RecorderError.micUnavailable(answer?.message ?? "unknown error")
        }
        return (answer.milliseconds ?? 0) / 1000
    }

    private struct Answer: Sendable { let ok: Bool, message: String?, mime: String?, milliseconds: Double? }

    /// nil when there is none: the web view is gone, or it took longer than `timeout`.
    private func callRecorder(_ body: String, arguments: [String: Any] = [:], within timeout: Duration? = nil) async -> Answer? {
        let webView = webView
        let call = Task { () -> Answer? in
            guard let value = try? await webView.callAsyncJavaScript(body, arguments: arguments, in: nil, contentWorld: .page) as? [String: Any] else { return nil }
            return Answer(ok: value["ok"] as? Bool == true, message: value["msg"] as? String, mime: value["mime"] as? String,
                          milliseconds: (value["ms"] as? NSNumber)?.doubleValue)
        }
        if let timeout, await !Deadline.wait(for: call, timeout: timeout) { return nil }
        return await call.value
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
        case "gap":
            onGap?()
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
        isInUse = false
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

/// Waiting for something that may never end.
@MainActor
enum Deadline {
    /// False when `task` took longer.
    static func wait<T: Sendable>(for task: Task<T, Never>, timeout: Duration) async -> Bool {
        let race = Race()
        return await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
            Task { @MainActor in
                _ = await task.value
                if race.finish() { continuation.resume(returning: true) }
            }
            Task { @MainActor in
                try? await Task.sleep(for: timeout)
                if race.finish() { continuation.resume(returning: false) }
            }
        }
    }

    /// The first one wins.
    @MainActor private final class Race {
        private var done = false
        func finish() -> Bool {
            guard !done else { return false }
            done = true
            return true
        }
    }
}
