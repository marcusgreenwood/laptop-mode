import Combine
import Network
import SwiftUI
import WebKit

@MainActor
final class Remote: NSObject, ObservableObject, WKNavigationDelegate, WKScriptMessageHandler {
    let inputActivity = PassthroughSubject<Void, Never>()
    let pointerContact = PassthroughSubject<Void, Never>()
    @Published var showSettings = false
    @Published var ready = false
    @Published var error: String?
    @Published var modifiers: [String] = []
    #if DEBUG && targetEnvironment(simulator)
        private var testFixture = false
    #endif
    #if DEBUG
        private var previewSettings = ProcessInfo.processInfo.arguments.contains("-previewSettings")
    #endif
    // Bounded local diagnostic trail survives viewer recreation. Only fixed
    // event names and timestamps, never input, screen contents or addresses.
    enum SessionEvent: String {
        case streaming = "Video started"
        case background = "App backgrounded"
        case interruption = "Network interrupted"
        case freeze = "Video refresh requested"
        case h264 = "Receiving H.264"
        case hevc = "Receiving HEVC"
        case otherCodec = "Receiving another video codec"
        case independent = "Independent H.264 frame displayed"
        case display = "Direct frame drawing started"
        case fallback = "Direct drawing unavailable"
        case decoded = "Decoder advancing during refresh"
        case loss = "Packet loss during video stall"
        case decodeStall = "Video packets without decoded frames"
        case quiet = "No incoming video packets"
        case replacement = "Viewer replaced connection"
        case terminated = "WebKit process stopped"
        case manual = "Manual restart"
        case dns = "Mac hostname lookup failed"
        case route = "Using saved Tailscale route"
        case routeFailed = "Saved Tailscale route unavailable"
        case offline = "Network unavailable during startup"
        case loaded = "Viewer loaded"
        case navigation = "Viewer navigation failed"
    }

    private static let historyFile = URL.cachesDirectory.appending(path: "connection-events.txt")
    private(set) var history = (try? String(contentsOf: Remote.historyFile, encoding: .utf8)) ?? ""
    func record(_ event: SessionEvent) {
        let timestamp = Date.now.formatted(date: .omitted, time: .standard)
        let line = timestamp + "  " + event.rawValue
        history = ([line] + history.components(separatedBy: "\n").prefix(11)).joined(separator: "\n")
        try? history.write(to: Self.historyFile, atomically: true, encoding: .utf8)
    }

    private var lastProcessRestart: TimeInterval?
    private var startupRetry: Task<Void, Never>?
    private var startupAttempts = 0
    private var route: TailnetRoute?
    private var triedRoute = false

    private func trySavedRoute() -> Bool {
        guard !triedRoute, let host = url.host else { return false }
        var ip = discoveredIP ?? UserDefaults.standard.dictionary(forKey: "tailnetRoute")?[host] as? String
        #if DEBUG
        let env = ProcessInfo.processInfo.environment
        if env["DUO_HOST"] == host, let address = env["DUO_TAILNET_IP"] { ip = address }
        #endif
        guard let ip, let fallback = TailnetRoute(host: host, ip: ip) else { return false }
        triedRoute = true
        route = fallback
        fallback.start { [weak self, weak fallback] endpoint in
            guard let self, let fallback, route === fallback else { return }
            guard let endpoint else {
                record(.routeFailed)
                clearRoute()
                navigationFailed(URLError(.cannotFindHost))
                return
            }
            var config = ProxyConfiguration(httpCONNECTProxy: endpoint)
            config.matchDomains = [host]
            web.configuration.websiteDataStore.proxyConfigurations = [config]
            record(.route)
            restartStream(manual: false)
        }
        return true
    }

    private func clearRoute() {
        guard let route else { return }
        self.route = nil
        web.configuration.websiteDataStore.proxyConfigurations = []
        route.stop()
    }
    private let world = WKContentWorld.world(name: "Duo")
    let url: URL
    let web: WKWebView

    static let bandwidthPreference = "reducedStreamBandwidth"

    private static func configurePlayback(_ controller: WKUserContentController) {
        let reduced = UserDefaults.standard.object(forKey: bandwidthPreference) as? Bool ?? true
        let playback = try! String(
            contentsOf: Bundle.main.url(forResource: "Playback", withExtension: "js")!, encoding: .utf8)
        controller.addUserScript(WKUserScript(
            source: "window.duoReducedBandwidth = \(reduced);\n" + playback,
            injectionTime: .atDocumentStart, forMainFrameOnly: true, in: .page))
    }

    func refreshQuality() {
        let controller = web.configuration.userContentController
        let scripts = controller.userScripts
        controller.removeAllUserScripts()
        for script in scripts {
            if script.source.hasPrefix("window.duoReducedBandwidth = ") {
                Self.configurePlayback(controller)
            } else {
                controller.addUserScript(script)
            }
        }
        restartStream()
    }

