/// Bundled release highlights for Perfalyzer's in-app What's new surface.
module perfalyzer_gui.whats_new_data;

import dui.whats_new : WhatsNewHighlight, WhatsNewRelease;

private static immutable WhatsNewHighlight[] highlights_0_3_0 = [
    WhatsNewHighlight(
        "palette",
        "Full Settings & Theme Switching",
        "Configure Light, Dark, or Follow-system theme mode with live Windows title-bar frame syncing, default game FPS, and startup preferences persisted to config.kdl.",
        "appearance",
        "Open this setting",
        "full-settings-theme-switching",
    ),
    WhatsNewHighlight(
        "download",
        "Built-in Updates, Rotating Logs & Redacted Debug Dump",
        "Standardized Updates & Diagnostics backed by app-essentials: check GitHub releases, view rotating logs, copy redacted debug info, or export a debug dump.",
        "updates",
        "Open this setting",
        "built-in-updates-rotating-logs-redacted-debug-dump",
    ),
    WhatsNewHighlight(
        "layers",
        "RustyFiles-Compatible File Pickers & Cleaner Browse Row",
        "All Open, Save, and Export dialogs now use Windows COM Common Item Dialogs so RustyFiles intercepts them automatically, and Browse sits directly beside the path input.",
        "recording",
        "Open this setting",
        "rustyfiles-compatible-file-pickers-cleaner-browse-row",
    ),
    WhatsNewHighlight(
        "shield",
        "Window Title-Bar Icon & Open-Source Licenses",
        "Embedded the Perfalyzer waveform icon across the window title bar, taskbar, and installer, and added full MIT and third-party license notices in Settings.",
        "licenses",
        "Open this setting",
        "window-title-bar-icon-open-source-licenses",
    ),
];

private static immutable WhatsNewHighlight[] highlights_0_2_1 = [
    WhatsNewHighlight(
        "eye",
        "Dark-Mode Window Chrome & Sidebar Selection Fix",
        "Synced the native Windows DWM frame border with dark mode and fixed DUI sidebar clicks always selecting the last item.",
    ),
];

private static immutable WhatsNewRelease[] perfalyzerReleases = [
    WhatsNewRelease(
        "0.3.0",
        "Brings Perfalyzer up to date with full Settings, app-essentials Updates & Diagnostics, What's new, open-source licenses, RustyFiles-compatible COM file dialogs, title-bar icon, and cleaner Browse layout.",
        "GitHub",
        "https://github.com/Desktop-Tooling/perfalyzer/releases/tag/v0.3.0",
        highlights_0_3_0,
    ),
    WhatsNewRelease(
        "0.2.1",
        "Rebuilt on DUI 0.8.0 / Dew 0.1.27 with synchronized dark-mode window borders and reliable sidebar navigation.",
        "GitHub",
        "https://github.com/Desktop-Tooling/perfalyzer/releases/tag/v0.2.1",
        highlights_0_2_1,
    ),
];

immutable(WhatsNewRelease)[] perfalyzerWhatsNewReleases() @safe pure nothrow
{
    return perfalyzerReleases;
}
