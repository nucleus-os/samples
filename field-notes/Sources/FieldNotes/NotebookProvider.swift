#if arch(wasm32)
import JavaScriptEventLoop
import JavaScriptKit

struct NotebookProvider: NotebookServices {
    func restore() async throws -> String? { try await perform("read") }
    func save(_ snapshot: String) async throws { _ = try await perform("write", snapshot) }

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
#if os(Android)
import Android
import FoundationEssentials
#else
import Foundation
#endif

struct NotebookProvider: NotebookServices {
    private let disk: NotebookDisk

    #if os(Android)
    init(privateFiles: String?) {
        disk = NotebookDisk(directory: privateFiles.map { URL(fileURLWithPath: $0, isDirectory: true) })
    }
    #else
    init(directory: URL? = nil) {
        disk = NotebookDisk(directory: directory)
    }
    #endif

    func restore() async throws -> String? { try await disk.restore() }
    func save(_ snapshot: String) async throws { try await disk.save(snapshot) }
}

private actor NotebookDisk {
    let directory: URL?

    init(directory: URL?) {
        self.directory = directory
    }

    private func location() throws -> URL {
        if let directory { return directory.appendingPathComponent("observations.txt") }
        #if os(Android)
        throw NotebookError.unavailable
        #else
        let root = try FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil,
            create: false)
        return root.appendingPathComponent("NucleusFieldNotesSample/observations.txt")
        #endif
    }

    func restore() throws -> String? {
        #if os(Android)
        // FoundationEssentials has no FileHandle. Read one byte past the
        // limit so an oversized file cannot look like a valid short note.
        let path = try location().path(percentEncoded: false)
        guard let file = fopen(path, "rb") else {
            if errno == ENOENT { return nil }
            throw NotebookError.unavailable
        }
        defer { fclose(file) }
        var data = Data(count: 65537)
        let count = data.withUnsafeMutableBytes { buffer in
            // The fixed, nonempty allocation above guarantees an address.
            fread(buffer.baseAddress!, 1, buffer.count, file)
        }
        guard ferror(file) == 0 else { throw NotebookError.unavailable }
        data.count = count
        #else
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
        #endif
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
        } catch let error as CocoaError where error.code == .fileWriteOutOfSpace {
            throw NotebookError.quota
        }
    }
}
#endif

extension NotebookProvider {
    func fetchObservation() async throws -> String {
        try Task.checkCancellation()
        return "Moon jelly drifting over eelgrass    ·    19:45\n"
    }
}
