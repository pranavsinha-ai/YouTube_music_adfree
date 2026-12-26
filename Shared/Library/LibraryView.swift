import SwiftUI
import UniformTypeIdentifiers

public struct LibraryView: View {
    @ObservedObject public var store: MusicLibraryStore
    public let currentWebTrack: NowPlayingSnapshot?
    public let currentWebURL: String?
    public var isEmbedded: Bool
    @Binding public var triggerNewLibrary: Bool
    public var onPlaySongURL: (URL) -> Void
    public var onPlayLocalSongID: ((String) -> Void)?

    @Environment(\.dismiss) private var dismiss
    @State private var showFolderPicker = false
    @State private var showNewLibraryAlert = false
    @State private var showServerSettings = false
    @State private var newLibraryName = ""
    @State private var libraryPendingDelete: MusicLibraryFolder?

    public init(
        store: MusicLibraryStore,
        currentWebTrack: NowPlayingSnapshot? = nil,
        currentWebURL: String? = nil,
        isEmbedded: Bool = false,
        triggerNewLibrary: Binding<Bool> = .constant(false),
        onPlaySongURL: @escaping (URL) -> Void,
        onPlayLocalSongID: ((String) -> Void)? = nil
    ) {
        self.store = store
        self.currentWebTrack = currentWebTrack
        self.currentWebURL = currentWebURL
        self.isEmbedded = isEmbedded
        self._triggerNewLibrary = triggerNewLibrary
        self.onPlaySongURL = onPlaySongURL
        self.onPlayLocalSongID = onPlayLocalSongID
    }

