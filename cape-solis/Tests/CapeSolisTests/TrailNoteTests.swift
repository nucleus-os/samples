import Foundation
import Testing

@testable import CapeSolis

@Test func editsSurviveReopening() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let note = TrailNote(directory: directory)
    #expect(try await note.restore() == "")
    try await note.save("Café by the sea 🌊", edit: 2)
    try await note.save("Caf", edit: 1)
    let reopened = TrailNote(directory: directory)
    #expect(try await reopened.restore() == "Café by the sea 🌊")
    try await reopened.save("", edit: 1)
    #expect(try await TrailNote(directory: directory).restore() == "")
}

@Test func missingPrivateDirectoryIsReported() async {
    let note = TrailNote(directory: nil)
    await #expect(throws: CocoaError.self) { try await note.restore() }
    await #expect(throws: CocoaError.self) { try await note.save("Pier", edit: 1) }
}

@Test func unreadableNoteIsNotTreatedAsMissing() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let file = directory.appendingPathComponent("trail-note.txt")
    try Data([0xff, 0xfe, 0xff]).write(to: file)
    let note = TrailNote(directory: directory)
    await #expect(throws: (any Error).self) { try await note.restore() }
}
