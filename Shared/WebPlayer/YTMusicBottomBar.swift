import SwiftUI

public enum YTMusicTab: String, CaseIterable, Identifiable {
    case home
    case search
    case library
    case downloads

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .home: return "Home"
        case .search: return "Search"
        case .library: return "Library"
        case .downloads: return "Downloads"
        }
    }

    public func iconName(isSelected: Bool) -> String {
        switch self {
        case .home: return isSelected ? "house.fill" : "house"
        case .search: return "magnifyingglass"
        case .library: return isSelected ? "bookmark.fill" : "bookmark"
        case .downloads: return isSelected ? "arrow.down.circle.fill" : "arrow.down.circle"
        }
    }
}

public enum YTPlayerPanelTab: String, CaseIterable, Identifiable {
    case upNext
    case lyrics
    case comments
    case related

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .upNext: return "Up next"
        case .lyrics: return "Lyrics"
        case .comments: return "Comments"
        case .related: return "Related"
        }
    }

    public func iconName(isSelected: Bool) -> String {
        switch self {
        case .upNext: return isSelected ? "list.bullet.rectangle.fill" : "list.bullet.rectangle"
        case .lyrics: return isSelected ? "quote.bubble.fill" : "quote.bubble"
        case .comments: return isSelected ? "bubble.left.and.bubble.right.fill" : "bubble.left.and.bubble.right"
        case .related: return isSelected ? "music.note.list" : "music.note.list"
        }
    }
}

public struct YTMusicBottomBar: View {
    @Binding public var selectedTab: YTMusicTab
    @Binding public var selectedPlayerTab: YTPlayerPanelTab?
    public var isPlayerOpen: Bool
    public var onSelectNav: (YTMusicTab) -> Void
    public var onSelectPlayerTab: (YTPlayerPanelTab) -> Void

    public init(
        selectedTab: Binding<YTMusicTab>,
        selectedPlayerTab: Binding<YTPlayerPanelTab?>,
        isPlayerOpen: Bool,
        onSelectNav: @escaping (YTMusicTab) -> Void,
        onSelectPlayerTab: @escaping (YTPlayerPanelTab) -> Void
    ) {
        self._selectedTab = selectedTab
        self._selectedPlayerTab = selectedPlayerTab
        self.isPlayerOpen = isPlayerOpen
        self.onSelectNav = onSelectNav
        self.onSelectPlayerTab = onSelectPlayerTab
    }

    public var body: some View {
        HStack(spacing: 4) {
            if isPlayerOpen {
                ForEach(YTPlayerPanelTab.allCases) { tab in
                    pillItem(
                        title: tab.title,
                        icon: tab.iconName(isSelected: selectedPlayerTab == tab),
                        isSelected: selectedPlayerTab == tab
                    ) {
                        onSelectPlayerTab(tab)
                    }
                }
            } else {
                ForEach(YTMusicTab.allCases) { tab in
                    pillItem(
                        title: tab.title,
                        icon: tab.iconName(isSelected: selectedTab == tab),
                        isSelected: selectedTab == tab
                    ) {
                        if tab != .downloads {
                            withAnimation(.snappy(duration: 0.22)) {
                                selectedTab = tab
                            }
                        }
                        onSelectNav(tab)
                    }
                }
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 6)
        .background {
            Capsule(style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay {
                    Capsule(style: .continuous)
                        .fill(Color.black.opacity(0.45))
                }
                .overlay {
                    Capsule(style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                colors: [Color.white.opacity(0.28), Color.white.opacity(0.08)],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 0.8
                        )
                }
                .shadow(color: .black.opacity(0.45), radius: 18, x: 0, y: 8)
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 6)
        .animation(.snappy(duration: 0.25), value: isPlayerOpen)
    }

    @ViewBuilder
    private func pillItem(
        title: String,
        icon: String,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: icon)
                    .font(.system(size: 18, weight: isSelected ? .semibold : .regular))
                Text(title)
                    .font(.system(size: 10, weight: isSelected ? .semibold : .medium))
                    .lineLimit(1)
            }
            .foregroundStyle(isSelected ? Color(red: 0.25, green: 0.65, blue: 1.0) : Color.white.opacity(0.86))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background {
                if isSelected {
                    Capsule(style: .continuous)
                        .fill(Color.white.opacity(0.14))
                }
            }
        }
        .buttonStyle(.plain)
    }
}
