# Architecture

DeepSeek Harness Native is deliberately a shell, not a fork of DeepSeek Harness.

## Boundaries

```text
┌──────────────────────────────────────────────┐
│ DeepSeek Harness Native                     │
│  native window · runtime discovery · logs   │
│  health check · child-process lifecycle      │
└──────────────────────┬───────────────────────┘
                       │ http://127.0.0.1:{verified or private port}
┌──────────────────────▼───────────────────────┐
│ Official DeepSeek Harness                    │
│  dsh web · official UI · plugins · sessions  │
│  provider configuration · tools              │
└──────────────────────────────────────────────┘
```

The shell owns only desktop concerns. The official runtime owns all agent behavior, UI, plugins, sessions, tools, and provider configuration.

## macOS implementation

- AppKit manages the application and native window.
- WKWebView renders the official local UI using the WebKit already supplied by macOS.
- `RuntimeResolver` finds a compatible Node.js 22+ binary and the official `@deepseek-ai/dsh` entry point.
- The shell attaches only when port 3080 belongs to the current user's official dsh process and its response carries the Harness boot signature.
- Otherwise, the shell allocates a random loopback port and starts its own official dsh child process.
- Navigation stays on the exact active origin. Explicitly clicked HTTP(S) and mail links open in the default system application; custom and file schemes are blocked.
- Health checks stop reading after 64 KiB and use short socket timeouts.
- Logs are written to `~/Library/Logs/DeepSeek Harness Native/dsh.log` with user-only permissions.
- The App is single-instance per bundle identifier and manages only the child it starts.

## Runtime resolution order

1. Explicit `DSH_NATIVE_NODE` and `DSH_NATIVE_ENTRY` overrides.
2. Common Homebrew, Volta, asdf, mise, fnm, and nvm locations.
3. App-managed runtime directory reserved for the Adaptive Runtime edition.

The resolver validates the Node major version, executable permissions, dsh package identity, and package permissions before launching Harness. Dynamic-loader and Node injection variables are removed from the child environment while provider configuration remains untouched.

## Cross-platform direction

The public cross-platform edition will keep the same boundary while replacing the platform-specific window layer with Tauri 2:

- macOS: WKWebView
- Windows: WebView2
- Linux: WebKitGTK

No platform should bundle Chromium unless a future compatibility requirement makes that unavoidable.
