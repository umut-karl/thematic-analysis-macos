import AVFoundation
import Foundation
@preconcurrency import MediaPlayer

@MainActor
final class AudioPlaybackController: NSObject, ObservableObject {
    @Published private(set) var currentTime: TimeInterval = 0
    @Published private(set) var duration: TimeInterval = 0
    @Published private(set) var isPlaying = false
    @Published private(set) var loadedURL: URL?
    @Published private(set) var errorMessage: String?
    @Published var volume: Double = 1 {
        didSet { player?.volume = Float(volume) }
    }
    @Published var playbackRate: Double = 1 {
        didSet {
            player?.enableRate = true
            player?.rate = Float(playbackRate)
            updateNowPlayingInfo()
        }
    }

    private var player: AVAudioPlayer?
    private var progressTimer: Timer?
    private var remoteCommandTargets: [(MPRemoteCommand, Any)] = []
    private var nowPlayingTitle = ""

    override init() {
        super.init()
        configureRemoteCommands()
    }

    isolated deinit {
        progressTimer?.invalidate()
        for (command, target) in remoteCommandTargets { command.removeTarget(target) }
    }

    var hasAudio: Bool { player != nil }
    var fileName: String? { loadedURL?.lastPathComponent }

    func load(url: URL?, title: String) {
        stopTimer()
        player?.stop()
        player = nil
        loadedURL = nil
        currentTime = 0
        duration = 0
        isPlaying = false
        errorMessage = nil
        nowPlayingTitle = title

        guard let url else {
            updateRemoteCommandAvailability()
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }
        do {
            let audioPlayer = try AVAudioPlayer(contentsOf: url)
            audioPlayer.delegate = self
            audioPlayer.volume = Float(volume)
            audioPlayer.enableRate = true
            audioPlayer.rate = Float(playbackRate)
            audioPlayer.prepareToPlay()
            player = audioPlayer
            loadedURL = url
            duration = audioPlayer.duration
            updateRemoteCommandAvailability()
            updateNowPlayingInfo()
        } catch {
            errorMessage = error.localizedDescription
            updateRemoteCommandAvailability()
        }
    }

    func togglePlayback() {
        isPlaying ? pause() : play()
    }

    func play() {
        guard let player else { return }
        if player.currentTime >= player.duration { player.currentTime = 0 }
        guard player.play() else { return }
        isPlaying = true
        startTimer()
        updateNowPlayingInfo()
    }

    func pause() {
        guard let player else { return }
        player.pause()
        currentTime = player.currentTime
        isPlaying = false
        stopTimer()
        updateNowPlayingInfo()
    }

    func seek(to time: TimeInterval) {
        guard let player else { return }
        let target = min(max(0, time), player.duration)
        player.currentTime = target
        currentTime = target
        updateNowPlayingInfo()
    }

    func skip(by interval: TimeInterval) {
        seek(to: currentTime + interval)
    }

    private func startTimer() {
        stopTimer()
        progressTimer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, let player = self.player else { return }
                self.currentTime = player.currentTime
            }
        }
    }

    private func stopTimer() {
        progressTimer?.invalidate()
        progressTimer = nil
    }

    private func configureRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        addTarget(to: center.playCommand) { $0.play() }
        addTarget(to: center.pauseCommand) { $0.pause() }
        addTarget(to: center.togglePlayPauseCommand) { $0.togglePlayback() }
        center.skipForwardCommand.preferredIntervals = [5]
        center.skipBackwardCommand.preferredIntervals = [5]
        addTarget(to: center.skipForwardCommand) { $0.skip(by: 5) }
        addTarget(to: center.skipBackwardCommand) { $0.skip(by: -5) }
        let positionTarget = center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let positionEvent = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            Task { @MainActor [weak self] in self?.seek(to: positionEvent.positionTime) }
            return .success
        }
        remoteCommandTargets.append((center.changePlaybackPositionCommand, positionTarget))
        updateRemoteCommandAvailability()
    }

    private func addTarget(to command: MPRemoteCommand, action: @escaping @MainActor (AudioPlaybackController) -> Void) {
        let target = command.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                action(self)
            }
            return .success
        }
        remoteCommandTargets.append((command, target))
    }

    private func updateRemoteCommandAvailability() {
        let enabled = player != nil
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.isEnabled = enabled
        center.pauseCommand.isEnabled = enabled
        center.togglePlayPauseCommand.isEnabled = enabled
        center.skipForwardCommand.isEnabled = enabled
        center.skipBackwardCommand.isEnabled = enabled
        center.changePlaybackPositionCommand.isEnabled = enabled
    }

    private func updateNowPlayingInfo() {
        guard let player else { return }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = [
            MPMediaItemPropertyTitle: nowPlayingTitle,
            MPMediaItemPropertyAlbumTitle: AppLocalization.string("Kodlama ses kaydı"),
            MPMediaItemPropertyPlaybackDuration: player.duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: player.currentTime,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? playbackRate : 0.0
        ]
    }
}

extension AudioPlaybackController: AVAudioPlayerDelegate {
    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        let completedDuration = player.duration
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.currentTime = completedDuration
            self.isPlaying = false
            self.stopTimer()
            self.updateNowPlayingInfo()
        }
    }
}
