import SwiftUI
import UniformTypeIdentifiers

public struct DownloadedCheckBadge: View {
    public init() {}

    public var body: some View {
        ZStack {
            Circle()
                .fill(Color(white: 0.45))
            Image(systemName: "checkmark")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(.white)
        }
        .frame(width: 18, height: 18)
    }
}

public struct SongArtworkThumb: View {
    public let urlString: String?

    public init(urlString: String?) {
        self.urlString = urlString
    }

    public var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.white.opacity(0.09))
            if let urlString, let url = URL(string: urlString) {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFill()
                    default:
                        Image(systemName: "music.note")
                            .font(.subheadline)
                            .foregroundStyle(.white.opacity(0.55))
                    }
                }
            } else {
                Image(systemName: "music.note")
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.55))
            }
        }
        .frame(width: 44, height: 44)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

public struct DownloadsView: View {
    @ObservedObject public var store: MusicLibraryStore
    public var isEmbedded: Bool
    public var onPlayLocalSong: ((SongMetadata, MusicLibraryFolder) -> Void)?
    @Environment(\.dismiss) private var dismiss
    @State private var showUpNextSheet = false

    public init(
        store: MusicLibraryStore,
        isEmbedded: Bool = false,
        onPlayLocalSong: ((SongMetadata, MusicLibraryFolder) -> Void)? = nil
    ) {
        self.store = store
        self.isEmbedded = isEmbedded
        self.onPlayLocalSong = onPlayLocalSong
    }

    public var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if store.downloadedLibraries.isEmpty {
                    emptyState
                } else {
                    List {
                        ForEach(store.downloadedLibraries) { library in
                            let localCount = library.songs.filter { store.isDownloaded(songID: $0.id) }.count
                            let totalBytes = library.songs.reduce(Int64(0)) { sum, song in
                                sum + (store.localEntries[song.id]?.fileSizeBytes ?? 0)
                            }
                            let sizeMB = String(format: "%.1f MB", Double(totalBytes) / 1_048_576.0)
                            NavigationLink {
                                DownloadedLibraryDetailView(
                                    store: store,
                                    library: library,
                                    onPlayLocalSong: onPlayLocalSong
                                )
                            } label: {
                                HStack(spacing: 12) {
                                    ZStack {
                                        RoundedRectangle(cornerRadius: 8)
                                            .fill(Color.white.opacity(0.1))
                                            .frame(width: 46, height: 46)
                                        Image(systemName: library.symbolName)
                                            .foregroundStyle(.white)
                                    }
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(library.name)
                                            .font(.body.weight(.semibold))
                                            .foregroundStyle(.white)
                                        Text("\(localCount) of \(library.songs.count) downloaded • \(sizeMB)")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                            .listRowBackground(Color.clear)
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                }

                if !isEmbedded, let playing = store.currentPlayingSong {
                    localMiniPlayer(song: playing)
                }
            }
            .background(Color(white: 0.03).ignoresSafeArea())
            .navigationTitle("Downloads")
            .safeAreaInset(edge: .bottom) {
                if isEmbedded {
                    Color.clear.frame(height: 145)
                }
            }
            .toolbar {
                if !isEmbedded {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Done") { dismiss() }
                            .foregroundStyle(.white)
                    }
                }
            }
            .sheet(isPresented: $showUpNextSheet) {
                NavigationStack {
                    List(store.upNextQueue) { song in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(song.title).foregroundStyle(.white)
                            Text(song.artist).font(.caption).foregroundStyle(.secondary)
                        }
                        .listRowBackground(Color.clear)
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                    .background(Color(white: 0.03).ignoresSafeArea())
                    .navigationTitle("Up Next (Local)")
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Close") { showUpNextSheet = false }
                        }
                    }
                }
                .preferredColorScheme(.dark)
            }
        }
        .preferredColorScheme(.dark)
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: "arrow.down.circle")
                .font(.system(size: 50))
                .foregroundStyle(.white.opacity(0.25))
            Text("No Downloaded Libraries")
                .font(.title3.weight(.semibold))
                .foregroundStyle(.white)
            Text("Open Library and tap the download icon next to any library to store a unique local copy (never synced to iCloud).")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func localMiniPlayer(song: SongMetadata) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(song.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text("\(store.currentLocalLibraryName ?? "Local") • Up next: \(store.upNextQueue.count)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                showUpNextSheet = true
            } label: {
                Image(systemName: "list.bullet")
                    .foregroundStyle(.white)
            }
            .buttonStyle(.plain)
            Button {
                store.toggleLocalPlayPause()
            } label: {
                Image(systemName: store.isLocalPlaying ? "pause.fill" : "play.fill")
                    .foregroundStyle(.white)
                    .frame(width: 30, height: 30)
            }
            .buttonStyle(.plain)
            Button {
                store.playNextInLocalQueue()
            } label: {
                Image(systemName: "forward.fill")
                    .foregroundStyle(.white)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Color.white.opacity(0.1))
    }
}

