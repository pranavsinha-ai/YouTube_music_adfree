import SwiftUI

public struct ServerSettingsView: View {
    @ObservedObject public var service: AudioDownloadService
    @Environment(\.dismiss) private var dismiss

    @State private var checkMessage: String?
    @State private var checkSucceeded = false
    @State private var isChecking = false

    public init(service: AudioDownloadService = .shared) {
        self.service = service
    }

    public var body: some View {
        NavigationStack {
            Form {
                Section("Self-Hosted Audio Server") {
                    TextField("http://192.168.1.x:8000", text: $service.serverBaseURL)
                        #if os(iOS)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        #endif
                        .autocorrectionDisabled()

                    SecureField("X-API-Key (optional)", text: $service.apiKey)
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        #endif
                        .autocorrectionDisabled()

                    Picker("Audio Format", selection: $service.preferredFormatRaw) {
                        ForEach(AudioDownloadFormat.allCases) { fmt in
                            Text(fmt.displayName).tag(fmt.rawValue)
                        }
                    }
                }

                Section {
                    Button {
                        runHealthCheck()
                    } label: {
                        HStack {
                            Text("Test Server Connection")
                            Spacer()
                            if isChecking {
                                ProgressView()
                            }
                        }
                    }
                    .disabled(isChecking)

                    if let checkMessage {
                        Label(checkMessage, systemImage: checkSucceeded ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(checkSucceeded ? .green : .orange)
                    }
                } footer: {
                    Text("Point this to your running `backend/yt-audio-actor` Docker server. Intended for user-permitted, royalty-free, or personal content workflows.")
                }
            }
            .navigationTitle("Download Server")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func runHealthCheck() {
        isChecking = true
        checkMessage = nil
        Task {
            do {
                _ = try await service.healthCheck()
                checkSucceeded = true
                checkMessage = "Connected to yt-audio-actor successfully."
            } catch {
                checkSucceeded = false
                checkMessage = error.localizedDescription
            }
            isChecking = false
        }
    }
}
