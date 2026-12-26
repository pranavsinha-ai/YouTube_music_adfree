import AVFoundation
import Foundation
import MediaPlayer

#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

private struct LibraryFileDocument: Codable {
    var name: String
    var songs: [SongMetadata]
    var updatedAt: Date
}

@MainActor
public final class MusicLibraryStore: NSObject, ObservableObject, AVAudioPlayerDelegate {
    @Published public private(set) var libraries: [MusicLibraryFolder] = []
    @Published public private(set) var localEntries: [String: LocalDownloadEntry] = [:]
    @Published public private(set) var downloadStates: [String: SongDownloadState] = [:]
    @Published public private(set) var linkedICloudFolderURL: URL?
    @Published public private(set) var linkedFolderName: String?
    @Published public private(set) var isDownloadingQueue = false
    @Published public private(set) var statusMessage: String?

    @Published public private(set) var currentPlayingSong: SongMetadata?
    @Published public private(set) var currentLocalLibraryName: String?
    @Published public private(set) var upNextQueue: [SongMetadata] = []
    @Published public private(set) var isLocalPlaying = false
    @Published public private(set) var localPosition: TimeInterval = 0
    @Published public private(set) var localDuration: TimeInterval = 0
    public var onLocalSnapshotUpdated: ((NowPlayingSnapshot) -> Void)?
    public var onDownloadedIDsChanged: (([String]) -> Void)?

    private var positionTimer: Timer?
    private var artworkCache: [String: Data] = [:]
    private var artworkInFlight: Set<String> = []

    private static let bookmarkKey = "com.psr.ytmusic.icloudMusicRootBookmark"
    private let fileManager = FileManager.default
    private var isAccessingLinkedFolder = false
    private var player: AVAudioPlayer?
    private var pendingQueue: [SongMetadata] = []

