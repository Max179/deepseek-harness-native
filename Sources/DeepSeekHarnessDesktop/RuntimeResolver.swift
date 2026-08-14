import Darwin
import Foundation

struct HarnessRuntime {
    let node: URL
    let dshEntry: URL
}

enum RuntimeResolverError: LocalizedError {
    case nodeNotFound
    case dshNotFound
    case logFileUnavailable

    var errorDescription: String? {
        switch self {
        case .nodeNotFound:
            return "没有找到兼容的 Node.js 22+。"
        case .dshNotFound:
            return "没有找到官方 @deepseek-ai/dsh。"
        case .logFileUnavailable:
            return "无法安全地创建 Harness 日志文件。"
        }
    }
}

enum RuntimeResolver {
    private static let fileManager = FileManager.default
    private static let home = FileManager.default.homeDirectoryForCurrentUser

    static func resolve() throws -> HarnessRuntime {
        guard let node = nodeCandidates().compactMap(validatedNode).first else {
            throw RuntimeResolverError.nodeNotFound
        }
        guard let dshEntry = dshCandidates(for: node).compactMap(validatedDSHEntry).first else {
            throw RuntimeResolverError.dshNotFound
        }
        return HarnessRuntime(node: node, dshEntry: dshEntry)
    }

    static func validateRuntime(node: URL, dshEntry: URL) -> HarnessRuntime? {
        guard
            let validatedNode = validatedNode(node),
            let validatedEntry = validatedDSHEntry(dshEntry.path)
        else {
            return nil
        }
        return HarnessRuntime(node: validatedNode, dshEntry: validatedEntry)
    }

    static func logFileHandle() throws -> FileHandle {
        let directory = home
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("Logs", isDirectory: true)
            .appendingPathComponent("DeepSeek Harness Native", isDirectory: true)
        try fileManager.createDirectory(
            at: directory,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        try fileManager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)

        let logURL = directory.appendingPathComponent("dsh.log")
        let descriptor = open(logURL.path, O_WRONLY | O_CREAT | O_APPEND | O_NOFOLLOW, S_IRUSR | S_IWUSR)
        guard descriptor >= 0 else { throw RuntimeResolverError.logFileUnavailable }
        guard fchmod(descriptor, S_IRUSR | S_IWUSR) == 0 else {
            close(descriptor)
            throw RuntimeResolverError.logFileUnavailable
        }
        return FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
    }

    static func logFileURLIfAvailable() -> URL {
        home
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("Logs", isDirectory: true)
            .appendingPathComponent("DeepSeek Harness Native", isDirectory: true)
            .appendingPathComponent("dsh.log")
    }

    private static func nodeCandidates() -> [URL] {
        var paths: [String] = []
        if let override = ProcessInfo.processInfo.environment["DSH_NATIVE_NODE"], !override.isEmpty {
            paths.append(override)
        }

        paths.append(contentsOf: [
            "/opt/homebrew/bin/node",
            "/usr/local/bin/node",
            home.appendingPathComponent(".volta/bin/node").path,
            home.appendingPathComponent(".asdf/shims/node").path,
            home.appendingPathComponent(".local/share/mise/shims/node").path,
            home.appendingPathComponent(".fnm/aliases/default/bin/node").path
        ])

        paths.append(contentsOf: versionDirectories().map { $0.appendingPathComponent("bin/node").path })
        return uniqueURLs(paths)
    }

    private static func dshCandidates(for node: URL) -> [String] {
        var paths: [String] = []
        if let override = ProcessInfo.processInfo.environment["DSH_NATIVE_ENTRY"], !override.isEmpty {
            paths.append(override)
        }

        let nodePrefix = node.deletingLastPathComponent().deletingLastPathComponent()
        paths.append(nodePrefix.appendingPathComponent("lib/node_modules/@deepseek-ai/dsh/lib/bin.js").path)
        paths.append(contentsOf: [
            "/opt/homebrew/lib/node_modules/@deepseek-ai/dsh/lib/bin.js",
            "/usr/local/lib/node_modules/@deepseek-ai/dsh/lib/bin.js",
            home.appendingPathComponent("Library/Application Support/DeepSeek Harness Native/runtime/node_modules/@deepseek-ai/dsh/lib/bin.js").path
        ])
        paths.append(contentsOf: versionDirectories().map {
            $0.appendingPathComponent("lib/node_modules/@deepseek-ai/dsh/lib/bin.js").path
        })
        return uniqueStrings(paths)
    }

    private static func versionDirectories() -> [URL] {
        let root = home.appendingPathComponent(".nvm/versions/node", isDirectory: true)
        let directories = (try? fileManager.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        )) ?? []
        return directories.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedDescending }
    }

    private static func validatedNode(_ candidate: URL) -> URL? {
        let url = candidate.resolvingSymlinksInPath()
        guard
            fileManager.isExecutableFile(atPath: url.path),
            isNotGroupOrWorldWritable(url),
            isNotGroupOrWorldWritable(url.deletingLastPathComponent())
        else {
            return nil
        }
        let process = Process()
        let output = Pipe()
        process.executableURL = url
        process.arguments = ["--version"]
        process.environment = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin"]
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            process.waitUntilExit()
            let data = output.fileHandleForReading.readDataToEndOfFile()
            let version = String(data: data, encoding: .utf8) ?? ""
            let major = version.trimmingCharacters(in: .whitespacesAndNewlines)
                .trimmingCharacters(in: CharacterSet(charactersIn: "v"))
                .split(separator: ".")
                .first
                .flatMap { Int($0) } ?? 0
            return process.terminationStatus == 0 && major >= 22 ? url : nil
        } catch {
            return nil
        }
    }

    private static func validatedDSHEntry(_ path: String) -> URL? {
        let entry = URL(fileURLWithPath: path).resolvingSymlinksInPath()
        guard
            entry.lastPathComponent == "bin.js",
            fileManager.fileExists(atPath: entry.path),
            isNotGroupOrWorldWritable(entry),
            isNotGroupOrWorldWritable(entry.deletingLastPathComponent())
        else {
            return nil
        }

        let packageRoot = entry.deletingLastPathComponent().deletingLastPathComponent()
        let packageJSON = packageRoot.appendingPathComponent("package.json")
        guard
            isNotGroupOrWorldWritable(packageJSON),
            isNotGroupOrWorldWritable(packageRoot),
            let data = try? Data(contentsOf: packageJSON, options: [.mappedIfSafe]),
            let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            object["name"] as? String == "@deepseek-ai/dsh",
            let version = object["version"] as? String,
            !version.isEmpty
        else {
            return nil
        }
        return entry
    }

    private static func isNotGroupOrWorldWritable(_ url: URL) -> Bool {
        guard
            let attributes = try? fileManager.attributesOfItem(atPath: url.path),
            let permissions = attributes[.posixPermissions] as? NSNumber
        else {
            return false
        }
        return permissions.intValue & 0o022 == 0
    }

    private static func uniqueURLs(_ paths: [String]) -> [URL] {
        uniqueStrings(paths).map { URL(fileURLWithPath: $0) }
    }

    private static func uniqueStrings(_ values: [String]) -> [String] {
        var seen = Set<String>()
        return values.filter { seen.insert($0).inserted }
    }
}
