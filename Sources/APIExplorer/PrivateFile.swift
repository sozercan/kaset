import Darwin
import Foundation

enum PrivateFile {
    enum Input {
        case body
        case prompt
        case token

        var limit: Int {
            self == .body ? 2 * 1_048_576 : 64 * 1024
        }

        var name: String {
            switch self {
            case .body: "Request body"
            case .prompt: "Prompt"
            case .token: "Access token"
            }
        }
    }

    static func read(_ path: String, as input: Input) throws -> String {
        let data: Data
        if path == "-" {
            guard input != .token else { throw Failure("Access tokens must come from a private file") }
            guard input == .body || isatty(STDIN_FILENO) == 0 else {
                throw Failure("Interactive stdin is not accepted; pipe or redirect the prompt instead")
            }
            data = try Self.readAll(STDIN_FILENO, input: input)
        } else {
            let descriptor = open(Self.expand(path), O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
            guard descriptor >= 0 else { throw Self.posix("Could not open private \(input.name.lowercased()) file") }
            defer { close(descriptor) }
            var status = stat()
            guard fstat(descriptor, &status) == 0, status.st_mode & S_IFMT == S_IFREG else {
                throw Failure("\(input.name) path must be a regular file")
            }
            guard status.st_uid == geteuid(), status.st_mode & 0o077 == 0 else {
                throw Failure("\(input.name) file must be owned by you and owner-only (chmod 600)")
            }
            guard try !Self.hasExtendedACL(descriptor) else {
                throw Failure("\(input.name) file must not have an extended ACL (use chmod -N)")
            }
            data = try Self.readAll(descriptor, input: input)
        }
        guard let text = String(data: data, encoding: .utf8) else { throw Failure("\(input.name) must be valid UTF-8") }
        return text
    }

    static func prompt(_ path: String) throws -> String {
        let prompt = try Self.read(path, as: .prompt).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty, prompt.count <= 16000 else { throw Failure("Prompt must contain 1-16000 characters") }
        return prompt
    }

    static func accessToken(_ path: String) throws -> String {
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~+/=")
        guard let token = try? Self.read(path, as: .token).trimmingCharacters(in: .whitespacesAndNewlines),
              !token.isEmpty, token.utf8.count <= 8192, token.unicodeScalars.allSatisfy(allowed.contains)
        else { throw Failure("Invalid mobile access-token file") }
        return token
    }

    static func requestBody(inline: String?, file: String?) throws -> [String: JSON] {
        let text: String
        switch (inline, file) {
        case let (inline?, nil): text = inline
        case let (nil, file?): text = try Self.read(file, as: .body)
        case (.some, .some): throw Failure("Use either an inline body or --body-file, not both")
        case (nil, nil): throw Failure("A JSON body or --body-file is required")
        }
        guard case let .object(body) = try? JSON(data: Data(text.utf8)) else { throw Failure("Invalid JSON object body") }
        return body
    }

    static func write(_ data: Data, to path: String) throws {
        let url = URL(fileURLWithPath: Self.expand(path))
        var template = Array("\(url.deletingLastPathComponent().path)/.\(url.lastPathComponent).stage.XXXXXX".utf8CString)
        guard mkdtemp(&template) != nil else { throw Self.posix("Could not create private staging directory") }
        let directory = String(decoding: template.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
        defer {
            unlink(directory + "/payload")
            rmdir(directory)
        }
        let directoryDescriptor = open(directory, O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW)
        guard directoryDescriptor >= 0 else { throw Self.posix("Could not open private staging directory") }
        defer { close(directoryDescriptor) }
        try Self.secure(directoryDescriptor, mode: S_IRWXU, type: S_IFDIR)
        let descriptor = openat(directoryDescriptor, "payload", O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC | O_NOFOLLOW, S_IRUSR | S_IWUSR)
        guard descriptor >= 0 else { throw Self.posix("Could not create private output") }
        defer { close(descriptor) }
        try Self.secure(descriptor, mode: S_IRUSR | S_IWUSR, type: S_IFREG)
        try data.withUnsafeBytes { buffer in
            var offset = 0
            while offset < buffer.count, let base = buffer.baseAddress {
                let written = Darwin.write(descriptor, base + offset, buffer.count - offset)
                guard written >= 0 || errno == EINTR else { throw Self.posix("Could not write private output") }
                offset += max(0, written)
            }
        }
        guard fsync(descriptor) == 0 else { throw Self.posix("Could not synchronize private output") }
        guard rename(directory + "/payload", url.path) == 0 else { throw Self.posix("Could not replace output file") }
    }

    static func sameFile(_ first: String, _ second: String) -> Bool {
        let resolve = { (path: String) in URL(fileURLWithPath: Self.expand(path)).resolvingSymlinksInPath().standardizedFileURL }
        let (lhs, rhs) = (resolve(first), resolve(second))
        var (lhsStatus, rhsStatus) = (stat(), stat())
        return lhs == rhs || (lstat(lhs.path, &lhsStatus) == 0 && lstat(rhs.path, &rhsStatus) == 0
            && lhsStatus.st_dev == rhsStatus.st_dev && lhsStatus.st_ino == rhsStatus.st_ino)
    }

    static func descriptor(_ descriptor: Int32, refersTo path: String) -> Bool {
        let output = URL(fileURLWithPath: Self.expand(path)).resolvingSymlinksInPath().standardizedFileURL
        var (input, existing) = (stat(), stat())
        return fstat(descriptor, &input) == 0 && input.st_mode & S_IFMT == S_IFREG
            && lstat(output.path, &existing) == 0 && input.st_dev == existing.st_dev && input.st_ino == existing.st_ino
    }

    private static func readAll(_ descriptor: Int32, input: Input) throws -> Data {
        var result = Data()
        var buffer = [UInt8](repeating: 0, count: 64 * 1024)
        while true {
            let count = buffer.withUnsafeMutableBytes { Darwin.read(descriptor, $0.baseAddress, $0.count) }
            if count == 0 {
                return result
            }
            guard count > 0 || errno == EINTR else { throw Self.posix("Could not read \(input.name.lowercased())") }
            result.append(buffer, count: max(0, count))
            guard result.count <= input.limit else { throw Failure("\(input.name) exceeds its size limit") }
        }
    }

    private static func secure(_ descriptor: Int32, mode: mode_t, type: mode_t) throws {
        guard fchmod(descriptor, mode) == 0 else { throw self.posix("Could not secure private output") }
        if let empty = acl_init(0) {
            defer { acl_free(UnsafeMutableRawPointer(empty)) }
            guard acl_set_fd_np(descriptor, empty, ACL_TYPE_EXTENDED) == 0 || errno == ENOTSUP || errno == EOPNOTSUPP else {
                throw self.posix("Could not clear inherited file access controls")
            }
        }
        var status = stat()
        guard fstat(descriptor, &status) == 0, status.st_mode & S_IFMT == type, status.st_uid == geteuid(),
              status.st_mode & 0o077 == 0, try !Self.hasExtendedACL(descriptor)
        else { throw Failure("File access is not owner-only") }
    }

    private static func hasExtendedACL(_ descriptor: Int32) throws -> Bool {
        errno = 0
        guard let acl = acl_get_fd_np(descriptor, ACL_TYPE_EXTENDED) else {
            guard [ENOENT, ENOTSUP, EOPNOTSUPP].contains(errno) else { throw self.posix("Could not inspect file access controls") }
            return false
        }
        defer { acl_free(UnsafeMutableRawPointer(acl)) }
        var entry: acl_entry_t?
        return acl_get_entry(acl, Int32(ACL_FIRST_ENTRY.rawValue), &entry) == 0
    }

    private static func expand(_ path: String) -> String {
        NSString(string: path).expandingTildeInPath
    }

    private static func posix(_ description: String) -> NSError {
        NSError(domain: NSPOSIXErrorDomain, code: Int(errno), userInfo: [NSLocalizedDescriptionKey: description])
    }
}
