module perfalyzer.diagnostics.probes;

import std.algorithm : canFind, sort, uniq;
import std.array : array, join;
import std.conv : to;
import std.datetime.systime : Clock;
import std.format : format;
import std.string : strip, toLower;

import perfalyzer.core.types;

/// Run all Vanguard-safe user-mode system diagnostic probes (zero DLL injection, zero kernel drivers).
SystemDiagnosticReport runSystemDiagnostics() {
    SystemDiagnosticReport report;
    report.collectedAtIso = Clock.currTime().toISOExtString();

    version (Windows) {
        report.platform = "windows";
        probeCaptureAndOverlayProcesses(report);
        probeWindowsGameAndDwmConfig(report);
        probeDisplaysAndVrr(report);
        probeWheaHardwareHealth(report);
        probeStorageCacheDrivers(report);
    } else {
        version (OSX) report.platform = "macos";
        else report.platform = "linux";
        report.findings ~= DiagnosticFinding(
            "platform-non-windows",
            CulpritCategory.windowsConfig,
            FindingSeverity.info,
            "Windows live probes unavailable on this OS",
            "Live capture/overlay, Game DVR, DisplayConfig, and WHEA Event Log probes are implemented for Windows. Video recording analysis works cross-platform.",
            "platform=" ~ report.platform,
            "Use `perfalyzer analyze <video>` on any platform, or run `perfalyzer diagnose` on Windows."
        );
    }

    return report;
}

