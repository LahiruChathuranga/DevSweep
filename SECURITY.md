# Security & Safety Policy

DevSweep operates on local developer filesystems. We treat any bug that could lead to unintended file deletion, symlink escape, path traversal, or command injection as a critical security issue.

## Supported Versions
Only the latest release / `main` branch is actively supported.

## Reporting a Vulnerability
Please **do not** open a public GitHub issue for path-validation bypasses, symlink escapes, or command-injection bugs.

Instead, report it privately via GitHub Security Advisories on this repository with:
- Steps to reproduce (exact path layout / fixture)
- Expected vs. actual guard behavior
- macOS and Xcode versions

We will acknowledge reports promptly and prioritize a fix with regression tests before public disclosure.
