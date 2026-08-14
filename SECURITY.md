# Security policy

## Supported versions

Only the latest commit on the default branch is currently supported while the project is in pre-release development.

## Reporting a vulnerability

Please use GitHub's private vulnerability reporting feature instead of opening a public issue. Include the affected version, reproduction steps, and potential impact.

## Security boundaries

DeepSeek Harness Native does not implement the agent runtime and does not take custody of provider API keys. Those responsibilities remain with the official DeepSeek Harness runtime.

The desktop shell is responsible for:

- validating both the owner/command of a reused local process and the Harness page signature;
- starting private instances on a randomly allocated loopback port;
- limiting in-window navigation to the exact active Harness origin;
- managing only the child process it starts;
- validating Node.js 22+ and the official `@deepseek-ai/dsh` package before execution;
- stripping dynamic-loader and Node injection variables from the child environment;
- protecting the log directory and file with user-only permissions;
- sealing local builds with code signing and supporting Developer ID signing for releases;
- validating future managed-runtime downloads before execution.

The shell intentionally renders the unmodified official Harness UI in the operating system WebView.
It does not add a JavaScript bridge and does not read or store provider API keys.
