import Foundation

public struct FilterListSource: Sendable, Identifiable {
    public let id: String
    public let name: String
    public let url: URL

    public init(id: String, name: String, url: URL) {
        self.id = id
        self.name = name
        self.url = url
    }
}

public enum DefaultFilterLists {
    public static let remoteSources: [FilterListSource] = [
        FilterListSource(
            id: "shields.youtube",
            name: "uBlock YouTube Quick Fixes",
            url: URL(string: "https://raw.githubusercontent.com/uBlockOrigin/uAssets/master/filters/quick-fixes.txt")!
        ),
        FilterListSource(
            id: "shields.privacy",
            name: "EasyPrivacy",
            url: URL(string: "https://easylist.to/easylist/easyprivacy.txt")!
        ),
        FilterListSource(
            id: "shields.core",
            name: "EasyList",
            url: URL(string: "https://easylist.to/easylist/easylist.txt")!
        ),
    ]

    public static let bundledYouTubeRules: String = """
    ! YTMusicShield built-in rules (Phase 1 verified endpoints)
    ||doubleclick.net^
    ||googlesyndication.com^
    ||googleadservices.com^
    ||google-analytics.com^
    ||youtube.com/pagead/
    ||youtube.com/ptracking
    ||youtube.com/api/stats/ads
    ||youtube.com/api/stats/qoe
    ||youtube.com/youtubei/v1/player/ad_break
    ||youtube.com/get_video_info?*adformat=
    ||music.youtube.com/pagead/
    ||music.youtube.com/ptracking
    ||music.youtube.com/api/stats/ads
    ||music.youtube.com/api/stats/qoe
    ||music.youtube.com/youtubei/v1/player/ad_break
    ||googlevideo.com/videoplayback*&oad=
    ||googlevideo.com/videoplayback*&ctier=L
    ||adservice.google.com^
    ||static.doubleclick.net^
    ||tpc.googlesyndication.com^
    """
}
