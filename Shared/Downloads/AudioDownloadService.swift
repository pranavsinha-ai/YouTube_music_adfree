import Foundation
import SwiftUI

public enum AudioDownloadFormat: String, CaseIterable, Identifiable, Codable, Sendable {
    case m4a
    case mp3

    public var id: String { rawValue }
    public var displayName: String { rawValue.uppercased() }
}

public struct AudioActorRunResponse: Codable, Sendable {
    public let run_id: String
    public let status: String
    public let title: String?
    public let artist: String?
    public let album: String?
    public let duration: Double?
    public let format: String
    public let filename: String?
    public let download_url: String?
    public let error: String?
}

public struct DownloadedAudioResult: Sendable {
    public let localURL: URL
    public let filename: String
    public let fileSizeBytes: Int64
    public let title: String?
    public let artist: String?
    public let duration: Double?
    public let format: AudioDownloadFormat
}

public enum AudioDownloadError: LocalizedError, Sendable {
    case missingServerURL
    case invalidServerURL
    case invalidResponse
    case serverError(String)
    case runFailed(String)
    case timedOut
    case fileVerificationFailed

    public var errorDescription: String? {
        switch self {
        case .missingServerURL:
            return "Configure your yt-audio-actor server URL in Settings first."
        case .invalidServerURL:
            return "Invalid server URL."
        case .invalidResponse:
            return "Unexpected response from server."
        case .serverError(let msg):
            return msg
        case .runFailed(let msg):
            return msg
        case .timedOut:
            return "Extraction timed out."
        case .fileVerificationFailed:
            return "Downloaded file failed integrity check."
        }
    }
}

@MainActor
public final class AudioDownloadService: ObservableObject {
    public static let shared = AudioDownloadService()

    nonisolated public static let appGroupIdentifier = "group.com.psr.ytmusic"

    @AppStorage("com.psr.ytmusic.audioServerURL") public var serverBaseURL: String = ""
    @AppStorage("com.psr.ytmusic.audioServerAPIKey") public var apiKey: String = ""
    @AppStorage("com.psr.ytmusic.audioFormat") public var preferredFormatRaw: String = AudioDownloadFormat.m4a.rawValue

    public var preferredFormat: AudioDownloadFormat {
        get { AudioDownloadFormat(rawValue: preferredFormatRaw) ?? .m4a }
        set { preferredFormatRaw = newValue.rawValue }
    }

    public var isConfigured: Bool {
        !normalizedBaseURL.isEmpty && URL(string: normalizedBaseURL) != nil
    }

    private var normalizedBaseURL: String {
        serverBaseURL
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    }

    public init() {}

    public nonisolated static func sharedDownloadsDirectory() -> URL {
        let fm = FileManager.default
        let appSupportFallback = (fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fm.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? fm.temporaryDirectory)
            .appendingPathComponent("YTMusicShield", isDirectory: true)
            .appendingPathComponent("Downloads", isDirectory: true)

        var chosen = appSupportFallback
        #if os(iOS) || os(watchOS)
        if let groupURL = fm.containerURL(forSecurityApplicationGroupIdentifier: appGroupIdentifier) {
            let groupDir = groupURL.appendingPathComponent("Downloads", isDirectory: true)
            if (try? fm.createDirectory(at: groupDir, withIntermediateDirectories: true)) != nil {
                chosen = groupDir
            }
        }
        #endif

        if !fm.fileExists(atPath: chosen.path) {
            try? fm.createDirectory(at: chosen, withIntermediateDirectories: true)
        }
        var mutableBase = chosen
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? mutableBase.setResourceValues(values)
        return chosen
    }

    public func healthCheck() async throws -> Bool {
        guard let base = URL(string: normalizedBaseURL), !normalizedBaseURL.isEmpty else {
            throw AudioDownloadError.missingServerURL
        }
        var req = URLRequest(url: base.appendingPathComponent("health"))
        req.timeoutInterval = 8
        applyAuth(to: &req)

        let (_, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw AudioDownloadError.invalidResponse
        }
        return true
    }

