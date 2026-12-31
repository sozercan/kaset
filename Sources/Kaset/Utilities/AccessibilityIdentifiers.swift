import Foundation

enum AccessibilityID {
    static func isAuxiliaryPlayerWindowIdentifier(_ identifier: String?) -> Bool {
        [VideoWindow.container, MiniPlayer.container, YouTubeContent.videoWindow].contains(identifier)
    }

    enum Sidebar {
        static let container = "sidebar"

        static func section(_ section: SidebarSection) -> String {
            "sidebar.section.\(section.rawValue)"
        }
    }

    enum PlayerBar {
        static let nowPlayingButton = "playerBar.nowPlayingButton"
        static let playPauseButton = "playerBar.playPause"
        static let previousButton = "playerBar.previous"
        static let nextButton = "playerBar.next"
        static let shuffleButton = "playerBar.shuffle"
        static let repeatButton = "playerBar.repeat"
        static let likeButton = "playerBar.like"
        static let dislikeButton = "playerBar.dislike"
        static let lyricsButton = "playerBar.lyrics"
        static let queueButton = "playerBar.queue"
        static let miniPlayerButton = "playerBar.miniPlayer"
        static let videoButton = "playerBar.video"
        static let airplayButton = "playerBar.airplayButton"
        static let mixTracksButton = "playerBar.mixTracks"
        static let adIndicator = "playerBar.adIndicator"
        static let volumeSlider = "playerBar.volumeSlider"
        static let trackTitle = "playerBar.trackTitle"
        static let trackArtist = "playerBar.trackArtist"
        static let thumbnail = "playerBar.thumbnail"
    }

    enum MiniPlayer {
        static let container = "miniPlayer"
        static let playPauseButton = "miniPlayer.playPause"
        static let previousButton = "miniPlayer.previous"
        static let nextButton = "miniPlayer.next"
        static let likeButton = "miniPlayer.like"
        static let shuffleButton = "miniPlayer.shuffle"
        static let repeatButton = "miniPlayer.repeat"
        static let closeButton = "miniPlayer.close"
        static let minimizeButton = "miniPlayer.minimize"
        static let expandButton = "miniPlayer.expand"
        static let panelToggleButton = "miniPlayer.panelToggle"
        static let lyricsButton = "miniPlayer.lyrics"
        static let lyricsView = "miniPlayer.lyricsView"
        static let queueButton = "miniPlayer.queue"
        static let airplayButton = "miniPlayer.airplay"
        static let volumeButton = "miniPlayer.volumeButton"
        static let volumeSlider = "miniPlayer.volumeSlider"
        static let seekSlider = "miniPlayer.seekSlider"
        static let trackTitle = "miniPlayer.trackTitle"
        static let trackArtist = "miniPlayer.trackArtist"
    }

    enum Queue {
        static let container = "queueView"
        static let scrollView = "queueView.scrollView"
        static let clearButton = "queueView.clearButton"
        static let saveToPlaylistButton = "queueView.saveToPlaylistButton"
        static let removeDuplicatesButton = "queueView.removeDuplicatesButton"
        static let emptyState = "queueView.emptyState"

        static func row(index: Int) -> String {
            "queueView.row.\(index)"
        }
    }

    enum Lyrics {
        static let panel = "lyrics.panel"
        static let fallbackPanel = "lyrics.fallbackPanel"
    }

    enum Home {
        static let scrollView = "homeView.scrollView"
    }

    enum Playlist {
        static let searchField = "playlistDetailView.searchField"
        static let searchButton = "playlistDetailView.searchButton"
    }

    enum Search {
        static let searchField = "searchView.searchField"
        static let clearButton = "searchView.clearButton"
        static let suggestionsContainer = "searchView.suggestions"

        static func suggestion(index: Int) -> String {
            "searchView.suggestion.\(index)"
        }

        static func resultRow(index: Int) -> String {
            "searchView.result.\(index)"
        }
    }

    enum MainWindow {
        static let aiButton = "mainWindow.aiButton"
        static let commandBarOverlay = "mainWindow.commandBarOverlay"
        static let commandBarInput = "mainWindow.commandBarInput"
    }

    enum Explore {
        static let scrollView = "exploreView.scrollView"
    }

    enum History {
        static let scrollView = "historyView.scrollView"
    }

    enum VideoWindow {
        static let container = "videoWindow"
    }
}

extension AccessibilityID.YouTubeContent {
    static let videoWindow = "youtubeContent.videoWindow"
    static let videoWindowFloatOnTop = "youtubeContent.videoWindow.floatOnTop"
}
