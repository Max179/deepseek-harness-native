# Architecture

DeepSeek Harness Native is deliberately a shell, not a fork of DeepSeek Harness.

## Boundaries

```text
┌──────────────────────────────────────────────┐
│ DeepSeek Harness Native                     │
│  native window · runtime discovery · logs   │
│  health check · child-process lifecycle      │
└──────────────────────┬───────────────────────┘
                       │ http://127.0.0.1:3080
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
- The shell attaches to a valid existing Harness instance or starts a child process.
- A response signature check prevents an unrelated service on port 3080 from being mistaken for Harness.
- External links are opened by the default system browser.
- Logs are written to `~/Library/Logs/DeepSeek Harness Native/dsh.log`.

## Runtime resolution order

1. Explicit `DSH_NATIVE_NODE` and `DSH_NATIVE_ENTRY` overrides.
2. Common Homebrew, Volta, asdf, mise, fnm, and nvm locations.
3. App-managed runtime directory reserved for the Adaptive Runtime edition.

The resolver validates the Node major version before launching Harness.

## Cross-platform direction

The public cross-platform edition will keep the same boundary while replacing the platform-specific window layer with Tauri 2:

- macOS: WKWebView
- Windows: WebView2
- Linux: WebKitGTK

No platform should bundle Chromium unless a future compatibility requirement makes that unavoidable.
