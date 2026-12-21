import AppKit

// Each recording is panned for the Mac playing it. Departures play on
// the sending side and arrivals play on the receiving side.
final class PortalAudio {
    enum Cue: String, CaseIterable {
        case tick, depart, arrive

        func filename(on side: DividerSide) -> String {
            rawValue + (side == .left ? "-left" : "-right")
        }
    }

    private var sounds = [String: NSSound]()

    init() {
        for cue in Cue.allCases {
            for side in [DividerSide.left, .right] {
                let name = cue.filename(on: side)
                guard let url = Bundle.main.url(forResource: name, withExtension: "wav", subdirectory: "Portal"),
                      let sound = NSSound(contentsOf: url, byReference: false) else { continue }
                sounds[name] = sound
            }
        }
    }

    func play(_ cue: Cue, side: DividerSide) {
        sounds[cue.filename(on: side)]?.play()
    }

    func stop() {
        for sound in sounds.values where sound.isPlaying { sound.stop() }
    }
}
