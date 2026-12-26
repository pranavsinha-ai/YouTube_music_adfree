import Foundation

public struct SongMetadata: Codable, Identifiable, Sendable, Equatable, Hashable {
    public let id: String
    public var title: String
    public var artist: String
    public var album: String
    public var url: String
    public var audioURL: String?
    public var artworkURL: String?
    public var duration: TimeInterval
    public var addedAt: Date

    public init(
        id: String? = nil,
        title: String,
        artist: String = "Unknown Artist",
        album: String = "",
        url: String,
        audioURL: String? = nil,
        artworkURL: String? = nil,
        duration: TimeInterval = 0,
        addedAt: Date = Date()
    ) {
        self.id = id ?? Self.deriveUniqueID(from: url, title: title)
        self.title = title
        self.artist = artist
        self.album = album
        self.url = url
        self.audioURL = audioURL
        self.artworkURL = artworkURL
        self.duration = duration
        self.addedAt = addedAt
    }

    public var formattedDuration: String {
        guard duration > 0 else { return "--:--" }
        let total = Int(duration.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    public static func deriveUniqueID(from urlString: String, title: String) -> String {
        if let components = URLComponents(string: urlString),
           let v = components.queryItems?.first(where: { $0.name == "v" })?.value,
           !v.isEmpty {
            return v
        }
        let cleaned = urlString.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let basis = cleaned.isEmpty ? title.lowercased() : cleaned
        var hash: UInt64 = 14695981039346656037
        for byte in basis.utf8 {
            hash ^= UInt64(byte)
            hash &*= 1099511628211
        }
        return String(format: "song_%016llx", hash)
    }
}

public struct MusicLibraryFolder: Identifiable, Sendable, Equatable {
    public let id: String
    public var name: String
    public var folderURL: URL
    public var songs: [SongMetadata]

    public init(name: String, folderURL: URL, songs: [SongMetadata]) {
        self.id = name
        self.name = name
        self.folderURL = folderURL
        self.songs = songs
    }

    public var symbolName: String {
        let lower = name.lowercased()
        if lower.contains("heartbreak") || lower.contains("breakup") || lower.contains("sad") || lower.contains("cry") || lower.contains("alone") {
            return "heart.slash.fill"
        }
        if lower.contains("love") || lower.contains("roman") || lower.contains("heart") || lower.contains("liked") {
            return "heart.fill"
        }
        if lower.contains("gym") || lower.contains("workout") || lower.contains("run") || lower.contains("fitness") || lower.contains("pump") {
            return "figure.run"
        }
        if lower.contains("chill") || lower.contains("relax") || lower.contains("calm") || lower.contains("lofi") || lower.contains("lo-fi") {
            return "cup.and.saucer.fill"
        }
        if lower.contains("sleep") || lower.contains("night") || lower.contains("midnight") || lower.contains("dream") {
            return "moon.stars.fill"
        }
        if lower.contains("party") || lower.contains("dance") || lower.contains("club") || lower.contains("dj") || lower.contains("bass") {
            return "sparkles"
        }
        if lower.contains("drive") || lower.contains("road") || lower.contains("car") || lower.contains("travel") {
            return "car.fill"
        }
        if lower.contains("focus") || lower.contains("study") || lower.contains("work") || lower.contains("coding") {
            return "brain.head.profile"
        }
        if lower.contains("rock") || lower.contains("metal") || lower.contains("guitar") || lower.contains("punk") {
            return "guitars.fill"
        }
        if lower.contains("rap") || lower.contains("hip hop") || lower.contains("hiphop") || lower.contains("beat") {
            return "waveform"
        }
        if lower.contains("bollywood") || lower.contains("hindi") || lower.contains("punjabi") || lower.contains("desi") || lower.contains("indian") {
            return "music.quarternote.3"
        }
        if lower.contains("podcast") || lower.contains("talk") || lower.contains("story") {
            return "mic.fill"
        }
        if lower.contains("classic") || lower.contains("piano") || lower.contains("jazz") || lower.contains("instrumental") {
            return "pianokeys"
        }
        if lower.contains("morning") || lower.contains("sun") || lower.contains("happy") || lower.contains("vibe") {
            return "sun.max.fill"
        }
        if lower.contains("rain") || lower.contains("monsoon") {
            return "cloud.rain.fill"
        }
        return "music.note.list"
    }
}

public enum SongDownloadState: Sendable, Equatable {
    case notDownloaded
    case queued
    case downloading(progress: Double)
    case downloaded
    case failed(message: String)

    public var label: String {
        switch self {
        case .notDownloaded: return "Not Downloaded"
        case .queued: return "Queued"
        case .downloading(let p): return "Downloading \(Int(p * 100))%"
        case .downloaded: return "Downloaded"
        case .failed(let msg): return msg
        }
    }

    public var isDownloaded: Bool {
        if case .downloaded = self { return true }
        return false
    }
}

public struct LocalDownloadEntry: Codable, Sendable, Equatable {
    public let songID: String
    public var filename: String
    public var fileSizeBytes: Int64
    public var duration: TimeInterval
    public var downloadedAt: Date

    public init(
        songID: String,
        filename: String,
        fileSizeBytes: Int64,
        duration: TimeInterval = 0,
        downloadedAt: Date = Date()
    ) {
        self.songID = songID
        self.filename = filename
        self.fileSizeBytes = fileSizeBytes
        self.duration = duration
        self.downloadedAt = downloadedAt
    }

    public var formattedSize: String {
        ByteCountFormatter.string(fromByteCount: fileSizeBytes, countStyle: .file)
    }
}