    public var defaultMetadataRoot: URL {
        let docs = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? fileManager.temporaryDirectory
        let dir = docs.appendingPathComponent("Music", isDirectory: true)
        if !fileManager.fileExists(atPath: dir.path) {
            try? fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    public var activeMetadataRoot: URL {
        linkedICloudFolderURL ?? defaultMetadataRoot
    }

    public var localDownloadsDirectory: URL {
        AudioDownloadService.sharedDownloadsDirectory()
    }

    private var localIndexURL: URL {
        localDownloadsDirectory.appendingPathComponent("index.json")
    }

    public override init() {
        super.init()
        restoreLinkedFolderBookmark()
        loadLocalIndex()
        refreshLibraries()
    }

    public func linkICloudMusicFolder(url: URL) {
        statusMessage = nil
        if isAccessingLinkedFolder, let old = linkedICloudFolderURL {
            old.stopAccessingSecurityScopedResource()
            isAccessingLinkedFolder = false
        }

        isAccessingLinkedFolder = url.startAccessingSecurityScopedResource()
        do {
            #if os(macOS)
            let bookmark = try url.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil)
            #else
            let bookmark = try url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
            #endif
            UserDefaults.standard.set(bookmark, forKey: Self.bookmarkKey)
            linkedICloudFolderURL = url
            linkedFolderName = url.lastPathComponent
            refreshLibraries()
        } catch {
            statusMessage = "Could not link folder: \(error.localizedDescription)"
        }
    }

    private func restoreLinkedFolderBookmark() {
        guard let data = UserDefaults.standard.data(forKey: Self.bookmarkKey) else { return }
        var isStale = false
        do {
            #if os(macOS)
            let url = try URL(resolvingBookmarkData: data, options: [.withSecurityScope], relativeTo: nil, bookmarkDataIsStale: &isStale)
            #else
            let url = try URL(resolvingBookmarkData: data, options: [], relativeTo: nil, bookmarkDataIsStale: &isStale)
            #endif
            isAccessingLinkedFolder = url.startAccessingSecurityScopedResource()
            linkedICloudFolderURL = url
            linkedFolderName = url.lastPathComponent
        } catch {
            UserDefaults.standard.removeObject(forKey: Self.bookmarkKey)
        }
    }

    private func libraryFileURL(for name: String) -> URL {
        activeMetadataRoot.appendingPathComponent("\(name).json")
    }

    private func writeLibraryDocument(name: String, songs: [SongMetadata]) throws {
        let doc = LibraryFileDocument(name: name, songs: songs, updatedAt: Date())
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(doc)
        try data.write(to: libraryFileURL(for: name), options: .atomic)
    }

    public func refreshLibraries() {
        let root = activeMetadataRoot
        var discovered: [MusicLibraryFolder] = []
        let coordinator = NSFileCoordinator(filePresenter: nil)
        var coordError: NSError?

        coordinator.coordinate(readingItemAt: root, options: [], error: &coordError) { rootURL in
            guard let items = try? fileManager.contentsOfDirectory(
                at: rootURL,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            ) else { return }

            var seenNames: Set<String> = []
            for file in items where file.pathExtension.lowercased() == "json" {
                guard let data = try? Data(contentsOf: file),
                      let doc = try? JSONDecoder().decode(LibraryFileDocument.self, from: data) else { continue }
                let sorted = doc.songs.sorted { $0.addedAt > $1.addedAt }
                let libName = file.deletingPathExtension().lastPathComponent
                seenNames.insert(libName)
                discovered.append(MusicLibraryFolder(name: libName, folderURL: file, songs: sorted))
            }

            for dir in items {
                let isDir = (try? dir.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
                guard isDir else { continue }
                let libName = dir.lastPathComponent
                var migratedSongs: [SongMetadata] = []
                if let subFiles = try? fileManager.contentsOfDirectory(
                    at: dir,
                    includingPropertiesForKeys: nil,
                    options: [.skipsHiddenFiles]
                ) {
                    for sf in subFiles where sf.pathExtension.lowercased() == "json" {
                        if let data = try? Data(contentsOf: sf),
                           let meta = try? JSONDecoder().decode(SongMetadata.self, from: data) {
                            migratedSongs.append(meta)
                        }
                    }
                }
                if !migratedSongs.isEmpty && !seenNames.contains(libName) {
                    migratedSongs.sort { $0.addedAt > $1.addedAt }
                    let destJSON = rootURL.appendingPathComponent("\(libName).json")
                    try? self.writeLibraryDocument(name: libName, songs: migratedSongs)
                    discovered.append(MusicLibraryFolder(name: libName, folderURL: destJSON, songs: migratedSongs))
                    seenNames.insert(libName)
                    try? self.fileManager.removeItem(at: dir)
                }
            }
        }

        libraries = discovered.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        syncDownloadStates()
    }

    public func createLibrary(name: String) {
        let sanitized = name
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "/", with: "-")
        guard !sanitized.isEmpty else { return }

        do {
            let fileURL = libraryFileURL(for: sanitized)
            if !fileManager.fileExists(atPath: fileURL.path) {
                try writeLibraryDocument(name: sanitized, songs: [])
            }
            refreshLibraries()
        } catch {
            statusMessage = "Failed to create library: \(error.localizedDescription)"
        }
    }

    public func addSongMetadata(_ song: SongMetadata, toLibraryNamed libraryName: String) {
        var existingSongs = libraries.first(where: { $0.name == libraryName })?.songs ?? []
        if let idx = existingSongs.firstIndex(where: { $0.id == song.id }) {
            existingSongs[idx] = song
        } else {
            existingSongs.insert(song, at: 0)
        }
        do {
            try writeLibraryDocument(name: libraryName, songs: existingSongs)
            refreshLibraries()

            let lowerTitle = song.title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if (lowerTitle.isEmpty || lowerTitle == "unknown song" || lowerTitle == "untitled"),
               let pageURL = URL(string: song.url) {
                Task {
                    await resolveAndBackfillMetadata(songID: song.id, from: pageURL)
                }
            }
        } catch {
            statusMessage = "Could not save song metadata: \(error.localizedDescription)"
        }
    }

    private func resolveAndBackfillMetadata(songID: String, from url: URL) async {
        var req = URLRequest(url: url)
        req.timeoutInterval = 12
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1", forHTTPHeaderField: "User-Agent")
        guard let (data, _) = try? await URLSession.shared.data(for: req),
              let html = String(data: data, encoding: .utf8) else { return }

        var resolvedTitle: String?
        if let range = html.range(of: #"<meta\s+property="og:title"\s+content="([^"]+)""#, options: .regularExpression) {
            let match = String(html[range])
            if let q1 = match.range(of: #"content=""#),
               let q2 = match.range(of: #"""#, options: .backwards),
               q1.upperBound < q2.lowerBound {
                resolvedTitle = String(match[q1.upperBound..<q2.lowerBound])
                    .replacingOccurrences(of: " - YouTube Music", with: "")
                    .replacingOccurrences(of: " - YouTube", with: "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        if let resolvedTitle, !resolvedTitle.isEmpty {
            updateMetadataAcrossLibraries(songID: songID, title: resolvedTitle, artist: nil, duration: nil)
        }
    }

    public func deleteLibrary(named libraryName: String) {
        let removedSongIDs = libraries.first(where: { $0.name == libraryName })?.songs.map(\.id) ?? []
        let fileURL = libraryFileURL(for: libraryName)
        try? fileManager.removeItem(at: fileURL)
        refreshLibraries()

        var deletedLocalCount = 0
        for songID in removedSongIDs {
            let stillReferenced = libraries.contains { lib in
                lib.songs.contains { $0.id == songID }
            }
            if !stillReferenced && isDownloaded(songID: songID) {
                removeLocalCopy(songID: songID)
                deletedLocalCount += 1
            }
        }
        statusMessage = deletedLocalCount > 0
            ? "Deleted '\(libraryName)' and \(deletedLocalCount) unused local download\(deletedLocalCount == 1 ? "" : "s")."
            : "Deleted '\(libraryName)'."
    }

    public func removeSongMetadata(songID: String, fromLibraryNamed libraryName: String) {
        var existingSongs = libraries.first(where: { $0.name == libraryName })?.songs ?? []
        existingSongs.removeAll { $0.id == songID }
        try? writeLibraryDocument(name: libraryName, songs: existingSongs)
        refreshLibraries()

        let stillReferenced = libraries.contains { lib in
            lib.songs.contains { $0.id == songID }
        }
        if !stillReferenced && isDownloaded(songID: songID) {
            removeLocalCopy(songID: songID)
            statusMessage = "Removed from '\(libraryName)' and deleted unused local copy."
        } else {
            statusMessage = "Removed from '\(libraryName)' (shared local copy kept for another library)."
        }
    }

    public func playDownloadedSongByID(_ songID: String) {
        guard isDownloaded(songID: songID) else { return }
        for lib in libraries {
            if let song = lib.songs.first(where: { $0.id == songID }) {
                playFromDownloads(song: song, in: lib)
                return
            }
        }
    }

    public func downloadedSongIDs() -> [String] {
        Array(localEntries.keys)
    }

    public var downloadedLibraries: [MusicLibraryFolder] {
        libraries.filter { library in
            library.songs.contains { song in
                if localEntries[song.id] != nil { return true }
                switch downloadStates[song.id] {
                case .queued, .downloading, .downloaded:
                    return true
                default:
                    return false
                }
            }
        }
    }

    public func state(for songID: String) -> SongDownloadState {
        if localEntries[songID] != nil {
            return .downloaded
        }
        return downloadStates[songID] ?? .notDownloaded
    }

    public func isDownloaded(songID: String) -> Bool {
        localEntries[songID] != nil
    }

    public func downloadSong(_ song: SongMetadata) {
        if isDownloaded(songID: song.id) {
            downloadStates[song.id] = .downloaded
            return
        }
        if !pendingQueue.contains(where: { $0.id == song.id }) {
            pendingQueue.append(song)
            downloadStates[song.id] = .queued
        }
        if !isDownloadingQueue {
            Task {
                await processSequentialQueue()
            }
        }
    }

    public func downloadEntireLibrary(_ library: MusicLibraryFolder) {
        statusMessage = nil
        if library.songs.isEmpty {
            statusMessage = "'\(library.name)' has no songs yet."
            return
        }

        var enqueuedCount = 0
        for song in library.songs {
            if isDownloaded(songID: song.id) {
                downloadStates[song.id] = .downloaded
                continue
            }
            if !pendingQueue.contains(where: { $0.id == song.id }) {
                pendingQueue.append(song)
                downloadStates[song.id] = .queued
                enqueuedCount += 1
            }
        }

        if enqueuedCount == 0 {
            statusMessage = "All songs in '\(library.name)' are already downloaded locally."
            return
        }

        statusMessage = "Queued \(enqueuedCount) song\(enqueuedCount == 1 ? "" : "s") from '\(library.name)' (sequential)."

        if !isDownloadingQueue {
            Task {
                await processSequentialQueue()
            }
        }
    }

    private func processSequentialQueue() async {
        isDownloadingQueue = true
        defer { isDownloadingQueue = false }

        while !pendingQueue.isEmpty {
            let song = pendingQueue.removeFirst()

            if isDownloaded(songID: song.id) {
                downloadStates[song.id] = .downloaded
                continue
            }

            if let directURLString = song.audioURL,
               let remoteURL = URL(string: directURLString) {
                downloadStates[song.id] = .downloading(progress: 0.1)
                do {
                    let (tempURL, response) = try await URLSession.shared.download(from: remoteURL)
                    guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                        downloadStates[song.id] = .failed(message: "Download failed")
                        continue
                    }

                    let ext = remoteURL.pathExtension.isEmpty ? "m4a" : remoteURL.pathExtension.lowercased()
                    let filename = "\(song.id).\(ext)"
                    var destURL = localDownloadsDirectory.appendingPathComponent(filename)

                    if fileManager.fileExists(atPath: destURL.path) {
                        try? fileManager.removeItem(at: destURL)
                    }
                    try fileManager.moveItem(at: tempURL, to: destURL)

                    var values = URLResourceValues()
                    values.isExcludedFromBackup = true
                    try? destURL.setResourceValues(values)

                    let attrs = try? fileManager.attributesOfItem(atPath: destURL.path)
                    let size = (attrs?[.size] as? Int64) ?? 0
                    let duration = (try? AVAudioPlayer(contentsOf: destURL).duration) ?? song.duration

                    localEntries[song.id] = LocalDownloadEntry(
                        songID: song.id,
                        filename: filename,
                        fileSizeBytes: size,
                        duration: duration
                    )
                    saveLocalIndex()
                    downloadStates[song.id] = .downloaded
                    statusMessage = "Downloaded '\(song.title)' locally."
                } catch {
                    downloadStates[song.id] = .failed(message: "Error: \(error.localizedDescription)")
                }
                continue
            }

            if AudioDownloadService.shared.isConfigured,
               let pageURL = URL(string: song.url) {
                downloadStates[song.id] = .downloading(progress: 0.05)
                statusMessage = "Extracting '\(song.title)' via server…"
                do {
                    let result = try await AudioDownloadService.shared.downloadAudio(
                        from: pageURL,
                        destinationID: song.id
                    ) { msg in
                        Task { @MainActor in
                            self.statusMessage = "\(song.title): \(msg)"
                        }
                    }
                    let duration = result.duration ?? ((try? AVAudioPlayer(contentsOf: result.localURL).duration) ?? song.duration)
                    localEntries[song.id] = LocalDownloadEntry(
                        songID: song.id,
                        filename: result.filename,
                        fileSizeBytes: result.fileSizeBytes,
                        duration: duration
                    )
                    saveLocalIndex()

                    updateMetadataAcrossLibraries(
                        songID: song.id,
                        title: result.title,
                        artist: result.artist,
                        duration: duration
                    )

                    downloadStates[song.id] = .downloaded
                    let displayTitle = (result.title?.isEmpty == false) ? result.title! : song.title
                    statusMessage = "Downloaded '\(displayTitle)' (\(result.format.displayName))."
                } catch {
                    downloadStates[song.id] = .failed(message: error.localizedDescription)
                    statusMessage = "Failed '\(song.title)': \(error.localizedDescription)"
                }
                continue
            }

            downloadStates[song.id] = .failed(message: "Set server URL or attach file")
            statusMessage = "Tap the gear icon to set your yt-audio-actor server URL, or attach a local file."
        }
    }

    public func attachLocalAudioFile(_ sourceURL: URL, toSong song: SongMetadata) {
        let accessed = sourceURL.startAccessingSecurityScopedResource()
        defer {
            if accessed { sourceURL.stopAccessingSecurityScopedResource() }
        }

        let ext = sourceURL.pathExtension.isEmpty ? "m4a" : sourceURL.pathExtension.lowercased()
        let filename = "\(song.id).\(ext)"
        var destURL = localDownloadsDirectory.appendingPathComponent(filename)

        do {
            if fileManager.fileExists(atPath: destURL.path) {
                try fileManager.removeItem(at: destURL)
            }
            try fileManager.copyItem(at: sourceURL, to: destURL)

            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? destURL.setResourceValues(values)

            let attrs = try? fileManager.attributesOfItem(atPath: destURL.path)
            let size = (attrs?[.size] as? Int64) ?? 0
            let duration = (try? AVAudioPlayer(contentsOf: destURL).duration) ?? song.duration

            localEntries[song.id] = LocalDownloadEntry(
                songID: song.id,
                filename: filename,
                fileSizeBytes: size,
                duration: duration
            )
            saveLocalIndex()
            downloadStates[song.id] = .downloaded
        } catch {
            downloadStates[song.id] = .failed(message: "Import failed")
        }
    }

    public func removeLocalCopy(songID: String) {
        if currentPlayingSong?.id == songID {
            stopLocalPlayback()
        }
        if let entry = localEntries[songID] {
            let fileURL = localDownloadsDirectory.appendingPathComponent(entry.filename)
            try? fileManager.removeItem(at: fileURL)
            localEntries.removeValue(forKey: songID)
            saveLocalIndex()
        }
        downloadStates[songID] = .notDownloaded
        upNextQueue.removeAll { $0.id == songID }
    }

    public func playFromDownloads(song: SongMetadata, in library: MusicLibraryFolder) {
        let localOnlySongs = library.songs.filter { isDownloaded(songID: $0.id) }
        guard let entry = localEntries[song.id] else { return }

        let fileURL = localDownloadsDirectory.appendingPathComponent(entry.filename)
        do {
            #if os(iOS)
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, options: [])
            try session.setActive(true)
            #endif
            let audioPlayer = try AVAudioPlayer(contentsOf: fileURL)
            audioPlayer.delegate = self
            audioPlayer.prepareToPlay()
            audioPlayer.play()

            player = audioPlayer
            currentPlayingSong = song
            currentLocalLibraryName = library.name
            isLocalPlaying = true

            if let idx = localOnlySongs.firstIndex(where: { $0.id == song.id }) {
                let tail = Array(localOnlySongs.suffix(from: idx + 1))
                let head = Array(localOnlySongs.prefix(idx))
                upNextQueue = tail + head
            } else {
                upNextQueue = localOnlySongs
            }
            pushLocalNowPlaying(song: song, duration: audioPlayer.duration)
            startLocalPositionTimer()
        } catch {
            statusMessage = "Local playback failed: \(error.localizedDescription)"
        }
    }

    public func toggleLocalPlayPause() {
        guard let player, let song = currentPlayingSong else { return }
        if player.isPlaying {
            player.pause()
            isLocalPlaying = false
        } else {
            player.play()
            isLocalPlaying = true
        }
        pushLocalNowPlaying(song: song, duration: player.duration)
    }

    public func playNextInLocalQueue() {
        guard !upNextQueue.isEmpty,
              let libName = currentLocalLibraryName,
              let lib = libraries.first(where: { $0.name == libName }) else { return }
        let nextSong = upNextQueue.removeFirst()
        playFromDownloads(song: nextSong, in: lib)
    }

    public func seekLocal(to time: TimeInterval) {
        guard let player, let song = currentPlayingSong else { return }
        let clamped = max(0, min(time, player.duration))
        player.currentTime = clamped
        localPosition = clamped
        pushLocalNowPlaying(song: song, duration: player.duration)
    }

    public func playPreviousInLocalQueue() {
        guard let libName = currentLocalLibraryName,
              let lib = libraries.first(where: { $0.name == libName }),
              let current = currentPlayingSong else { return }
        let localOnly = lib.songs.filter { isDownloaded(songID: $0.id) }
        guard let idx = localOnly.firstIndex(where: { $0.id == current.id }), !localOnly.isEmpty else { return }
        let prevIdx = (idx - 1 + localOnly.count) % localOnly.count
        playFromDownloads(song: localOnly[prevIdx], in: lib)
    }

    public func stopLocalPlayback() {
        positionTimer?.invalidate()
        positionTimer = nil
        player?.stop()
        player = nil
        currentPlayingSong = nil
        isLocalPlaying = false
        localPosition = 0
        localDuration = 0
    }

    nonisolated public func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in
            if flag && !self.upNextQueue.isEmpty {
                self.playNextInLocalQueue()
            } else {
                self.isLocalPlaying = false
                self.positionTimer?.invalidate()
                self.positionTimer = nil
            }
        }
    }

    private func startLocalPositionTimer() {
        positionTimer?.invalidate()
        positionTimer = Timer.scheduledTimer(withTimeInterval: 0.8, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, let player = self.player, let song = self.currentPlayingSong else { return }
                self.localPosition = player.currentTime
                self.localDuration = player.duration
                if player.isPlaying {
                    self.pushLocalNowPlaying(song: song, duration: player.duration)
                }
            }
        }
    }

