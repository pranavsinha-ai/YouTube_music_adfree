import SwiftUI
import WebKit

@MainActor
final class DownloadsMessageHandler: NSObject, WKScriptMessageHandler {
    static let name = "downloadsBridge"
    var onOpenDownloads: (() -> Void)?
    var onPlayerPageStateChanged: ((Bool) -> Void)?
    var onPlayerPanelStateChanged: ((Bool) -> Void)?
    var onOpenSongMenu: ((SongMetadata) -> Void)?
    var onPanelContent: ((String, [PlayerPanelItem], String) -> Void)?
    var onPlayLocalSong: ((String) -> Void)?

    func userContentController(
        _ userContentController: WKUserContentController,
        didReceive message: WKScriptMessage
    ) {
        guard message.name == Self.name,
              let body = message.body as? [String: Any],
              let type = body["type"] as? String else { return }

        switch type {
        case "openDownloads":
            onOpenDownloads?()
        case "playerPageState":
            if let isOpen = body["isOpen"] as? Bool {
                onPlayerPageStateChanged?(isOpen)
            }
        case "playerPanelState":
            if let isOpen = body["isOpen"] as? Bool {
                onPlayerPanelStateChanged?(isOpen)
            }
        case "openSongMenu":
            let title = (body["title"] as? String) ?? "Unknown Song"
            let artist = (body["artist"] as? String) ?? "Unknown Artist"
            let url = (body["url"] as? String) ?? "https://music.youtube.com/"
            let art = body["artworkURL"] as? String
            let meta = SongMetadata(title: title, artist: artist, url: url, artworkURL: art)
            onOpenSongMenu?(meta)
        case "playLocalSong":
            if let songID = body["songID"] as? String {
                onPlayLocalSong?(songID)
            }
        case "panelContent":
            let tab = (body["tab"] as? String) ?? "upNext"
            let text = (body["text"] as? String) ?? ""
            let rawItems = (body["items"] as? [[String: Any]]) ?? []
            let parsed = rawItems.enumerated().map { offset, dict in
                PlayerPanelItem(
                    index: (dict["index"] as? Int) ?? offset,
                    title: (dict["title"] as? String) ?? "",
                    subtitle: (dict["subtitle"] as? String) ?? "",
                    duration: (dict["duration"] as? String) ?? ""
                )
            }.filter { !$0.title.isEmpty }
            onPanelContent?(tab, parsed, text)
        default:
            break
        }
    }
}

@MainActor
public final class YouTubeWebController: NSObject, ObservableObject, WKNavigationDelegate {
    public let webView: WKWebView
    public let mediaBridge: MediaSessionBridge

    @Published public private(set) var shieldsReady = false
    @Published public private(set) var isLoading = false
    @Published public var showDownloadsSheet = false
    @Published public private(set) var isPlayerPageOpen = false
    @Published public private(set) var isPlayerPanelOpen = false
    @Published public var songMenuTarget: SongMetadata?
    @Published public private(set) var panelItems: [PlayerPanelItem] = []
    @Published public private(set) var panelText: String = ""
    @Published public private(set) var isLoadingPanel = false

    private let downloadsHandler = DownloadsMessageHandler()
    private var hasStartedInitialLoad = false
    private var userMinimizedPlayer = false

    public func selectPlayerTab(_ tab: YTPlayerPanelTab) {
        isPlayerPanelOpen = true
        isLoadingPanel = true
        panelItems = []
        panelText = ""
        let js = "window.__ytmSelectPlayerTab && window.__ytmSelectPlayerTab('\(tab.rawValue)');"
        webView.evaluateJavaScript(js, completionHandler: nil)
    }

    public func clearPanelContent() {
        panelItems = []
        panelText = ""
        isLoadingPanel = false
    }

    public func clickQueueItem(index: Int) {
        webView.evaluateJavaScript("window.__ytmClickQueueItem && window.__ytmClickQueueItem(\(index));", completionHandler: nil)
    }

    public func toggleShuffle() {
        webView.evaluateJavaScript("window.__ytmToggleShuffle && window.__ytmToggleShuffle();", completionHandler: nil)
    }

    public func toggleRepeat() {
        webView.evaluateJavaScript("window.__ytmToggleRepeat && window.__ytmToggleRepeat();", completionHandler: nil)
    }

    public func pauseWebPlayback() {
        let js = """
        window.__ytmInvokeAction && window.__ytmInvokeAction('pause');
        document.querySelectorAll('video, audio').forEach(function(m) { try { m.pause(); } catch(_) {} });
        """
        webView.evaluateJavaScript(js, completionHandler: nil)
    }

    public var onPlayLocalSongRequested: ((String) -> Void)?
    private var lastDownloadedIDs: [String] = []

