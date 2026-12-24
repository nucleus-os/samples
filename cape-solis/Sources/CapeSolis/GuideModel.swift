import Observation

@MainActor
@Observable
final class GuideModel {
    enum NoteStatus { case ready, unavailable, unsaved }

    var night = false
    private(set) var text = ""
    private(set) var status = NoteStatus.ready
    @ObservationIgnored private var revision = 0

    // A slow restore must never replace text entered since launch.
    func restore(_ saved: String?) {
        guard revision == 0 else { return }
        if let saved {
            text = saved
        } else {
            status = .unavailable
        }
    }

    func edit(_ value: String) -> Int {
        revision += 1
        text = value
        return revision
    }

    func finishSave(_ edit: Int, succeeded: Bool) {
        guard edit == revision else { return }
        status = succeeded ? .ready : .unsaved
    }
}
