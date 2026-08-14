# Packaging strategies

The project separates the desktop shell from the official Harness runtime so users can choose the right balance between size and convenience.

## 1. System Runtime — ultra-light

The installer contains only the native shell. It discovers an existing Node.js 22+ installation and an existing global `@deepseek-ai/dsh` package.

Advantages:

- Smallest download and disk footprint.
- No duplicate Node.js runtime.
- Official Harness can be updated independently with npm.

Trade-offs:

- Requires a compatible local developer environment.
- GUI applications do not always inherit shell PATH configuration, so discovery must cover nvm, fnm, Volta, asdf, mise, Homebrew, and manual overrides.
- A system Node upgrade can introduce compatibility changes.

Best for developers and package-manager users.

## 2. Adaptive Runtime — recommended

The installer remains small. On first launch it checks the local environment and downloads only what is missing into an app-owned data directory.

```text
Node 22+ and dsh found   → reuse both
Node 22+ found           → install only dsh
Nothing compatible found → install private Node + dsh
```

Advantages:

- One-click experience for non-technical users.
- No duplicate Node.js when a compatible runtime already exists.
- Does not modify the user's system Node installation.
- Runtime can be repaired, removed, or updated independently.

Trade-offs:

- First launch may require a download.
- Requires signed manifests, checksum validation, resume support, and update policy.
- Runtime compatibility must be tested for every dsh release.

This is the target design for general public distribution.

## 3. Fully Bundled — portable/offline

Every installer includes a platform-specific Node.js runtime and the full official Harness dependency tree.

Advantages:

- Works immediately without internet access or developer tools.
- Most predictable runtime and easiest support story.
- Suitable for managed or offline environments.

Trade-offs:

- Largest installer and installed footprint.
- Duplicates Node.js for users who already have it.
- Each OS and CPU architecture requires a separate runtime artifact.

Best for offline distribution and controlled environments.

## Release matrix

Artifacts should remain architecture-specific to avoid unnecessary downloads:

| Artifact | Shell | Runtime policy |
| --- | --- | --- |
| macOS arm64 | Tauri/WKWebView | Adaptive by default |
| macOS x64 | Tauri/WKWebView | Adaptive by default |
| Windows x64 | Tauri/WebView2 | Adaptive by default |
| Windows ARM64 | Tauri/WebView2 | Adaptive by default |
| Linux x64 | Tauri/WebKitGTK | Adaptive by default |
| Linux ARM64 | Tauri/WebKitGTK | Adaptive by default |

Universal 2 can be offered as a convenience artifact, but separate macOS builds should remain available for the smallest download.

## Runtime integrity

Adaptive and bundled editions must:

- pin supported Node and dsh version ranges;
- verify SHA-256 checksums before execution;
- download only from official release or registry endpoints;
- store runtime files in the per-user application data directory;
- never write provider keys into logs or update metadata;
- support rollback when a runtime update fails its health check.
