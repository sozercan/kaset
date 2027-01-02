import SwiftUI

struct PlayerControl {
    let symbol: String
    let label: String
    var value: String?
    var isActive = false
    var isEnabled = true
    var badge: String?
    var isDimmed = false
    let action: () -> Void

    static func volumeSymbol(_ volume: Double) -> String {
        if volume == 0 {
            return "speaker.slash.fill"
        }
        return volume < 0.5 ? "speaker.wave.1.fill" : "speaker.wave.2.fill"
    }
}

@MainActor
extension PlayerControl {
    static func playPause(_ player: PlayerService) -> PlayerControl {
        let willPause = player.binding.wantsPlayback
        return PlayerControl(
            symbol: willPause ? "pause.fill" : "play.fill",
            label: willPause ? String(localized: "Pause") : String(localized: "Play")
        ) {
            HapticService.playback()
            Task { await player.playPause() }
        }
    }

    static func previous(_ player: PlayerService) -> PlayerControl {
        PlayerControl(symbol: "backward.fill", label: String(localized: "Previous track"), isEnabled: player.currentEpisode == nil) {
            HapticService.playback()
            Task { await player.previous() }
        }
    }

    static func next(_ player: PlayerService) -> PlayerControl {
        PlayerControl(symbol: "forward.fill", label: String(localized: "Next track"), isEnabled: player.currentEpisode == nil) {
            HapticService.playback()
            Task { await player.next() }
        }
    }

    static func shuffle(_ player: PlayerService, cyclesSmartShuffle: Bool = true) -> PlayerControl {
        let value = switch player.shuffleMode {
        case .off: String(localized: "Off")
        case .on: String(localized: "On")
        case .smart: String(localized: "Smart")
        }
        return PlayerControl(
            symbol: "shuffle",
            label: String(localized: "Shuffle"),
            value: value,
            isActive: player.shuffleEnabled,
            isEnabled: player.currentTrack != nil,
            badge: player.shuffleMode == .smart ? "sparkles" : nil,
            isDimmed: player.isApplyingSmartShuffle
        ) {
            HapticService.toggle()
            if cyclesSmartShuffle {
                player.cycleShuffleMode()
            } else {
                player.toggleShuffle()
            }
        }
    }

    static func repeatMode(_ player: PlayerService) -> PlayerControl {
        let value = switch player.repeatMode {
        case .off: String(localized: "Off")
        case .all: String(localized: "All")
        case .one: String(localized: "One")
        }
        return PlayerControl(
            symbol: player.repeatMode == .one ? "repeat.1" : "repeat",
            label: String(localized: "Repeat"),
            value: value,
            isActive: player.repeatMode != .off,
            isEnabled: player.currentTrack != nil
        ) {
            HapticService.toggle()
            player.cycleRepeatMode()
        }
    }

    static func like(_ player: PlayerService) -> PlayerControl {
        let isLiked = player.currentTrackLikeStatus == .like
        return PlayerControl(
            symbol: isLiked ? "hand.thumbsup.fill" : "hand.thumbsup",
            label: String(localized: "Like"),
            value: isLiked ? String(localized: "Liked") : String(localized: "Not liked"),
            isActive: isLiked,
            isEnabled: player.currentTrack != nil
        ) {
            HapticService.toggle()
            player.likeCurrentTrack()
        }
    }

    static func dislike(_ player: PlayerService) -> PlayerControl {
        let isDisliked = player.currentTrackLikeStatus == .dislike
        return PlayerControl(
            symbol: isDisliked ? "hand.thumbsdown.fill" : "hand.thumbsdown",
            label: String(localized: "Dislike"),
            value: isDisliked ? String(localized: "Disliked") : String(localized: "Not disliked"),
            isActive: isDisliked,
            isEnabled: player.currentTrack != nil
        ) {
            HapticService.toggle()
            player.dislikeCurrentTrack()
        }
    }

    static func lyrics(_ player: PlayerService) -> PlayerControl {
        PlayerControl(
            symbol: player.showLyrics ? "quote.bubble.fill" : "quote.bubble",
            label: String(localized: "Lyrics"),
            value: player.showLyrics ? String(localized: "Showing") : String(localized: "Hidden"),
            isActive: player.showLyrics
        ) {
            HapticService.toggle()
            withAnimation(AppAnimation.standard) { player.showLyrics.toggle() }
        }
    }

    static func queue(_ player: PlayerService) -> PlayerControl {
        PlayerControl(
            symbol: "list.bullet",
            label: String(localized: "Queue"),
            value: player.showQueue ? String(localized: "Showing") : String(localized: "Hidden"),
            isActive: player.showQueue
        ) {
            HapticService.toggle()
            withAnimation(AppAnimation.standard) { player.showQueue.toggle() }
        }
    }

    static func video(_ player: PlayerService) -> PlayerControl {
        let canShow = Self.canShowVideo(player)
        return PlayerControl(
            symbol: player.showVideo ? "pip.exit" : "pip.enter",
            label: String(localized: "Video"),
            value: player.showVideo ? String(localized: "Playing") : String(localized: "Off"),
            isActive: player.showVideo,
            isEnabled: canShow
        ) {
            guard canShow else { return }
            HapticService.toggle()
            withAnimation(AppAnimation.standard) { player.showVideo.toggle() }
        }
    }

    static func miniPlayer(_ player: PlayerService, before: (() -> Void)? = nil) -> PlayerControl {
        let isVisible = player.isMiniPlayerVisible
        return PlayerControl(
            symbol: isVisible ? "macwindow" : "rectangle.inset.bottomright.filled",
            label: isVisible ? String(localized: "Return to Kaset") : String(localized: "Switch to Mini Player"),
            value: isVisible ? String(localized: "Showing") : String(localized: "Hidden"),
            isActive: isVisible
        ) {
            HapticService.toggle()
            before?()
            player.presentation.toggleMiniPlayer(mode: .switchFromMainWindow)
        }
    }

    static func mute(_ player: PlayerService) -> PlayerControl {
        PlayerControl(
            symbol: self.volumeSymbol(player.volume),
            label: player.isMuted ? String(localized: "Unmute") : String(localized: "Mute"),
            isActive: player.isMuted
        ) {
            Task { await player.toggleMute() }
        }
    }

    static func airPlay(_ player: PlayerService, anchor: AirPlayPickerAnchor) -> PlayerControl {
        let connected = player.isAirPlaying
        let name = connected && !player.isAirPlayConnected ? player.nativeAirPlay.receiverName : nil
        return PlayerControl(
            symbol: "airplayaudio",
            label: name.map { "AirPlay: \($0)" } ?? (connected ? String(localized: "AirPlay Connected") : String(localized: "AirPlay")),
            isActive: connected,
            isEnabled: player.currentTrack != nil
        ) {
            HapticService.toggle()
            player.showAirPlayPicker(from: anchor.view)
        }
    }

    private static func canShowVideo(_ player: PlayerService) -> Bool {
        guard player.currentTrack != nil else { return false }
        if UITestConfig.isUITestMode, UITestConfig.environmentValue(for: UITestConfig.mockHasVideoKey) == "true" {
            return true
        }
        return player.currentTrackHasVideo
    }
}
