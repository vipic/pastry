import Darwin
import Foundation
import OSLog

enum AppDirectories {
    private static let log = Logger(subsystem: "com.nekutai.pastry", category: "app-directories")

    static func applicationSupportDirectory() -> URL {
        if let appSupport = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first {
            return appSupport.appendingPathComponent(Constants.appName)
        }

        log.error("无法获取 Application Support 目录，停止初始化以避免把用户数据写入临时目录")
        preconditionFailure("Application Support directory unavailable")
    }

    /// `~/Library/Logs/Pastry`（DEBUG 为 Pastry Dev）
    static func logsDirectory() -> URL {
        if let library = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first {
            return library
                .appendingPathComponent("Logs", isDirectory: true)
                .appendingPathComponent(Constants.appName, isDirectory: true)
        }
        return applicationSupportDirectory().appendingPathComponent("LogsFallback", isDirectory: true)
    }

    @discardableResult
    static func ensureDirectory(_ url: URL, logCategory: String) -> Bool {
        do {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            let fd = open(url.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
            guard fd >= 0 else { throw posixError() }
            defer { close(fd) }
            try enforceMode(0o700, kind: S_IFDIR, fd: fd)
            return true
        } catch {
            let logger = Logger(subsystem: "com.nekutai.pastry", category: logCategory)
            let nsError = error as NSError
            logger.error("无法创建目录（\(nsError.domain, privacy: .public) \(nsError.code, privacy: .public)）")
            return false
        }
    }

    /// 只收紧当前用户的普通文件，不跟随符号链接或更改其他硬链接的权限。
    @discardableResult
    static func protectFileIfPresent(_ url: URL) throws -> Bool {
        let fd = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        if fd < 0, errno == ENOENT { return false }
        guard fd >= 0 else { throw posixError() }
        defer { close(fd) }
        try enforceMode(0o600, kind: S_IFREG, fd: fd)
        return true
    }

    static func createPrivateFile(_ url: URL) throws -> FileHandle {
        let fd = open(url.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, mode_t(0o600))
        guard fd >= 0 else { throw posixError() }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        do { try enforceMode(0o600, kind: S_IFREG, fd: fd) }
        catch {
            try? handle.close()
            try? FileManager.default.removeItem(at: url)
            throw error
        }
        return handle
    }

    static func readPrivateData(from url: URL, maxBytes: Int) throws -> Data? {
        let fd = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        if fd < 0, errno == ENOENT { return nil }
        guard fd >= 0 else { throw posixError() }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? handle.close() }
        try enforceMode(0o600, kind: S_IFREG, fd: fd)
        return try handle.read(upToCount: maxBytes)
    }

    static func appendPrivateData(_ data: Data, to url: URL) throws {
        let fd = open(url.path, O_WRONLY | O_APPEND | O_CREAT | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC, mode_t(0o600))
        guard fd >= 0 else { throw posixError() }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? handle.close() }
        try enforceMode(0o600, kind: S_IFREG, fd: fd)
        try handle.write(contentsOf: data)
    }

    /// 在已保护的目录内原子替换，临时文件本身从创建起就不向其他账户开放。
    static func writePrivateData(_ data: Data, to url: URL) throws {
        let temp = url.deletingLastPathComponent().appendingPathComponent(".pastry-write-\(UUID().uuidString)")
        let handle = try createPrivateFile(temp)
        defer { try? FileManager.default.removeItem(at: temp) }
        do {
            try handle.write(contentsOf: data)
            try handle.close()
        } catch {
            try? handle.close()
            throw error
        }
        guard rename(temp.path, url.path) == 0 else { throw posixError() }
    }

    static func makePrivateUpdateDirectory(in parent: URL = FileManager.default.temporaryDirectory) throws -> URL {
        var template = parent.appendingPathComponent("pastry-update-XXXXXX").path.utf8CString
        guard let path = template.withUnsafeMutableBufferPointer({ buffer in
            mkdtemp(buffer.baseAddress!).map { String(cString: $0) }
        }) else { throw posixError() }
        return URL(fileURLWithPath: path, isDirectory: true)
    }

    private static func enforceMode(_ mode: mode_t, kind: mode_t, fd: Int32) throws {
        var info = stat()
        guard fstat(fd, &info) == 0 else { throw posixError() }
        guard info.st_mode & S_IFMT == kind, info.st_uid == geteuid(),
              kind != S_IFREG || info.st_nlink == 1 else { throw POSIXError(.EPERM) }
        if info.st_mode & 0o7777 != mode, fchmod(fd, mode) != 0 { throw posixError() }
    }

    private static func posixError() -> POSIXError {
        POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
    }
}
