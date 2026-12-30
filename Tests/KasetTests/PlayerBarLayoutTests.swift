import CoreGraphics
import Testing
@testable import Kaset

struct PlayerBarLayoutTests {
    @Test("Music retains existing details widths whenever controls fit")
    func unscaledRows() {
        let regular = PlayerBarLayout.MusicRow(availableWidth: 810, hiddenControls: [], hasMixTracks: true)
        #expect(!regular.isCompact)
        #expect(regular.detailsWidth == 234)
        #expect(regular.scale == .standard)
        let compact = PlayerBarLayout.MusicRow(availableWidth: 614, hiddenControls: [], hasMixTracks: true)
        #expect(compact.isCompact)
        #expect(compact.detailsWidth == 152)
        #expect(compact.scale == .standard)
    }

    @Test("Wide Music rows give the requested size to every control", arguments: MainWindowScale.allCases)
    func wideRow(scale: MainWindowScale) {
        let row = PlayerBarLayout.MusicRow(availableWidth: 1100, hiddenControls: [], hasMixTracks: true, scale: scale)
        #expect(!row.isCompact)
        #expect(row.detailsWidth == scale.scaled(234))
        #expect(row.optionsWidth == scale.scaled(142))
        #expect(row.scale == scale)
    }

    @Test("Narrow Music rows use the largest fitting native size", arguments: MainWindowScale.allCases, [220, 300])
    func narrowRow(scale: MainWindowScale, sidebarWidth: CGFloat) {
        let available = MainWindowLayout.minimumWidth - scale.scaled(sidebarWidth + 32)
        let row = PlayerBarLayout.MusicRow(availableWidth: available, hiddenControls: [], hasMixTracks: true, scale: scale)
        let transport = PlayerBarLayout.buttonGroupWidth(9)
        let fixedWidth = row.detailsWidth + row.optionsWidth
        let buttonsAndGaps = transport + 2 * PlayerBarLayout.MusicRow.spacing
        #expect(row.options == PlayerBarControl.playbackOptions)
        #expect(fixedWidth + row.scale.scaled(buttonsAndGaps) <= available)
        #expect(row.scale.rawValue <= scale.rawValue)
        if row.scale != scale, let bigger = row.scale.bigger {
            #expect(bigger.scaled(152 + 142 + buttonsAndGaps) > available)
        }
    }

    @Test("Only a visible mix menu consumes a button slot", arguments: MainWindowScale.allCases)
    func mixMenu(scale: MainWindowScale) {
        let width = scale.scaled(595)
        let plain = PlayerBarLayout.MusicRow(availableWidth: width, hiddenControls: [], hasMixTracks: false, scale: scale)
        let hidden = PlayerBarLayout.MusicRow(availableWidth: width, hiddenControls: [.mixTracks], hasMixTracks: true, scale: scale)
        let mix = PlayerBarLayout.MusicRow(availableWidth: width, hiddenControls: [], hasMixTracks: true, scale: scale)
        #expect(plain.scale == scale)
        #expect(hidden.scale == scale)
        #expect(mix.scale == (scale.smaller ?? scale))
    }

    @Test("Hidden controls free width before reducing the Music controls' scale")
    func customizedRow() {
        let row = PlayerBarLayout.MusicRow(availableWidth: 550, hiddenControls: [.volume, .video], hasMixTracks: true)
        #expect(row.options == [.lyrics, .queue, .miniPlayer])
        #expect(row.optionsWidth == 108)
        #expect(row.scale == .standard)
    }
}
