import SwiftUI
import UniformTypeIdentifiers

struct CodingAudioPlayerView: View {
    @ObservedObject var store: AnalysisStore
    @ObservedObject var player: AudioPlaybackController
    @Binding var isCollapsed: Bool
    @State private var isChoosingAudio = false
    @State private var isAudioDropTargeted = false
    @State private var isScrubbing = false
    @State private var scrubTime: TimeInterval = 0
    @State private var attachmentError: String?

    var body: some View {
        VStack(spacing: 0) {
            header
            if !isCollapsed && player.hasAudio {
                Divider()
                controls
            }
        }
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(
                    isAudioDropTargeted ? Color.accentColor : Color(nsColor: .separatorColor).opacity(0.7),
                    style: StrokeStyle(lineWidth: isAudioDropTargeted ? 2 : 1, dash: isAudioDropTargeted ? [6, 4] : [])
                )
            if isAudioDropTargeted {
                Label("Ses dosyasını bırak", systemImage: "waveform.badge.plus")
                    .font(.callout.weight(.semibold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(.regularMaterial, in: Capsule())
                    .allowsHitTesting(false)
            }
        }
        .shadow(color: .black.opacity(0.08), radius: 8, y: 3)
        .padding(12)
        .dropDestination(for: URL.self) { urls, _ in
            handleAudioDrop(urls)
        } isTargeted: { isTargeted in
            isAudioDropTargeted = isTargeted
        }
        .fileImporter(
            isPresented: $isChoosingAudio,
            allowedContentTypes: AudioFileSupport.supportedContentTypes,
            allowsMultipleSelection: false
        ) { result in
            handleAudioSelection(result)
        }
        .alert("Ses kaydı eklenemedi", isPresented: Binding(
            get: { attachmentError != nil },
            set: { if !$0 { attachmentError = nil } }
        )) {
            Button("Tamam", role: .cancel) { attachmentError = nil }
        } message: {
            Text(verbatim: attachmentError ?? "")
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: player.hasAudio ? "waveform" : "waveform.badge.plus")
                .foregroundStyle(.secondary)
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 1) {
                Text("Görüşme Kaydı")
                    .font(.callout.weight(.semibold))
                Text(verbatim: player.fileName ?? AppLocalization.string("Ses eklenmedi"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            if player.hasAudio && isCollapsed {
                Button { player.togglePlayback() } label: {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                }
                .buttonStyle(.plain)
                .help(AppLocalization.string(player.isPlaying ? "Duraklat" : "Oynat"))
            }
            Button { isChoosingAudio = true } label: {
                Image(systemName: player.hasAudio ? "arrow.triangle.2.circlepath" : "plus")
            }
            .buttonStyle(.plain)
            .help(AppLocalization.string(player.hasAudio ? "Ses kaydını değiştir…" : "Ses kaydı ekle…"))
            if player.hasAudio {
                Button { isCollapsed.toggle() } label: {
                    Image(systemName: isCollapsed ? "chevron.up" : "chevron.down")
                }
                .buttonStyle(.plain)
                .help(AppLocalization.string(isCollapsed ? "Oynatıcıyı genişlet" : "Oynatıcıyı küçült"))
            }
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 48)
        .contentShape(Rectangle())
        .onTapGesture { if player.hasAudio && isCollapsed { isCollapsed = false } }
    }

    private var controls: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                Text(TranscriptTimecode.display(displayedTime))
                    .frame(width: 52, alignment: .trailing)
                Slider(
                    value: Binding(
                        get: { displayedTime },
                        set: { scrubTime = $0 }
                    ),
                    in: 0...max(player.duration, 0.01),
                    onEditingChanged: { editing in
                        if editing {
                            scrubTime = player.currentTime
                            isScrubbing = true
                        } else {
                            player.seek(to: scrubTime)
                            isScrubbing = false
                        }
                    }
                )
                .accessibilityLabel(Text("Kayıt konumu"))
                Text(TranscriptTimecode.display(player.duration))
                    .frame(width: 52, alignment: .leading)
            }
            .font(.caption.monospacedDigit())

            HStack(spacing: 16) {
                Spacer()
                Button { player.skip(by: -5) } label: {
                    Label("5 saniye geri", systemImage: "gobackward.5").labelStyle(.iconOnly)
                }
                .help("5 saniye geri")
                Button { player.togglePlayback() } label: {
                    Label(
                        player.isPlaying ? "Duraklat" : "Oynat",
                        systemImage: player.isPlaying ? "pause.fill" : "play.fill"
                    )
                    .labelStyle(.iconOnly)
                    .frame(width: 24, height: 24)
                }
                .buttonStyle(.bordered)
                .tint(.secondary)
                .controlSize(.large)
                Button { player.skip(by: 5) } label: {
                    Label("5 saniye ileri", systemImage: "goforward.5").labelStyle(.iconOnly)
                }
                .help("5 saniye ileri")
                Spacer()
                Image(systemName: player.volume == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .foregroundStyle(.secondary)
                Slider(value: $player.volume, in: 0...1)
                    .frame(width: 90)
                    .accessibilityLabel(Text("Ses düzeyi"))
                Picker("Hız", selection: $player.playbackRate) {
                    Text("0,75×").tag(0.75)
                    Text("1×").tag(1.0)
                    Text("1,25×").tag(1.25)
                    Text("1,5×").tag(1.5)
                    Text("2×").tag(2.0)
                }
                .labelsHidden()
                .frame(width: 72)
                .help("Oynatma hızı")
            }
            if let errorMessage = player.errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(12)
    }

    private var displayedTime: TimeInterval {
        isScrubbing ? scrubTime : player.currentTime
    }

    private func handleAudioDrop(_ urls: [URL]) -> Bool {
        guard let sourceURL = urls.first(where: AudioFileSupport.isSupported) else { return false }
        return attachAudio(from: sourceURL)
    }

    private func handleAudioSelection(_ result: Result<[URL], Error>) {
        switch result {
        case let .success(urls):
            guard let sourceURL = urls.first else { return }
            guard AudioFileSupport.isSupported(sourceURL) else {
                attachmentError = AppLocalization.string("Desteklenen bir ses dosyası seçin.")
                return
            }
            attachAudio(from: sourceURL)
        case let .failure(error):
            attachmentError = error.localizedDescription
        }
    }

    @discardableResult
    private func attachAudio(from sourceURL: URL) -> Bool {
        guard let interviewID = store.selectedInterviewID else { return false }
        do {
            let destination = try store.attachAudio(from: sourceURL, to: interviewID)
            player.load(url: destination, title: store.selectedInterview?.name ?? sourceURL.lastPathComponent)
            isCollapsed = false
            return true
        } catch {
            attachmentError = error.localizedDescription
            return false
        }
    }
}
