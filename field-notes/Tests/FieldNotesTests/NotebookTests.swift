import Foundation
import Testing

@testable import FieldNotes

@Test @MainActor
func surveySurvivesReopeningAndRejectedWrite() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let provider = NotebookProvider(directory: directory)
    #expect(try await provider.restore() == nil)
    let survey = try await provider.fetchObservation()
    #expect(survey.contains("Moon jelly"))
    try await provider.save(survey)
    await #expect(throws: NotebookError.invalidData) {
        try await provider.save(String(repeating: "é", count: 32769))
    }
    let reopened = NotebookProvider(directory: directory)
    #expect(try await reopened.restore() == survey)
}
