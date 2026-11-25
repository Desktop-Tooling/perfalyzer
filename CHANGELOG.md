# Changelog

## 0.1.0 (2026-11-24)

### Added

- **`perfalyzer:core` D library:** Frame-timing data structures, percentile / 1% low / 0.1% low FPS metrics, PresentMon v1/v2 CSV parser with `Hardware: Independent Flip` → `Composed: Flip` transition detection, A/B comparison engine, JSON serialization, and Markdown evidence report exporter.
- **`perfalyzer:video` D library:** Cross-platform `ffprobe`/`ffmpeg` binary discovery (including Windows WinGet Packages fallback for truncated `PATH`), `ffprobe` CFR/VFR PTS gap analyzer, streaming `ffmpeg` grayscale rawvideo pipe into LLVM-compiled D MAD / high-diff / coarse block-motion kernels, and motion-gated duplicate hitch + sub-60 cadence + motion-jump detector.
- **`perfalyzer:diagnostics` D library:** Vanguard-safe user-mode Windows culprit probes (capture/overlay process detection, Windows Game Mode / Xbox Game DVR / DWM MPO registry checks, display refresh & multi-monitor VRR cap analysis, storage cache minifilter detection, and 30-day `WHEA-Logger` Event Log hardware health verification).
- **`perfalyzer` CLI:** OpenShellOrg `prohelp` (`help.sdl`) progressive CLI with `analyze`, `presentmon`, `diagnose`, and `doctor` subcommands (`CH-n`, `CO-n`, `CD-n`).
- **Desktop GUI (`apps/desktop`):** Tauri v2 + SolidJS + Tailwind CSS v4 application with self-hosted Fontsource typography (`Plus Jakarta Sans Variable` + `JetBrains Mono Variable`), interactive frame-time & motion canvas timeline, hitch verification video scrubber, live culprit scan view, and PresentMon A/B comparator.
