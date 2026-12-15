#if arch(wasm32)
import JavaScriptEventLoop
import JavaScriptKit

struct NotebookProvider: NotebookServices {
    func restore() async throws -> String? { try await perform("read") }
    func save(_ snapshot: String) async throws { _ = try await perform("write", snapshot) }

    func fetchObservation() async throws -> String {
        guard let text = try await perform("import") else { throw NotebookError.invalidData }
        return text
    }

    private func perform(_ action: String, _ text: String = "") async throws -> String? {
        try Task.checkCancellation()
        guard let document = JSObject.global.fieldNotes.object,
            let operation = document.notebook!(action, text).object,
            let promise = operation.result.object
        else { throw NotebookError.unavailable }
        let request = Request(operation)
        let response = try await withTaskCancellationHandler {
            try await JSPromise(unsafelyWrapping: promise).value()
        } onCancel: {
            Task { @MainActor in request.cancel() }
        }
        try Task.checkCancellation()
        switch response.object?.status.string {
        case "ok":
            if action == "write" { return nil }
            guard let value = response.object?.value.string else { throw NotebookError.invalidData }
            return value
        case "missing" where action == "read": return nil
        case "quota": throw NotebookError.quota
        case "conflict": throw NotebookError.conflict
        case "cancelled": throw CancellationError()
        default: throw NotebookError.unavailable
        }
    }

    @MainActor
    private final class Request {
        let operation: JSObject
        init(_ operation: JSObject) { self.operation = operation }
        func cancel() { _ = operation.cancel!() }
    }
}
#else
import Foundation

struct NotebookProvider: NotebookServices {
    private let disk: NotebookDisk

    init(directory: URL? = nil) {
        disk = NotebookDisk(directory: directory)
    }

    func restore() async throws -> String? { try await disk.restore() }
    func save(_ snapshot: String) async throws { try await disk.save(snapshot) }

    func fetchObservation() async throws -> String {
        guard let url = Bundle.module.url(forResource: "survey", withExtension: "txt")
        else { throw NotebookError.unavailable }
        try Task.checkCancellation()
        return try String(contentsOf: url, encoding: .utf8)
    }
}

private actor NotebookDisk {
    let directory: URL?

    init(directory: URL?) {
        self.directory = directory
    }

    private func location() throws -> URL {
        if let directory { return directory.appendingPathComponent("observations.txt") }
        let root = try FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil,
            create: false)
        return root.appendingPathComponent("NucleusFieldNotesSample/observations.txt")
    }

    func restore() throws -> String? {
        let handle: FileHandle
        do {
            handle = try FileHandle(forReadingFrom: location())
        } catch CocoaError.fileReadNoSuchFile, CocoaError.fileNoSuchFile {
            return nil
        }
        defer { try? handle.close() }
        var data = Data()
        while data.count <= 65536, let chunk = try handle.read(upToCount: 65537 - data.count),
            !chunk.isEmpty
        {
            data.append(chunk)
        }
        guard data.count <= 65536, let text = String(data: data, encoding: .utf8)
        else { throw NotebookError.invalidData }
        return text
    }

    func save(_ text: String) throws {
        guard text.utf8.count <= 65536 else { throw NotebookError.invalidData }
        let url = try location()
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Task.checkCancellation()
        do {
            try Data(text.utf8).write(to: url, options: .atomic)
        } catch CocoaError.fileWriteOutOfSpace { throw NotebookError.quota }
    }
}
#endif
