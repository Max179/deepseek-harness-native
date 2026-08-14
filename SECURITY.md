# Security policy

## Supported versions

Only the latest commit on the default branch is currently supported while the project is in pre-release development.

## Reporting a vulnerability

Please use GitHub's private vulnerability reporting feature instead of opening a public issue. Include the affected version, reproduction steps, and potential impact.

## Security boundaries

DeepSeek Harness Native does not implement the agent runtime and does not take custody of provider API keys. Those responsibilities remain with the official DeepSeek Harness runtime.

The desktop shell is responsible for:

- validating that the local page appears to be an official Harness instance;
- limiting in-window navigation to localhost;
- managing only the child process it starts;
- avoiding secrets in logs and update metadata;
- validating future managed-runtime downloads before execution.
