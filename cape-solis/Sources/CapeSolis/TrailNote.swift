#if arch(wasm32)
import JavaScriptKit

@MainActor
final class TrailNote {
    private enum Failure: Error { case unavailable }
    private var newestEdit = 0

    static func application(privateFiles: String?) -> TrailNote { TrailNote() }

    func restore() async throws -> String {
        guard let storage = JSObject.global.capeSolis.object,
            let text = storage.read!().string
        else { throw Failure.unavailable }
        return text
    }

    func save(_ text: String, edit: Int) async throws {
        guard edit > newestEdit else { return }
        newestEdit = edit
        guard let storage = JSObject.global.capeSolis.object,
            storage.write!(text).boolean == true
        else { throw Failure.unavailable }
    }
}
#else
#if os(Android) || os(Linux)
import FoundationEssentials
#else
import Foundation
#endif

actor TrailNote {
    private let directory: URL?
    private var newestEdit = 0

    init(directory: URL?) {
        self.directory = directory
    }

    static func application(privateFiles: String?) -> TrailNote {
        #if os(Android)
        let directory = privateFiles.map { URL(fileURLWithPath: $0, isDirectory: true) }
        #else
        let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first?.appendingPathComponent("CapeSolis", isDirectory: true)
        #endif
        return TrailNote(directory: directory)
    }

    private func location() throws -> URL {
        guard let directory else { throw CocoaError(.fileNoSuchFile) }
        return directory.appendingPathComponent("trail-note.txt")
    }

    func restore() throws -> String {
        let file = try location()
        do {
            return try String(contentsOf: file, encoding: .utf8)
        } catch let error as CocoaError
            where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile
        {
            return ""
        }
    }

    // Tasks created by successive edits can reach this actor out of order.
    func save(_ text: String, edit: Int) throws {
        guard edit > newestEdit else { return }
        newestEdit = edit
        let file = try location()
        try FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: file, atomically: true, encoding: .utf8)
    }
}
#endif
