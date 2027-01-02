# Changelog

## Unreleased

### Changed

- Desktop and D GUI use the App Updater launch gate from app-essentials 0.3.2. Subscribe no longer sends a feed URL.
- **DUI 0.8.20:** Upgraded `perfalyzer-gui` to `dui ~>0.8.20` so app borders stay untinted by default.
- **DUI 0.8.15 / Dew 0.1.31:** Upgraded `perfalyzer-gui` to `dui ~>0.8.15` and `dew ~>0.1.31` from the DUB registry.

## 0.2.1 (2026-12-28)

### Changed

- **DUI 0.8.20:** Upgraded `perfalyzer-gui` to `dui ~>0.8.20` so app borders stay untinted by default.
- **DUI 0.8.0 / Dew 0.1.27:** Upgraded `perfalyzer-gui` to `dui ~>0.8.0` and `dew ~>0.1.27` from the DUB registry.

### Fixed

- **Desktop CI/Release lockfile:** Synced `apps/desktop/pnpm-lock.yaml` with `apps/desktop/package.json` so `pnpm install --frozen-lockfile` passes in CI and Release workflows.

## 0.2.0 (2026-12-24)

### Fixed

- **Dark-mode window border and title bar (Windows):** Synced DWM non-client frame attributes (`DWMWA_USE_IMMERSIVE_DARK_MODE`, `DWMWA_CAPTION_COLOR`, `DWMWA_BORDER_COLOR`, `DWMWA_TEXT_COLOR`) via `dui.window.frame_chrome.syncNativeWindowFrame` before showing the native window, and set `theme: "Dark"` in the Tauri window config.
- **Left sidebar always selecting the last item:** Upgraded to `dui` `0.4.1` and migrated the sidebar to `dui.Sidebar(SidebarItem[], ...)` so each row captures its own index safely instead of sharing a `foreach` closure variable.

## 2026-12-22

### Added

- **Native desktop GUI (`perfalyzer-gui`):** Added a D + DUI/Dew + tgc window (GLFW + Vello GPU backend) with Recording analysis, PresentMon A/B, System diagnostics, and Environment pages, native open/save dialogs, and drag-and-drop. `dub build -c windowed` builds it; `-c gui-headless` renders pages to PNG for CI and docs.
- **Windows installer:** Added a per-user WiX MSI (`scripts/build-windows-installer.ps1`, `packaging/wix/Perfalyzer.wxs`) that installs the GUI and CLI to `%LOCALAPPDATA%\Programs\Desktop-Tooling\Perfalyzer` and creates a **Perfalyzer** Start menu shortcut to `perfalyzer-gui.exe` with the Perfalyzer icon. `scripts/inspect-msi.ps1` reads the MSI tables without installing.
- **App icon:** `perfalyzer-gui.exe` now embeds the Perfalyzer icon (9 sizes) and version info from `assets/windows/perfalyzer-gui.rc`.

### Changed

- **DUI 0.8.20:** Upgraded `perfalyzer-gui` to `dui ~>0.8.20` so app borders stay untinted by default.
- **GUI sidebar:** The navigation items are top-aligned and each has an icon (video, chart, activity, monitor). A flexible spacer used to push them to the middle of the bar.
- **Frame-time graphs:** Both pages now draw the timeline with the shared `dui.chart` LineChart (DUI 0.1.24): axes with round tick values, a y-axis in ms, a legend for A/B, hitch events as vertical severity markers, and a frame-budget line on the recording page.
- **Light and dark:** `perfalyzer-gui --theme light|dark` picks the theme (used for screenshots).

### Fixed

- **Right-edge clipping:** The content column was as wide as the whole window next to a 220 px sidebar, so cards, the comparison verdict, diagnostics text and the status bar were cut off on the right. It now fills the remaining width, and long verdict, finding, evidence and action text wraps.
- **Console windows from the GUI:** ffprobe, ffmpeg, and wevtutil now start with `Config.suppressConsole`, so the GUI no longer opens console windows while it analyzes or runs diagnostics.
- **PresentMon A/B buttons:** Browse A, Browse B, and Analyze are visible again; before, a fixed-width spacer pushed them off the right edge.
- **Environment page:** long ffprobe/ffmpeg paths wrap instead of running past the card edge.

## 2026-12-12

- Help comes from prohelp 0.4.1 (DUB `~>0.4.1`): section summaries line up and wrap instead of being cut off, long usage lines wrap with a hanging indent, a docs link that only repeats the repository is hidden, and `?` / `?:i` are not help triggers (use `help`, `-help`, or `-help/i`).

## Unreleased

### Added

- **Updates & Diagnostics (`app-essentials`):** Added `app-essentials` (Rust) + `@devcentr/configui-web` integration to the Tauri desktop shell with SHA-256 verified update checks/installs, rotating diagnostics logs, redacted debug info copy/export, external log openers, and `latest.json` (`devcentr.update-feed/v1`) emission in `.github/workflows/release.yml`.

## 0.1.1 (2026-12-01)

### Changed

- **DUI 0.8.20:** Upgraded `perfalyzer-gui` to `dui ~>0.8.20` so app borders stay untinted by default.
- **Thread-Local GC (`tgc ~>0.2.0`):** Enabled `dlang-supplemental/tgc` (`Tgc_default` + `tgc.gcobj`) as the default runtime garbage collector for the native D `perfalyzer` engine so per-thread allocations avoid global stop-the-world pauses.
- **Installers, Docs, & Marketing Page:** Added Windows NSIS & WiX MSI Tauri v2 installers bundling `perfalyzer.exe` with an OpenShellOrg `~/.local/bin` CLI shim hook, published Antora documentation to the Desktop Tooling docs hub, and added the `desktop-tooling.github.io/perfalyzer` landing page.

## 0.1.0 (2026-11-24)

### Added

- **`perfalyzer:core` D library:** Frame-timing data structures, percentile / 1% low / 0.1% low FPS metrics, PresentMon v1/v2 CSV parser with `Hardware: Independent Flip` → `Composed: Flip` transition detection, A/B comparison engine, JSON serialization, and Markdown evidence report exporter.
- **`perfalyzer:video` D library:** Cross-platform `ffprobe`/`ffmpeg` binary discovery (including Windows WinGet Packages fallback for truncated `PATH`), `ffprobe` CFR/VFR PTS gap analyzer, streaming `ffmpeg` grayscale rawvideo pipe into LLVM-compiled D MAD / high-diff / coarse block-motion kernels, and motion-gated duplicate hitch + sub-60 cadence + motion-jump detector.
- **`perfalyzer:diagnostics` D library:** Vanguard-safe user-mode Windows culprit probes (capture/overlay process detection, Windows Game Mode / Xbox Game DVR / DWM MPO registry checks, display refresh & multi-monitor VRR cap analysis, storage cache minifilter detection, and 30-day `WHEA-Logger` Event Log hardware health verification).
- **`perfalyzer` CLI:** OpenShellOrg `prohelp` (`help.sdl`) progressive CLI with `analyze`, `presentmon`, `diagnose`, and `doctor` subcommands (`CH-n`, `CO-n`, `CD-n`).
- **Desktop GUI (`apps/desktop`):** Tauri v2 + SolidJS + Tailwind CSS v4 application with self-hosted Fontsource typography (`Plus Jakarta Sans Variable` + `JetBrains Mono Variable`), interactive frame-time & motion canvas timeline, hitch verification video scrubber, live culprit scan view, and PresentMon A/B comparator.
