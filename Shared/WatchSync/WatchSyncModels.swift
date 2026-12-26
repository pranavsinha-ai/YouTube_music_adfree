import Foundation

public struct NowPlayingSnapshot: Codable, Sendable, Equatable {
    public var title: String
    public var artist: String
    public var album: String
    public var artworkURL: String?
    public var artworkJPEG: Data?
    public var isPlaying: Bool
    public var position: TimeInterval
    public var duration: TimeInterval
    public var timestamp: TimeInterval

    public init(
        title: String = "YouTube Music",
        artist: String = "Not Playing",
        album: String = "",
        artworkURL: String? = nil,
        artworkJPEG: Data? = nil,
        isPlaying: Bool = false,
        position: TimeInterval = 0,
        duration: TimeInterval = 0,
        timestamp: TimeInterval = Date().timeIntervalSince1970
    ) {
        self.title = title
        self.artist = artist
        self.album = album
        self.artworkURL = artworkURL
        self.artworkJPEG = artworkJPEG
        self.isPlaying = isPlaying
        self.position = position
        self.duration = duration
        self.timestamp = timestamp
    }

    public var dictionaryRepresentation: [String: Any] {
        var dict: [String: Any] = [
            "title": title,
            "artist": artist,
            "album": album,
            "isPlaying": isPlaying,
            "position": position,
            "duration": duration,
            "timestamp": timestamp,
        ]
        if let artworkURL { dict["artworkURL"] = artworkURL }
        if let artworkJPEG { dict["artworkJPEG"] = artworkJPEG }
        return dict
    }

    public init?(dictionary: [String: Any]) {
        guard let title = dictionary["title"] as? String else { return nil }
        self.title = title
        self.artist = (dictionary["artist"] as? String) ?? ""
        self.album = (dictionary["album"] as? String) ?? ""
        self.artworkURL = dictionary["artworkURL"] as? String
        self.artworkJPEG = dictionary["artworkJPEG"] as? Data
        self.isPlaying = (dictionary["isPlaying"] as? Bool) ?? false
        self.position = (dictionary["position"] as? Double) ?? 0
        self.duration = (dictionary["duration"] as? Double) ?? 0
        self.timestamp = (dictionary["timestamp"] as? Double) ?? Date().timeIntervalSince1970
    }
}

public struct WatchPresetPlaylist: Identifiable, Sendable {
    public let id: String
    public let title: String
    public let icon: String
    public let urlString: String

    public static let defaults: [WatchPresetPlaylist] = [
        WatchPresetPlaylist(id: "home", title: "Home Mix", icon: "sparkles", urlString: "https://music.youtube.com/"),
        WatchPresetPlaylist(id: "liked", title: "Liked Music", icon: "heart.fill", urlString: "https://music.youtube.com/playlist?list=LM"),
        WatchPresetPlaylist(id: "explore", title: "Explore", icon: "safari.fill", urlString: "https://music.youtube.com/explore"),
        WatchPresetPlaylist(id: "library", title: "Library", icon: "music.note.list", urlString: "https://music.youtube.com/library"),
    ]
}

public struct WatchSongItem: Codable, Identifiable, Sendable, Equatable {
    public let id: String
    public let title: String
    public let artist: String
    public let url: String
    public let libraryName: String

    public init(id: String, title: String, artist: String, url: String, libraryName: String) {
        self.id = id
        self.title = title
        self.artist = artist
        self.url = url
        self.libraryName = libraryName
    }
}

public struct WatchLibrarySummary: Codable, Identifiable, Sendable, Equatable {
    public let id: String
    public let name: String
    public let symbolName: String
    public let songs: [WatchSongItem]

    public init(name: String, symbolName: String, songs: [WatchSongItem]) {
        self.id = name
        self.name = name
        self.symbolName = symbolName
        self.songs = songs
    }
}

public enum WatchCommandKeys {
    public static let command = "command"
    public static let playlistURL = "playlistURL"
    public static let query = "query"
    public static let songURL = "songURL"
    public static let songID = "songID"
    public static let librariesData = "librariesData"
    public static let play = "play"
    public static let pause = "pause"
    public static let toggle = "toggle"
    public static let next = "next"
    public static let previous = "previous"
    public static let openPlaylist = "openPlaylist"
    public static let search = "search"
    public static let playSong = "playSong"
}
