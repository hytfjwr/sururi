import Foundation

/// Why the store could not do what it was asked.
public enum StoreError: Error, Equatable {
    /// The history on disk cannot be opened. Only `deleteAll` helps.
    case unreadable
    /// Its key cannot be used now.
    case locked
    /// Something went wrong that says nothing about the files, or a system call failed.
    case failed
    /// Another process has the history.
    case taken
}

/// Keeps other processes away from the files of a directory for as long as it exists.
final class Lock {
    private let descriptor: Int32

    /// Waits up to `patience` seconds for the one that has it. The lock is on the directory itself,
    /// which stays when everything in it is deleted.
    init(_ directory: URL, patience: Double) throws {
        descriptor = open(directory.path, O_RDONLY | O_CLOEXEC)
        guard descriptor >= 0 else { throw StoreError.failed }
        let end = ContinuousClock.now + .seconds(patience)
        while flock(descriptor, LOCK_EX | LOCK_NB) != 0 {
            guard errno == EWOULDBLOCK || errno == EINTR else { throw StoreError.failed }
            guard ContinuousClock.now < end else { throw StoreError.taken }
            usleep(20_000)
        }
    }

    deinit { if descriptor >= 0 { close(descriptor) } }
}

/// An open file that is closed when it is let go.
final class File {
    private let descriptor: Int32

    /// Opens for appending, creating the file for its owner alone. `truncate` empties it first.
    init(_ url: URL, truncate: Bool = false) throws {
        descriptor = open(url.path, O_WRONLY | O_APPEND | O_CREAT | O_CLOEXEC | (truncate ? O_TRUNC : 0), 0o600)
        guard descriptor >= 0, fchmod(descriptor, 0o600) == 0 else { throw StoreError.failed }
    }

    // It also runs when the initializer has thrown.
    deinit { if descriptor >= 0 { close(descriptor) } }

    func write(_ bytes: [UInt8]) throws {
        try bytes.withUnsafeBytes { buffer in
            var at = 0
            while at < buffer.count {
                guard let base = buffer.baseAddress else { return }
                let n = Darwin.write(descriptor, base + at, buffer.count - at)
                if n < 0 && errno == EINTR { continue }
                guard n > 0 else { throw StoreError.failed }
                at += n
            }
        }
    }

    /// What has been written reaches the disk before anything that is written from now on. A power
    /// cut can still take the last moment.
    func sync() throws {
        guard fcntl(descriptor, F_BARRIERFSYNC) == 0 || fsync(descriptor) == 0 else { throw StoreError.failed }
    }

    func truncate(to length: Int) throws {
        guard ftruncate(descriptor, off_t(length)) == 0 else { throw StoreError.failed }
    }

    var mark: Files.Mark {
        get throws {
            var info = stat()
            guard fstat(descriptor, &info) == 0 else { throw StoreError.failed }
            return Files.Mark(info)
        }
    }
}

enum Files {
    /// Makes a directory for its owner alone, if it is not there.
    static func makeDirectory(_ url: URL) throws {
        try FileManager.default.createDirectory(
            at: url, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        guard chmod(url.path, 0o700) == 0 else { throw StoreError.failed }
    }

    /// Old backups would keep what has been deleted since.
    static func excludeFromBackup(_ url: URL) throws {
        var url = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try url.setResourceValues(values)
    }

    /// Makes the names in a directory last, and all that has been synced before. Without
    /// `F_FULLFSYNC` the disk may keep it to itself for many seconds, and a power cut would bring
    /// back what has been deleted. A failure is nothing that could be undone.
    static func syncDirectory(_ url: URL) {
        let descriptor = open(url.path, O_RDONLY | O_CLOEXEC)
        guard descriptor >= 0 else { return }
        // Not every file system can do it.
        if fcntl(descriptor, F_FULLFSYNC) != 0 { fsync(descriptor) }
        close(descriptor)
    }

    /// Puts a file in place of another in one step and returns it, open for appending.
    @discardableResult
    static func replace(_ url: URL, with bytes: [UInt8]) throws -> File {
        let temporary = url.appendingPathExtension("tmp")
        let file = try File(temporary, truncate: true)
        try file.write(bytes)
        try file.sync()
        guard rename(temporary.path, url.path) == 0 else { throw StoreError.failed }
        syncDirectory(url.deletingLastPathComponent())
        return file
    }

    /// Removes a file, if it is there.
    static func remove(_ url: URL) throws {
        guard unlink(url.path) == 0 || errno == ENOENT else { throw StoreError.failed }
        syncDirectory(url.deletingLastPathComponent())
    }

    /// Tells a file from the one that `replace` puts in its place.
    struct Mark: Equatable {
        private let inode: UInt64
        private let seconds: Int
        private let nanoseconds: Int

        init(_ info: stat) {
            inode = info.st_ino
            seconds = info.st_mtimespec.tv_sec
            nanoseconds = info.st_mtimespec.tv_nsec
        }
    }

    /// Nil if there is no file.
    static func mark(_ url: URL) throws -> Mark? {
        var info = stat()
        guard stat(url.path, &info) != 0 else { return Mark(info) }
        guard errno == ENOENT else { throw StoreError.failed }
        return nil
    }

    /// The bytes of a file, mapped into memory. Nil if there is no file.
    static func map(_ url: URL) throws -> Data? {
        try mark(url) == nil ? nil : Data(contentsOf: url, options: .alwaysMapped)
    }
}
