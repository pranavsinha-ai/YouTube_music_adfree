import SwiftUI

#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

public struct NowPlayingOverlayView: View {
    public let snapshot: NowPlayingSnapshot
    @Binding public var activePanelTab: YTPlayerPanelTab?
    public let panelItems: [PlayerPanelItem]
    public let panelText: String
    public let isLoadingPanel: Bool

    public var onClosePlayer: () -> Void
    public var onOpenMenu: () -> Void
    public var onTogglePlay: () -> Void
    public var onNext: () -> Void
    public var onPrevious: () -> Void
    public var onShuffle: () -> Void
    public var onRepeat: () -> Void
    public var onSeek: (Double) -> Void
    public var onSelectQueueItem: (Int) -> Void

    @State private var isScrubbing = false
    @State private var scrubPosition: Double = 0
    @State private var shuffleActive = false
    @State private var repeatActive = false

    public init(
        snapshot: NowPlayingSnapshot,
        activePanelTab: Binding<YTPlayerPanelTab?>,
        panelItems: [PlayerPanelItem],
        panelText: String,
        isLoadingPanel: Bool,
        onClosePlayer: @escaping () -> Void,
        onOpenMenu: @escaping () -> Void,
        onTogglePlay: @escaping () -> Void,
        onNext: @escaping () -> Void,
        onPrevious: @escaping () -> Void,
        onShuffle: @escaping () -> Void,
        onRepeat: @escaping () -> Void,
        onSeek: @escaping (Double) -> Void,
        onSelectQueueItem: @escaping (Int) -> Void
    ) {
        self.snapshot = snapshot
        self._activePanelTab = activePanelTab
        self.panelItems = panelItems
        self.panelText = panelText
        self.isLoadingPanel = isLoadingPanel
        self.onClosePlayer = onClosePlayer
        self.onOpenMenu = onOpenMenu
        self.onTogglePlay = onTogglePlay
        self.onNext = onNext
        self.onPrevious = onPrevious
        self.onShuffle = onShuffle
        self.onRepeat = onRepeat
        self.onSeek = onSeek
        self.onSelectQueueItem = onSelectQueueItem
    }

    private var displayedPosition: Double {
        isScrubbing ? scrubPosition : min(snapshot.position, max(snapshot.duration, 1))
    }

