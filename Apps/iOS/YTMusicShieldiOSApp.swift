import AVFoundation
import SwiftUI
import UIKit

@main
struct YTMusicShieldiOSApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var webController = YouTubeWebController()
    @StateObject private var watchBridge = WatchSessionBridge()
    @StateObject private var libraryStore = MusicLibraryStore()

    @State private var selectedTab: YTMusicTab = .home
    @State private var selectedPlayerTab: YTPlayerPanelTab? = nil
    @State private var showSearchOverlay = false
    @State private var triggerNewLibrary = false
    @State private var currentSnapshot = NowPlayingSnapshot()
    @State private var isPlayingLocalSource = false

    init() {
        configureAudioSession()
        UIApplication.shared.beginReceivingRemoteControlEvents()
    }

    private var hasActiveTrack: Bool {
        currentSnapshot.title != "YouTube Music" && !currentSnapshot.title.isEmpty
    }

    private var showingWebContent: Bool {
        !webController.isPlayerPageOpen && (selectedTab == .home || (selectedTab == .search && !showSearchOverlay))
    }

    var body: some Scene {
        WindowGroup {
            ZStack(alignment: .bottom) {
                YouTubeWebView(controller: webController)
                    .ignoresSafeArea()
                    .background(Color.black.ignoresSafeArea())
                    .opacity(showingWebContent ? 1 : 0)
                    .allowsHitTesting(showingWebContent)

                if selectedTab == .library && !webController.isPlayerPageOpen {
                    LibraryView(
                        store: libraryStore,
                        currentWebTrack: hasActiveTrack ? currentSnapshot : nil,
                        currentWebURL: webController.webView.url?.absoluteString,
                        isEmbedded: true,
                        triggerNewLibrary: $triggerNewLibrary,
                        onPlaySongURL: { url in
                            isPlayingLocalSource = false
                            libraryStore.stopLocalPlayback()
                            selectedTab = .home
                            webController.load(url: url)
                        },
                        onPlayLocalSongID: { songID in
                            webController.pauseWebPlayback()
                            isPlayingLocalSource = true
                            libraryStore.playDownloadedSongByID(songID)
                        }
                    )
                    .zIndex(1)
                }

                if selectedTab == .downloads && !webController.isPlayerPageOpen {
                    DownloadsView(
                        store: libraryStore,
                        isEmbedded: true,
                        onPlayLocalSong: { song, library in
                            webController.pauseWebPlayback()
                            isPlayingLocalSource = true
                            libraryStore.playFromDownloads(song: song, in: library)
                        }
                    )
                    .zIndex(1)
                }

                if showSearchOverlay && !webController.isPlayerPageOpen {
                    SearchOverlayView(
                        isPresented: $showSearchOverlay,
                        onSearch: { query in
                            webController.searchSPA(query: query)
                            selectedTab = .search
                        },
                        onBackToHome: {
                            selectedTab = .home
                            webController.navigateHomeSPA()
                        }
                    )
                    .transition(.opacity)
                    .zIndex(2)
                }

                if webController.isPlayerPageOpen {
                    let localQueueItems: [PlayerPanelItem] = libraryStore.upNextQueue.enumerated().map { idx, s in
                        PlayerPanelItem(index: idx, title: s.title, subtitle: s.artist, duration: s.formattedDuration)
                    }
                    NowPlayingOverlayView(
                        snapshot: currentSnapshot,
                        activePanelTab: $selectedPlayerTab,
                        panelItems: (isPlayingLocalSource && selectedPlayerTab == .upNext) ? localQueueItems : webController.panelItems,
                        panelText: webController.panelText,
                        isLoadingPanel: (isPlayingLocalSource && selectedPlayerTab == .upNext) ? false : webController.isLoadingPanel,
                        onClosePlayer: {
                            selectedPlayerTab = nil
                            webController.closePlayerPage()
                        },
                        onOpenMenu: {
                            let url = isPlayingLocalSource
                                ? (libraryStore.currentPlayingSong?.url ?? "https://music.youtube.com/")
                                : (webController.webView.url?.absoluteString ?? "https://music.youtube.com/")
                            webController.songMenuTarget = SongMetadata(
                                title: currentSnapshot.title,
                                artist: currentSnapshot.artist,
                                album: currentSnapshot.album,
                                url: url,
                                artworkURL: currentSnapshot.artworkURL,
                                duration: currentSnapshot.duration
                            )
                        },
                        onTogglePlay: {
                            if isPlayingLocalSource {
                                libraryStore.toggleLocalPlayPause()
                            } else {
                                let action = currentSnapshot.isPlaying ? "pause" : "play"
                                webController.mediaBridge.sendRemoteAction(action)
                            }
                        },
                        onNext: {
                            if isPlayingLocalSource {
                                libraryStore.playNextInLocalQueue()
                            } else {
                                webController.mediaBridge.sendRemoteAction("nexttrack")
                            }
                        },
                        onPrevious: {
                            if isPlayingLocalSource {
                                libraryStore.playPreviousInLocalQueue()
                            } else {
                                webController.mediaBridge.sendRemoteAction("previoustrack")
                            }
                        },
                        onShuffle: {
                            if !isPlayingLocalSource { webController.toggleShuffle() }
                        },
                        onRepeat: {
                            if !isPlayingLocalSource { webController.toggleRepeat() }
                        },
                        onSeek: { time in
                            if isPlayingLocalSource {
                                libraryStore.seekLocal(to: time)
                            } else {
                                webController.mediaBridge.sendRemoteAction("seekto", seekTime: time)
                            }
                        },
                        onSelectQueueItem: { idx in
                            if isPlayingLocalSource {
                                guard idx < libraryStore.upNextQueue.count,
                                      let libName = libraryStore.currentLocalLibraryName,
                                      let lib = libraryStore.libraries.first(where: { $0.name == libName }) else { return }
                                let chosen = libraryStore.upNextQueue[idx]
                                libraryStore.playFromDownloads(song: chosen, in: lib)
                            } else {
                                webController.clickQueueItem(index: idx)
                            }
                            withAnimation(.snappy(duration: 0.24)) {
                                selectedPlayerTab = nil
                            }
                        }
                    )
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .zIndex(2)
                }

                VStack(spacing: 8) {
                    if hasActiveTrack && !webController.isPlayerPageOpen && !showSearchOverlay {
                        FloatingMiniPlayer(
                            snapshot: currentSnapshot,
                            onExpand: {
                                selectedPlayerTab = nil
                                webController.openPlayerPage()
                            },
                            onTogglePlay: {
                                if isPlayingLocalSource {
                                    libraryStore.toggleLocalPlayPause()
                                } else {
                                    let action = currentSnapshot.isPlaying ? "pause" : "play"
                                    webController.mediaBridge.sendRemoteAction(action)
                                }
                            },
                            onNext: {
                                if isPlayingLocalSource {
                                    libraryStore.playNextInLocalQueue()
                                } else {
                                    webController.mediaBridge.sendRemoteAction("nexttrack")
                                }
                            }
                        )
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                    }

                    YTMusicBottomBar(
                        selectedTab: $selectedTab,
                        selectedPlayerTab: $selectedPlayerTab,
                        isPlayerOpen: webController.isPlayerPageOpen,
                        onSelectNav: { tab in
                            if webController.isPlayerPageOpen {
                                selectedPlayerTab = nil
                                webController.closePlayerPage()
                            }
                            switch tab {
                            case .home:
                                showSearchOverlay = false
                                selectedTab = .home
                                webController.syncDownloadedIDs(libraryStore.downloadedSongIDs())
                                webController.navigateHomeSPA()
                            case .search:
                                selectedTab = .search
                                withAnimation(.easeInOut(duration: 0.18)) {
                                    showSearchOverlay = true
                                }
                            case .library:
                                showSearchOverlay = false
                                selectedTab = .library
                                libraryStore.refreshLibraries()
                                watchBridge.publishLibraries(libraryStore.libraries)
                            case .downloads:
                                showSearchOverlay = false
                                selectedTab = .downloads
                            }
                        },
                        onSelectPlayerTab: { playerTab in
                            withAnimation(.snappy(duration: 0.24)) {
                                if selectedPlayerTab == playerTab {
                                    selectedPlayerTab = nil
                                    webController.closePlayerPanel()
                                } else {
                                    selectedPlayerTab = playerTab
                                    webController.selectPlayerTab(playerTab)
                                }
                            }
                        }
                    )
                }
                .animation(.snappy(duration: 0.25), value: hasActiveTrack)
                .animation(.snappy(duration: 0.25), value: webController.isPlayerPageOpen)
                .zIndex(3)

                if let songTarget = webController.songMenuTarget {
                    SongActionGlassOverlay(
                        song: songTarget,
                        libraries: libraryStore.libraries,
                        onAddToLibrary: { libName in
                            libraryStore.addSongMetadata(songTarget, toLibraryNamed: libName)
                            webController.songMenuTarget = nil
                        },
                        onCreateNewLibrary: {
                            webController.songMenuTarget = nil
                            if webController.isPlayerPageOpen {
                                selectedPlayerTab = nil
                                webController.closePlayerPage()
                            }
                            showSearchOverlay = false
                            selectedTab = .library
                            triggerNewLibrary = true
                        },
                        onDismiss: {
                            webController.songMenuTarget = nil
                        }
                    )
                    .zIndex(4)
                }
            }
            .background(Color.black.ignoresSafeArea())
            .preferredColorScheme(.dark)
            .onAppear {
                configureAudioSessionIfNeeded()
                wireWatchSync()
            }
            .onChange(of: scenePhase) { _, newPhase in
                if newPhase == .background && !isPlayingLocalSource && currentSnapshot.isPlaying {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                        if currentSnapshot.isPlaying && !isPlayingLocalSource {
                            webController.mediaBridge.sendRemoteAction("play")
                        }
                    }
                }
            }
        }
    }

    private func configureAudioSession() {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .default, options: [])
            try session.setActive(true)
        } catch {
            print("[AudioSession] Failed to configure playback session: \(error.localizedDescription)")
        }
    }

    private func configureAudioSessionIfNeeded() {
        let session = AVAudioSession.sharedInstance()
        if session.category != .playback {
            configureAudioSession()
        }
    }

    private func wireWatchSync() {
        webController.mediaBridge.onSnapshotUpdated = { [weak watchBridge, weak webController] snapshot in
            if !isPlayingLocalSource {
                if currentSnapshot.title != snapshot.title {
                    webController?.clearPanelContent()
                }
                currentSnapshot = snapshot
                watchBridge?.publish(snapshot: snapshot)
            }
        }
        libraryStore.onLocalSnapshotUpdated = { [weak watchBridge] snapshot in
            currentSnapshot = snapshot
            watchBridge?.publish(snapshot: snapshot)
        }
        webController.mediaBridge.onRemoteAction = { [weak libraryStore] action, seekTime in
            guard isPlayingLocalSource, let libraryStore else { return false }
            switch action {
            case "play":
                if !libraryStore.isLocalPlaying { libraryStore.toggleLocalPlayPause() }
                return true
            case "pause":
                if libraryStore.isLocalPlaying { libraryStore.toggleLocalPlayPause() }
                return true
            case "nexttrack":
                libraryStore.playNextInLocalQueue()
                return true
            case "previoustrack":
                libraryStore.playPreviousInLocalQueue()
                return true
            case "seekto":
                if let seekTime { libraryStore.seekLocal(to: seekTime) }
                return true
            default:
                return false
            }
        }
        libraryStore.onDownloadedIDsChanged = { [weak webController] ids in
            webController?.syncDownloadedIDs(ids)
        }
        webController.onPlayLocalSongRequested = { [weak webController, weak libraryStore] songID in
            webController?.pauseWebPlayback()
            isPlayingLocalSource = true
            libraryStore?.playDownloadedSongByID(songID)
        }
        webController.syncDownloadedIDs(libraryStore.downloadedSongIDs())
        watchBridge.publishLibraries(libraryStore.libraries)
        watchBridge.onCommand = { [weak webController, weak libraryStore] command, payload, songID in
            guard let webController else { return }
            switch command {
            case WatchCommandKeys.play:
                if isPlayingLocalSource {
                    if libraryStore?.isLocalPlaying == false { libraryStore?.toggleLocalPlayPause() }
                } else {
                    webController.mediaBridge.sendRemoteAction("play")
                }
            case WatchCommandKeys.pause:
                if isPlayingLocalSource {
                    if libraryStore?.isLocalPlaying == true { libraryStore?.toggleLocalPlayPause() }
                } else {
                    webController.mediaBridge.sendRemoteAction("pause")
                }
            case WatchCommandKeys.toggle:
                if isPlayingLocalSource {
                    libraryStore?.toggleLocalPlayPause()
                } else {
                    let nextAction = webController.mediaBridge.snapshot.isPlaying ? "pause" : "play"
                    webController.mediaBridge.sendRemoteAction(nextAction)
                }
            case WatchCommandKeys.next:
                if isPlayingLocalSource {
                    libraryStore?.playNextInLocalQueue()
                } else {
                    webController.mediaBridge.sendRemoteAction("nexttrack")
                }
            case WatchCommandKeys.previous:
                if isPlayingLocalSource {
                    libraryStore?.playPreviousInLocalQueue()
                } else {
                    webController.mediaBridge.sendRemoteAction("previoustrack")
                }
            case WatchCommandKeys.openPlaylist:
                if let payload, let url = URL(string: payload) {
                    webController.load(url: url)
                }
            case WatchCommandKeys.search:
                if let payload, !payload.isEmpty {
                    selectedTab = .search
                    webController.searchSPA(query: payload)
                }
            case WatchCommandKeys.playSong:
                if let songID, libraryStore?.isDownloaded(songID: songID) == true {
                    webController.pauseWebPlayback()
                    isPlayingLocalSource = true
                    libraryStore?.playDownloadedSongByID(songID)
                } else if let payload, let url = URL(string: payload) {
                    isPlayingLocalSource = false
                    libraryStore?.stopLocalPlayback()
                    webController.load(url: url)
                }
            default:
                break
            }
        }
    }
}
