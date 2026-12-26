import SwiftUI
import WatchKit

@main
struct YTMusicShieldwatchOSApp: App {
    @StateObject private var store = WatchPlaybackStore()

    var body: some Scene {
        WindowGroup {
            TabView {
                WatchPlayerView(store: store)
                WatchHomeTilesView(store: store)
                WatchSearchView(store: store)
                WatchLibraryView(store: store)
            }
            .tabViewStyle(.page)
        }
    }
}

struct WatchPlayerView: View {
    @ObservedObject var store: WatchPlaybackStore

    var body: some View {
        ZStack {
            Group {
                if let data = store.snapshot.artworkJPEG, let uiImage = UIImage(data: data) {
                    Image(uiImage: uiImage)
                        .resizable()
                        .scaledToFill()
                } else {
                    LinearGradient(
                        colors: [Color(red: 0.14, green: 0.06, blue: 0.08), Color.black],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }
            }
            .ignoresSafeArea()
            .overlay(Color.black.opacity(0.45).ignoresSafeArea())

            VStack(spacing: 10) {
                Spacer()

                VStack(spacing: 2) {
                    Text(store.snapshot.title)
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                    Text(store.snapshot.artist.isEmpty ? "YouTube Music" : store.snapshot.artist)
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.8))
                        .lineLimit(1)
                }
                .padding(.horizontal, 6)

                HStack(spacing: 14) {
                    Button {
                        store.send(command: WatchCommandKeys.previous)
                    } label: {
                        Image(systemName: "backward.fill")
                            .font(.body)
                            .foregroundStyle(.white)
                            .frame(width: 34, height: 34)
                            .background(Color.black.opacity(0.45))
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)

                    Button {
                        store.send(command: WatchCommandKeys.toggle)
                    } label: {
                        Image(systemName: store.snapshot.isPlaying ? "pause.fill" : "play.fill")
                            .font(.title3)
                            .foregroundStyle(.white)
                            .frame(width: 46, height: 46)
                            .background(Color.white.opacity(0.25))
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)

                    Button {
                        store.send(command: WatchCommandKeys.next)
                    } label: {
                        Image(systemName: "forward.fill")
                            .font(.body)
                            .foregroundStyle(.white)
                            .frame(width: 34, height: 34)
                            .background(Color.black.opacity(0.45))
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                }
                .padding(.bottom, 10)
            }
        }
    }
}

struct WatchHomeTilesView: View {
    @ObservedObject var store: WatchPlaybackStore

    private let columns = [
        GridItem(.flexible(), spacing: 6),
        GridItem(.flexible(), spacing: 6),
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                if store.allSongs.isEmpty {
                    VStack(spacing: 8) {
                        ForEach(WatchPresetPlaylist.defaults) { playlist in
                            Button {
                                store.send(command: WatchCommandKeys.openPlaylist, playlistURL: playlist.urlString)
                            } label: {
                                Label(playlist.title, systemImage: playlist.icon)
                                    .font(.caption)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                    .padding(.horizontal, 4)
                } else {
                    LazyVGrid(columns: columns, spacing: 6) {
                        ForEach(store.allSongs) { song in
                            Button {
                                store.send(command: WatchCommandKeys.playSong, song: song)
                            } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    Image(systemName: "music.note")
                                        .font(.caption)
                                        .foregroundStyle(.white.opacity(0.8))
                                    Text(song.title)
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(.white)
                                        .lineLimit(2)
                                        .multilineTextAlignment(.leading)
                                    Text(song.artist)
                                        .font(.system(size: 9))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                .frame(maxWidth: .infinity, minHeight: 62, alignment: .topLeading)
                                .padding(6)
                                .background(Color.white.opacity(0.12))
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 4)
                }
            }
            .navigationTitle("Home")
        }
    }
}

struct WatchSearchView: View {
    @ObservedObject var store: WatchPlaybackStore
    @State private var query = ""

    private var matchingLocalSongs: [WatchSongItem] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return [] }
        return store.allSongs.filter {
            $0.title.lowercased().contains(q) || $0.artist.lowercased().contains(q)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                TextField("Search songs", text: $query)
                    .onSubmit {
                        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !trimmed.isEmpty else { return }
                        store.send(command: WatchCommandKeys.search, query: trimmed)
                    }

                if !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Button {
                        store.send(command: WatchCommandKeys.search, query: query.trimmingCharacters(in: .whitespacesAndNewlines))
                    } label: {
                        Label("Search on iPhone", systemImage: "magnifyingglass")
                            .font(.caption.weight(.semibold))
                    }
                }

                ForEach(matchingLocalSongs) { song in
                    Button {
                        store.send(command: WatchCommandKeys.playSong, song: song)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(song.title).font(.caption.weight(.semibold)).lineLimit(1)
                            Text(song.artist).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                }
            }
            .navigationTitle("Search")
        }
    }
}

struct WatchLibraryView: View {
    @ObservedObject var store: WatchPlaybackStore

    var body: some View {
        NavigationStack {
            Group {
                if store.libraries.isEmpty {
                    VStack(spacing: 6) {
                        Image(systemName: "icloud")
                            .font(.title3)
                            .foregroundStyle(.secondary)
                        Text("Open Library on iPhone to sync")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                } else {
                    List(store.libraries) { lib in
                        NavigationLink {
                            List(lib.songs) { song in
                                Button {
                                    store.send(command: WatchCommandKeys.playSong, song: song)
                                } label: {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(song.title).font(.caption.weight(.semibold)).lineLimit(1)
                                        Text(song.artist).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                                    }
                                }
                            }
                            .navigationTitle(lib.name)
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: lib.symbolName)
                                    .foregroundStyle(.white)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(lib.name)
                                        .font(.caption.weight(.semibold))
                                        .lineLimit(1)
                                    Text("\(lib.songs.count) songs")
                                        .font(.system(size: 10))
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Library")
        }
    }
}