    public func syncDownloadedIDs(_ ids: [String]) {
        lastDownloadedIDs = ids
        guard let data = try? JSONSerialization.data(withJSONObject: ids),
              let json = String(data: data, encoding: .utf8) else { return }
        webView.evaluateJavaScript("window.__ytmSetDownloadedIDs && window.__ytmSetDownloadedIDs(\(json));", completionHandler: nil)
    }

    public func closePlayerPanel() {
        isPlayerPanelOpen = false
        webView.evaluateJavaScript("window.__ytmSetPlayerPanelOpen && window.__ytmSetPlayerPanelOpen(false);", completionHandler: nil)
    }

    public func openPlayerPage() {
        userMinimizedPlayer = false
        isPlayerPageOpen = true
        isPlayerPanelOpen = false
        let js = "window.__ytmOpenPlayerPage && window.__ytmOpenPlayerPage();"
        webView.evaluateJavaScript(js, completionHandler: nil)
    }

    public func closePlayerPage() {
        userMinimizedPlayer = true
        isPlayerPanelOpen = false
        isPlayerPageOpen = false
        let js = """
        (function() {
          window.__ytmSetPlayerPanelOpen && window.__ytmSetPlayerPanelOpen(false);
          // Collapse the underlying web ytmusic-player-page without reloading or pausing audio
          // so the very first minimize tap/swipe reveals the Home/Search screen immediately.
          var closeBtn = document.querySelector(
            'ytmusic-player-page tp-yt-paper-icon-button[aria-label*="Close" i], ' +
            'ytmusic-player-page tp-yt-paper-icon-button[aria-label*="Collapse" i], ' +
            'ytmusic-player-page .collapse-button'
          );
          if (closeBtn && typeof closeBtn.click === 'function') {
            closeBtn.click();
          }
          var playerPage = document.querySelector('ytmusic-player-page');
          if (playerPage) {
            playerPage.removeAttribute('player-page-open_');
            playerPage.removeAttribute('is-player-page-open');
            playerPage.setAttribute('player-page-closed_', '');
          }
          window.dispatchEvent(new Event('resize'));
        })();
        """
        webView.evaluateJavaScript(js, completionHandler: nil)
    }

    public func handleDownwardSwipe() {
        if isPlayerPanelOpen {
            closePlayerPanel()
        } else if isPlayerPageOpen {
            closePlayerPage()
        }
    }

    public init(mediaBridge: MediaSessionBridge = MediaSessionBridge()) {
        self.mediaBridge = mediaBridge

        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.mediaTypesRequiringUserActionForPlayback = []

        #if os(iOS)
        config.allowsInlineMediaPlayback = true
        config.allowsAirPlayForMediaPlayback = true
        config.allowsPictureInPictureMediaPlayback = true
        #endif

        let ucc = WKUserContentController()
        for script in ScriptletProvider.makeAllScripts() {
            ucc.addUserScript(script)
        }
        ucc.add(mediaBridge, name: MediaSessionBridge.messageHandlerName)
        ucc.add(downloadsHandler, name: DownloadsMessageHandler.name)
        config.userContentController = ucc

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.customUserAgent = UserAgentProvider.current

        #if os(iOS)
        webView.allowsBackForwardNavigationGestures = true
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.scrollView.bounces = false
        webView.isOpaque = false
        webView.backgroundColor = .black
        webView.scrollView.backgroundColor = .black
        #elseif os(macOS)
        webView.allowsBackForwardNavigationGestures = true
        #endif

        self.webView = webView
        super.init()

        self.webView.navigationDelegate = self
        self.mediaBridge.webView = webView
        self.downloadsHandler.onOpenDownloads = { [weak self] in
            self?.showDownloadsSheet = true
        }
        self.downloadsHandler.onPlayerPageStateChanged = { [weak self] isOpen in
            guard let self else { return }
            if isOpen && self.userMinimizedPlayer { return }
            if !isOpen {
                self.userMinimizedPlayer = false
                self.isPlayerPanelOpen = false
            }
            if self.isPlayerPageOpen != isOpen {
                self.isPlayerPageOpen = isOpen
            }
        }
        self.downloadsHandler.onPlayerPanelStateChanged = { [weak self] isOpen in
            guard let self, self.isPlayerPanelOpen != isOpen else { return }
            self.isPlayerPanelOpen = isOpen
        }
        self.downloadsHandler.onOpenSongMenu = { [weak self] song in
            self?.songMenuTarget = song
        }
        self.downloadsHandler.onPanelContent = { [weak self] _, items, text in
            guard let self else { return }
            self.isLoadingPanel = false
            self.panelItems = items
            self.panelText = text
        }
        self.downloadsHandler.onPlayLocalSong = { [weak self] songID in
            self?.onPlayLocalSongRequested?(songID)
        }

        Task {
            await configureShieldsAndLoad()
        }
    }

