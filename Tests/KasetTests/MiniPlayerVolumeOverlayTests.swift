import Foundation
import Testing
@testable import Kaset

@Suite("Mini player volume overlay", .serialized, .tags(.service))
@MainActor
struct MiniPlayerVolumeOverlayTests {
    var playerService: PlayerService

    init() {
        UserDefaults.standard.removeObject(forKey: "playerVolume")
        UserDefaults.standard.removeObject(forKey: "playerVolumeBeforeMute")
        self.playerService = PlayerService()
    }

    @Test("Command pill stays visible while the volume overlay is presented")
    func commandPillStaysVisibleWhileVolumeOverlayIsPresented() {
        #expect(!MiniPlayerVolumeControl.showsCommandPill(
            isHovering: false,
            panel: .compact,
            isVolumeOverlayPresented: false
        ))
        #expect(MiniPlayerVolumeControl.showsCommandPill(
            isHovering: true,
            panel: .compact,
            isVolumeOverlayPresented: false
        ))
        #expect(MiniPlayerVolumeControl.showsCommandPill(
            isHovering: false,
            panel: .expanded,
            isVolumeOverlayPresented: false
        ))
        #expect(MiniPlayerVolumeControl.showsCommandPill(
            isHovering: false,
            panel: .compact,
            isVolumeOverlayPresented: true
        ))
        #expect(MiniPlayerVolumeControl.showsCommandPill(
            isHovering: false,
            panel: .lyrics,
            isVolumeOverlayPresented: true
        ))
    }

    @Test("Volume button reports the live slider value while dragging")
    func volumeButtonReportsLiveSliderValueWhileDragging() {
        #expect(MiniPlayerVolumeControl.displayedVolume(isAdjusting: true, sliderValue: 0.2, playerVolume: 0.9) == 0.2)
        #expect(MiniPlayerVolumeControl.displayedVolume(isAdjusting: false, sliderValue: 0.2, playerVolume: 0.9) == 0.9)
    }

    @Test("Volume icon and accessibility value follow the volume", arguments: [
        (0.0, "speaker.slash.fill", "0%"),
        (0.25, "speaker.wave.1.fill", "25%"),
        (0.5, "speaker.wave.2.fill", "50%"),
        (1.0, "speaker.wave.2.fill", "100%"),
        (1.5, "speaker.wave.2.fill", "100%"),
    ])
    func volumeIconAndAccessibilityValue(volume: Double, iconName: String, accessibilityValue: String) {
        #expect(MiniPlayerVolumeControl.iconName(volume: volume) == iconName)
        #expect(MiniPlayerVolumeControl.accessibilityValue(volume: volume) == accessibilityValue)
    }

    @Test("Mute button label follows the mute state")
    func muteButtonLabelFollowsMuteState() {
        #expect(MiniPlayerVolumeControl.muteLabel(isMuted: false) == String(localized: "Mute"))
        #expect(MiniPlayerVolumeControl.muteLabel(isMuted: true) == String(localized: "Unmute"))
    }

    @Test("Slider boundary haptics fire only on arrival at either end")
    func sliderBoundaryHapticsFireOnlyOnArrival() {
        #expect(MiniPlayerVolumeControl.reachesBoundary(from: 0.1, to: 0))
        #expect(MiniPlayerVolumeControl.reachesBoundary(from: 0.9, to: 1))
        #expect(!MiniPlayerVolumeControl.reachesBoundary(from: 0, to: 0))
        #expect(!MiniPlayerVolumeControl.reachesBoundary(from: 1, to: 1))
        #expect(!MiniPlayerVolumeControl.reachesBoundary(from: 0, to: 0.1))
        #expect(!MiniPlayerVolumeControl.reachesBoundary(from: 0.4, to: 0.6))
    }

    @Test("Dragging the slider to zero mutes and unmute restores the previous volume")
    func draggingToZeroMutesAndUnmuteRestoresPreviousVolume() async {
        var appliedVolumes: [Double] = []
        self.playerService.applyMusicPlaybackVolume = { appliedVolumes.append($0) }
        self.playerService.setVolumeImmediately(0.6)

        MiniPlayerVolumeControl.editingChanged(true, sliderValue: 0.6, playerService: self.playerService)
        self.playerService.setVolumeImmediately(0.3)
        self.playerService.setVolumeImmediately(0)
        MiniPlayerVolumeControl.editingChanged(false, sliderValue: 0, playerService: self.playerService)

        #expect(appliedVolumes == [0.6, 0.3, 0, 0])
        #expect(self.playerService.isMuted)
        #expect(self.playerService.volumeBeforeMute == 0.6)

        await self.playerService.toggleMute()

        #expect(!self.playerService.isMuted)
        #expect(self.playerService.volume == 0.6)
    }

    @Test("Starting a drag while muted keeps the remembered volume")
    func startingDragWhileMutedKeepsRememberedVolume() async {
        self.playerService.applyMusicPlaybackVolume = { _ in }
        self.playerService.setVolumeImmediately(0.8)
        await self.playerService.toggleMute()
        #expect(self.playerService.isMuted)

        MiniPlayerVolumeControl.editingChanged(true, sliderValue: 0, playerService: self.playerService)
        #expect(self.playerService.volumeBeforeMute == 0.8)

        self.playerService.setVolumeImmediately(0.35)
        MiniPlayerVolumeControl.editingChanged(false, sliderValue: 0.35, playerService: self.playerService)

        #expect(!self.playerService.isMuted)
        #expect(self.playerService.volume == 0.35)
    }

    @Test("Mini player volume controls expose distinct accessibility identifiers")
    func volumeControlsExposeDistinctAccessibilityIdentifiers() {
        #expect(AccessibilityID.MiniPlayer.volumeButton == "miniPlayer.volumeButton")
        #expect(AccessibilityID.MiniPlayer.volumeSlider == "miniPlayer.volumeSlider")
    }
}
