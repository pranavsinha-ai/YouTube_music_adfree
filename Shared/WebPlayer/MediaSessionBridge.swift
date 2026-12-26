import Combine
import Foundation
import MediaPlayer
import WebKit

#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

@MainActor
public final class MediaSessionBridge: NSObject, ObservableObject, WKScriptMessageHandler {
    public static let messageHandlerName = "mediaSessionBridge"

    public weak var webView: WKWebView?
    public var onSnapshotUpdated: ((NowPlayingSnapshot) -> Void)?
    public var onRemoteAction: ((String, Double?) -> Bool)?

    @Published public private(set) var snapshot = NowPlayingSnapshot()
    private var lastArtworkURL: String?
    private var commandsRegistered = false

    public override init() {
        super.init()
        registerRemoteCommands()
    }

    public func userContentController(
        _ userContentController: WKUserContentController,
        didReceive message: WKScriptMessage
    ) {
        guard message.name == Self.messageHandlerName,
              let body = message.body as? [String: Any],
              let type = body["type"] as? String else { return }

        switch type {
        case "metadata":
            snapshot.title = (body["title"] as? String) ?? snapshot.title
            snapshot.artist = (body["artist"] as? String) ?? snapshot.artist
            snapshot.album = (body["album"] as? String) ?? snapshot.album
            if let artURL = body["artworkURL"] as? String, !artURL.isEmpty, artURL != lastArtworkURL {
                lastArtworkURL = artURL
                snapshot.artworkURL = artURL
                fetchArtwork(from: artURL)
            }
            snapshot.timestamp = Date().timeIntervalSince1970
            pushNowPlayingInfo()

        case "playbackState":
            let state = (body["playbackState"] as? String) ?? "none"
            snapshot.isPlaying = (state == "playing")
            snapshot.timestamp = Date().timeIntervalSince1970
            pushNowPlayingInfo()

        case "positionState":
            if let duration = body["duration"] as? Double, duration.isFinite {
                snapshot.duration = duration
            }
            if let position = body["position"] as? Double, position.isFinite {
                snapshot.position = position
            }
            if let rate = body["playbackRate"] as? Double, rate.isFinite {
                snapshot.isPlaying = rate > 0
            }
            snapshot.timestamp = Date().timeIntervalSince1970
            pushNowPlayingInfo()

        default:
            break
        }
    }

    public func sendRemoteAction(_ action: String, seekTime: Double? = nil) {
        if onRemoteAction?(action, seekTime) == true {
            return
        }
        let js: String
        if let seekTime {
            js = "window.__ytmInvokeAction && window.__ytmInvokeAction('\(action)', { seekTime: \(seekTime) });"
        } else {
            js = "window.__ytmInvokeAction && window.__ytmInvokeAction('\(action)');"
        }
        webView?.evaluateJavaScript(js, completionHandler: nil)
    }

    private func registerRemoteCommands() {
        guard !commandsRegistered else { return }
        commandsRegistered = true

        let center = MPRemoteCommandCenter.shared()

        center.playCommand.isEnabled = true
        center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.sendRemoteAction("play") }
            return .success
        }

        center.pauseCommand.isEnabled = true
        center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.sendRemoteAction("pause") }
            return .success
        }

        center.togglePlayPauseCommand.isEnabled = true
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.sendRemoteAction(self.snapshot.isPlaying ? "pause" : "play")
            }
            return .success
        }

        center.nextTrackCommand.isEnabled = true
        center.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.sendRemoteAction("nexttrack") }
            return .success
        }

        center.previousTrackCommand.isEnabled = true
        center.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.sendRemoteAction("previoustrack") }
            return .success
        }

        center.changePlaybackPositionCommand.isEnabled = true
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let posEvent = event as? MPChangePlaybackPositionCommandEvent else {
                return .commandFailed
            }
            Task { @MainActor in
                self?.sendRemoteAction("seekto", seekTime: posEvent.positionTime)
            }
            return .success
        }
    }

    private func pushNowPlayingInfo() {
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: snapshot.title,
            MPMediaItemPropertyArtist: snapshot.artist,
            MPMediaItemPropertyAlbumTitle: snapshot.album,
            MPMediaItemPropertyPlaybackDuration: snapshot.duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: snapshot.position,
            MPNowPlayingInfoPropertyPlaybackRate: snapshot.isPlaying ? 1.0 : 0.0,
        ]

        if let data = snapshot.artworkJPEG, let artwork = Self.makeArtwork(from: data) {
            info[MPMediaItemPropertyArtwork] = artwork
        }

        let center = MPNowPlayingInfoCenter.default()
        center.nowPlayingInfo = info
        #if os(macOS)
        center.playbackState = snapshot.isPlaying ? .playing : .paused
        #endif

        onSnapshotUpdated?(snapshot)
    }

    private func fetchArtwork(from urlString: String) {
        guard let url = URL(string: urlString) else { return }
        Task {
            do {
                let (data, _) = try await URLSession.shared.data(from: url)
                await MainActor.run {
                    guard self.lastArtworkURL == urlString else { return }
                    self.snapshot.artworkJPEG = Self.compressArtwork(data)
                    self.pushNowPlayingInfo()
                }
            } catch {
            }
        }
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

    private static func compressArtwork(_ data: Data) -> Data? {
        #if canImport(UIKit)
        guard let image = UIImage(data: data) else { return data }
        return image.jpegData(compressionQuality: 0.7) ?? data
        #elseif canImport(AppKit)
        guard let image = NSImage(data: data),
              let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff) else { return data }
        return rep.representation(using: .jpeg, properties: [.compressionFactor: 0.7]) ?? data
        #else
        return data
        #endif
    }
}