    public var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if let msg = store.statusMessage, !msg.isEmpty {
                    HStack(spacing: 8) {
                        if store.isDownloadingQueue {
                            ProgressView().tint(.white).scaleEffect(0.8)
                        } else {
                            Image(systemName: "info.circle.fill")
                                .foregroundStyle(.cyan)
                                .font(.caption)
                        }
                        Text(msg)
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.88))
                            .lineLimit(2)
                        Spacer()
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Color.white.opacity(0.1))
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
                }

                if store.libraries.isEmpty {
                    emptyState
                } else {
                    List {
                        ForEach(store.libraries) { library in
                            HStack(spacing: 12) {
                                NavigationLink {
                                    LibraryDetailView(
                                        store: store,
                                        library: library,
                                        currentWebTrack: currentWebTrack,
                                        currentWebURL: currentWebURL,
                                        onPlaySongURL: { url in
                                            dismiss()
                                            onPlaySongURL(url)
                                        },
                                        onPlayLocalSongID: onPlayLocalSongID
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
                                            Text("\(library.songs.count) song\(library.songs.count == 1 ? "" : "s")")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                }

                                Button {
                                    store.downloadEntireLibrary(library)
                                } label: {
                                    Image(systemName: "arrow.down.circle")
                                        .font(.title3)
                                        .foregroundStyle(.white)
                                        .padding(6)
                                }
                                .buttonStyle(.plain)

                                Button(role: .destructive) {
                                    libraryPendingDelete = library
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.caption)
                                        .foregroundStyle(.red.opacity(0.85))
                                        .padding(6)
                                }
                                .buttonStyle(.plain)
                            }
                            .listRowBackground(Color.clear)
                        }
                        .onDelete { offsets in
                            if let idx = offsets.first {
                                libraryPendingDelete = store.libraries[idx]
                            }
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                }
            }
            .background(Color(white: 0.03).ignoresSafeArea())
            .navigationTitle("Library")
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
                ToolbarItem(placement: .primaryAction) {
                    HStack(spacing: 10) {
                        Button {
                            showServerSettings = true
                        } label: {
                            Label("Server Settings", systemImage: "gearshape")
                        }
                        .foregroundStyle(.white)

                        if let icloudURL = store.linkedICloudFolderURL {
                            Menu {
                                ShareLink(item: icloudURL) {
                                    Label("Share with Family", systemImage: "person.2.fill")
                                }
                                Button {
                                    showFolderPicker = true
                                } label: {
                                    Label("Change iCloud Folder", systemImage: "folder")
                                }
                            } label: {
                                Image(systemName: "icloud.fill")
                                    .foregroundStyle(.cyan)
                            }
                        } else {
                            Button {
                                showFolderPicker = true
                            } label: {
                                Label("Link iCloud Folder", systemImage: "icloud")
                            }
                            .foregroundStyle(.white)
                        }

                        Button {
                            showNewLibraryAlert = true
                        } label: {
                            Label("New Library", systemImage: "folder.badge.plus")
                        }
                        .foregroundStyle(.white)
                    }
                }
            }
            .sheet(isPresented: $showServerSettings) {
                ServerSettingsView()
            }
            .alert(
                "Delete Library?",
                isPresented: Binding(
                    get: { libraryPendingDelete != nil },
                    set: { if !$0 { libraryPendingDelete = nil } }
                ),
                presenting: libraryPendingDelete
            ) { lib in
                Button("Delete", role: .destructive) {
                    store.deleteLibrary(named: lib.name)
                    libraryPendingDelete = nil
                }
                Button("Cancel", role: .cancel) {
                    libraryPendingDelete = nil
                }
            } message: { lib in
                Text("Delete '\(lib.name)'? Any downloaded songs not used by another library will also be removed locally.")
            }
            .alert("New Library", isPresented: $showNewLibraryAlert) {
                TextField("Library name", text: $newLibraryName)
                Button("Create") {
                    store.createLibrary(name: newLibraryName)
                    newLibraryName = ""
                }
                Button("Cancel", role: .cancel) {
                    newLibraryName = ""
                }
            } message: {
                Text("Creates Music/<library_name>.json in your iCloud folder.")
            }
            .fileImporter(
                isPresented: $showFolderPicker,
                allowedContentTypes: [.folder],
                allowsMultipleSelection: false
            ) { result in
                if case .success(let urls) = result, let url = urls.first {
                    store.linkICloudMusicFolder(url: url)
                }
            }
            .onAppear {
                if triggerNewLibrary {
                    triggerNewLibrary = false
                    showNewLibraryAlert = true
                }
            }
            .onChange(of: triggerNewLibrary) { _, newValue in
                if newValue {
                    triggerNewLibrary = false
                    showNewLibraryAlert = true
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private var iCloudFolderBanner: some View {
        HStack(spacing: 12) {
            Image(systemName: store.linkedICloudFolderURL != nil ? "icloud.fill" : "folder.fill")
                .font(.title3)
                .foregroundStyle(store.linkedICloudFolderURL != nil ? Color.cyan : Color.white.opacity(0.65))

            VStack(alignment: .leading, spacing: 2) {
                Text(store.linkedFolderName.map { "iCloud: \($0)" } ?? "Local Music Folder")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text("Stores metadata only (music → library → song JSON). Syncs with Family Sharing via Files.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            Spacer()

            if let url = store.linkedICloudFolderURL {
                ShareLink(item: url) {
                    Image(systemName: "person.2.fill")
                        .font(.caption)
                        .padding(8)
                        .background(Color.white.opacity(0.14))
                        .clipShape(Circle())
                        .foregroundStyle(.white)
                }
            } else {
                Button("Link") {
                    showFolderPicker = true
                }
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Color.white)
                .foregroundStyle(.black)
                .clipShape(Capsule())
            }
        }
        .padding(12)
        .background(Color.white.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: "folder.badge.plus")
                .font(.system(size: 50))
                .foregroundStyle(.white.opacity(0.25))
            Text("No Libraries Yet")
                .font(.title3.weight(.semibold))
                .foregroundStyle(.white)
            Text("Create a library folder inside Music/. Only song metadata links are synced to iCloud.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            Button {
                showNewLibraryAlert = true
            } label: {
                Text("New Library")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 20)
                    .padding(.vertical, 10)
                    .foregroundStyle(.white)
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct LibraryDetailView: View {
    @ObservedObject var store: MusicLibraryStore
    let library: MusicLibraryFolder
    let currentWebTrack: NowPlayingSnapshot?
    let currentWebURL: String?
    var onPlaySongURL: (URL) -> Void
    var onPlayLocalSongID: ((String) -> Void)?

    @State private var showAddSongSheet = false
    @State private var manualTitle = ""
    @State private var manualArtist = ""
    @State private var manualURL = ""
    @State private var manualAudioURL = ""
    @State private var songToAttachFile: SongMetadata?
    @State private var songPendingDelete: SongMetadata?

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
                            if let onPlayLocalSongID {
                                onPlayLocalSongID(song.id)
                            } else {
                                store.playDownloadedSongByID(song.id)
                            }
                        } else if let url = URL(string: song.url) {
                            onPlaySongURL(url)
                        }
                    } label: {
                        HStack(spacing: 12) {
                            SongArtworkThumb(urlString: song.artworkURL)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(song.title)
                                    .font(.body.weight(.medium))
                                    .foregroundStyle(.white)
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
                        DownloadedCheckBadge()
                    } else {
                        Button("Attach") {
                            songToAttachFile = song
                        }
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.white.opacity(0.14))
                        .foregroundStyle(.white)
                        .clipShape(Capsule())
                        .buttonStyle(.plain)
                    }

                    Button(role: .destructive) {
                        songPendingDelete = song
                    } label: {
                        Image(systemName: "trash")
                            .font(.caption)
                            .foregroundStyle(.red.opacity(0.85))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.vertical, 2)
                .listRowBackground(Color.clear)
            }
            .onDelete { offsets in
                if let idx = offsets.first {
                    songPendingDelete = liveLibrary.songs[idx]
                }
            }
        }
        .alert(
            "Remove Song from Library?",
            isPresented: Binding(
                get: { songPendingDelete != nil },
                set: { if !$0 { songPendingDelete = nil } }
            ),
            presenting: songPendingDelete
        ) { song in
            Button("Remove", role: .destructive) {
                store.removeSongMetadata(songID: song.id, fromLibraryNamed: liveLibrary.name)
                songPendingDelete = nil
            }
            Button("Cancel", role: .cancel) {
                songPendingDelete = nil
            }
        } message: { song in
            Text("Remove '\(song.title)' from '\(liveLibrary.name)'? If no other library uses it, its local download will also be removed.")
        }
        .fileImporter(
            isPresented: Binding(
                get: { songToAttachFile != nil },
                set: { if !$0 { songToAttachFile = nil } }
            ),
            allowedContentTypes: [.audio, .mp3, .mpeg4Audio, .wav],
            allowsMultipleSelection: false
        ) { result in
            if case .success(let urls) = result,
               let fileURL = urls.first,
               let target = songToAttachFile {
                store.attachLocalAudioFile(fileURL, toSong: target)
            }
            songToAttachFile = nil
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Color(white: 0.03).ignoresSafeArea())
        .navigationTitle(liveLibrary.name)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    if let track = currentWebTrack, !track.title.isEmpty, track.title != "YouTube Music" {
                        Button {
                            let url = currentWebURL ?? "https://music.youtube.com/"
                            let meta = SongMetadata(
                                title: track.title,
                                artist: track.artist,
                                album: track.album,
                                url: url,
                                artworkURL: track.artworkURL,
                                duration: track.duration
                            )
                            store.addSongMetadata(meta, toLibraryNamed: liveLibrary.name)
                        } label: {
                            Label("Add Current Song", systemImage: "music.note")
                        }
                    }
                    Button {
                        showAddSongSheet = true
                    } label: {
                        Label("Add Song Link", systemImage: "link.badge.plus")
                    }
                    Button {
                        store.downloadEntireLibrary(liveLibrary)
                    } label: {
                        Label("Download Entire Library", systemImage: "arrow.down.circle")
                    }
                } label: {
                    Image(systemName: "plus.circle.fill")
                        .foregroundStyle(.white)
                }
            }
        }
        .sheet(isPresented: $showAddSongSheet) {
            NavigationStack {
                Form {
                    TextField("Song Title", text: $manualTitle)
                    TextField("Artist", text: $manualArtist)
                    TextField("YouTube Music URL", text: $manualURL)
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        #endif
                        .autocorrectionDisabled()
                    TextField("Direct Audio URL (optional, for download)", text: $manualAudioURL)
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        #endif
                        .autocorrectionDisabled()
                }
                .navigationTitle("Add Song Metadata")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { showAddSongSheet = false }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") {
                            let meta = SongMetadata(
                                title: manualTitle.isEmpty ? "Untitled" : manualTitle,
                                artist: manualArtist.isEmpty ? "Unknown Artist" : manualArtist,
                                url: manualURL.isEmpty ? "https://music.youtube.com/" : manualURL,
                                audioURL: manualAudioURL.isEmpty ? nil : manualAudioURL
                            )
                            store.addSongMetadata(meta, toLibraryNamed: liveLibrary.name)
                            manualTitle = ""
                            manualArtist = ""
                            manualURL = ""
                            manualAudioURL = ""
                            showAddSongSheet = false
                        }
                    }
                }
            }
            .preferredColorScheme(.dark)
        }
    }
}
