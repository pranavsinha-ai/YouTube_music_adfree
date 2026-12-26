import SwiftUI

@main
struct YTMusicShieldmacOSApp: App {
    @StateObject private var webController = YouTubeWebController()
    @StateObject private var libraryStore = MusicLibraryStore()

    @State private var selectedTab: YTMusicTab = .home
    @State private var selectedPlayerTab: YTPlayerPanelTab? = nil
    @State private var showSearchOverlay = false
    @State private var triggerNewLibrary = false
    @State private var currentSnapshot = NowPlayingSnapshot()
    @State private var isPlayingLocalSource = false

    private var hasActiveTrack: Bool {
        currentSnapshot.title != "YouTube Music" && !currentSnapshot.title.isEmpty
    }

    private var showingWebContent: Bool {
        !webController.isPlayerPageOpen && (selectedTab == .home || (selectedTab == .search && !showSearchOverlay))
    }

    var body: some Scene {
        WindowGroup("YouTube Music") {
            ZStack(alignment: .bottom) {
                YouTubeWebView(controller: webController)
                    .background(Color.black)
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
                    .frame(maxWidth: 560)
                }
                .frame(maxWidth: 560)
                .padding(.bottom, 10)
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
            .frame(minWidth: 960, minHeight: 640)
            .background(Color.black)
            .preferredColorScheme(.dark)
            .onAppear {
                wireBridges()
            }
        }
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandMenu("Playback") {
                Button("Play / Pause") {
                    if isPlayingLocalSource {
                        libraryStore.toggleLocalPlayPause()
                    } else {
                        let action = currentSnapshot.isPlaying ? "pause" : "play"
                        webController.mediaBridge.sendRemoteAction(action)
                    }
                }
                .keyboardShortcut(.space, modifiers: [])

                Button("Next Track") {
                    if isPlayingLocalSource {
                        libraryStore.playNextInLocalQueue()
                    } else {
                        webController.mediaBridge.sendRemoteAction("nexttrack")
                    }
                }
                .keyboardShortcut(.rightArrow, modifiers: [.command])

                Button("Previous Track") {
                    if isPlayingLocalSource {
                        libraryStore.playPreviousInLocalQueue()
                    } else {
                        webController.mediaBridge.sendRemoteAction("previoustrack")
                    }
                }
                .keyboardShortcut(.leftArrow, modifiers: [.command])

                Divider()

                Button("Reload YouTube Music") {
                    webController.webView.reload()
                }
                .keyboardShortcut("r", modifiers: [.command])
            }
        }
    }

    private func wireBridges() {
        webController.mediaBridge.onSnapshotUpdated = { [weak webController] snapshot in
            if !isPlayingLocalSource {
                if currentSnapshot.title != snapshot.title {
                    webController?.clearPanelContent()
                }
                currentSnapshot = snapshot
            }
        }
        libraryStore.onLocalSnapshotUpdated = { snapshot in
            currentSnapshot = snapshot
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
    }
}
