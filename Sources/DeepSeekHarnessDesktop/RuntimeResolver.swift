import Foundation

struct HarnessRuntime {
    let node: URL
    let dshEntry: URL
}

enum RuntimeResolverError: LocalizedError {
    case nodeNotFound
    case dshNotFound

    var errorDescription: String? {
        switch self {
        case .nodeNotFound:
            return "没有找到兼容的 Node.js 22+。"
        case .dshNotFound:
            return "没有找到官方 @deepseek-ai/dsh。"
        }
    }
}

enum RuntimeResolver {
    private static let fileManager = FileManager.default
    private static let home = FileManager.default.homeDirectoryForCurrentUser

    static func resolve() throws -> HarnessRuntime {
        guard let node = nodeCandidates().first(where: isCompatibleNode) else {
            throw RuntimeResolverError.nodeNotFound
        }
        guard let dshPath = dshCandidates(for: node).first(where: fileManager.fileExists(atPath:)) else {
            throw RuntimeResolverError.dshNotFound
        }
        return HarnessRuntime(node: node, dshEntry: URL(fileURLWithPath: dshPath))
    }

    static func logFileURL() throws -> URL {
        let directory = home
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("Logs", isDirectory: true)
            .appendingPathComponent("DeepSeek Harness Native", isDirectory: true)
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appendingPathComponent("dsh.log")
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

    private static func isCompatibleNode(_ url: URL) -> Bool {
        guard fileManager.isExecutableFile(atPath: url.path) else { return false }
        let process = Process()
        let output = Pipe()
        process.executableURL = url
        process.arguments = ["--version"]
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
            return process.terminationStatus == 0 && major >= 22
        } catch {
            return false
        }
    }

    private static func uniqueURLs(_ paths: [String]) -> [URL] {
        uniqueStrings(paths).map { URL(fileURLWithPath: $0) }
    }

    private static func uniqueStrings(_ values: [String]) -> [String] {
        var seen = Set<String>()
        return values.filter { seen.insert($0).inserted }
    }
}
