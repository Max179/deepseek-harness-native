import Cocoa
import WebKit

final class AppDelegate: NSObject, NSApplicationDelegate, WKNavigationDelegate {
    private let harnessURL = URL(string: "http://127.0.0.1:3080/")!
    private var serverProcess: Process?
    private var window: NSWindow?
    private var webView: WKWebView?
    private var readinessTimer: Timer?
    private var readinessAttempts = 0

    func applicationDidFinishLaunching(_ notification: Notification) {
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

        let viewMenuItem = NSMenuItem()
        let viewMenu = NSMenu(title: "视图")
        viewMenu.addItem(withTitle: "重新加载", action: #selector(reloadPage), keyEquivalent: "r")
        viewMenuItem.submenu = viewMenu
        mainMenu.addItem(viewMenuItem)
        NSApp.mainMenu = mainMenu
    }

    private func startOrAttach() {
        probeServer { [weak self] ready in
            guard let self else { return }
            if ready {
                self.showWindow()
                return
            }

            do {
                let runtime = try RuntimeResolver.resolve()
                try self.launchHarness(using: runtime)
                self.waitUntilReady()
            } catch {
                self.showError(
                    "无法启动 DeepSeek Harness",
                    detail: "\(error.localizedDescription)\n\n请安装 Node.js 22+ 和官方 @deepseek-ai/dsh，或通过 DSH_NATIVE_NODE 与 DSH_NATIVE_ENTRY 指定路径。"
                )
            }
        }
    }

    private func launchHarness(using runtime: HarnessRuntime) throws {
        let process = Process()
        process.executableURL = runtime.node
        process.arguments = [runtime.dshEntry.path, "web"]

        var environment = ProcessInfo.processInfo.environment
        let commonPaths = [
            runtime.node.deletingLastPathComponent().path,
            "/opt/homebrew/bin",
            "/usr/local/bin",
            "/usr/bin",
            "/bin"
        ]
        environment["PATH"] = commonPaths.joined(separator: ":")
        process.environment = environment

        let logURL = try RuntimeResolver.logFileURL()
        FileManager.default.createFile(atPath: logURL.path, contents: nil)
        if let handle = try? FileHandle(forWritingTo: logURL) {
            _ = try? handle.seekToEnd()
            process.standardOutput = handle
            process.standardError = handle
        }

        try process.run()
        serverProcess = process
    }

    private func waitUntilReady() {
        readinessAttempts = 0
        readinessTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] timer in
            guard let self else { return }
            self.readinessAttempts += 1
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
        var request = URLRequest(url: harnessURL)
        request.timeoutInterval = 0.8
        URLSession.shared.dataTask(with: request) { data, response, _ in
            let statusOK = (response as? HTTPURLResponse)?.statusCode == 200
            let body = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
            let isHarness = body.contains("__DSH_BOOT__") || body.localizedCaseInsensitiveContains("DeepSeek Harness")
            DispatchQueue.main.async { completion(statusOK && isHarness) }
        }.resume()
    }

    private func showWindow() {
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
        if target.host == "127.0.0.1" || target.host == "localhost" {
            decisionHandler(.allow)
        } else {
            NSWorkspace.shared.open(target)
            decisionHandler(.cancel)
        }
    }

    @objc private func reloadPage() {
        webView?.reload()
    }

    @objc private func showAbout() {
        NSApp.orderFrontStandardAboutPanel(options: [
            .applicationName: "DeepSeek Harness Native",
            .applicationVersion: "0.2.0",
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