struct DownloadedLibraryDetailView: View {
    @ObservedObject var store: MusicLibraryStore
    let library: MusicLibraryFolder
    var onPlayLocalSong: ((SongMetadata, MusicLibraryFolder) -> Void)?

    @State private var songForFileAttach: SongMetadata?
    @State private var songPendingLocalDelete: SongMetadata?

    private var liveLibrary: MusicLibraryFolder {
        store.libraries.first(where: { $0.id == library.id }) ?? library
    }

    var body: some View {
        List {
            ForEach(liveLibrary.songs) { song in
                let st = store.state(for: song.id)
                HStack(spacing: 12) {
                    Button {
                        if st.isDownloaded {
                            if let onPlayLocalSong {
                                onPlayLocalSong(song, liveLibrary)
                            } else {
                                store.playFromDownloads(song: song, in: liveLibrary)
                            }
                        }
                    } label: {
                        HStack(spacing: 12) {
                            ZStack(alignment: .bottomTrailing) {
                                SongArtworkThumb(urlString: song.artworkURL)
                                if st.isDownloaded {
                                    DownloadedCheckBadge()
                                        .offset(x: 4, y: 4)
                                }
                            }
                            VStack(alignment: .leading, spacing: 3) {
                                Text(song.title)
                                    .font(.body.weight(.medium))
                                    .foregroundStyle(st.isDownloaded ? .white : .white.opacity(0.55))
                                    .lineLimit(1)
                                Text(song.artist)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                        }
                    }
                    .buttonStyle(.plain)

                    if st.isDownloaded {
                        Button(role: .destructive) {
                            songPendingLocalDelete = song
                        } label: {
                            Image(systemName: "trash")
                                .font(.caption)
                                .foregroundStyle(.red.opacity(0.85))
                        }
                        .buttonStyle(.plain)
                    } else if case .downloading = st {
                        ProgressView()
                            .tint(.white)
                            .scaleEffect(0.8)
                    } else if case .queued = st {
                        Image(systemName: "clock")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    } else {
                        Button {
                            store.downloadSong(song)
                        } label: {
                            Image(systemName: "arrow.down.circle")
                                .font(.title3)
                                .foregroundStyle(.white)
                                .padding(4)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .listRowBackground(Color.clear)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Color(white: 0.03).ignoresSafeArea())
        .navigationTitle(liveLibrary.name)
        .alert(
            "Delete Local Download?",
            isPresented: Binding(
                get: { songPendingLocalDelete != nil },
                set: { if !$0 { songPendingLocalDelete = nil } }
            ),
            presenting: songPendingLocalDelete
        ) { song in
            Button("Delete Download", role: .destructive) {
                store.removeLocalCopy(songID: song.id)
                songPendingLocalDelete = nil
            }
            Button("Cancel", role: .cancel) {
                songPendingLocalDelete = nil
            }
        } message: { song in
            Text("Delete the local copy of '\(song.title)'? It will stay in your iCloud library.")
        }
        .fileImporter(
            isPresented: Binding(
                get: { songForFileAttach != nil },
                set: { if !$0 { songForFileAttach = nil } }
            ),
            allowedContentTypes: [.audio, .mp3, .mpeg4Audio, .wav],
            allowsMultipleSelection: false
        ) { result in
            if case .success(let urls) = result,
               let fileURL = urls.first,
               let target = songForFileAttach {
                store.attachLocalAudioFile(fileURL, toSong: target)
            }
            songForFileAttach = nil
        }
    }

    @ViewBuilder
    private func stateIcon(for state: SongDownloadState) -> some View {
        switch state {
        case .downloaded:
            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
        case .downloading:
            ProgressView().tint(.white).frame(width: 20, height: 20)
        case .queued:
            Image(systemName: "clock.fill").foregroundStyle(.orange)
        case .failed:
            Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.red)
        case .notDownloaded:
            Image(systemName: "circle.dashed").foregroundStyle(.secondary)
        }
    }

    private func stateColor(for state: SongDownloadState) -> Color {
        switch state {
        case .downloaded: return .green
        case .downloading: return .cyan
        case .queued: return .orange
        case .failed: return .red
        case .notDownloaded: return .secondary
        }
    }
}
