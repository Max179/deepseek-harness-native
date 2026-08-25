import Cocoa
import Darwin
import WebKit

final class AppDelegate: NSObject, NSApplicationDelegate, WKNavigationDelegate {
    private let defaultHarnessPort = 3080
    private var harnessPort: Int?
    private var harnessURL: URL?
    private var serverProcess: Process?
    private var window: NSWindow?
    private var webView: WKWebView?
    private var readinessTimer: Timer?
    private var readinessAttempts = 0

    func applicationDidFinishLaunching(_ notification: Notification) {
        if activateExistingInstance() {
            NSApp.terminate(nil)
            return
        }
        configureMenu()
        startOrAttach()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        readinessTimer?.invalidate()
        if let process = serverProcess, process.isRunning {
            process.terminate()
        }
        return .terminateNow
    }

    private func configureMenu() {
        let mainMenu = NSMenu()
        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "关于 DeepSeek Harness Native", action: #selector(showAbout), keyEquivalent: "")
        appMenu.addItem(NSMenuItem.separator())
        appMenu.addItem(withTitle: "退出 DeepSeek Harness Native", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: "编辑")
        let cutItem = NSMenuItem(title: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        let copyItem = NSMenuItem(title: "复制", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        let pasteItem = NSMenuItem(title: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        let selectAllItem = NSMenuItem(title: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        [cutItem, copyItem, pasteItem, selectAllItem].forEach { editMenu.addItem($0) }
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        let viewMenuItem = NSMenuItem()
        let viewMenu = NSMenu(title: "视图")
        viewMenu.addItem(withTitle: "重新加载", action: #selector(reloadPage), keyEquivalent: "r")
        viewMenuItem.submenu = viewMenu
        mainMenu.addItem(viewMenuItem)
        NSApp.mainMenu = mainMenu
    }

    private func startOrAttach() {
        guard LocalHarnessInspector.isVerifiedOfficialHarness(port: defaultHarnessPort) else {
            startPrivateHarness()
            return
        }

        LoopbackProbe.matchesHarness(port: defaultHarnessPort) { [weak self] ready in
            guard let self else { return }
            if ready {
                self.selectHarness(port: self.defaultHarnessPort)
                self.showWindow()
            } else {
                self.startPrivateHarness()
            }
        }
    }

    private func startPrivateHarness() {
        do {
            let runtime = try RuntimeResolver.resolve()
            let port = try LoopbackPort.allocate()
            selectHarness(port: port)
            try launchHarness(using: runtime, port: port)
            waitUntilReady()
        } catch {
            showError(
                "无法启动 DeepSeek Harness",
                detail: "\(error.localizedDescription)\n\n请安装 Node.js 22+ 和官方 @deepseek-ai/dsh，或通过 DSH_NATIVE_NODE 与 DSH_NATIVE_ENTRY 指定路径。"
            )
        }
    }

    private func selectHarness(port: Int) {
        harnessPort = port
        harnessURL = URL(string: "http://127.0.0.1:\(port)/")
    }

    private func launchHarness(using runtime: HarnessRuntime, port: Int) throws {
        let process = Process()
        process.executableURL = runtime.node
        process.arguments = [runtime.dshEntry.path, "web", "--host", "127.0.0.1", "--port", "\(port)"]

        var environment = ProcessInfo.processInfo.environment
        environment.keys
            .filter { $0.hasPrefix("DYLD_") }
            .forEach { environment.removeValue(forKey: $0) }
        ["LD_PRELOAD", "NODE_OPTIONS", "NODE_PATH"].forEach { environment.removeValue(forKey: $0) }
        let commonPaths = [
            runtime.node.deletingLastPathComponent().path,
            "/opt/homebrew/bin",
            "/usr/local/bin",
            "/usr/bin",
            "/bin"
        ]
        environment["PATH"] = commonPaths.joined(separator: ":")
        process.environment = environment

        let logHandle = try RuntimeResolver.logFileHandle()
        process.standardOutput = logHandle
        process.standardError = logHandle

        try process.run()
        serverProcess = process
    }

    private func waitUntilReady() {
        readinessAttempts = 0
        readinessTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] timer in
            guard let self else { return }
            self.readinessAttempts += 1
            if let process = self.serverProcess, !process.isRunning {
                timer.invalidate()
                self.readinessTimer = nil
                self.showError(
                    "Harness 启动失败",
                    detail: "官方 dsh 进程已退出。请检查日志：\n\(RuntimeResolver.logFileURLIfAvailable().path)"
                )
                return
            }
            self.probeServer { ready in
                if ready {
                    timer.invalidate()
                    self.readinessTimer = nil
                    self.showWindow()
                } else if self.readinessAttempts >= 60 {
                    timer.invalidate()
                    self.readinessTimer = nil
                    self.showError(
                        "Harness 启动超时",
                        detail: "请检查日志：\n\(RuntimeResolver.logFileURLIfAvailable().path)"
                    )
                }
            }
        }
    }

    private func probeServer(completion: @escaping (Bool) -> Void) {
        guard let harnessPort else {
            completion(false)
            return
        }
        LoopbackProbe.matchesHarness(port: harnessPort, completion: completion)
    }

    private func showWindow() {
        guard let harnessURL else {
            showError("无法打开 Harness", detail: "本地 Harness 地址尚未准备好。")
            return
        }
        guard window == nil else {
            window?.makeKeyAndOrderFront(nil)
            return
        }

        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.navigationDelegate = self
        view.allowsBackForwardNavigationGestures = true
        webView = view

        let frame = NSRect(x: 0, y: 0, width: 1280, height: 820)
        let newWindow = NSWindow(
            contentRect: frame,
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        newWindow.title = "DeepSeek Harness"
        newWindow.minSize = NSSize(width: 920, height: 620)
        newWindow.center()
        newWindow.contentView = view
        newWindow.isReleasedWhenClosed = false
        newWindow.makeKeyAndOrderFront(nil)
        newWindow.makeFirstResponder(view)
        window = newWindow
        NSApp.activate(ignoringOtherApps: true)
        view.load(URLRequest(url: harnessURL))
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        guard let target = navigationAction.request.url else {
            decisionHandler(.cancel)
            return
        }
        if isHarnessOrigin(target) || isHarnessBlobURL(target) || target.absoluteString == "about:blank" {
            decisionHandler(.allow)
            return
        }

        let externalSchemes = Set(["http", "https", "mailto"])
        let userInitiated = navigationAction.navigationType == .linkActivated
            || navigationAction.navigationType == .formSubmitted
        if userInitiated, let scheme = target.scheme?.lowercased(), externalSchemes.contains(scheme) {
            NSWorkspace.shared.open(target)
        }
        decisionHandler(.cancel)
    }

    private func isHarnessOrigin(_ target: URL) -> Bool {
        guard let origin = harnessURL else { return false }
        return target.scheme?.lowercased() == origin.scheme?.lowercased()
            && target.host?.lowercased() == origin.host?.lowercased()
            && target.port == origin.port
    }

    private func isHarnessBlobURL(_ target: URL) -> Bool {
        guard target.scheme?.lowercased() == "blob", let origin = harnessURL else { return false }
        return target.absoluteString.hasPrefix("blob:\(origin.absoluteString)")
    }

    private func activateExistingInstance() -> Bool {
        guard let identifier = Bundle.main.bundleIdentifier else { return false }
        let currentPID = getpid()
        guard let existing = NSRunningApplication
            .runningApplications(withBundleIdentifier: identifier)
            .first(where: {
                guard
                    $0.processIdentifier != currentPID,
                    let otherExecutable = $0.executableURL?.resolvingSymlinksInPath(),
                    let currentExecutable = Bundle.main.executableURL?.resolvingSymlinksInPath()
                else {
                    return false
                }
                return otherExecutable == currentExecutable
            })
        else {
            return false
        }
        existing.activate(options: [.activateAllWindows])
        return true
    }

    @objc private func reloadPage() {
        webView?.reload()
    }

    @objc private func showAbout() {
        NSApp.orderFrontStandardAboutPanel(options: [
            .applicationName: "DeepSeek Harness Native",
            .applicationVersion: "0.2.1",
            .credits: NSAttributedString(
                string: "Unofficial lightweight desktop shell for DeepSeek Harness.\nDeepSeek Harness is provided by DeepSeek AI."
            )
        ])
    }

    private func showError(_ title: String, detail: String) {
        let diagnostic = "[DeepSeek Harness Native] \(title): \(detail)\n"
        if let data = diagnostic.data(using: .utf8) {
            try? FileHandle.standardError.write(contentsOf: data)
        }
        let alert = NSAlert()
        alert.alertStyle = .critical
        alert.messageText = title
        alert.informativeText = detail
        alert.runModal()
        NSApp.terminate(nil)
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