    public func downloadAudio(
        from sourceURL: URL,
        format: AudioDownloadFormat? = nil,
        bitrate: String = "192",
        destinationID: String,
        onStatus: ((String) -> Void)? = nil
    ) async throws -> DownloadedAudioResult {
        guard !normalizedBaseURL.isEmpty, let base = URL(string: normalizedBaseURL) else {
            throw AudioDownloadError.missingServerURL
        }
        let chosenFormat = format ?? preferredFormat

        var createReq = URLRequest(url: base.appendingPathComponent("v1/runs"))
        createReq.httpMethod = "POST"
        createReq.setValue("application/json", forHTTPHeaderField: "Content-Type")
        createReq.timeoutInterval = 20
        applyAuth(to: &createReq)

        let body: [String: Any] = [
            "url": sourceURL.absoluteString,
            "format": chosenFormat.rawValue,
            "bitrate": bitrate,
        ]
        createReq.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (createData, createResp) = try await URLSession.shared.data(for: createReq)
        guard let createHTTP = createResp as? HTTPURLResponse, (200..<300).contains(createHTTP.statusCode) else {
            let msg = String(data: createData, encoding: .utf8) ?? "Server rejected run."
            throw AudioDownloadError.serverError(msg)
        }

        var run = try JSONDecoder().decode(AudioActorRunResponse.self, from: createData)
        onStatus?("Queued on server…")

        let pollStart = Date()
        let timeoutSeconds: TimeInterval = 300
        while run.status == "READY" || run.status == "RUNNING" {
            try Task.checkCancellation()
            if Date().timeIntervalSince(pollStart) > timeoutSeconds {
                throw AudioDownloadError.timedOut
            }
            try await Task.sleep(for: .seconds(1.5))

            var pollReq = URLRequest(url: base.appendingPathComponent("v1/runs/\(run.run_id)"))
            pollReq.timeoutInterval = 15
            applyAuth(to: &pollReq)

            let (pollData, pollResp) = try await URLSession.shared.data(for: pollReq)
            guard let pollHTTP = pollResp as? HTTPURLResponse, (200..<300).contains(pollHTTP.statusCode) else {
                throw AudioDownloadError.invalidResponse
            }
            run = try JSONDecoder().decode(AudioActorRunResponse.self, from: pollData)
            if run.status == "RUNNING" {
                onStatus?("Extracting \(chosenFormat.displayName)…")
            }
        }

        if run.status == "FAILED" {
            throw AudioDownloadError.runFailed(run.error ?? "Extraction failed on server.")
        }

        guard let remoteFilename = run.filename else {
            throw AudioDownloadError.invalidResponse
        }

        onStatus?("Downloading file…")
        let storageURL: URL
        if let dlURLString = run.download_url, let parsed = URL(string: dlURLString) {
            storageURL = parsed
        } else {
            storageURL = base.appendingPathComponent("v1/storage/\(remoteFilename)")
        }

        var dlReq = URLRequest(url: storageURL)
        dlReq.timeoutInterval = 180
        applyAuth(to: &dlReq)

        let (tempURL, dlResp) = try await URLSession.shared.download(for: dlReq)
        guard let dlHTTP = dlResp as? HTTPURLResponse, (200..<300).contains(dlHTTP.statusCode) else {
            throw AudioDownloadError.invalidResponse
        }

        let localFilename = "\(destinationID).\(chosenFormat.rawValue)"
        var destURL = Self.sharedDownloadsDirectory().appendingPathComponent(localFilename)
        let fm = FileManager.default
        if fm.fileExists(atPath: destURL.path) {
            try? fm.removeItem(at: destURL)
        }
        try fm.moveItem(at: tempURL, to: destURL)

        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? destURL.setResourceValues(values)

        let attrs = try? fm.attributesOfItem(atPath: destURL.path)
        let size = (attrs?[.size] as? Int64) ?? 0
        guard size > 0 else {
            try? fm.removeItem(at: destURL)
            throw AudioDownloadError.fileVerificationFailed
        }

        Task.detached { [base, remoteFilename, apiKey = self.apiKey] in
            var delReq = URLRequest(url: base.appendingPathComponent("v1/storage/\(remoteFilename)"))
            delReq.httpMethod = "DELETE"
            if !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                delReq.setValue(apiKey.trimmingCharacters(in: .whitespacesAndNewlines), forHTTPHeaderField: "X-API-Key")
            }
            _ = try? await URLSession.shared.data(for: delReq)
        }

        return DownloadedAudioResult(
            localURL: destURL,
            filename: localFilename,
            fileSizeBytes: size,
            title: run.title,
            artist: run.artist,
            duration: run.duration,
            format: chosenFormat
        )
    }

    private func applyAuth(to request: inout URLRequest) {
        let trimmed = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            request.setValue(trimmed, forHTTPHeaderField: "X-API-Key")
        }
    }
}
