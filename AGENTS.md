# perfalyzer

Org overlay: `Desktop-Tooling/agent-rules/AGENTS.md`.
Shared rules: `dev-centr/agent-rules`.

## Architecture

- **D libraries & CLI** (`dub.sdl`, `libs/core`, `libs/video`, `libs/diagnostics`, `source/app.d`): native LLVM-compiled frame-timing math (LDC2), `ffprobe` + `ffmpeg` streaming visual analysis, PresentMon CSV analysis, Vanguard-safe Windows user-mode culprit probes, and OpenShellOrg `prohelp` (`help.sdl`) CLI.
- **Desktop GUI** (`apps/desktop`): Tauri v2 + SolidJS + Tailwind CSS + self-hosted Fontsource typography.
