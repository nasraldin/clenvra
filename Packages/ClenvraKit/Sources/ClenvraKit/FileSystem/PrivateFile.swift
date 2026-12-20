import Darwin
import Foundation

/// Keep local paths private from file creation, including during atomic settings saves.
enum PrivateFile {
    private static func failure() -> POSIXError {
        POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
    }

    private static func open(_ url: URL, flags: Int32) throws -> FileHandle {
        let fd = Darwin.open(url.path(percentEncoded: false), flags | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK, 0o600)
        guard fd >= 0 else { throw failure() }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        var info = stat()
        guard fstat(fd, &info) == 0 else { throw failure() }
        guard info.st_mode & S_IFMT == S_IFREG, info.st_uid == geteuid(), info.st_nlink == 1 else {
            throw POSIXError(.EPERM)
        }
        if flags & O_CREAT != 0, info.st_mode & 0o777 != 0o600 {
            guard fchmod(fd, 0o600) == 0 else { throw failure() }
        }
        return handle
    }

    static func activityWriter(_ url: URL) throws -> FileHandle {
        try open(url, flags: O_RDWR | O_CREAT | O_APPEND)
    }

    static func read(_ url: URL) throws -> Data {
        let handle = try open(url, flags: O_RDONLY)
        defer { try? handle.close() }
        return try handle.readToEnd() ?? Data()
    }

    static func replace(_ url: URL, with data: Data) throws {
        let temporary = url.deletingLastPathComponent().appending(path: UUID().uuidString)
        let handle = try open(temporary, flags: O_WRONLY | O_CREAT | O_EXCL)
        do {
            try handle.write(contentsOf: data)
            try handle.close()
            guard rename(temporary.path(percentEncoded: false), url.path(percentEncoded: false)) == 0 else {
                throw failure()
            }
        } catch {
            try? FileManager.default.removeItem(at: temporary)
            throw error
        }
    }
}
