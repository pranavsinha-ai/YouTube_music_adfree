import SwiftUI

public struct SongActionGlassOverlay: View {
    public let song: SongMetadata
    public let libraries: [MusicLibraryFolder]
    public var onAddToLibrary: (String) -> Void
    public var onCreateNewLibrary: () -> Void
    public var onDismiss: () -> Void

    public init(
        song: SongMetadata,
        libraries: [MusicLibraryFolder],
        onAddToLibrary: @escaping (String) -> Void,
        onCreateNewLibrary: @escaping () -> Void,
        onDismiss: @escaping () -> Void
    ) {
        self.song = song
        self.libraries = libraries
        self.onAddToLibrary = onAddToLibrary
        self.onCreateNewLibrary = onCreateNewLibrary
        self.onDismiss = onDismiss
    }

    public var body: some View {
        ZStack(alignment: .center) {
            Color.black.opacity(0.45)
                .ignoresSafeArea()
                .onTapGesture(perform: onDismiss)

            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(song.title)
                        .font(.headline)
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text(song.artist)
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.65))
                        .lineLimit(1)
                }
                .padding(.horizontal, 18)
                .padding(.top, 18)
                .padding(.bottom, 12)

                Divider().background(Color.white.opacity(0.14))

                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(libraries) { lib in
                            Button {
                                onAddToLibrary(lib.name)
                            } label: {
                                HStack(spacing: 14) {
                                    Image(systemName: "folder.badge.plus")
                                        .font(.body)
                                        .foregroundStyle(.white.opacity(0.85))
                                        .frame(width: 24)
                                    Text("Add to \(lib.name)")
                                        .font(.body)
                                        .foregroundStyle(.white)
                                    Spacer()
                                }
                                .padding(.horizontal, 18)
                                .padding(.vertical, 14)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }

                        Button(action: onCreateNewLibrary) {
                            HStack(spacing: 14) {
                                Image(systemName: "plus.circle.fill")
                                    .font(.body)
                                    .foregroundStyle(Color(red: 0.25, green: 0.65, blue: 1.0))
                                    .frame(width: 24)
                                Text("Create new library")
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(Color(red: 0.25, green: 0.65, blue: 1.0))
                                Spacer()
                            }
                            .padding(.horizontal, 18)
                            .padding(.vertical, 14)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .frame(maxHeight: 320)
            }
            .background {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(.ultraThinMaterial)
                    .overlay {
                        RoundedRectangle(cornerRadius: 24, style: .continuous)
                            .fill(Color.black.opacity(0.55))
                    }
                    .overlay {
                        RoundedRectangle(cornerRadius: 24, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.22), lineWidth: 0.8)
                    }
                    .shadow(color: .black.opacity(0.6), radius: 28, x: 0, y: 12)
            }
            .padding(.horizontal, 28)
        }
        .transition(.opacity.combined(with: .scale(scale: 0.96)))
    }
}
