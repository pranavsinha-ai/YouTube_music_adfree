import Foundation
import WatchConnectivity

@MainActor
public final class WatchSessionBridge: NSObject, ObservableObject, WCSessionDelegate {
    public var onCommand: ((String, String?, String?) -> Void)?

    private var session: WCSession?
    private var latestSnapshot = NowPlayingSnapshot()
    private var latestLibrariesData: Data?

    public override init() {
        super.init()
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        session.delegate = self
        session.activate()
        self.session = session
    }

    public func transferAudioFile(url: URL, title: String, artist: String, songID: String) {
        guard let session, session.activationState == .activated else { return }
        session.transferFile(url, metadata: [
            "songID": songID,
            "title": title,
            "artist": artist,
            "filename": url.lastPathComponent,
        ])
    }

    public func publishLibraries(_ libraries: [MusicLibraryFolder]) {
        let summaries = libraries.map { lib in
            WatchLibrarySummary(
                name: lib.name,
                symbolName: lib.symbolName,
                songs: lib.songs.map {
                    WatchSongItem(id: $0.id, title: $0.title, artist: $0.artist, url: $0.url, libraryName: lib.name)
                }
            )
        }
        guard let encoded = try? JSONEncoder().encode(summaries) else { return }
        latestLibrariesData = encoded
        guard let session, session.activationState == .activated else { return }
        var payload = latestSnapshot.dictionaryRepresentation
        payload[WatchCommandKeys.librariesData] = encoded
        try? session.updateApplicationContext(payload)
    }

    public func publish(snapshot: NowPlayingSnapshot) {
        latestSnapshot = snapshot
        guard let session, session.activationState == .activated else { return }

        var payload = snapshot.dictionaryRepresentation
        if let latestLibrariesData {
            payload[WatchCommandKeys.librariesData] = latestLibrariesData
        }
        try? session.updateApplicationContext(payload)

        if session.isReachable {
            session.sendMessage(snapshot.dictionaryRepresentation, replyHandler: nil, errorHandler: nil)
        }
    }

    nonisolated public func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: Error?
    ) {
        if activationState == .activated {
            Task { @MainActor in
                self.publish(snapshot: self.latestSnapshot)
            }
        }
    }

    nonisolated public func sessionDidBecomeInactive(_ session: WCSession) {}

    nonisolated public func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }

    nonisolated public func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        guard let command = message[WatchCommandKeys.command] as? String else { return }
        let payload = (message[WatchCommandKeys.playlistURL] as? String)
            ?? (message[WatchCommandKeys.songURL] as? String)
            ?? (message[WatchCommandKeys.query] as? String)
        let songID = message[WatchCommandKeys.songID] as? String
        Task { @MainActor in
            self.onCommand?(command, payload, songID)
        }
    }
}
