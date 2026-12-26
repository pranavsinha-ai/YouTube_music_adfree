import SwiftUI

#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

public struct FloatingMiniPlayer: View {
    public let snapshot: NowPlayingSnapshot
    public var onExpand: () -> Void
    public var onTogglePlay: () -> Void
    public var onNext: () -> Void

    public init(
        snapshot: NowPlayingSnapshot,
        onExpand: @escaping () -> Void,
        onTogglePlay: @escaping () -> Void,
        onNext: @escaping () -> Void
    ) {
        self.snapshot = snapshot
        self.onExpand = onExpand
        self.onTogglePlay = onTogglePlay
        self.onNext = onNext
    }

    public var body: some View {
        HStack(spacing: 12) {
            Button(action: onExpand) {
                HStack(spacing: 11) {
                    artworkView
                        .frame(width: 42, height: 42)
                        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))

                    VStack(alignment: .leading, spacing: 2) {
                        Text(snapshot.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Text(snapshot.artist.isEmpty ? "YouTube Music" : snapshot.artist)
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.68))
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                }
            }
            .buttonStyle(.plain)

            Button(action: onTogglePlay) {
                Image(systemName: snapshot.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 34)
            }
            .buttonStyle(.plain)

            Button(action: onNext) {
                Image(systemName: "forward.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.9))
                    .frame(width: 34, height: 34)
            }
            .buttonStyle(.plain)
        }
        .padding(.leading, 8)
        .padding(.trailing, 10)
        .padding(.vertical, 8)
        .background {
            Capsule(style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay {
                    Capsule(style: .continuous)
                        .fill(Color.black.opacity(0.42))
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
                .shadow(color: .black.opacity(0.4), radius: 14, x: 0, y: 6)
        }
        .padding(.horizontal, 16)
    }

    @ViewBuilder
    private var artworkView: some View {
        #if canImport(UIKit)
        if let data = snapshot.artworkJPEG, let image = UIImage(data: data) {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
        } else {
            placeholderArtwork
        }
        #elseif canImport(AppKit)
        if let data = snapshot.artworkJPEG, let image = NSImage(data: data) {
            Image(nsImage: image)
                .resizable()
                .scaledToFill()
        } else {
            placeholderArtwork
        }
        #else
        placeholderArtwork
        #endif
    }

    private var placeholderArtwork: some View {
        ZStack {
            Color.red.opacity(0.28)
            Image(systemName: "music.note")
                .font(.subheadline)
                .foregroundStyle(.white)
        }
    }
}

public struct SearchOverlayView: View {
    @Binding public var isPresented: Bool
    public var onSearch: (String) -> Void
    public var onBackToHome: () -> Void

    @State private var query = ""
    @State private var recentQueries: [String] = UserDefaults.standard.stringArray(forKey: "com.psr.ytmusic.recentSearches") ?? []
    @FocusState private var isFocused: Bool

    public init(
        isPresented: Binding<Bool>,
        onSearch: @escaping (String) -> Void,
        onBackToHome: @escaping () -> Void
    ) {
        self._isPresented = isPresented
        self.onSearch = onSearch
        self.onBackToHome = onBackToHome
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                HStack(spacing: 8) {
                    Button {
                        isFocused = false
                        isPresented = false
                        onBackToHome()
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 28, height: 28)
                    }
                    .buttonStyle(.plain)

                    TextField("Type to search", text: $query)
                        .foregroundStyle(.white)
                        .submitLabel(.search)
                        .focused($isFocused)
                        .onSubmit {
                            submitSearch(query)
                        }

                    if !query.isEmpty {
                        Button {
                            query = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.white.opacity(0.6))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(Color.white.opacity(0.14))
                .clipShape(Capsule())
            }
            .padding(.horizontal, 14)
            .padding(.top, 10)

            if !recentQueries.isEmpty {
                ScrollView {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Recent searches")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 18)
                            .padding(.bottom, 4)

                        ForEach(recentQueries, id: \.self) { item in
                            HStack(spacing: 14) {
                                Image(systemName: "clock.arrow.circlepath")
                                    .foregroundStyle(.white.opacity(0.7))
                                Text(item)
                                    .foregroundStyle(.white)
                                    .font(.body)
                                    .lineLimit(1)
                                Spacer()
                                Image(systemName: "arrow.up.left")
                                    .font(.caption)
                                    .foregroundStyle(.white.opacity(0.5))
                            }
                            .padding(.horizontal, 18)
                            .padding(.vertical, 10)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                query = item
                                submitSearch(item)
                            }
                        }
                    }
                }
            } else {
                VStack(spacing: 8) {
                    Text("Search songs, artists, albums, or playlists")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 40)
            }

            Spacer()
        }
        .background(Color.black.ignoresSafeArea())
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                isFocused = true
            }
        }
    }

    private func submitSearch(_ raw: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var updated = recentQueries.filter { $0.lowercased() != trimmed.lowercased() }
        updated.insert(trimmed, at: 0)
        if updated.count > 12 { updated = Array(updated.prefix(12)) }
        recentQueries = updated
        UserDefaults.standard.set(updated, forKey: "com.psr.ytmusic.recentSearches")
        isFocused = false
        isPresented = false
        onSearch(trimmed)
    }
}
