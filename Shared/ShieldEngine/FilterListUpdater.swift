import Foundation

public actor FilterListUpdater {
    public static let shared = FilterListUpdater()

    private let fileManager = FileManager.default
    private let session: URLSession
    private let ttl: TimeInterval = 60 * 60 * 24 // 24 hours

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func cacheDirectoryURL() -> URL {
        let appSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.temporaryDirectory
        let dir = appSupport
            .appendingPathComponent("YTMusicShield", isDirectory: true)
            .appendingPathComponent("Filters", isDirectory: true)
        if !fileManager.fileExists(atPath: dir.path) {
            try? fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    public func cachedText(for source: FilterListSource) -> String? {
        let url = cacheDirectoryURL().appendingPathComponent("\(source.id).txt")
        return try? String(contentsOf: url, encoding: .utf8)
    }

    @discardableResult
    public func refreshIfNeeded(
        sources: [FilterListSource] = DefaultFilterLists.remoteSources,
        force: Bool = false
    ) async -> [String: String] {
        var updated: [String: String] = [:]
        let dir = cacheDirectoryURL()

        for source in sources {
            let fileURL = dir.appendingPathComponent("\(source.id).txt")
            let etagURL = dir.appendingPathComponent("\(source.id).etag")

            if !force,
               let attrs = try? fileManager.attributesOfItem(atPath: fileURL.path),
               let modified = attrs[.modificationDate] as? Date,
               Date().timeIntervalSince(modified) < ttl,
               let existing = try? String(contentsOf: fileURL, encoding: .utf8),
               !existing.isEmpty {
                updated[source.id] = existing
                continue
            }

            var request = URLRequest(url: source.url)
            request.timeoutInterval = 20
            if !force, let etag = try? String(contentsOf: etagURL, encoding: .utf8) {
                request.setValue(etag.trimmingCharacters(in: .whitespacesAndNewlines), forHTTPHeaderField: "If-None-Match")
            }

            do {
                let (data, response) = try await session.data(for: request)
                guard let http = response as? HTTPURLResponse else { continue }

                if http.statusCode == 304,
                   let existing = try? String(contentsOf: fileURL, encoding: .utf8) {
                    try? fileManager.setAttributes([.modificationDate: Date()], ofItemAtPath: fileURL.path)
                    updated[source.id] = existing
                    continue
                }

                guard (200..<300).contains(http.statusCode),
                      let text = String(data: data, encoding: .utf8),
                      !text.isEmpty else {
                    if let fallback = try? String(contentsOf: fileURL, encoding: .utf8) {
                        updated[source.id] = fallback
                    }
                    continue
                }

                try text.write(to: fileURL, atomically: true, encoding: .utf8)
                if let etag = http.value(forHTTPHeaderField: "ETag") {
                    try? etag.write(to: etagURL, atomically: true, encoding: .utf8)
                }
                updated[source.id] = text
            } catch {
                if let fallback = try? String(contentsOf: fileURL, encoding: .utf8) {
                    updated[source.id] = fallback
                }
            }
        }

        return updated
    }
}