version (Windows) {
    import core.sys.windows.windows;
    import core.sys.windows.tlhelp32;
    import std.windows.registry;
    import std.process : execute, Config;

    private struct KnownApp {
        string exeLower;
        string displayName;
        string role; // "capture", "overlay", "limiter"
    }

    private static immutable KnownApp[] knownSuspects = [
        KnownApp("medal.exe", "Medal.tv", "capture"),
        KnownApp("medalencoder.exe", "Medal.tv Encoder", "capture"),
        KnownApp("gamebarftserver.exe", "Xbox Game Bar Capture", "capture"),
        KnownApp("obs64.exe", "OBS Studio", "capture"),
        KnownApp("obs32.exe", "OBS Studio", "capture"),
        KnownApp("rtss.exe", "RivaTuner Statistics Server (RTSS)", "limiter"),
        KnownApp("msiafterburner.exe", "MSI Afterburner", "overlay"),
        KnownApp("overwolf.exe", "Overwolf Overlay", "overlay"),
        KnownApp("discord.exe", "Discord (check overlay setting)", "overlay"),
        KnownApp("radeonsoftware.exe", "AMD Adrenalin Software", "overlay"),
        KnownApp("nvidia overlay.exe", "NVIDIA App Overlay", "overlay"),
        KnownApp("nvsphelper64.exe", "NVIDIA ShadowPlay Capture", "capture"),
    ];

    private void probeCaptureAndOverlayProcesses(ref SystemDiagnosticReport report) {
        string[] runningLower;
        HANDLE snap = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
        if (snap != INVALID_HANDLE_VALUE) {
            scope (exit) CloseHandle(snap);
            PROCESSENTRY32W pe;
            pe.dwSize = PROCESSENTRY32W.sizeof;
            if (Process32FirstW(snap, &pe)) {
                do {
                    string name = wcharsToUtf8(pe.szExeFile[]);
                    if (name.length > 0) runningLower ~= name.toLower();
                } while (Process32NextW(snap, &pe));
            }
        }

        string[] captures;
        string[] overlays;
        string[] limiters;

        foreach (app; knownSuspects) {
            if (runningLower.canFind(app.exeLower)) {
                report.detectedCaptureApps ~= app.displayName;
                if (app.role == "capture") captures ~= app.displayName;
                else if (app.role == "limiter") limiters ~= app.displayName;
                else overlays ~= app.displayName;
            }
        }

        if (captures.length > 0) {
            bool multiCapture = captures.length >= 2 || (captures.length >= 1 && overlays.length >= 2);
            report.findings ~= DiagnosticFinding(
                "active-capture-hooks",
                CulpritCategory.captureOverlay,
                multiCapture ? FindingSeverity.suspect : FindingSeverity.warning,
                multiCapture ? "Multiple capture/overlay pipelines active" : "Active game capture software detected",
                "Background capture and replay buffers hook the DXGI Present chain and copy GPU render surfaces, which can cause 15-40 ms frametime spikes even when the in-game FPS counter stays steady.",
                "Running: " ~ report.detectedCaptureApps.join(", "),
                "Disable in-game overlays (Medal 'Enable Overlay', Discord/AMD/Overwolf overlays) first, ensure only one recorder is active, and run a 2-minute PresentMon A/B comparison with the capture app exited."
            );
        } else if (overlays.length > 0 || limiters.length > 0) {
            report.findings ~= DiagnosticFinding(
                "active-overlays-limiters",
                CulpritCategory.captureOverlay,
                FindingSeverity.info,
                "Overlay or frame-limiter utilities running",
                "Overlay injectors and external frame limiters can interact with FreeSync/VRR or alt-tab presentation transitions.",
                "Running: " ~ report.detectedCaptureApps.join(", "),
                "If stutters occur right after alt-tabbing, test with overlays disabled and verify only one FPS limiter (e.g. AMD FRTC or RTSS, not dynamic Radeon Chill) is active."
            );
        } else {
            report.findings ~= DiagnosticFinding(
                "no-capture-conflict",
                CulpritCategory.captureOverlay,
                FindingSeverity.ok,
                "No competing capture or overlay hooks detected",
                "None of the common game capture or overlay hook processes (Medal, GameBarFTServer, OBS, RTSS, Overwolf) are currently running.",
                "0 capture/overlay processes matched",
                "Clean baseline for PresentMon A/B frametime testing."
            );
        }
    }

    private void probeWindowsGameAndDwmConfig(ref SystemDiagnosticReport report) {
        // 1. Windows Game Mode
        int gameMode = readRegDword(Registry.currentUser, `Software\Microsoft\GameBar`, "AutoGameModeEnabled", -1);
        if (gameMode == 0) {
            report.findings ~= DiagnosticFinding(
                "windows-game-mode-off",
                CulpritCategory.windowsConfig,
                FindingSeverity.warning,
                "Windows Game Mode is disabled",
                "Some capture tools (including Medal's 'Disable Windows Game Mode' option) turn Game Mode off, which on modern Windows 10/11 can increase background scheduler interference.",
                `HKCU\Software\Microsoft\GameBar\AutoGameModeEnabled = 0`,
                "Re-enable Windows Game Mode and test A/B frametimes; avoid letting third-party recorders override Windows scheduling silently."
            );
        } else {
            report.findings ~= DiagnosticFinding(
                "windows-game-mode-on",
                CulpritCategory.windowsConfig,
                FindingSeverity.ok,
                "Windows Game Mode is enabled (or default)",
                "Windows Game Mode is active to prioritize foreground game threads and suppress Windows Update restarts during play.",
                format(`AutoGameModeEnabled = %d (default/on)`, gameMode),
                "No change needed."
            );
        }

        // 2. Xbox Game DVR / Background Recording
        int dvrStore = readRegDword(Registry.currentUser, `System\GameConfigStore`, "GameDVR_Enabled", 0);
        int appCapture = readRegDword(Registry.currentUser, `Software\Microsoft\Windows\CurrentVersion\GameDVR`, "AppCaptureEnabled", 0);
        if (appCapture == 1) {
            bool hasOtherCapture = report.detectedCaptureApps.canFind("Medal.tv") || report.detectedCaptureApps.canFind("OBS Studio");
            report.findings ~= DiagnosticFinding(
                "game-dvr-background-capture",
                CulpritCategory.captureOverlay,
                hasOtherCapture ? FindingSeverity.suspect : FindingSeverity.warning,
                hasOtherCapture ? "Dual capture conflict: Xbox Game DVR + third-party recorder" : "Windows Background Recording (Game DVR) is enabled",
                "Background recording keeps a continuous capture hook active in Windows.",
                format("AppCaptureEnabled = %d, GameDVR_Enabled = %d", appCapture, dvrStore),
                "Disable Settings -> Gaming -> Captures -> 'Record what happened' if you already use Medal, OBS, or driver replay."
            );
        } else {
            report.findings ~= DiagnosticFinding(
                "game-dvr-disabled",
                CulpritCategory.captureOverlay,
                FindingSeverity.ok,
                "Xbox Game DVR background recording is off",
                "Windows Game DVR background capture is not competing with other recorders.",
                format("AppCaptureEnabled = %d, GameDVR_Enabled = %d", appCapture, dvrStore),
                "No change needed."
            );
        }

        // 3. DWM Multi-Plane Overlay (MPO) registry override
        int mpoOverride = readRegDword(Registry.localMachine, `SOFTWARE\Microsoft\Windows\Dwm`, "OverlayTestMode", -1);
        if (mpoOverride == 5) {
            report.findings ~= DiagnosticFinding(
                "dwm-mpo-disabled",
                CulpritCategory.displayVrr,
                FindingSeverity.info,
                "DWM Multi-Plane Overlay (MPO) is manually disabled",
                "OverlayTestMode=5 disables hardware MPO planes. This is a common workaround for AMD/NVIDIA alt-tab flicker, though it forces more DWM composition.",
                `HKLM\SOFTWARE\Microsoft\Windows\Dwm\OverlayTestMode = 5`,
                "Keep only if it solved flicker/black-screens on your driver; otherwise test default MPO enabled on newer drivers."
            );
        }
    }

    private void probeDisplaysAndVrr(ref SystemDiagnosticReport report) {
        DISPLAY_DEVICEW dd;
        dd.cb = DISPLAY_DEVICEW.sizeof;

        int maxHz = 0;
        int minHz = int.max;

        for (DWORD idx = 0; EnumDisplayDevicesW(null, idx, &dd, 0) != 0; idx++) {
            if ((dd.StateFlags & DISPLAY_DEVICE_ACTIVE) == 0) continue;

            DEVMODEW dm;
            dm.dmSize = DEVMODEW.sizeof;
            if (EnumDisplaySettingsW(dd.DeviceName.ptr, ENUM_CURRENT_SETTINGS, &dm) != 0) {
                DisplayInfo info;
                info.deviceName = wcharsToUtf8(dd.DeviceName[]);
                info.monitorName = wcharsToUtf8(dd.DeviceString[]);
                info.width = cast(int) dm.dmPelsWidth;
                info.height = cast(int) dm.dmPelsHeight;
                info.refreshHz = cast(int) dm.dmDisplayFrequency;
                info.isPrimary = (dd.StateFlags & DISPLAY_DEVICE_PRIMARY_DEVICE) != 0;
                report.displays ~= info;

                if (info.refreshHz > maxHz) maxHz = info.refreshHz;
                if (info.refreshHz > 0 && info.refreshHz < minHz) minHz = info.refreshHz;
            }
            dd.cb = DISPLAY_DEVICEW.sizeof;
        }

        if (report.displays.length == 0) return;

        if (report.displays.length > 1 && maxHz > minHz && (maxHz - minHz) >= 30) {
            report.findings ~= DiagnosticFinding(
                "mixed-refresh-monitors",
                CulpritCategory.displayVrr,
                FindingSeverity.warning,
                format("Mixed multi-monitor refresh rates detected (%d Hz and %d Hz)", maxHz, minHz),
                "Hardware-accelerated video or animated browser/Discord tabs on a lower-Hz secondary monitor can trigger DWM composition stalls or kick borderless games out of Independent Flip after alt-tabbing.",
                format("%d active displays, range %d Hz - %d Hz", report.displays.length, minHz, maxHz),
                format("Use Fullscreen (or verify Hardware: Independent Flip in PresentMon) and cap in-game/FRTC FPS at %d FPS (3 below %d Hz) to stay cleanly inside your FreeSync/VRR range.", maxHz - 3, maxHz)
            );
        } else if (maxHz >= 100) {
            report.findings ~= DiagnosticFinding(
                "high-refresh-vrr-guidance",
                CulpritCategory.displayVrr,
                FindingSeverity.ok,
                format("High-refresh display active (%d Hz)", maxHz),
                format("For Tear-Free FreeSync/VRR without hitting the upper refresh boundary, pair FreeSync ON with a fixed FPS cap of %d FPS (avoid dynamic AMD Radeon Chill).", maxHz - 3),
                format("Primary/max refresh = %d Hz across %d display(s)", maxHz, report.displays.length),
                format("Use AMD Frame Rate Target Control (FRTC) or RTSS at %d FPS; verify FPS does not exceed %d Hz where VRR disengages.", maxHz - 3, maxHz)
            );
        } else {
            report.findings ~= DiagnosticFinding(
                "display-60hz-check",
                CulpritCategory.displayVrr,
                FindingSeverity.info,
                format("Display currently running at %d Hz", maxHz),
                "If your monitor supports 120/144/165+ Hz and FreeSync, Windows Advanced Display settings may have reset to 60 Hz after a driver install.",
                format("Max detected refresh = %d Hz", maxHz),
                "Verify Windows Settings -> System -> Display -> Advanced display matches your panel's native refresh rate."
            );
        }
    }

    private void probeWheaHardwareHealth(ref SystemDiagnosticReport report) {
        try {
            auto res = execute([
                "wevtutil", "qe", "System",
                `/q:*[System[Provider[@Name='Microsoft-Windows-WHEA-Logger'] and TimeCreated[timediff(@SystemTime) <= 2592000000]]]`,
                "/c:5", "/f:text"
            ], null, Config.suppressConsole);
            if (res.status == 0) {
                string outTrim = res.output.strip();
                if (outTrim.length == 0) {
                    report.findings ~= DiagnosticFinding(
                        "whea-clean",
                        CulpritCategory.hardwareHealth,
                        FindingSeverity.ok,
                        "0 WHEA hardware errors in the last 30 days",
                        "No Windows Hardware Error Architecture (WHEA-Logger) events were found in the System Event Log — strong evidence that CPU/RAM hardware is NOT failing.",
                        "System Event Log: 0 Microsoft-Windows-WHEA-Logger events (30d)",
                        "Focus troubleshooting on capture hooks, overlays, GPU driver state, and VRR/DWM pacing rather than replacing CPU or RAM."
                    );
                } else {
                    report.findings ~= DiagnosticFinding(
                        "whea-errors-present",
                        CulpritCategory.hardwareHealth,
                        FindingSeverity.suspect,
                        "WHEA hardware errors found in System Event Log (30 days)",
                        "Windows logged hardware machine-check / bus / memory errors within the last 30 days. This can indicate unstable RAM/CPU clocks, voltage, or failing hardware.",
                        outTrim.length > 260 ? outTrim[0 .. 260] ~ "..." : outTrim,
                        "Open Event Viewer -> Windows Logs -> System and filter by WHEA-Logger; verify RAM timings/XMP and CPU stability."
                    );
                }
            }
        } catch (Exception) {
        }
    }

    private void probeStorageCacheDrivers(ref SystemDiagnosticReport report) {
        string[] found;
        string[string] knownCacheServices = [
            "FancyCcV": "PrimoCache (SSD-caching volume filter driver)",
            "ecache": "AMD StoreMI / Enmotus FuzeDrive cache driver",
            "StoreMI": "AMD StoreMI storage tiering driver",
            "RstMwService": "Intel Rapid Storage Technology service",
        ];

        foreach (svcKey, label; knownCacheServices) {
            try {
                Key k = Registry.localMachine.getKey(`SYSTEM\CurrentControlSet\Services\` ~ svcKey, std.windows.registry.REGSAM.KEY_READ);
                if (k !is null) {
                    found ~= label;
                }
            } catch (Exception) {
            }
        }

        if (found.length > 0) {
            report.findings ~= DiagnosticFinding(
                "storage-cache-filter-drivers",
                CulpritCategory.storageFilter,
                FindingSeverity.info,
                "Third-party storage caching / filter driver installed",
                "Volume-level SSD-caching drivers operate as kernel storage minifilters. They rarely cause smooth-then-instant-relief stutter on their own, but can add DPC/I/O latency spikes during heavy recording writes.",
                "Detected: " ~ found.join(", "),
                "Keep as a secondary suspect behind capture/overlay hooks and GPU drivers; verify recording target I/O latency if stutters align with clip saves."
            );
        }
    }

    private int readRegDword(Key root, string subKeyPath, string valueName, int fallback) {
        try {
            Key k = root.getKey(subKeyPath, std.windows.registry.REGSAM.KEY_READ);
            Value v = k.getValue(valueName);
            return cast(int) v.value_DWORD();
        } catch (Exception) {
            return fallback;
        }
    }

    private string wcharsToUtf8(const(wchar)[] buf) {
        import std.utf : toUTF8;
        size_t len = 0;
        while (len < buf.length && buf[len] != 0) len++;
        if (len == 0) return "";
        return toUTF8(buf[0 .. len]);
    }
}
