import Darwin
import Foundation

enum LoopbackServiceError: LocalizedError {
    case socketCreationFailed
    case bindFailed
    case portLookupFailed

    var errorDescription: String? {
        switch self {
        case .socketCreationFailed:
            return "无法创建本地网络端口。"
        case .bindFailed:
            return "无法分配本地网络端口。"
        case .portLookupFailed:
            return "无法读取本地网络端口。"
        }
    }
}

enum LoopbackPort {
    static func allocate() throws -> Int {
        let descriptor = socket(AF_INET, SOCK_STREAM, 0)
        guard descriptor >= 0 else { throw LoopbackServiceError.socketCreationFailed }
        defer { close(descriptor) }

        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = 0
        address.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))

        let bindResult = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(descriptor, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bindResult == 0 else { throw LoopbackServiceError.bindFailed }

        var resolvedAddress = sockaddr_in()
        var resolvedLength = socklen_t(MemoryLayout<sockaddr_in>.size)
        let lookupResult = withUnsafeMutablePointer(to: &resolvedAddress) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                getsockname(descriptor, $0, &resolvedLength)
            }
        }
        guard lookupResult == 0 else { throw LoopbackServiceError.portLookupFailed }
        return Int(UInt16(bigEndian: resolvedAddress.sin_port))
    }
}

enum LoopbackProbe {
    private static let responseLimit = 64 * 1024

    static func matchesHarness(port: Int, completion: @escaping (Bool) -> Void) {
        DispatchQueue.global(qos: .utility).async {
            let result = matchesHarness(port: port)
            DispatchQueue.main.async { completion(result) }
        }
    }

    private static func matchesHarness(port: Int) -> Bool {
        let descriptor = socket(AF_INET, SOCK_STREAM, 0)
        guard descriptor >= 0 else { return false }
        defer { close(descriptor) }

        var noSignal: Int32 = 1
        setsockopt(descriptor, SOL_SOCKET, SO_NOSIGPIPE, &noSignal, socklen_t(MemoryLayout<Int32>.size))
        var timeout = timeval(tv_sec: 0, tv_usec: 800_000)
        setsockopt(descriptor, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(descriptor, SOL_SOCKET, SO_SNDTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))

        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = in_port_t(UInt16(port).bigEndian)
        address.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))

        let connectResult = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                connect(descriptor, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard connectResult == 0 else { return false }

        let request = "GET / HTTP/1.1\r\nHost: 127.0.0.1:\(port)\r\nAccept: text/html\r\nConnection: close\r\n\r\n"
        guard let requestData = request.data(using: .utf8) else { return false }
        let requestSent = requestData.withUnsafeBytes { rawBuffer -> Bool in
            guard let baseAddress = rawBuffer.baseAddress else { return false }
            var offset = 0
            while offset < rawBuffer.count {
                let count = send(descriptor, baseAddress.advanced(by: offset), rawBuffer.count - offset, 0)
                guard count > 0 else { return false }
                offset += count
            }
            return true
        }
        guard requestSent else { return false }

        var response = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while response.count < responseLimit {
            let remaining = min(buffer.count, responseLimit - response.count)
            let count = recv(descriptor, &buffer, remaining, 0)
            guard count > 0 else { break }
            response.append(contentsOf: buffer.prefix(count))
        }

        guard let text = String(data: response, encoding: .utf8) else { return false }
        let statusOK = text.hasPrefix("HTTP/1.1 200") || text.hasPrefix("HTTP/1.0 200")
        let signatureOK = text.contains("window.__DSH_BOOT__ =")
        return statusOK && signatureOK
    }
}

enum LocalHarnessInspector {
    static func isVerifiedOfficialHarness(port: Int) -> Bool {
        guard
            let pidText = commandOutput(
                executable: "/usr/sbin/lsof",
                arguments: ["-nP", "-iTCP:\(port)", "-sTCP:LISTEN", "-t"]
            )?.split(whereSeparator: \.isNewline).first,
            let pid = Int32(pidText),
            let uidText = commandOutput(
                executable: "/bin/ps",
                arguments: ["-p", "\(pid)", "-o", "uid="]
            )?.trimmingCharacters(in: .whitespacesAndNewlines),
            let uid = uid_t(uidText),
            uid == getuid(),
            let arguments = processArguments(pid: pid),
            arguments.count >= 3,
            RuntimeResolver.validateRuntime(
                node: URL(fileURLWithPath: arguments[0]),
                dshEntry: URL(fileURLWithPath: arguments[1])
            ) != nil
        else {
            return false
        }

        return arguments[2] == "web"
    }

    private static func processArguments(pid: Int32) -> [String]? {
        var query = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&query, u_int(query.count), nil, &size, nil, 0) == 0, size > 0 else {
            return nil
        }

        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctl(&query, u_int(query.count), &buffer, &size, nil, 0) == 0 else {
            return nil
        }

        var argumentCount: Int32 = 0
        withUnsafeMutableBytes(of: &argumentCount) { countBuffer in
            buffer.withUnsafeBytes { sourceBuffer in
                countBuffer.copyBytes(from: sourceBuffer.prefix(MemoryLayout<Int32>.size))
            }
        }
        guard argumentCount > 0 else { return nil }

        var index = MemoryLayout<Int32>.size
        while index < size, buffer[index] != 0 { index += 1 }
        while index < size, buffer[index] == 0 { index += 1 }

        var arguments: [String] = []
        while index < size, arguments.count < Int(argumentCount) {
            let start = index
            while index < size, buffer[index] != 0 { index += 1 }
            guard index > start, let argument = String(bytes: buffer[start..<index], encoding: .utf8) else {
                return nil
            }
            arguments.append(argument)
            while index < size, buffer[index] == 0 { index += 1 }
        }
        return arguments.count == Int(argumentCount) ? arguments : nil
    }

    private static func commandOutput(executable: String, arguments: [String]) -> String? {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.environment = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin"]
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else { return nil }
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            return String(data: data, encoding: .utf8)
        } catch {
            return nil
        }
    }
}
