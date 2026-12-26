import AVFoundation
import Foundation
import WatchConnectivity

@MainActor
final class WatchPlaybackStore: NSObject, ObservableObject, WCSessionDelegate {
    @Published var snapshot = NowPlayingSnapshot()
    @Published var isPhoneReachable = false
    @Published var offlineTracks: [URL] = []
    @Published var libraries: [WatchLibrarySummary] = []

    var allSongs: [WatchSongItem] {
        libraries.flatMap(\.songs)
    }

    private var session: WCSession?
    private var localPlayer: AVAudioPlayer?

    private var watchOfflineDir: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = docs.appendingPathComponent("OfflineAudio", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    override init() {
        super.init()
        loadOfflineTracks()
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        session.delegate = self
        session.activate()
        self.session = session
    }

    func loadOfflineTracks() {
        let fm = FileManager.default
        let files = (try? fm.contentsOfDirectory(at: watchOfflineDir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
        offlineTracks = files.filter { ["m4a", "mp3", "wav"].contains($0.pathExtension.lowercased()) }
    }

    func playOfflineTrack(_ url: URL) {
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
            try AVAudioSession.sharedInstance().setActive(true)
            let p = try AVAudioPlayer(contentsOf: url)
            p.prepareToPlay()
            p.play()
            localPlayer = p
        } catch {
        }
    }

    func send(command: String, playlistURL: String? = nil, query: String? = nil, song: WatchSongItem? = nil) {
        guard let session, session.isReachable else { return }
        var payload: [String: Any] = [WatchCommandKeys.command: command]
        if let playlistURL {
            payload[WatchCommandKeys.playlistURL] = playlistURL
        }
        if let query {
            payload[WatchCommandKeys.query] = query
        }
        if let song {
            payload[WatchCommandKeys.songURL] = song.url
            payload[WatchCommandKeys.songID] = song.id
        }
        session.sendMessage(payload, replyHandler: nil, errorHandler: nil)
    }

    private func apply(dictionary: [String: Any]) {
        if let updated = NowPlayingSnapshot(dictionary: dictionary) {
            snapshot = updated
        }
        if let libData = dictionary[WatchCommandKeys.librariesData] as? Data,
           let decoded = try? JSONDecoder().decode([WatchLibrarySummary].self, from: libData) {
            libraries = decoded
        }
    }

    nonisolated func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: Error?
    ) {
        let context = session.receivedApplicationContext
        let updated = NowPlayingSnapshot(dictionary: context)
        let decodedLibs: [WatchLibrarySummary]? = (context[WatchCommandKeys.librariesData] as? Data).flatMap {
            try? JSONDecoder().decode([WatchLibrarySummary].self, from: $0)
        }
        let reachable = session.isReachable
        Task { @MainActor in
            self.isPhoneReachable = reachable
            if let updated {
                self.snapshot = updated
            }
            if let decodedLibs {
                self.libraries = decodedLibs
            }
        }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        let reachable = session.isReachable
        Task { @MainActor in
            self.isPhoneReachable = reachable
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        let updated = NowPlayingSnapshot(dictionary: message)
        let decodedLibs: [WatchLibrarySummary]? = (message[WatchCommandKeys.librariesData] as? Data).flatMap {
            try? JSONDecoder().decode([WatchLibrarySummary].self, from: $0)
        }
        Task { @MainActor in
            if let updated { self.snapshot = updated }
            if let decodedLibs { self.libraries = decodedLibs }
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        let updated = NowPlayingSnapshot(dictionary: applicationContext)
        let decodedLibs: [WatchLibrarySummary]? = (applicationContext[WatchCommandKeys.librariesData] as? Data).flatMap {
            try? JSONDecoder().decode([WatchLibrarySummary].self, from: $0)
        }
        Task { @MainActor in
            if let updated { self.snapshot = updated }
            if let decodedLibs { self.libraries = decodedLibs }
        }
    }

    nonisolated func session(_ session: WCSession, didReceive file: WCSessionFile) {
        let fm = FileManager.default
        let docs = fm.urls(for: .documentDirectory, in: .userDomainMask).first ?? fm.temporaryDirectory
        let dir = docs.appendingPathComponent("OfflineAudio", isDirectory: true)
        if !fm.fileExists(atPath: dir.path) {
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        let name = (file.metadata?["filename"] as? String) ?? file.fileURL.lastPathComponent
        let dest = dir.appendingPathComponent(name)
        try? fm.removeItem(at: dest)
        try? fm.copyItem(at: file.fileURL, to: dest)
        Task { @MainActor in
            self.loadOfflineTracks()
        }
    }
}
