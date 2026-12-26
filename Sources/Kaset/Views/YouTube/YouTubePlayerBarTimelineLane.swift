import SwiftUI

struct YouTubePlayerBarTimelineLane: View {
    let markers: [PlayerBarProgressMarker]
    let segments: [PlayerBarProgressSegment]
    let isLive: Bool
    let canSeek: Bool
    let controlsWidth: CGFloat
    let onMarkerPreviewChange: (PlayerBarProgressMarker?) -> Void

    @Environment(YouTubePlayerService.self) private var youtubePlayer
    @State private var scrub = SeekScrub.idle

    var body: some View {
        PlayerBarProgressLane(
            scrub: self.$scrub,
            progress: self.youtubePlayer.progress,
            duration: self.youtubePlayer.duration,
            identity: self.youtubePlayer.currentVideo?.videoId ?? "none",
            markers: self.markers,
            segments: self.segments,
            isLive: self.isLive,
            canSeek: self.canSeek,
            isLoading: self.youtubePlayer.isPlaybackLoading,
            controlsWidth: self.controlsWidth,
            onMarkerPreviewChange: self.onMarkerPreviewChange
        ) { self.youtubePlayer.seek(to: $0) }
    }
}