    public func load(url: URL) {
        webView.load(URLRequest(url: url))
    }

    public func searchSPA(query: String) {
        let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? query
        guard let currentURL = webView.url,
              let host = currentURL.host,
              host.contains("music.youtube.com") else {
            if let url = URL(string: "https://music.youtube.com/search?q=\(encoded)") {
                load(url: url)
            }
            return
        }
        let escapedQuery = query
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "'", with: "\\'")
        let js = """
        (function() {
          var q = '\(escapedQuery)';
          var target = '/search?q=' + encodeURIComponent(q);
          // 1. Native YouTube Music SPA navigation event (keeps audio playing uninterrupted)
          var app = document.querySelector('ytmusic-app');
          if (app) {
            app.dispatchEvent(new CustomEvent('yt-navigate', {
              bubbles: true,
              composed: true,
              detail: {
                endpoint: {
                  searchEndpoint: { query: q },
                  commandMetadata: { webCommandMetadata: { url: target, webPageType: 'WEB_PAGE_TYPE_SEARCH' } }
                }
              }
            }));
          }
          // 2. Also update URL & trigger popstate for Polymer iron-location
          try {
            window.history.pushState({}, '', target);
            window.dispatchEvent(new PopStateEvent('popstate'));
          } catch (_) {}
          return true;
        })();
        """
        webView.evaluateJavaScript(js, completionHandler: nil)
    }

    public func navigateHomeSPA() {
        let currentURL = webView.url
        guard let currentURL,
              let host = currentURL.host,
              host.contains("music.youtube.com") else {
            load(url: UserAgentProvider.defaultURL)
            return
        }
        if currentURL.path == "/" || currentURL.path.isEmpty {
            return
        }
        let js = """
        (function() {
          var homeLink = document.querySelector('ytmusic-pivot-bar-item-renderer a[href="/"], ytmusic-pivot-bar-item-renderer:first-child, ytmusic-logo a[href="/"]');
          if (homeLink && typeof homeLink.click === 'function') {
            homeLink.click();
            return true;
          }
          try {
            window.history.pushState({}, '', '/');
            window.dispatchEvent(new PopStateEvent('popstate'));
            return true;
          } catch (_) {
            return false;
          }
        })();
        """
        webView.evaluateJavaScript(js, completionHandler: nil)
    }

    private func configureShieldsAndLoad() async {
        if let bundled = await AdblockRuleStore.shared.loadBundledRuleList() {
            webView.configuration.userContentController.add(bundled)
        }
        shieldsReady = true

        if !hasStartedInitialLoad {
            hasStartedInitialLoad = true
            webView.load(URLRequest(url: UserAgentProvider.defaultURL))
        }

        let allLists = await AdblockRuleStore.shared.loadAndRefreshRuleLists()
        let ucc = webView.configuration.userContentController
        ucc.removeAllContentRuleLists()
        for list in allLists {
            ucc.add(list)
        }
    }

    public func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        isLoading = true
    }

    public func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        isLoading = false
        if !lastDownloadedIDs.isEmpty {
            syncDownloadedIDs(lastDownloadedIDs)
        }
    }

    public func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        isLoading = false
    }
}

#if canImport(UIKit)
public struct YouTubeWebView: UIViewRepresentable {
    @ObservedObject public var controller: YouTubeWebController

    public init(controller: YouTubeWebController) {
        self.controller = controller
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator(controller: controller)
    }

    public func makeUIView(context: Context) -> WKWebView {
        let swipe = UISwipeGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleSwipeDown(_:)))
        swipe.direction = .down
        swipe.delegate = context.coordinator
        controller.webView.addGestureRecognizer(swipe)
        return controller.webView
    }

    public func updateUIView(_ uiView: WKWebView, context: Context) {}

    @MainActor
    public final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        private let controller: YouTubeWebController

        init(controller: YouTubeWebController) {
            self.controller = controller
        }

        @objc func handleSwipeDown(_ gesture: UISwipeGestureRecognizer) {
            guard gesture.state == .ended else { return }
            controller.handleDownwardSwipe()
        }

        public func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            true
        }
    }
}
#elseif canImport(AppKit)
public struct YouTubeWebView: NSViewRepresentable {
    @ObservedObject public var controller: YouTubeWebController

    public init(controller: YouTubeWebController) {
        self.controller = controller
    }

    public func makeNSView(context: Context) -> WKWebView {
        controller.webView
    }

    public func updateNSView(_ nsView: WKWebView, context: Context) {}
}
#endif