    private func pushLocalNowPlaying(song: SongMetadata, duration: TimeInterval) {
        let elapsed = player?.currentTime ?? 0
        localPosition = elapsed
        localDuration = duration

        if artworkCache[song.id] == nil && !artworkInFlight.contains(song.id) {
            artworkInFlight.insert(song.id)
            let localURL = localEntries[song.id].map { localDownloadsDirectory.appendingPathComponent($0.filename) }
            let remoteURLString = song.artworkURL
            let songID = song.id
            Task {
                var artData: Data?
                if let localURL {
                    artData = await Self.extractEmbeddedArtwork(from: localURL)
                }
                if artData == nil, let remoteURLString, let remoteURL = URL(string: remoteURLString) {
                    artData = try? await URLSession.shared.data(from: remoteURL).0
                }
                await MainActor.run {
                    self.artworkInFlight.remove(songID)
                    if let artData, !artData.isEmpty {
                        self.artworkCache[songID] = artData
                        if self.currentPlayingSong?.id == songID {
                            self.pushLocalNowPlaying(song: song, duration: duration)
                        }
                    }
                }
            }
        }

        let cachedArt = artworkCache[song.id]
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: song.title,
            MPMediaItemPropertyArtist: song.artist,
            MPMediaItemPropertyAlbumTitle: currentLocalLibraryName ?? song.album,
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: elapsed,
            MPNowPlayingInfoPropertyPlaybackRate: isLocalPlaying ? 1.0 : 0.0,
        ]
        if let cachedArt, let mpArtwork = Self.makeArtwork(from: cachedArt) {
            info[MPMediaItemPropertyArtwork] = mpArtwork
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info

        onLocalSnapshotUpdated?(NowPlayingSnapshot(
            title: song.title,
            artist: song.artist,
            album: currentLocalLibraryName ?? song.album,
            artworkURL: song.artworkURL,
            artworkJPEG: cachedArt,
            isPlaying: isLocalPlaying,
            position: elapsed,
            duration: duration
        ))
    }