    private let discoveredIP: String?
    init(_ url: URL, discoveredIP: String? = nil) {
        self.discoveredIP = discoveredIP
        self.url = url
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        // TailRemote classifies the unfolded phone as a desktop at startup,
        // which would overwrite the chosen virtual mode on every selection.
        let phoneLayout = """
            if (Math.min(screen.width, screen.height) >= 600) {
              Object.defineProperty(screen, 'width', {configurable: true, value: 599});
              window.addEventListener('load', () => { delete screen.width; }, {once:true});
            }
            """
        config.userContentController.addUserScript(
            WKUserScript(source: phoneLayout, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        Self.configurePlayback(config.userContentController)
        for script in ["Controller", "Displays"] {
            let source = try! String(
                contentsOf: Bundle.main.url(forResource: script, withExtension: "js")!, encoding: .utf8)
            config.userContentController.addUserScript(
                WKUserScript(
                    source: source, injectionTime: .atDocumentEnd,
                    forMainFrameOnly: true, in: world))
        }
        // The viewer owns the zoom transform and its matching input coordinates.
        // The native bridge stays isolated from the page adapters.
        let layout = try! String(
            contentsOf: Bundle.main.url(forResource: "Viewport", withExtension: "js")!, encoding: .utf8)
        config.userContentController.addUserScript(
            WKUserScript(source: layout, injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: .page))
        web = WKWebView(frame: .zero, configuration: config)
        super.init()
        web.navigationDelegate = self
        web.scrollView.contentInsetAdjustmentBehavior = .never
        web.isOpaque = false
        config.userContentController.add(self, contentWorld: world, name: "status")
        #if DEBUG && targetEnvironment(simulator)
            if ProcessInfo.processInfo.environment["DUO_FIXTURE"] != nil,
                let html = try? String(
                    contentsOf: URL.documentsDirectory.appending(path: "fixture.html"), encoding: .utf8)
            {
                let fixtureAPI = """
                    window.fetch = async () => Response.json({platform:"macos", displays:[
                      {id:"test",name:"Main display",width:1920,height:1080,pixelWidth:1920,
                       isVirtual:false,canRestore:false}
                    ]});
                    """
                config.userContentController.addUserScript(
                    WKUserScript(
                        source: fixtureAPI, injectionTime: .atDocumentStart, forMainFrameOnly: true, in: world
                    ))
                testFixture = true
                web.loadHTMLString(html, baseURL: url)
                return
            }
        #endif
        web.load(URLRequest(url: url))
    }

    func userContentController(
        _ userContentController: WKUserContentController, didReceive message: WKScriptMessage
    ) {
        guard message.frameInfo.isMainFrame, Endpoint.isViewer(message.frameInfo.request.url, for: url) else {
            return
        }
        if let swipe = message.body as? [String: NSNumber],
           let count = swipe["fingers"], let x = swipe["dx"], let y = swipe["dy"] {
            handleSwipe(fingers: count.intValue, delta: CGPoint(x: x.doubleValue, y: y.doubleValue))
            return
        }
        switch message.body as? String {
        case "duo-interruption": record(.interruption); return
        case "duo-freeze": record(.freeze); return
        case "duo-h264": record(.h264); return
        case "duo-hevc": record(.hevc); return
        case "duo-other-codec": record(.otherCodec); return
        case "duo-independent": record(.independent); return
        case "duo-display": record(.display); return
        case "duo-fallback": record(.fallback); return
        case "duo-decoded": record(.decoded); return
        case "duo-loss": record(.loss); return
        case "duo-decode-stall": record(.decodeStall); return
        case "duo-quiet": record(.quiet); return
        case "duo-replacement": record(.replacement); return
        default: break
        }
        if message.body as? String == "pointer" {
            pointerContact.send()
            return
        }
        if message.body as? String == "settings" {
            send("release")
            showSettings = true
            return
        }
        let playing = message.body as? Bool == true
        if playing && !ready {
            record(.streaming)
            if let route, let host = url.host {
                UserDefaults.standard.set([host: route.ip], forKey: "tailnetRoute")
            }
        }
        ready = playing
        if !ready { modifiers.removeAll() }
        #if DEBUG
            if ready && previewSettings {
                previewSettings = false
                showSettings = true
            }
        #endif
        #if DEBUG && targetEnvironment(simulator)
            if ready && testFixture {
                testFixture = false
                if ProcessInfo.processInfo.arguments.contains("-previewLandscape") {
                    web.window?.windowScene?.requestGeometryUpdate(.iOS(interfaceOrientations: .landscapeRight))
                }
                modifiers = ["ShiftLeft"]
                send("key", "KeyA")
                send("text", "Hello 🌍")
                send("click", button: 2)
                send("down")
                send("move", delta: CGPoint(x: 24, y: 10))
                send("up")
                send("wheel", delta: CGPoint(x: 0, y: 12))
                send("key", "Escape")
                send("key", "Enter")
                modifiers = ["ShiftLeft"]
                send("key", "Backquote")
                sendCommand("Space")
                sendCommand("Tab")
                for action in MacAction.allCases { performAction(action) }

            }
        #endif
    }

    func webView(
        _ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        decisionHandler(
            navigationAction.targetFrame?.isMainFrame == true && navigationAction.request.url == url
                ? .allow : .cancel)
    }

    func webView(
        _ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error
    ) {
        navigationFailed(error)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        navigationFailed(error)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        startupRetry?.cancel()
        startupAttempts = 0
        error = nil
        record(.loaded)
    }

    private func navigationFailed(_ failure: Error) {
        let code = (failure as? URLError)?.code
        guard code != .cancelled else { return }
        let dns = code == .cannotFindHost || code == .dnsLookupFailed
        let transient = dns || code == .notConnectedToInternet || code == .networkConnectionLost
        record(dns ? .dns : transient ? .offline : .navigation)
        ready = false
        if dns && trySavedRoute() { return }
        error = dns
            ? "Couldn’t find \(url.host ?? "your Mac"). Check the address and make sure Tailscale is connected with Tailscale DNS enabled."
            : failure.localizedDescription
        startupRetry?.cancel()
        // The tunnel and MagicDNS can take a few seconds to resume after wake.
        guard transient, startupAttempts < 3 else { return }
        let delay = 1 << startupAttempts
        startupAttempts += 1
        startupRetry = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .seconds(delay)) } catch { return }
            self?.restartStream(manual: false)
        }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        ready = false
        record(.terminated)
        let now = ProcessInfo.processInfo.systemUptime
        if let lastProcessRestart, now - lastProcessRestart < 30 {
            error = "The viewer stopped twice. Reopen Laptop to try again."
            return
        }
        lastProcessRestart = now
        restartStream(manual: false)
    }

    func setToolbarSettingsVisible(_ visible: Bool) {
        web.callAsyncJavaScript(
            "window.duoToolbarSettings?.(visible)", arguments: ["visible": visible],
            in: nil, in: world
        ) { _ in }
    }

    func display(_ action: String, id: String = "", mode: [String: Any] = [:]) async throws -> DisplayStatus {
        guard Endpoint.isViewer(web.url, for: url) else { throw URLError(.badURL) }
        let json: String = try await withCheckedThrowingContinuation { continuation in
            web.callAsyncJavaScript(
                "return await window.duoDisplay(request)",
                arguments: ["request": ["action": action, "id": id, "mode": mode] as [String: Any]], in: nil,
                in: world
            ) { result in
                continuation.resume(
                    with: result.flatMap { value -> Result<String, Error> in
                        guard let string = value as? String else {
                            return .failure(URLError(.badServerResponse))
                        }
                        return .success(string)
                    })
            }
        }
        let status = try JSONDecoder().decode(DisplayStatus.self, from: Data(json.utf8))
        if let error = status.error {
            throw NSError(domain: "Duo", code: 1, userInfo: [NSLocalizedDescriptionKey: error])
        }
        return status
    }

    func restartStream(manual: Bool = true) {
        startupRetry?.cancel()
        if manual {
            clearRoute()
            triedRoute = false
            startupAttempts = 0
            record(.manual)
        }
        send("release")
        error = nil
        ready = false
        // The viewer remembers its selected display in this web view's session.
        web.load(URLRequest(url: url))
    }

    func close() {
        startupRetry?.cancel()
        clearRoute()
        send("release")
        web.configuration.userContentController.removeScriptMessageHandler(
            forName: "status", contentWorld: world)
        web.stopLoading()
        web.navigationDelegate = nil
        web.loadHTMLString("", baseURL: nil)
    }

    func handleSwipe(fingers: Int, delta: CGPoint) {
        guard ready, !showSettings, let action = MacAction.swipe(fingers: fingers, delta: delta) else { return }
        pointerContact.send()
        performAction(action)
        UISelectionFeedbackGenerator().selectionChanged()
    }

    func performAction(_ action: MacAction) {
        let (mods, code) = action.chord
        modifiers = mods
        send("key", code)
    }

    func sendCommand(_ code: String, shift: Bool = false) {
        // A shortcut always consumes the latch and sends exactly its advertised chord.
        modifiers = shift ? ["MetaLeft", "ShiftLeft"] : ["MetaLeft"]
        send("key", code)
    }

    func send(_ action: String, _ code: String = "", delta: CGPoint = .zero, button: Int = 0) {
        if action != "release" { inputActivity.send() }
        let consume = ["key", "click", "release", "text"].contains(action)
        let args: [String: Any] = [
            "action": action, "code": code, "dx": delta.x, "dy": delta.y,
            "button": button, "mods": consume ? modifiers : [],
        ]
        if consume { modifiers.removeAll() }
        web.callAsyncJavaScript("window.duo?.(eventData)", arguments: ["eventData": args], in: nil, in: world)
        { _ in }
    }
}

struct Viewer: UIViewRepresentable {
    let remote: Remote
    func makeUIView(context: Context) -> WKWebView { remote.web }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}
