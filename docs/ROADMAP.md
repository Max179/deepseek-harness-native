# Roadmap

## Phase 1 — native macOS proof of concept

- [x] Native AppKit window with WKWebView
- [x] Attach to an existing official Harness instance
- [x] Start and stop the official `dsh web` child process
- [x] Health check and startup timeout
- [x] Runtime discovery without user-specific paths
- [x] Universal 2 build script targeting macOS 13+
- [x] Exact-origin WebView navigation policy
- [x] Verified official-process reuse and private random ports
- [x] Runtime/file-permission validation and protected logs
- [x] Single-instance behavior and signed local builds

## Phase 2 — distributable macOS release

- [ ] First-run runtime diagnostics
- [ ] Adaptive Node.js and dsh installation
- [ ] Runtime download signatures and checksums
- [ ] Preferences and log viewer
- [ ] Code signing, notarization, and DMG packaging
- [ ] Automated release workflow

## Phase 3 — cross-platform shell

- [ ] Tauri 2 workspace
- [ ] Windows x64 and ARM64 builds using WebView2
- [ ] Linux x64 and ARM64 builds using WebKitGTK
- [ ] Platform-specific runtime discovery and managed runtime directories
- [ ] Cross-platform installer and update tests

## Phase 4 — reliability

- [ ] Runtime rollback after failed health check
- [ ] Port conflict diagnostics and configurable port support
- [ ] Crash recovery and structured local logs
- [ ] Delta updates

The project intentionally does not plan to fork or redesign the official Harness UI.
