import Foundation
import WebKit
import AdblockRust

@MainActor
public final class AdblockRuleStore {
    public static let shared = AdblockRuleStore()

    private let store = WKContentRuleListStore.default()
    private let maxLinesPerChunk = 15_000

    public init() {}

    public var engineVersion: String {
        guard let cStr = adblock_bridge_version() else { return "adblock-rust (unknown)" }
        return String(cString: cStr)
    }

    nonisolated public static func convertToWebKitJSON(rulesText: String) -> String {
        rulesText.withCString { cPtr in
            guard let outPtr = adblock_bridge_convert_rules(cPtr) else {
                return #"[{"trigger":{"url-filter":"^https://adblock-noop\\.invalid/$"},"action":{"type":"ignore-previous-rules"}}]"#
            }
            defer { adblock_bridge_free_string(outPtr) }
            return String(cString: outPtr)
        }
    }

    public func loadBundledRuleList() async -> WKContentRuleList? {
        let json = await Task.detached(priority: .userInitiated) {
            Self.convertToWebKitJSON(rulesText: DefaultFilterLists.bundledYouTubeRules)
        }.value
        return await compile(identifier: "com.psr.ytmusic.shields.bundled", json: json)
    }

    public func loadAndRefreshRuleLists() async -> [WKContentRuleList] {
        var compiled: [WKContentRuleList] = []

        if let bundled = await loadBundledRuleList() {
            compiled.append(bundled)
        }

        let refreshed = await FilterListUpdater.shared.refreshIfNeeded()
        for source in DefaultFilterLists.remoteSources {
            guard let text = refreshed[source.id], !text.isEmpty else { continue }
            let lines = text.split(separator: "\n", omittingEmptySubsequences: true)
            let chunk = lines.prefix(maxLinesPerChunk).joined(separator: "\n")
            let json = await Task.detached(priority: .utility) {
                Self.convertToWebKitJSON(rulesText: chunk)
            }.value
            if let list = await compile(identifier: "com.psr.ytmusic.\(source.id)", json: json) {
                compiled.append(list)
            }
        }

        return compiled
    }

    private func compile(identifier: String, json: String) async -> WKContentRuleList? {
        await withCheckedContinuation { continuation in
            store?.compileContentRuleList(forIdentifier: identifier, encodedContentRuleList: json) { ruleList, error in
                if let error {
                    print("[AdblockRuleStore] Failed to compile \(identifier): \(error.localizedDescription)")
                }
                continuation.resume(returning: ruleList)
            }
        }
    }
}