    public var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .bottom) {
                backgroundView(size: geo.size)
                    .ignoresSafeArea()

                VStack(spacing: 0) {
                    topBar
                        .padding(.horizontal, 20)
                        .padding(.top, 56)

                    Spacer(minLength: 14)

                    artworkCard
                        .padding(.horizontal, 32)
                        .onTapGesture {
                            if activePanelTab != nil {
                                withAnimation(.snappy(duration: 0.24)) {
                                    activePanelTab = nil
                                }
                            }
                        }

                    Spacer(minLength: 18)

                    VStack(alignment: .leading, spacing: 4) {
                        Text(snapshot.title.isEmpty ? "Not Playing" : snapshot.title)
                            .font(.title2.weight(.bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Text(snapshot.artist.isEmpty ? "YouTube Music" : snapshot.artist)
                            .font(.body)
                            .foregroundStyle(.white.opacity(0.72))
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 26)
                    .padding(.bottom, 12)

                    scrubberSection
                        .padding(.horizontal, 26)
                        .padding(.bottom, 18)

                    transportControls
                        .padding(.horizontal, 20)
                        .padding(.bottom, 114) // Clearance for floating bottom pill
                }
                .frame(width: geo.size.width, height: geo.size.height)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 28)
                        .onEnded { value in
                            if value.translation.height > 75 && value.translation.height > abs(value.translation.width) * 1.2 {
                                if activePanelTab != nil {
                                    withAnimation(.snappy(duration: 0.24)) {
                                        activePanelTab = nil
                                    }
                                } else {
                                    onClosePlayer()
                                }
                            }
                        }
                )

                if let tab = activePanelTab {
                    floatingPanelCard(for: tab)
                        .frame(width: geo.size.width - 28, height: min(geo.size.height * 0.48, 380))
                        .padding(.bottom, 98)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                        .zIndex(5)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
        }
        .ignoresSafeArea()
        .animation(.snappy(duration: 0.26), value: activePanelTab)
    }

    @ViewBuilder
    private func backgroundView(size: CGSize) -> some View {
        ZStack {
            Color(red: 0.05, green: 0.05, blue: 0.07)
            #if canImport(UIKit)
            if let data = snapshot.artworkJPEG, let image = UIImage(data: data) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: size.width, height: size.height)
                    .blur(radius: 55)
                    .scaleEffect(1.25)
                    .opacity(0.55)
                    .clipped()
            }
            #elseif canImport(AppKit)
            if let data = snapshot.artworkJPEG, let image = NSImage(data: data) {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: size.width, height: size.height)
                    .blur(radius: 55)
                    .scaleEffect(1.25)
                    .opacity(0.55)
                    .clipped()
            }
            #endif
            LinearGradient(
                colors: [Color.black.opacity(0.35), Color.black.opacity(0.75), Color.black.opacity(0.95)],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .frame(width: size.width, height: size.height)
        .clipped()
    }

    private var topBar: some View {
        HStack {
            Button(action: onClosePlayer) {
                Image(systemName: "chevron.down")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(liquidGlassCircle)
            }
            .buttonStyle(.plain)

            Spacer()

            Capsule()
                .fill(Color.white.opacity(0.3))
                .frame(width: 38, height: 4.5)

            Spacer()

            Button(action: onOpenMenu) {
                Image(systemName: "ellipsis")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(liquidGlassCircle)
            }
            .buttonStyle(.plain)
        }
    }

    private var artworkCard: some View {
        ZStack {
            #if canImport(UIKit)
            if let data = snapshot.artworkJPEG, let image = UIImage(data: data) {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(1, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .shadow(color: .black.opacity(0.55), radius: 28, x: 0, y: 14)
            } else {
                placeholderArtwork
            }
            #elseif canImport(AppKit)
            if let data = snapshot.artworkJPEG, let image = NSImage(data: data) {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(1, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .shadow(color: .black.opacity(0.55), radius: 28, x: 0, y: 14)
            } else {
                placeholderArtwork
            }
            #else
            placeholderArtwork
            #endif
        }
        .frame(maxWidth: 340)
        .scaleEffect(snapshot.isPlaying ? 1.0 : 0.94)
        .animation(.spring(response: 0.35, dampingFraction: 0.78), value: snapshot.isPlaying)
    }

    private var placeholderArtwork: some View {
        RoundedRectangle(cornerRadius: 20, style: .continuous)
            .fill(Color.white.opacity(0.08))
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                Image(systemName: "music.note")
                    .font(.system(size: 56))
                    .foregroundStyle(.white.opacity(0.45))
            }
    }

    private var scrubberSection: some View {
        VStack(spacing: 6) {
            Slider(
                value: Binding(
                    get: { displayedPosition },
                    set: { newVal in
                        isScrubbing = true
                        scrubPosition = newVal
                    }
                ),
                in: 0...max(snapshot.duration, 1),
                onEditingChanged: { editing in
                    if !editing {
                        isScrubbing = false
                        onSeek(scrubPosition)
                    }
                }
            )
            .tint(.white)

            HStack {
                Text(formatTime(displayedPosition))
                Spacer()
                Text(formatTime(snapshot.duration))
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(.white.opacity(0.68))
        }
    }

    private var transportControls: some View {
        HStack(spacing: 14) {
            glassControlButton(
                icon: "shuffle",
                size: 46,
                iconSize: 17,
                isActive: shuffleActive
            ) {
                shuffleActive.toggle()
                onShuffle()
            }

            glassControlButton(
                icon: "backward.fill",
                size: 54,
                iconSize: 20,
                isActive: false,
                action: onPrevious
            )

            glassControlButton(
                icon: snapshot.isPlaying ? "pause.fill" : "play.fill",
                size: 74,
                iconSize: 28,
                isActive: true,
                action: onTogglePlay
            )

            glassControlButton(
                icon: "forward.fill",
                size: 54,
                iconSize: 20,
                isActive: false,
                action: onNext
            )

            glassControlButton(
                icon: "repeat",
                size: 46,
                iconSize: 17,
                isActive: repeatActive
            ) {
                repeatActive.toggle()
                onRepeat()
            }
        }
    }

    private func glassControlButton(
        icon: String,
        size: CGFloat,
        iconSize: CGFloat,
        isActive: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: iconSize, weight: .semibold))
                .foregroundStyle(isActive ? Color.white : Color.white.opacity(0.88))
                .frame(width: size, height: size)
                .background {
                    Circle()
                        .fill(.ultraThinMaterial)
                        .overlay {
                            Circle()
                                .fill(isActive ? Color.white.opacity(0.20) : Color.white.opacity(0.08))
                        }
                        .overlay {
                            Circle()
                                .strokeBorder(
                                    LinearGradient(
                                        colors: [Color.white.opacity(0.45), Color.white.opacity(0.08)],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    ),
                                    lineWidth: 0.9
                                )
                        }
                        .shadow(color: .black.opacity(0.38), radius: 12, x: 0, y: 6)
                }
        }
        .buttonStyle(.plain)
    }

    private var liquidGlassCircle: some View {
        Circle()
            .fill(.ultraThinMaterial)
            .overlay {
                Circle().fill(Color.white.opacity(0.08))
            }
            .overlay {
                Circle()
                    .strokeBorder(
                        LinearGradient(
                            colors: [Color.white.opacity(0.38), Color.white.opacity(0.08)],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 0.8
                    )
            }
    }

    private func floatingPanelCard(for tab: YTPlayerPanelTab) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(tab.title)
                    .font(.headline.weight(.semibold))
                    .foregroundStyle(.white)
                Spacer()
                Button {
                    withAnimation(.snappy(duration: 0.24)) {
                        activePanelTab = nil
                    }
                } label: {
                    Image(systemName: "xmark")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.white.opacity(0.8))
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(Color.white.opacity(0.14)))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 18)
            .padding(.top, 14)
            .padding(.bottom, 10)

            Divider().background(Color.white.opacity(0.14))

            if isLoadingPanel {
                HStack {
                    Spacer()
                    ProgressView().tint(.white)
                    Spacer()
                }
                .padding(.vertical, 48)
            } else if tab == .lyrics || (panelItems.isEmpty && !panelText.isEmpty) {
                ScrollView {
                    Text(panelText.isEmpty ? "No \(tab.title.lowercased()) available for this track." : panelText)
                        .font(.body)
                        .lineSpacing(6)
                        .foregroundStyle(.white.opacity(0.92))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(18)
                }
            } else if panelItems.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: tab.iconName(isSelected: false))
                        .font(.title2)
                        .foregroundStyle(.white.opacity(0.4))
                    Text("No \(tab.title.lowercased()) loaded yet")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(panelItems) { item in
                            Button {
                                if tab == .upNext {
                                    onSelectQueueItem(item.index)
                                }
                            } label: {
                                HStack(spacing: 12) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.title)
                                            .font(.subheadline.weight(.medium))
                                            .foregroundStyle(.white)
                                            .lineLimit(1)
                                        if !item.subtitle.isEmpty {
                                            Text(item.subtitle)
                                                .font(.caption)
                                                .foregroundStyle(.white.opacity(0.65))
                                                .lineLimit(1)
                                        }
                                    }
                                    Spacer()
                                    if !item.duration.isEmpty {
                                        Text(item.duration)
                                            .font(.caption.monospacedDigit())
                                            .foregroundStyle(.white.opacity(0.55))
                                    }
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 10)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 6)
                }
            }
        }
        .background {
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay {
                    RoundedRectangle(cornerRadius: 26, style: .continuous)
                        .fill(Color.black.opacity(0.52))
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 26, style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                colors: [Color.white.opacity(0.32), Color.white.opacity(0.08)],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 0.9
                        )
                }
                .shadow(color: .black.opacity(0.55), radius: 24, x: 0, y: 10)
        }
    }

    private func formatTime(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds > 0 else { return "0:00" }
        let total = Int(seconds.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

public struct PlayerPanelItem: Identifiable, Sendable, Equatable {
    public let id: Int
    public let index: Int
    public let title: String
    public let subtitle: String
    public let duration: String

    public init(index: Int, title: String, subtitle: String = "", duration: String = "") {
        self.id = index
        self.index = index
        self.title = title
        self.subtitle = subtitle
        self.duration = duration
    }
}
