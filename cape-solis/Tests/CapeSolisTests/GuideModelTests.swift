import Testing

@testable import CapeSolis

@MainActor
@Test func typingWinsOverLateRestore() {
    let model = GuideModel()
    _ = model.edit("Solis Light 🌅")
    model.restore("Old note")
    model.restore(nil)
    #expect(model.text == "Solis Light 🌅")
    #expect(model.status == .ready)
}

@MainActor
@Test func onlyTheNewestSaveChangesTheWarning() {
    let model = GuideModel()
    model.restore(nil)
    #expect(model.status == .unavailable)
    let first = model.edit("Cove")
    let second = model.edit("Driftwood Cove")
    model.finishSave(second, succeeded: false)
    model.finishSave(first, succeeded: true)
    #expect(model.status == .unsaved)
    let cleared = model.edit("")
    model.finishSave(cleared, succeeded: true)
    model.finishSave(second, succeeded: false)
    #expect(model.status == .ready)
    #expect(model.text.isEmpty)
}
