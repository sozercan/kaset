import SwiftUI

struct QueueContextMenuButtons: View {
    let playNext: () -> Void
    let addToQueue: () -> Void

    init(playNext: @escaping () -> Void, addToQueue: @escaping () -> Void) {
        self.playNext = playNext
        self.addToQueue = addToQueue
    }

    init(song: Song, playerService: PlayerService) {
        self.playNext = { playerService.queueEditor.insertNextInQueue([song]) }
        self.addToQueue = { playerService.appendToQueue([song]) }
    }

    var body: some View {
        Button(action: self.playNext) {
            Label(String(localized: "Play Next"), systemImage: "text.insert")
        }
        Button(action: self.addToQueue) {
            Label(String(localized: "Add to Queue"), systemImage: "text.append")
        }
    }
}