    nonisolated private static func extractEmbeddedArtwork(from fileURL: URL) async -> Data? {
        let asset = AVURLAsset(url: fileURL)
        guard let metadata = try? await asset.load(.commonMetadata) else { return nil }
        for item in metadata where item.commonKey == .commonKeyArtwork {
            if let data = try? await item.load(.dataValue), !data.isEmpty {
                return data
            }
        }
        return nil
    }

    nonisolated private static func makeArtwork(from data: Data) -> MPMediaItemArtwork? {
        #if canImport(UIKit)
        guard let image = UIImage(data: data) else { return nil }
        return MPMediaItemArtwork(boundsSize: image.size) { _ in image }
        #elseif canImport(AppKit)
        guard let image = NSImage(data: data) else { return nil }
        return MPMediaItemArtwork(boundsSize: image.size) { _ in image }
        #else
        return nil
        #endif
    }

    private func updateMetadataAcrossLibraries(
        songID: String,
        title: String?,
        artist: String?,
        duration: TimeInterval?
    ) {
        var didUpdate = false

        for lib in libraries {
            var songs = lib.songs
            guard let idx = songs.firstIndex(where: { $0.id == songID }) else { continue }
            var changed = false

            if let newTitle = title?.trimmingCharacters(in: .whitespacesAndNewlines), !newTitle.isEmpty {
                let lower = songs[idx].title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                if lower.isEmpty || lower == "unknown song" || lower == "untitled" {
                    songs[idx].title = newTitle
                    changed = true
                }
            }
            if let newArtist = artist?.trimmingCharacters(in: .whitespacesAndNewlines), !newArtist.isEmpty {
                let lower = songs[idx].artist.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                if lower.isEmpty || lower == "unknown artist" {
                    songs[idx].artist = newArtist
                    changed = true
                }
            }
            if let newDuration = duration, newDuration > 0, songs[idx].duration <= 0 {
                songs[idx].duration = newDuration
                changed = true
            }

            if changed {
                try? writeLibraryDocument(name: lib.name, songs: songs)
                didUpdate = true
            }
        }

        if didUpdate {
            refreshLibraries()
        }
    }

    private func loadLocalIndex() {
        guard let data = try? Data(contentsOf: localIndexURL),
              let decoded = try? JSONDecoder().decode([String: LocalDownloadEntry].self, from: data) else {
            return
        }
        localEntries = decoded.filter { _, entry in
            fileManager.fileExists(atPath: localDownloadsDirectory.appendingPathComponent(entry.filename).path)
        }
        syncDownloadStates()
    }

    private func saveLocalIndex() {
        guard let data = try? JSONEncoder().encode(localEntries) else { return }
        var target = localIndexURL
        try? data.write(to: target, options: .atomic)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? target.setResourceValues(values)
        onDownloadedIDsChanged?(Array(localEntries.keys))
    }

    private func syncDownloadStates() {
        for (songID, _) in localEntries {
            downloadStates[songID] = .downloaded
        }
    }
}
